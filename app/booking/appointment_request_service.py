from app.service_catalog import duration_minutes as configured_duration
"""Cancellation transactions. Caller validates CSRF and commits or rolls back.
All writers must acquire day lock before appointment row lock.
"""
from datetime import datetime, timedelta, timezone
from app.extensions import db
from app.models import Appointment, AppointmentRequest, Notification, Pet, OwnerProfile, User, Role, ClinicStaff
from app.booking.scheduling import (
    lock_booking_day,
    lock_booking_days,
)
from app.booking.appointment_request_policy import (
    can_request_cancel,
    is_effectively_pending,
    is_active_hold,
    calculate_request_timing,
    OWNER_REQUEST_LIMIT,
    OWNER_REQUEST_WINDOW_MINUTES,
    local,
    LOCAL_TZ,
)


class RequestError(ValueError):
    pass

def database_now():
    """
    Lấy thời gian thực từ PostgreSQL.

    Không sử dụng thời điểm bắt đầu transaction
    để kiểm tra hết hạn yêu cầu.
    """

    return db.session.execute(
        db.text("SELECT clock_timestamp()")
    ).scalar_one()

def clean_note(value, required=True):
    value = (value or '').strip()
    if len(value) > 2000 or (required and not value):
        raise RequestError('Vui lòng nhập nội dung hợp lệ (tối đa 2000 ký tự).')
    return value or None

def pending_request(appointment_id, now=None):
    """
    Lấy yêu cầu còn hiệu lực.

    Chỉ đọc dữ liệu, không tự cập nhật trạng thái
    khi người dùng mở trang hoặc gọi API.
    """

    now = database_now() if now is None else now

    r = (
        AppointmentRequest.query
        .filter_by(
            appointmentID=appointment_id,
            status="PENDING"
        )
        .populate_existing()
        .first()
    )

    if r is None:
        return None

    return r if is_effectively_pending(r, now) else None

def has_pending_change_request(
    appointment_id,
    now=None
):
    r = pending_request(
        appointment_id,
        now
    )

    return (
        r is not None
        and r.requestType in (
            "RESCHEDULE",
            "CHANGE_PROPOSAL"
        )
    )

def lock_appointment(
    appointment_id,
    version,
    extra_days=()
):
    """
    Khóa các ngày liên quan trước khi khóa lịch hẹn.

    extra_days:
        Các ngày đề xuất cần kiểm tra thêm.

    Thứ tự:
        1. Khóa ngày tăng dần.
        2. Khóa bản ghi appointment.
        3. Kiểm tra lại phiên bản lịch.
    """

    day = (
        db.session.query(Appointment.scheduledDate)
        .filter_by(appointmentID=appointment_id)
        .scalar()
    )

    if day is None:
        raise RequestError(
            "Không tìm thấy lịch hẹn."
        )

    pending_day = db.session.query(AppointmentRequest.proposedDate).filter_by(appointmentID=appointment_id, status='PENDING').scalar()
    lock_booking_days(day, pending_day, *extra_days)

    a = (
        Appointment.query
        .filter_by(appointmentID=appointment_id)
        .populate_existing()
        .with_for_update(of=Appointment)
        .first()
    )

    if (
        a is None
        or a.scheduledDate != day
        or a.updatedAt is None
        or version != a.updatedAt.isoformat()
    ):
        raise RequestError(
            "Lịch hẹn vừa thay đổi. "
            "Vui lòng tải lại trang."
        )

    current_pending_day = db.session.query(AppointmentRequest.proposedDate).filter_by(appointmentID=appointment_id, status='PENDING').scalar()
    if current_pending_day is not None and current_pending_day not in (day, pending_day, *extra_days):
        raise RequestError('Yêu cầu vừa thay đổi. Vui lòng tải lại trang.')
    return a

def owner_user_id(a):
    return db.session.query(OwnerProfile.userID).join(Pet, Pet.ownerID == OwnerProfile.ownerID).filter(Pet.petID == a.petID).scalar()


def require_actor(a, actor, role):
    if actor.status != 'ACTIVE' or not actor.has_role(role):
        raise RequestError('Bạn không có quyền thao tác.')
    if role == 'PET_OWNER' and owner_user_id(a) != actor.userID:
        raise RequestError('Bạn không có quyền thao tác.')
    if role == 'RECEPTIONIST' and not ClinicStaff.query.filter_by(userID=actor.userID, status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first():
        raise RequestError('Nhân viên không còn hoạt động.')


def notify(uid, a, kind, title, content):
    if uid is not None:
        db.session.add(Notification(userID=uid, type=kind, title=title, content=content, referenceType='APPOINTMENT', referenceID=a.appointmentID, isRead=False))


def notify_reception(a, kind, title, content):
    users = User.query.join(ClinicStaff, ClinicStaff.userID == User.userID).filter(User.status=='ACTIVE', ClinicStaff.status=='ACTIVE', ClinicStaff.has_job_role("RECEPTIONIST"), User.roles.any(db.and_(Role.roleCode=='RECEPTIONIST', Role.isActive.is_(True)))).all()
    for u in users:
        notify(u.userID, a, kind, title, content)


def close_request(r, status, actor_id, note, now):
    r.status, r.respondedByUserID, r.responseNote, r.respondedAt = status, actor_id, note, now


def expire_pending_request(a):
    """
    Đóng yêu cầu đổi lịch đã hết hạn.

    Điều kiện:
        Caller đã khóa bản ghi appointment.

    Chỉ giải phóng chỗ, không tạo giữ chỗ mới
    và không thay đổi lịch hẹn hiện tại.

    Caller chịu trách nhiệm commit hoặc rollback.
    """

    r = (
        AppointmentRequest.query
        .filter_by(
            appointmentID=a.appointmentID,
            status="PENDING"
        )
        .populate_existing()
        .with_for_update(of=AppointmentRequest)
        .first()
    )

    if r is None:
        return None

    # Yêu cầu hủy không có thời hạn.
    if r.requestType == "CANCEL":
        return None

    if r.requestType not in (
        "RESCHEDULE",
        "CHANGE_PROPOSAL"
    ):
        return None

    now = database_now()

    if r.expiresAt is None or now < r.expiresAt:
        return None

    note = (
        "Yêu cầu đã hết thời hạn phản hồi. "
        "Lịch hẹn hiện tại được giữ nguyên."
    )

    close_request(
        r,
        "EXPIRED",
        None,
        note,
        now
    )

    notify(
        owner_user_id(a),
        a,
        "APPOINTMENT_CHANGE_EXPIRED",
        "Yêu cầu thay đổi lịch đã hết hạn",
        f"Lịch {a.appointmentCode}. {note}"
    )

    notify_reception(
        a,
        "APPOINTMENT_CHANGE_EXPIRED",
        "Yêu cầu thay đổi lịch đã hết hạn",
        f"Lịch {a.appointmentCode}. {note}"
    )

    # Cập nhật trạng thái trước khi tạo
    # một yêu cầu PENDING mới.
    db.session.flush()

    return r


def ensure_no_pending_request(a):
    """
    Kiểm tra lịch không còn yêu cầu đang chờ.

    Caller phải khóa appointment trước khi gọi.
    """

    expire_pending_request(a)

    r = (
        AppointmentRequest.query
        .filter_by(
            appointmentID=a.appointmentID,
            status="PENDING"
        )
        .populate_existing()
        .with_for_update(of=AppointmentRequest)
        .first()
    )

    if r is not None:
        raise RequestError(
            "Lịch hẹn đang có yêu cầu chờ xử lý. "
            "Vui lòng xử lý hoặc rút yêu cầu "
            "hiện tại trước khi tiếp tục."
        )


def enforce_owner_reschedule_limit(
    a,
    actor,
    now=None
):
    """
    Giới hạn chủ nuôi gửi tối đa 3 yêu cầu
    đổi lịch trong 60 phút cho mỗi lịch hẹn.

    Tính cả yêu cầu đã rút, bị từ chối,
    hết hạn hoặc đã được xử lý.

    Không áp dụng cho yêu cầu hủy.
    Không áp dụng cho đề xuất của lễ tân.

    Caller đã khóa appointment và kiểm tra quyền.
    """

    now = (
        database_now()
        if now is None
        else now
    )

    window_start = now - timedelta(
        minutes=OWNER_REQUEST_WINDOW_MINUTES
    )

    recent_requests = (
        AppointmentRequest.query
        .filter(
            AppointmentRequest.appointmentID
            == a.appointmentID,

            AppointmentRequest.requestedByUserID
            == actor.userID,

            AppointmentRequest.requestedByRole
            == "PET_OWNER",

            AppointmentRequest.requestType
            == "RESCHEDULE",

            AppointmentRequest.createdAt
            > window_start
        )
        .order_by(
            AppointmentRequest.createdAt.desc(),
            AppointmentRequest.requestID.desc()
        )
        .limit(OWNER_REQUEST_LIMIT)
        .all()
    )

    if len(recent_requests) < OWNER_REQUEST_LIMIT:
        return

    retry_at = (
        recent_requests[-1].createdAt
        + timedelta(
            minutes=OWNER_REQUEST_WINDOW_MINUTES
        )
    )

    retry_label = local(retry_at).strftime(
        "%H:%M:%S ngày %d/%m/%Y"
    )

    raise RequestError(
        "Bạn đã gửi tối đa 3 yêu cầu đổi lịch "
        "trong 60 phút cho lịch hẹn này. "
        f"Bạn có thể gửi lại từ {retry_label}. "
        "Lịch hẹn hiện tại vẫn được giữ nguyên."
    )


def create_cancel_request(appointment_id, version, actor, reason):
    reason = clean_note(reason)
    a = lock_appointment(appointment_id, version)
    require_actor(a, actor, 'PET_OWNER')
    now = database_now()
    if not can_request_cancel(a, now):
        raise RequestError('Lịch không đủ điều kiện gửi yêu cầu hủy.')
    # Expired change requests are handled by the multi-day service in 6.7.
    # Do not close them here without locking their proposed day.
    ensure_no_pending_request(a)
    r = AppointmentRequest(appointmentID=a.appointmentID, requestType='CANCEL', requestedByUserID=actor.userID, requestedByRole='PET_OWNER', reason=reason, status='PENDING', originalStatus=a.status, originalUpdatedAt=a.updatedAt, originalPetID=a.petID, originalServiceID=a.serviceID, originalVeterinarianID=a.veterinarianID, originalPreferredVeterinarianID=a.preferredVeterinarianID, originalDate=a.scheduledDate, originalStartTime=a.startTime, originalEndTime=a.endTime, createdAt=now)
    db.session.add(r)
    db.session.flush()
    notify_reception(a, 'APPOINTMENT_CANCEL_REQUESTED', 'Yêu cầu hủy lịch', f'Lịch {a.appointmentCode} đang chờ xử lý yêu cầu hủy.')
    return r


def resolve_cancel_request(appointment_id, request_id, version, actor, action, note=None, consent=False):
    if action not in ('WITHDRAWN','ACCEPTED','REJECTED','INVALIDATED'):
        raise RequestError('Thao tác không hợp lệ.')
    note = clean_note(note, action in ('REJECTED','INVALIDATED'))
    a = lock_appointment(appointment_id, version)
    require_actor(a, actor, 'PET_OWNER' if action=='WITHDRAWN' else 'RECEPTIONIST')
    r = AppointmentRequest.query.filter_by(requestID=request_id, appointmentID=a.appointmentID, requestType='CANCEL', status='PENDING').populate_existing().with_for_update().first()
    if r is None:
        raise RequestError('Yêu cầu đã được xử lý hoặc không tồn tại.')
    now = datetime.now(timezone.utc)
    if a.status != 'CONFIRMED' or a.checkedInAt is not None or a.queueEntry is not None or a.updatedAt != r.originalUpdatedAt:
        raise RequestError('Lịch đã thay đổi hoặc đã tiếp nhận. Cần kiểm tra lại.')
    if action == 'WITHDRAWN' and (r.requestedByUserID != actor.userID or not can_request_cancel(a, now)):
        raise RequestError('Không còn được tự rút yêu cầu.')
    if action == 'INVALIDATED' and (consent is not True or a.scheduledDate != local(now).date()):
        raise RequestError('Cần xác nhận khách có mặt đúng ngày khám và đồng ý tiếp tục.')
    if action == 'ACCEPTED':
        a.status, a.cancelReason, a.cancelledAt = 'CANCELLED', r.reason, now
        a.updatedAt = now
    close_request(r, action, actor.userID, note, now)
    message = {'ACCEPTED':'Đã chấp thuận hủy lịch.', 'REJECTED':'Đã từ chối yêu cầu hủy.', 'WITHDRAWN':'Chủ nuôi đã rút yêu cầu hủy.', 'INVALIDATED':'Đã đóng yêu cầu hủy theo xác nhận của khách.'}[action]
    if action == 'WITHDRAWN':
        notify_reception(a, 'APPOINTMENT_CANCEL_WITHDRAWN', message, f'Lịch {a.appointmentCode}.')
    else:
        notify(owner_user_id(a), a, 'APPOINTMENT_CANCEL_'+action, message, f'Lịch {a.appointmentCode}. '+(note or ''))
    return r


def proposal_eligible(a, now=None):
    now = local(now)
    return (a.appointmentType == 'SCHEDULED' and a.status in ('PENDING', 'CONFIRMED')
            and a.checkedInAt is None and a.queueEntry is None
            and a.pet is not None and a.pet.status == 'ACTIVE'
            and a.endTime is not None and a.endTime > a.startTime
            and (a.status == 'PENDING' or datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ) > now))


def proposal_options(a, day, now=None, *, browse=False):
    from app.booking.scheduling import available_veterinarians, find_duplicate_service_appointment, SERVICES_SQL
    now = local(now)
    if not proposal_eligible(a, now):
        raise RequestError('Lịch không đủ điều kiện đề xuất thay đổi.')
    if not now.date() <= day <= now.date() + timedelta(days=90):
        raise RequestError('Ngày đề xuất phải trong 90 ngày tới.')
    from app.booking.follow_ups import validate_linked_edit
    try:
        validate_linked_edit(a, a.petID, day)
    except ValueError as exc:
        raise RequestError(str(exc)) from exc
    if find_duplicate_service_appointment(a.petID, a.serviceID, day, a.appointmentID):
        raise RequestError('Thú cưng đã có lịch hoặc giữ chỗ cùng dịch vụ trong ngày.')
    service = next((s for s in db.session.execute(SERVICES_SQL).mappings() if s['serviceID'] == a.serviceID), None)
    if not service or not service['defaultDurationMinutes'] or service['defaultDurationMinutes'] <= 0:
        raise RequestError('Dịch vụ không còn khả dụng.')
    original = datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ)
    result = []
    for vet in available_veterinarians(a.serviceID, day, a.petID, a.appointmentID):
        slots = []
        for slot in vet['slots']:
            start = datetime.combine(day, datetime.strptime(slot, '%H:%M').time(), LOCAL_TZ)
            if start == original and vet['id'] == a.veterinarianID and (not a.preferredVeterinarianID or a.preferredVeterinarianID == vet['id']) and start + timedelta(minutes=configured_duration(a.serviceID, vet['id'])) == datetime.combine(day, a.endTime, LOCAL_TZ):
                continue
            if browse or calculate_request_timing('CHANGE_PROPOSAL', now, original, start, a.status):
                slots.append(slot)
        if slots:
            result.append({'id': str(vet['id']), 'name': vet['name'], 'slots': slots, 'duration': configured_duration(a.serviceID, vet['id'])})
    return result, service['defaultDurationMinutes']


def create_change_proposal(appointment_id, version, actor, day, vet_id, slot, reason, parent_id=None):
    reason = clean_note(reason)
    extra = (day,)
    if parent_id is not None:
        old = db.session.query(AppointmentRequest.proposedDate).filter_by(requestID=parent_id, appointmentID=appointment_id, requestType='RESCHEDULE').scalar()
        if old is None:
            raise RequestError('Không tìm thấy yêu cầu đổi lịch.')
        extra += (old,)
    a = lock_appointment(appointment_id, version, extra_days=extra)
    require_actor(a, actor, 'RECEPTIONIST')
    parent = None
    if parent_id is not None:
        parent = locked_reschedule(a, parent_id)
        if parent.proposedDate != old:
            raise RequestError('Yêu cầu vừa thay đổi.')
        if (day, slot, vet_id) == (parent.proposedDate, parent.proposedStartTime.strftime('%H:%M'), parent.proposedVeterinarianID):
            raise RequestError('Hãy chấp thuận yêu cầu hiện tại hoặc chọn phương án khác.')
    else:
        ensure_no_pending_request(a)
    uid = owner_user_id(a)
    owner = db.session.get(User, uid) if uid else None
    if not owner or owner.status != 'ACTIVE' or not owner.has_role('PET_OWNER'):
        raise RequestError('Chủ nuôi chưa có tài khoản hoạt động để phản hồi đề xuất.')
    options, duration = proposal_options(a, day, database_now(), browse=True)
    if not any(v['id'] == str(vet_id) and slot in v['slots'] for v in options):
        raise RequestError('Khung giờ không còn phù hợp. Vui lòng chọn lại.')
    start = datetime.combine(day, datetime.strptime(slot, '%H:%M').time(), LOCAL_TZ)
    end = start + timedelta(minutes=configured_duration(a.serviceID, vet_id))
    now = database_now()
    timing = calculate_request_timing('CHANGE_PROPOSAL', now, datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ), start, a.status)
    if not timing or end.date() != day:
        raise RequestError('Không còn đủ thời gian phản hồi đề xuất.')
    if parent is not None:
        if not is_effectively_pending(parent, now) or not reschedule_eligible(a, now):
            raise RequestError('Yêu cầu đã hết hạn hoặc lịch không còn hợp lệ.')
        close_request(parent, 'SUPERSEDED', actor.userID, reason, now)
        db.session.flush()
    r = AppointmentRequest(parentRequestID=parent_id, appointmentID=a.appointmentID, requestType='CHANGE_PROPOSAL', requestedByUserID=actor.userID, requestedByRole='RECEPTIONIST', reason=reason, status='PENDING', originalStatus=a.status, originalUpdatedAt=a.updatedAt, originalPetID=a.petID, originalServiceID=a.serviceID, originalVeterinarianID=a.veterinarianID, originalPreferredVeterinarianID=a.preferredVeterinarianID, originalDate=a.scheduledDate, originalStartTime=a.startTime, originalEndTime=a.endTime, proposedDate=day, proposedStartTime=start.time(), proposedEndTime=end.time(), proposedVeterinarianID=vet_id, proposedPreferredVeterinarianID=vet_id if (parent.proposedPreferredVeterinarianID if parent is not None else a.preferredVeterinarianID) is not None else None, createdAt=now, expiresAt=timing.expires_at, holdUntil=timing.hold_until)
    db.session.add(r)
    db.session.flush()
    notify(uid, a, 'APPOINTMENT_CHANGE_PROPOSED', 'Đề xuất thay đổi lịch hẹn', f'Phòng khám đề xuất thay đổi lịch {a.appointmentCode}. Vui lòng xem chi tiết.')
    return r


def proposal_display(r):
    if not r or r.requestType not in ('CHANGE_PROPOSAL', 'RESCHEDULE'):
        return {}
    names = {}
    for key, vid in [('original', r.originalVeterinarianID), ('proposed', r.proposedVeterinarianID)]:
        names[key] = db.session.execute(db.text('''SELECT u."fullName" FROM clinic."veterinarians" v JOIN clinic."clinicStaff" s ON s."staffID"=v."staffID" JOIN auth."users" u ON u."userID"=s."userID" WHERE v."veterinarianID"=:vid'''), {'vid': vid}).scalar() if vid else None
    names['deadline'] = local(r.expiresAt).strftime('%H:%M:%S ngày %d/%m/%Y')
    return names


def resolve_change_proposal(appointment_id, request_id, version, actor, action, note=None):
    if action not in ('ACCEPTED', 'REJECTED'):
        raise RequestError('Thao tác không hợp lệ.')
    note = clean_note(note, action == 'REJECTED')
    day = db.session.query(AppointmentRequest.proposedDate).filter_by(requestID=request_id, appointmentID=appointment_id, requestType='CHANGE_PROPOSAL').scalar()
    if day is None:
        raise RequestError('Không tìm thấy đề xuất.')
    a = lock_appointment(appointment_id, version, extra_days=(day,))
    require_actor(a, actor, 'PET_OWNER')
    r = AppointmentRequest.query.filter_by(requestID=request_id, appointmentID=appointment_id, requestType='CHANGE_PROPOSAL', status='PENDING').populate_existing().with_for_update(of=AppointmentRequest).first()
    if r is None or r.proposedDate != day:
        raise RequestError('Đề xuất đã được xử lý hoặc thay đổi.')
    now = database_now()
    if not is_effectively_pending(r, now):
        expire_pending_request(a)
        return 'EXPIRED'
    def invalidate(message):
        close_request(r, 'INVALIDATED', actor.userID, message, database_now())
        notify_reception(a, 'APPOINTMENT_CHANGE_INVALIDATED', 'Đề xuất không còn hợp lệ', f'Lịch {a.appointmentCode}. {message}')
        notify(actor.userID, a, 'APPOINTMENT_CHANGE_INVALIDATED', 'Đề xuất không còn hợp lệ', message)
        return 'INVALIDATED'
    if a.updatedAt != r.originalUpdatedAt or a.status != r.originalStatus or a.checkedInAt is not None or a.queueEntry is not None:
        return invalidate('Lịch hiện tại đã thay đổi. Vui lòng liên hệ phòng khám.')
    if action == 'ACCEPTED':
        if not proposal_eligible(a, now) or not is_active_hold(r, now):
            return invalidate('Lịch hoặc khung giờ giữ chỗ không còn hợp lệ.')
        try:
            options, duration = proposal_options(a, day, now, browse=True)
        except RequestError as exc:
            return invalidate(str(exc))
        slot = r.proposedStartTime.strftime('%H:%M')
        start = datetime.combine(day, r.proposedStartTime, LOCAL_TZ)
        end = start + timedelta(minutes=configured_duration(a.serviceID, r.proposedVeterinarianID))
        if not any(v['id'] == str(r.proposedVeterinarianID) and slot in v['slots'] for v in options) or end.date() != day or end.time() != r.proposedEndTime:
            return invalidate('Bác sĩ, khung giờ hoặc thời lượng khám đã thay đổi.')
        staff = ClinicStaff.query.filter_by(userID=r.requestedByUserID, status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
        sender = db.session.get(User, r.requestedByUserID)
        if not staff or not sender or sender.status != 'ACTIVE' or not sender.has_role('RECEPTIONIST'):
            return invalidate('Nhân viên gửi đề xuất không còn đủ quyền xử lý.')
        now = database_now()
        if not is_effectively_pending(r, now):
            expire_pending_request(a)
            return 'EXPIRED'
        if not is_active_hold(r, now) or start <= local(now) or not proposal_eligible(a, now):
            return invalidate('Khung giờ đề xuất không còn hợp lệ.')
        previous_vet_id = a.veterinarianID
        a.scheduledDate, a.startTime, a.endTime = day, r.proposedStartTime, r.proposedEndTime
        a.veterinarianID, a.preferredVeterinarianID = r.proposedVeterinarianID, r.proposedPreferredVeterinarianID
        a.status = 'CONFIRMED'
        a.confirmedByStaffID, a.confirmedAt, a.updatedAt = staff.staffID, now, now
        from app.manager.leave_service import refresh_appointment_impacts
        refresh_appointment_impacts(a, "PET_OWNER", None)
        from app.notifications.services import appointment_coordinated
        appointment_coordinated(a, previous_vet_id)
    close_request(r, action, actor.userID, note, now)
    message = 'Chủ nuôi đã chấp thuận đề xuất.' if action == 'ACCEPTED' else 'Chủ nuôi đã từ chối đề xuất.'
    notify_reception(a, 'APPOINTMENT_CHANGE_'+action, message, f'Lịch {a.appointmentCode}. '+(note or ''))
    notify(actor.userID, a, 'APPOINTMENT_CHANGE_'+action, message, f'Lịch {a.appointmentCode}.')
    return action


def reschedule_eligible(a, now=None):
    return a.status == 'CONFIRMED' and proposal_eligible(a, now)


def reschedule_options(a, day, now=None):
    now = local(now)
    if not reschedule_eligible(a, now):
        raise RequestError('Lịch không đủ điều kiện đổi lịch.')
    vets, duration = proposal_options(a, day, now, browse=True)
    original = datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ)
    for vet in vets:
        choices = {}
        for slot in vet['slots']:
            start = datetime.combine(day, datetime.strptime(slot, '%H:%M').time(), LOCAL_TZ)
            if start < now + timedelta(minutes=60):
                continue
            timing = calculate_request_timing('RESCHEDULE', now, original, start, a.status)
            if timing:
                choices[slot] = {'deadline': local(timing.expires_at).strftime('%H:%M ngày %d/%m/%Y'), 'held': timing.hold_until is not None}
        vet['choices'] = choices
    return [v for v in vets if v['choices']], duration


def create_reschedule_request(appointment_id, version, actor, day, vet_choice, slot, reason):
    reason = clean_note(reason)
    a = lock_appointment(appointment_id, version, extra_days=(day,))
    require_actor(a, actor, 'PET_OWNER')
    ensure_no_pending_request(a)
    enforce_owner_reschedule_limit(a, actor)
    vets, duration = reschedule_options(a, day, database_now())
    candidates = [v for v in vets if slot in v['choices'] and (vet_choice == 'auto' or v['id'] == vet_choice)]
    if not candidates:
        raise RequestError('Khung giờ không còn phù hợp. Vui lòng chọn lại.')
    selected = next((v for v in candidates if v['id'] == str(a.veterinarianID)), candidates[0])
    vid = int(selected['id'])
    start = datetime.combine(day, datetime.strptime(slot, '%H:%M').time(), LOCAL_TZ)
    end = start + timedelta(minutes=configured_duration(a.serviceID, vid))
    now = database_now()
    timing = calculate_request_timing('RESCHEDULE', now, datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ), start, a.status)
    if not timing or start < local(now) + timedelta(minutes=60) or end.date() != day:
        raise RequestError('Không còn đủ thời gian xử lý yêu cầu.')
    r = AppointmentRequest(appointmentID=a.appointmentID, requestType='RESCHEDULE', requestedByUserID=actor.userID, requestedByRole='PET_OWNER', reason=reason, status='PENDING', originalStatus=a.status, originalUpdatedAt=a.updatedAt, originalPetID=a.petID, originalServiceID=a.serviceID, originalVeterinarianID=a.veterinarianID, originalPreferredVeterinarianID=a.preferredVeterinarianID, originalDate=a.scheduledDate, originalStartTime=a.startTime, originalEndTime=a.endTime, proposedDate=day, proposedStartTime=start.time(), proposedEndTime=end.time(), proposedVeterinarianID=vid, proposedPreferredVeterinarianID=None if vet_choice == 'auto' else vid, createdAt=now, expiresAt=timing.expires_at, holdUntil=timing.hold_until)
    db.session.add(r)
    db.session.flush()
    notify_reception(a, 'APPOINTMENT_RESCHEDULE_REQUESTED', 'Yêu cầu đổi lịch hẹn', f'Lịch {a.appointmentCode} đang chờ xử lý yêu cầu đổi lịch.')
    return r



def locked_reschedule(a, request_id):
    r = AppointmentRequest.query.filter_by(requestID=request_id, appointmentID=a.appointmentID, requestType='RESCHEDULE', status='PENDING').populate_existing().with_for_update(of=AppointmentRequest).first()
    if r is None:
        raise RequestError('Yêu cầu đã được xử lý hoặc không tồn tại.')
    if not is_effectively_pending(r, database_now()):
        raise RequestError('Yêu cầu đã hết hạn. Vui lòng tải lại trang.')
    if a.updatedAt != r.originalUpdatedAt or a.status != r.originalStatus or not reschedule_eligible(a, database_now()):
        raise RequestError('Lịch hiện tại không còn đủ điều kiện xử lý.')
    return r


def resolve_reschedule(appointment_id, request_id, version, actor, action, note=None):
    if action not in ('ACCEPTED', 'REJECTED'):
        raise RequestError('Thao tác không hợp lệ.')
    note = clean_note(note, action == 'REJECTED')
    day = db.session.query(AppointmentRequest.proposedDate).filter_by(requestID=request_id, appointmentID=appointment_id, requestType='RESCHEDULE').scalar()
    if day is None:
        raise RequestError('Không tìm thấy yêu cầu đổi lịch.')
    a = lock_appointment(appointment_id, version, extra_days=(day,))
    require_actor(a, actor, 'RECEPTIONIST')
    r = locked_reschedule(a, request_id)
    if r.proposedDate != day:
        raise RequestError('Yêu cầu vừa thay đổi.')
    now = database_now()
    if action == 'ACCEPTED':
        options, duration = proposal_options(a, day, now, browse=True)
        slot = r.proposedStartTime.strftime('%H:%M')
        start = datetime.combine(day, r.proposedStartTime, LOCAL_TZ)
        end = start + timedelta(minutes=configured_duration(a.serviceID, r.proposedVeterinarianID))
        if not any(v['id'] == str(r.proposedVeterinarianID) and slot in v['slots'] for v in options) or end.date() != day or end.time() != r.proposedEndTime:
            raise RequestError('Khung giờ hoặc bác sĩ không còn phù hợp. Hãy đề xuất phương án khác hoặc từ chối.')
        staff = ClinicStaff.query.filter_by(userID=actor.userID, status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
        if staff is None:
            raise RequestError('Nhân viên không còn hoạt động.')
        now = database_now()
        if not is_effectively_pending(r, now) or not reschedule_eligible(a, now) or start <= local(now):
            raise RequestError('Yêu cầu hoặc khung giờ đã hết hiệu lực.')
        previous_vet_id = a.veterinarianID
        a.scheduledDate, a.startTime, a.endTime = day, r.proposedStartTime, r.proposedEndTime
        a.veterinarianID, a.preferredVeterinarianID = r.proposedVeterinarianID, r.proposedPreferredVeterinarianID
        a.confirmedByStaffID, a.confirmedAt, a.updatedAt = staff.staffID, now, now
        from app.manager.leave_service import refresh_appointment_impacts
        refresh_appointment_impacts(a, "RECEPTIONIST", staff.staffID)
        from app.notifications.services import appointment_coordinated
        appointment_coordinated(a, previous_vet_id)
    close_request(r, action, actor.userID, note, now)
    title = 'Đã chấp thuận yêu cầu đổi lịch' if action == 'ACCEPTED' else 'Đã từ chối yêu cầu đổi lịch'
    notify(owner_user_id(a), a, 'APPOINTMENT_RESCHEDULE_'+action, title, f'Lịch {a.appointmentCode}. '+(note or ''))
    return action


def withdraw_change_request(appointment_id, request_id, version, actor, kind):
    if kind not in ('RESCHEDULE', 'CHANGE_PROPOSAL'):
        raise RequestError('Loại yêu cầu không hợp lệ.')
    day = db.session.query(AppointmentRequest.proposedDate).filter_by(requestID=request_id, appointmentID=appointment_id, requestType=kind).scalar()
    if day is None:
        raise RequestError('Không tìm thấy yêu cầu.')
    a = lock_appointment(appointment_id, version, extra_days=(day,))
    require_actor(a, actor, 'PET_OWNER' if kind == 'RESCHEDULE' else 'RECEPTIONIST')
    r = AppointmentRequest.query.filter_by(requestID=request_id, appointmentID=appointment_id, requestType=kind, status='PENDING').populate_existing().with_for_update(of=AppointmentRequest).first()
    if r is None or r.requestedByUserID != actor.userID:
        raise RequestError('Chỉ người gửi mới được rút yêu cầu đang chờ.')
    now = database_now()
    if not is_effectively_pending(r, now):
        expire_pending_request(a)
        return 'EXPIRED'
    if a.status != r.originalStatus or a.updatedAt != r.originalUpdatedAt or a.checkedInAt is not None or a.queueEntry is not None:
        raise RequestError('Lịch đã thay đổi. Vui lòng tải lại trang.')
    if (kind == 'RESCHEDULE' or a.status == 'CONFIRMED') and datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ) <= local(now):
        raise RequestError('Đã đến giờ khám, không thể rút yêu cầu.')
    if datetime.combine(r.proposedDate, r.proposedStartTime, LOCAL_TZ) <= local(now):
        raise RequestError('Đã đến giờ đề xuất.')
    note = 'Người gửi đã rút yêu cầu. Lịch hiện tại giữ nguyên.'
    close_request(r, 'WITHDRAWN', actor.userID, note, now)
    args = (a, 'APPOINTMENT_CHANGE_WITHDRAWN', 'Đã rút yêu cầu thay đổi lịch', f'Lịch {a.appointmentCode}. {note}')
    if kind == 'RESCHEDULE':
        notify_reception(*args)
    else:
        notify(owner_user_id(a), *args)
    return 'WITHDRAWN'


def expire_for_appointment(a):
    # Fast read before taking locks; caller commits only when an expiry is due.
    day = db.session.query(AppointmentRequest.proposedDate).filter(
        AppointmentRequest.appointmentID == a.appointmentID,
        AppointmentRequest.status == 'PENDING',
        AppointmentRequest.requestType.in_(['RESCHEDULE', 'CHANGE_PROPOSAL']),
        AppointmentRequest.expiresAt <= db.func.clock_timestamp()).scalar()
    if day is None:
        return False
    locked = lock_appointment(a.appointmentID, a.updatedAt.isoformat(), extra_days=(day,))
    return expire_pending_request(locked) is not None
