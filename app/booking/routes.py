from app.auth.decorators import permission_required, permission_if_authenticated
from app.service_catalog import duration_minutes as configured_duration, bookable_services
from app.models.clinic import ServiceCategory
from app import pricing
from app.booking.request_display import display_policy, pending_cancel_expression, pending_proposal_expression, pending_reschedule_expression, request_history
import secrets

from datetime import date, timedelta, datetime, timezone

from flask import (
    abort,
    current_app,
    render_template,
    request,
    flash,
    redirect,
    session,
    url_for,
    jsonify,
)

from flask_login import current_user, login_required
from sqlalchemy import or_, text
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from app.booking.appointment_request_service import (
    RequestError, pending_request, create_cancel_request, resolve_cancel_request,
    resolve_change_proposal, proposal_display,
)
from app.booking.appointment_request_policy import can_request_cancel

from app.booking import booking_bp
from app.extensions import db
from app.models import Appointment, AppointmentRequest, OwnerProfile, Pet, Service

from app.booking.scheduling import (
    LOCAL_TZ,
    ONLINE_BOOKING_MIN_LEAD_MINUTES,
    ONLINE_BOOKING_MAX_DAYS,
    available_veterinarians,
    lock_booking_day,
    find_duplicate_service_appointment,
)

from app.booking.appointment_policy import (
    get_appointment_policy, get_appointment_group,
    can_owner_edit, can_owner_cancel, is_valid_online_start,
)


@booking_bp.app_template_global()
def follow_up_can_book(row):
    from app.booking.follow_ups import can_book
    return can_book(row)


@booking_bp.app_template_global()
def follow_up_display_status(row):
    from app.booking.follow_ups import display_status
    return display_status(row)


@booking_bp.app_template_global()
def vaccination_can_book(row):
    from app.vaccination import can_book
    return can_book(row)


@booking_bp.app_template_global()
def vaccination_progress(row):
    from app.vaccination import progress
    return progress(row)


@booking_bp.app_template_global()
def vaccination_dose_label(row):
    from app.vaccination import dose_label
    return dose_label(row)


def _owned_appointment(owner_id, appointment_id, lock=False):
    query = (db.session.query(Appointment)
             .join(Pet, Appointment.petID == Pet.petID)
             .filter(Appointment.appointmentID == appointment_id,
                     Pet.ownerID == owner_id))
    if lock:
        query = query.populate_existing().with_for_update(of=Appointment)
    return query.first_or_404()


@booking_bp.get('/appointments')
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def my_appointments():
    owner = _require_pet_owner()
    keyword = request.args.get('q', '').strip()[:100]
    status = request.args.get('status', '').strip().upper()
    source = request.args.get('source', '').strip().upper()
    date_text = request.args.get('date', '').strip()
    sort = request.args.get('sort', 'upcoming').strip()
    group = request.args.get('group', 'all').strip()
    page = max(request.args.get("page", 1, type=int) or 1, 1)
    per_page = 10

    statuses = {'PENDING', 'CONFIRMED', 'CHECKED_IN', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED', 'NO_SHOW'}
    sources = {'ONLINE', 'PHONE', 'RECEPTION'}
    if status not in statuses | {'PROCESSING'}: status = ''
    if source not in sources: source = ''
    if sort not in {'upcoming', 'newest', 'oldest', 'created'}: sort = 'upcoming'
    if group not in {'all', 'upcoming', 'attention', 'history'}: group = 'all'
    try:
        selected_day = date.fromisoformat(date_text) if date_text else None
    except ValueError:
        selected_day, date_text = None, ''

    now = datetime.now(LOCAL_TZ)
    today = now.date()
    group_counts = dict(upcoming=0, attention=0, history=0)
    appointment_policies = {}
    stats = {s: 0 for s in statuses}
    total = 0
    active_counts = dict(pending=0, confirmed=0, processing=0)
    next_start = None
    items = []
    service_names = {}

    filtered_total = 0
    total_pages = 1
    page_start = 0
    page_end = 0
    if owner:
        base = (db.session.query(Appointment)
                .join(Pet, Appointment.petID == Pet.petID)
                .filter(Pet.ownerID == owner.ownerID))
        for item, has_request, has_proposal, has_reschedule in base.add_columns(pending_cancel_expression(Appointment.appointmentID), pending_proposal_expression(Appointment.appointmentID, now), pending_reschedule_expression(Appointment.appointmentID, now)).all():
            policy = display_policy(item, now, has_request, has_proposal, has_reschedule)
            appointment_policies[item.appointmentID] = policy
            group_counts[policy["group"]] += 1
            stats[item.status] = stats.get(item.status, 0) + 1
            total += 1
            if policy["group"] == "upcoming":
                if item.status in {"PENDING", "CONFIRMED"}:
                    active_counts[item.status.lower()] += 1
                elif item.status in {"CHECKED_IN", "IN_PROGRESS"}:
                    active_counts["processing"] += 1
            if item.status in {"PENDING", "CONFIRMED"}:
                for boundary in (policy["start_at"], policy["end_at"] if item.status == "CONFIRMED" else None):
                    if boundary is not None and boundary > now:
                        next_start = boundary if next_start is None else min(next_start, boundary)

        expiry = (db.session.query(db.func.min(AppointmentRequest.expiresAt))
                  .join(Appointment, Appointment.appointmentID == AppointmentRequest.appointmentID)
                  .join(Pet, Pet.petID == Appointment.petID)
                  .filter(Pet.ownerID == owner.ownerID,
                          Appointment.status.in_(["PENDING", "CONFIRMED"]),
                          AppointmentRequest.status == "PENDING",
                          AppointmentRequest.requestType.in_(["RESCHEDULE", "CHANGE_PROPOSAL"]),
                          AppointmentRequest.expiresAt > now).scalar())
        if expiry is not None:
            next_start = expiry if next_start is None else min(next_start, expiry)

        query = base
        if keyword:
            term = '%' + keyword.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') + '%'
            query = query.filter(or_(Appointment.appointmentCode.ilike(term, escape='\\'),
                                     Pet.name.ilike(term, escape='\\'),
                                     Pet.petCode.ilike(term, escape='\\')))
        if status == 'PROCESSING':
            query = query.filter(Appointment.status.in_(['CHECKED_IN', 'IN_PROGRESS']))
        elif status:
            query = query.filter(Appointment.status == status)
        if source: query = query.filter(Appointment.bookingSource == source)
        if selected_day: query = query.filter(Appointment.scheduledDate == selected_day)
        if sort == 'oldest':
            query = query.order_by(Appointment.scheduledDate.asc(), Appointment.startTime.asc(), Appointment.appointmentID.asc())
        elif sort == 'created':
            query = query.order_by(Appointment.createdAt.desc(), Appointment.appointmentID.desc())
        elif sort == 'newest':
            query = query.order_by(Appointment.scheduledDate.desc(), Appointment.startTime.desc(), Appointment.appointmentID.desc())
        else:
            query = query.order_by(Appointment.scheduledDate.asc(), Appointment.startTime.asc(), Appointment.appointmentID.asc())

        items = [item for item in query.all() if item.appointmentID in appointment_policies]

        # --------------------------------------------------
        # Lọc theo nhóm lịch hẹn
        # --------------------------------------------------

        if group != "all":
            items = [
                a for a in items
                if appointment_policies[
                    a.appointmentID
                ]["group"] == group
            ]

        # --------------------------------------------------
        # Ưu tiên nhóm cần chú ý trước,
        # sau đó đến lịch sắp tới và lịch sử.
        # --------------------------------------------------

        group_priority = {
            "attention": 0,
            "upcoming": 1,
            "history": 2,
        }

        items.sort(
            key=lambda a: group_priority.get(
                appointment_policies[
                    a.appointmentID
                ]["group"],
                3
            )
        )
        # --------------------------------------------------
        # Phân trang sau khi lọc và phân nhóm
        # --------------------------------------------------

        filtered_total = len(items)

        total_pages = max(
            1,
            (filtered_total + per_page - 1) // per_page
        )

        page = min(page, total_pages)

        offset = (page - 1) * per_page

        items = items[offset:offset + per_page]

        page_start = offset + 1 if filtered_total else 0

        page_end = min(
            offset + per_page,
            filtered_total
        )

        # Chỉ lấy tên dịch vụ của lịch trên trang hiện tại.
        ids = list({a.serviceID for a in items})
        if ids:
            # serviceID luôn lấy từ lịch của chính chủ nuôi, không phải dữ liệu nhập từ URL.
            rows = db.session.execute(db.select(Service.serviceID, Service.name).where(Service.serviceID.in_(ids))).all()
            service_names = dict(rows)

        # Đảm bảo số trang hợp lệ kể cả khi không có hồ sơ chủ nuôi.
    page = min(page, total_pages)

    # Các số trang hiển thị xung quanh trang hiện tại.
    page_numbers = sorted({
        1,
        total_pages,
        *range(
            max(1, page - 2),
            min(total_pages, page + 2) + 1
        )
    })

    return render_template(
        "booking/index.html",

        appointments=items,
        service_names=service_names,

        total=total,
        stats=stats,

        keyword=keyword,
        selected_status=status,
        selected_source=source,
        selected_date=date_text,
        selected_sort=sort,
        selected_group=group,

        today=today,
        group_counts=group_counts,
        appointment_policies=appointment_policies,
        active_counts=active_counts,

        # Pagination
        page=page,
        per_page=per_page,
        total_pages=total_pages,
        filtered_total=filtered_total,
        page_start=page_start,
        page_end=page_end,
        page_numbers=page_numbers,

        has_prev=page > 1,
        has_next=page < total_pages,

        refresh_after_ms=(
            max(
                1000,
                int(
                    (next_start - now).total_seconds() * 1000
                ) + 1000
            )
            if next_start else None
        ),
    )

# pet owner - online appointment booking
def _require_pet_owner():
    if (
        current_user.status != "ACTIVE"
        or not current_user.has_role("PET_OWNER")
    ):
        abort(403)
    return OwnerProfile.query.filter_by(userID=current_user.userID).first_or_404()

def _format_booking_datetime(value):
    """
    Hiển thị thời gian lịch hẹn theo múi giờ Việt Nam.
    """

    if value is None:
        return None

    if value.tzinfo is not None:
        value = value.astimezone(LOCAL_TZ)

    return value.strftime("%d/%m/%Y · %H:%M")

def _booking_csrf_token():
    if not session.get("booking_csrf_token"):
        session["booking_csrf_token"] = secrets.token_urlsafe(32)
    return session["booking_csrf_token"]


def _valid_booking_csrf():
    expected = session.get("booking_csrf_token", "")
    submitted = request.form.get("csrf_token", "")

    return bool(
        expected
        and submitted
        and secrets.compare_digest(
            expected.encode("utf-8"),
            submitted.encode("utf-8")
        )
    )


def _online_bookable_services():
    """
    Dịch vụ được phép đặt lịch khám online.
    """

    return Service.query.join(ServiceCategory).filter(
        ServiceCategory.isActive.is_(True),
        Service.isBookable.is_(True),
        Service.isEmergency.is_(False),
        Service.requiresVeterinarian.is_(True),
        Service.status == "ACTIVE"
    )


def _parse_booking_id(value):
    """
    Kiểm tra ID hợp lệ với kiểu BIGINT.
    """

    value = int(value)

    if not 0 < value <= 9223372036854775807:
        raise ValueError("ID không hợp lệ.")

    return value


def _online_booking_date_valid(day):
    """
    Kiểm tra ngày khám theo múi giờ Việt Nam.
    """

    today = datetime.now(LOCAL_TZ).date()

    return (
        today <= day <= today + timedelta(
            days=ONLINE_BOOKING_MAX_DAYS
        )
    )


def _booking_json(data, status=200):
    """
    Không cache kết quả giờ khám khả dụng.
    """

    response = jsonify(data)
    response.status_code = status
    response.headers["Cache-Control"] = "no-store"

    return response

def _duplicate_booking_message(
    appointment,
    pet_name,
    service_name
):
    """
    Tạo thông báo khi thú cưng đã có lịch
    cho cùng dịch vụ trong ngày.
    """

    status_labels = {
        "PENDING": "Chờ xác nhận",
        "CONFIRMED": "Đã xác nhận",
        "CHECKED_IN": "Đã check-in",
        "IN_PROGRESS": "Đang khám",
        "TEMPORARY_HOLD": "Đang giữ chỗ đổi lịch",
    }

    status_label = status_labels.get(
        appointment["status"],
        appointment["status"]
    )

    day_label = appointment[
        "scheduledDate"
    ].strftime("%d/%m/%Y")

    time_label = appointment[
        "startTime"
    ].strftime("%H:%M")

    if appointment["endTime"] is not None:

        time_label += (
            " – "
            + appointment["endTime"].strftime(
                "%H:%M"
            )
        )

    if appointment["status"] == "TEMPORARY_HOLD":
        return (
            f"{pet_name} đang có yêu cầu thay đổi lịch "
            f"cho dịch vụ {service_name} "
            f"ngày {day_label} ({time_label}). "
            "Vui lòng xử lý yêu cầu hiện tại "
            "hoặc chọn ngày khám khác."
        )

    return (
        f"{pet_name} đã có lịch cho dịch vụ "
        f"{service_name} ngày {day_label} "
        f"({time_label}, {status_label}). "
        "Vui lòng chọn ngày khác hoặc "
        "xem lịch hẹn hiện tại."
    )

# api - available veterinarians and time slots


@booking_bp.get("/appointments/availability")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def appointment_availability():

    owner = _require_pet_owner()

    if owner is None:
        abort(403)

    exclude_id = None
    edit_raw = request.args.get("appointmentID", "").strip()
    if edit_raw:
        try:
            exclude_id = _parse_booking_id(edit_raw)
        except (ValueError, TypeError):
            abort(400)
        editing = _owned_appointment(owner.ownerID, exclude_id)
        if not can_owner_edit(editing) or pending_request(exclude_id):
            return _booking_json({"error": "Lịch không còn được chỉnh sửa."}, 409)

    pet_raw = request.args.get("petID", "").strip()
    service_raw = request.args.get("serviceID", "").strip()
    day_raw = request.args.get("scheduledDate", "").strip()
    vet_raw = request.args.get("veterinarianID", "").strip()

    if not pet_raw or not service_raw or not day_raw:
        return _booking_json({
            "vets": [],
            "slots": [],
            "selectedVet": None,
            "message": (
                "Vui lòng chọn thú cưng, "
                "dịch vụ và ngày khám."
            )
        })

    try:
        pet_id = _parse_booking_id(pet_raw)
        service_id = _parse_booking_id(service_raw)

        day = date.fromisoformat(day_raw)

        vet_id = (
            _parse_booking_id(vet_raw)
            if vet_raw else None
        )

    except (ValueError, TypeError):
        return _booking_json({
            "error": "Thông tin đặt lịch không hợp lệ."
        }, 400)

    if not _online_booking_date_valid(day):
        return _booking_json({
            "error": (
                "Ngày khám nằm ngoài thời gian "
                "cho phép đặt lịch."
            )
        }, 400)

    # Chỉ cho phép kiểm tra lịch của thú cưng
    # đang hoạt động và thuộc chủ nuôi hiện tại.
    pet = Pet.query.filter_by(
        petID=pet_id,
        ownerID=owner.ownerID,
        status="ACTIVE"
    ).first()

    if pet is None:
        return _booking_json({
            "error": "Thú cưng không hợp lệ."
        }, 400)

    service = (
        _online_bookable_services()
        .filter(Service.serviceID == service_id)
        .first()
    )

    if service is None:
        return _booking_json({
            "error": "Dịch vụ không khả dụng."
        }, 400)

    try:

        # Kiểm tra trùng dịch vụ trước khi
        # truy vấn bác sĩ và giờ khám.

        duplicate = find_duplicate_service_appointment(
            pet_id=pet_id,
            service_id=service_id,
            day=day,
            exclude_appointment_id=exclude_id
        )

        if duplicate is not None:

            return _booking_json({
                "vets": [],
                "slots": [],
                "selectedVet": None,

                "duplicateBooking": True,

                "message": _duplicate_booking_message(
                    appointment=duplicate,
                    pet_name=pet.name,
                    service_name=service.name
                ),

                "existingAppointment": {
                    "appointmentCode": (
                        duplicate["appointmentCode"]
                    ),
                    "scheduledDate": (
                        duplicate["scheduledDate"].isoformat()
                    ),
                    "startTime": (
                        duplicate["startTime"].strftime(
                            "%H:%M"
                        )
                    ),
                    "endTime": (
                        duplicate["endTime"].strftime(
                            "%H:%M"
                        )
                        if duplicate["endTime"] is not None
                        else None
                    ),
                    "status": duplicate["status"]
                }
            })

        vets = available_veterinarians(
            service_id=service_id,
            day=day,
            pet_id=pet_id,
            exclude_appointment_id=exclude_id,
            min_lead_minutes=(0 if exclude_id and day == editing.scheduledDate else ONLINE_BOOKING_MIN_LEAD_MINUTES)
        )
        if exclude_id and day == editing.scheduledDate:
            now = datetime.now(LOCAL_TZ)
            original = editing.startTime.strftime("%H:%M")
            for vet in vets:
                vet["slots"] = [slot for slot in vet["slots"] if slot == original or is_valid_online_start(datetime.combine(day, datetime.strptime(slot, "%H:%M").time(), LOCAL_TZ), now)]
            vets = [vet for vet in vets if vet["slots"]]

    except SQLAlchemyError:
        db.session.rollback()

        current_app.logger.exception(
            "Failed to load online booking availability"
        )

        return _booking_json({
            "error": (
                "Không thể tải lịch khám lúc này. "
                "Vui lòng thử lại."
            )
        }, 500)

    vet_options = [
        {
            "id": str(vet["id"]),
            "name": vet["name"]
        }
        for vet in vets
    ]

    selected_vet = None

    if vet_id is not None:

        selected_vet = next(
            (
                vet for vet in vets
                if vet["id"] == vet_id
            ),
            None
        )

        slots = (
            selected_vet["slots"]
            if selected_vet else []
        )

    else:

        # Không yêu cầu bác sĩ cụ thể:
        # tổng hợp giờ trống của các bác sĩ phù hợp.
        slots = sorted({
            slot
            for vet in vets
            for slot in vet["slots"]
        })

    if vet_id is not None and selected_vet is None:

        message = (
            "Bác sĩ đã chọn không còn khung giờ phù hợp. "
            "Vui lòng chọn bác sĩ khác."
        )

    elif not vets:

        message = (
            "Không có bác sĩ khả dụng trong ngày này. "
            "Vui lòng chọn ngày khám khác."
        )

    elif not slots:

        message = (
            "Không còn khung giờ phù hợp. "
            "Vui lòng thay đổi lựa chọn."
        )

    else:

        message = "Vui lòng chọn giờ khám phù hợp."

    return _booking_json({
        "vets": vet_options,
        "slots": slots,
        "selectedVet": (
            str(selected_vet["id"])
            if selected_vet else None
        ),
        "message": message
    })


# create online appointment


@booking_bp.route(
    "/appointments/create",
    methods=["GET", "POST"]
)
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def create_appointment():
    return _appointment_form()


@booking_bp.route("/appointments/<int:appointment_id>/edit", methods=["GET", "POST"])
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def edit_appointment(appointment_id):
    if request.method == "GET":
        return redirect(url_for("booking.appointment_detail", appointment_id=appointment_id, edit=1))
    return _save_inline_edit(appointment_id)


def _appointment_form(appointment_id=None):

    owner = _require_pet_owner()

    if owner is None:
        flash(
            "Không tìm thấy hồ sơ chủ nuôi.",
            "danger"
        )

        return redirect(
            url_for("booking.my_appointments")
        )

    owner_id = owner.ownerID
    from app.booking.follow_ups import booking_context, can_book
    follow_up = booking_context((request.form if request.method == "POST" else request.args).get("followUpID"),
        owner_id=owner_id)
    from app.booking.vaccinations import booking_context as vaccine_context
    from app.vaccination import can_book as can_book_vaccine
    vaccination = vaccine_context((request.form if request.method == "POST" else request.args).get('vaccinationID'), owner_id=owner_id)
    if vaccination:
        if follow_up or appointment_id is not None:
            abort(400, description='Không gắn đồng thời đề nghị tái khám và mũi tiêm hoặc gắn mới khi sửa lịch.')
        if not can_book_vaccine(vaccination):
            if vaccination.nextAppointment:
                return redirect(url_for('booking.appointment_detail',appointment_id=vaccination.nextAppointmentID))
            abort(409, description='Mũi tiêm không còn cần đặt lịch.')
    if follow_up and request.method == "GET" and not can_book(follow_up):
        if follow_up.appointment and follow_up.appointment.status not in ("CANCELLED", "NO_SHOW"):
            return redirect(url_for("booking.appointment_detail", appointment_id=follow_up.appointmentID))
        abort(409, description="Đề nghị tái khám đã kết thúc.")
    if appointment_id is not None and follow_up is not None:
        abort(400, description="Không thể gắn đề nghị mới khi sửa lịch hiện có.")
    editing = None
    old_day = None
    if appointment_id is not None:
        if not 0 < appointment_id <= 9223372036854775807:
            abort(404)
        editing = _owned_appointment(owner_id, appointment_id)
        if not can_owner_edit(editing):
            flash("Lịch hẹn không còn được chỉnh sửa.", "warning")
            return redirect(url_for("booking.appointment_detail", appointment_id=appointment_id))
        old_day = editing.scheduledDate

    pets = (
        Pet.query
        .filter_by(
            ownerID=owner_id,
            status="ACTIVE"
        )
        .order_by(Pet.name.asc())
        .all()
    )

    services = (
        _online_bookable_services()
        .order_by(Service.name.asc())
        .all()
    )

    today = datetime.now(LOCAL_TZ).date()

    max_date = today + timedelta(
        days=ONLINE_BOOKING_MAX_DAYS
    )

    form_data = {
        "petID": "",
        "serviceID": "",
        "scheduledDate": "",
        "veterinarianID": "",
        "startTime": "",
        "reason": "",
        "ownerNote": "",
    }

    if request.method == "GET" and editing is None:
        from app.shop.consultation import consultation_product, consultation_reason
        context = consultation_product(request.args.get("product_id"))
        if context:
            form_data["reason"] = consultation_reason(context)

    if follow_up and request.method == "GET":
        from app.models import MedicalVisit
        source = db.session.get(MedicalVisit, follow_up.visitID)
        form_data.update(petID=str(follow_up.petID), serviceID=str(source.appointment.serviceID) if source.appointment and any(s.serviceID == source.appointment.serviceID for s in services) else "",
            scheduledDate=max(follow_up.scheduledDate, today).isoformat(),
            veterinarianID=str(follow_up.veterinarianID or ""), reason=("Tái khám: " + follow_up.reason)[:1000])
        pets = [pet for pet in pets if pet.petID == follow_up.petID]

    if vaccination and request.method == 'GET':
        from app.booking.vaccinations import suggested_service_id
        form_data.update(petID=str(vaccination.petID), scheduledDate=max(vaccination.nextDueDate,today).isoformat(),
            reason=('Tiêm phòng tiếp theo: '+vaccination.vaccine.name)[:1000])
        if not form_data.get('serviceID'):
            form_data['serviceID'] = suggested_service_id(vaccination, services)
        if vaccination.nextDueDate > max_date:
            form_data['scheduledDate'] = ''
            flash(f'Ngày tiêm dự kiến ngoài khoảng đặt lịch {ONLINE_BOOKING_MAX_DAYS} ngày. Liên hệ phòng khám hoặc đặt lịch khi gần đến hạn.', 'warning')
        pets = [pet for pet in pets if pet.petID == vaccination.petID]

    if editing is not None:
        form_data = {
            "petID": str(editing.petID),
            "serviceID": str(editing.serviceID),
            "scheduledDate": editing.scheduledDate.isoformat(),
            "veterinarianID": str(editing.preferredVeterinarianID or ""),
            "startTime": editing.startTime.strftime("%H:%M"),
            "reason": editing.reason or "",
            "ownerNote": editing.ownerNote or "",
        }

    if request.method == "POST":
        if not _valid_booking_csrf():
            abort(
                400,
                description="CSRF token không hợp lệ."
            )

        form_data = {
            key: request.form.get(key, "").strip()
            for key in form_data
        }

        error = None

        # --------------------------------------------------
        # 1. Kiểm tra dữ liệu đầu vào
        # --------------------------------------------------

        try:
            pet_id = _parse_booking_id(
                form_data["petID"]
            )

            service_id = _parse_booking_id(
                form_data["serviceID"]
            )

            scheduled_date = date.fromisoformat(
                form_data["scheduledDate"]
            )

            start_time = datetime.strptime(
                form_data["startTime"],
                "%H:%M"
            ).time()

            preferred_vet_id = (
                _parse_booking_id(
                    form_data["veterinarianID"]
                )
                if form_data["veterinarianID"]
                else None
            )

        except (ValueError, TypeError):
            error = (
                "Thông tin ngày, giờ hoặc "
                "lựa chọn không hợp lệ."
            )

        # --------------------------------------------------
        # 2. Kiểm tra thông tin đặt lịch
        # --------------------------------------------------

        if not error:

            if not any(
                pet.petID == pet_id
                for pet in pets
            ):
                error = "Thú cưng không hợp lệ."

            elif not any(
                service.serviceID == service_id
                for service in services
            ):
                error = "Dịch vụ không khả dụng."

            elif scheduled_date < today:
                error = (
                    "Không thể đặt lịch trong quá khứ."
                )

            elif scheduled_date > max_date:
                error = (
                    "Chỉ được đặt lịch trong vòng "
                    f"{ONLINE_BOOKING_MAX_DAYS} ngày."
                )

            elif not form_data["reason"]:
                error = "Vui lòng nhập lý do khám."

            elif len(form_data["reason"]) > 1000:
                error = "Lý do khám tối đa 1000 ký tự."

            elif len(form_data["ownerNote"]) > 2000:
                error = "Ghi chú tối đa 2000 ký tự."

        # --------------------------------------------------
        # 3. Kiểm tra quy định đặt trước 60 phút
        # --------------------------------------------------

        if not error:

            start_dt = datetime.combine(
                scheduled_date,
                start_time,
                tzinfo=LOCAL_TZ
            )

            if not is_valid_online_start(start_dt):
                error = (
                    "Vui lòng đặt lịch trước giờ khám "
                    f"ít nhất "
                    f"{ONLINE_BOOKING_MIN_LEAD_MINUTES} phút."
                )

        # --------------------------------------------------
        # 4. Khóa giao dịch và kiểm tra lại
        # --------------------------------------------------

        if not error:

            try:
                for lock_day in sorted({scheduled_date, old_day} - {None}):
                    lock_booking_day(lock_day)
                if editing is not None:
                    editing = _owned_appointment(owner_id, appointment_id, lock=True)
                    if editing.scheduledDate != old_day or not can_owner_edit(editing):
                        db.session.rollback()
                        flash("Lịch vừa thay đổi. Vui lòng kiểm tra lại.", "warning")
                        return redirect(url_for("booking.appointment_detail", appointment_id=appointment_id))

                if editing is not None:
                    from app.booking.follow_ups import validate_linked_edit
                    validate_linked_edit(editing, pet_id, scheduled_date)

                # Đọc lại thông tin thú cưng và dịch vụ
                # sau khi đã lấy được khóa giao dịch.
                pet = (
                    Pet.query
                    .filter_by(
                        petID=pet_id,
                        ownerID=owner_id,
                        status="ACTIVE"
                    )
                    .populate_existing()
                    .first()
                )

                service = (
                    _online_bookable_services()
                    .filter(
                        Service.serviceID == service_id
                    )
                    .populate_existing()
                    .first()
                )

                if pet is None:

                    error = (
                        "Thú cưng không còn khả dụng."
                    )

                elif service is None:

                    error = (
                        "Dịch vụ không còn khả dụng."
                    )

                elif (
                    not service.defaultDurationMinutes
                    or service.defaultDurationMinutes <= 0
                ):

                    error = (
                        "Thời lượng dịch vụ không hợp lệ."
                    )

                elif not _online_booking_date_valid(
                    scheduled_date
                ):

                    error = (
                        "Ngày khám không còn hợp lệ."
                    )
                
                # ------------------------------------------
                # 4.1. Kiểm tra trùng dịch vụ trong ngày
                # ------------------------------------------

                if not error:

                    duplicate = find_duplicate_service_appointment(
                        pet_id=pet_id,
                        service_id=service_id,
                        day=scheduled_date,
                        exclude_appointment_id=appointment_id
                    )

                    if duplicate is not None:

                        error = _duplicate_booking_message(
                            appointment=duplicate,
                            pet_name=pet.name,
                            service_name=service.name
                        )

                # ------------------------------------------
                # 6. Tìm bác sĩ có thể giữ chỗ
                # ------------------------------------------

                if not error:

                    candidates = available_veterinarians(
                        service_id=service_id,
                        day=scheduled_date,
                        pet_id=pet_id,
                        exclude_appointment_id=appointment_id,
                        min_lead_minutes=(
                            ONLINE_BOOKING_MIN_LEAD_MINUTES
                        ),
                        start_time=start_time.strftime(
                            "%H:%M"
                        )
                    )

                    if preferred_vet_id is not None:

                        # Chủ nuôi yêu cầu bác sĩ cụ thể.
                        # Không tự ý đổi sang bác sĩ khác.
                        selected_vet = next(
                            (
                                vet for vet in candidates
                                if vet["id"] == preferred_vet_id
                            ),
                            None
                        )

                    else:

                        # Không yêu cầu bác sĩ cụ thể.
                        # Hệ thống chọn bác sĩ để giữ chỗ.
                        selected_vet = (
                            candidates[0]
                            if candidates else None
                        )

                    if selected_vet is None:

                        error = (
                            "Khung giờ hoặc bác sĩ đã chọn "
                            "không còn khả dụng. "
                            "Vui lòng chọn lại."
                        )

                # ------------------------------------------
                # 7. Lưu lịch hẹn
                # ------------------------------------------

                if not error and not is_valid_online_start(start_dt):
                    error = "Giờ khám phải cách hiện tại ít nhất 60 phút."

                if not error:

                    end_dt = start_dt + timedelta(minutes=configured_duration(service_id, selected_vet["id"]))
                    if end_dt.date() != scheduled_date:
                        raise ValueError("Thời lượng khám không hợp lệ.")
                    pricing.quoted_price(service, start_dt)
                    appointment = editing if editing is not None else Appointment(
                        appointmentCode="OL" + secrets.token_hex(10).upper(),
                        appointmentType="SCHEDULED", bookingSource="ONLINE",
                        priority="NORMAL", status="PENDING",
                        createdByUserID=current_user.userID,
                    )
                    appointment.petID = pet_id
                    appointment.serviceID = service_id
                    appointment.preferredVeterinarianID = preferred_vet_id
                    appointment.veterinarianID = selected_vet["id"]
                    appointment.scheduledDate = scheduled_date
                    appointment.startTime = start_time
                    appointment.endTime = end_dt.time()
                    appointment.reason = form_data["reason"]
                    appointment.ownerNote = form_data["ownerNote"] or None
                    db.session.add(appointment)
                    if follow_up:
                        from app.booking.follow_ups import attach
                        db.session.flush()
                        attach(str(follow_up.followUpID), appointment, owner_id=owner_id)
                    if vaccination:
                        from app.booking.vaccinations import attach as attach_vaccine
                        db.session.flush()
                        attach_vaccine(str(vaccination.vaccinationID), appointment, owner_id=owner_id)
                    db.session.commit()
                    flash("Đã cập nhật lịch hẹn." if editing is not None else
                          "Đã gửi yêu cầu đặt lịch thành công! Vui lòng chờ Lễ tân xác nhận.", "success")
                    return redirect(url_for("booking.appointment_detail", appointment_id=appointment_id)
                                    if editing is not None else url_for("booking.my_appointments"))

                # Không lưu lịch thì giải phóng khóa.
                db.session.rollback()

            except ValueError as exc:
                db.session.rollback()
                error = str(exc)

            except IntegrityError:

                db.session.rollback()

                current_app.logger.exception(
                    "Online appointment integrity error"
                )

                error = (
                    "Không thể tạo lịch hẹn do dữ liệu "
                    "bị trùng hoặc không hợp lệ."
                )

            except SQLAlchemyError:

                db.session.rollback()

                current_app.logger.exception(
                    "Failed to create online appointment"
                )

                error = (
                    "Không thể tạo lịch hẹn lúc này. "
                    "Vui lòng thử lại."
                )

        flash(error, "danger")
    return render_template(
        "booking/create.html",
        pets=pets,
        services=bookable_services(),
        booking_slots=[],
        today=today,
        max_date=max_date,
        csrf_token=_booking_csrf_token(),
        form_data=form_data,
        min_lead_minutes=ONLINE_BOOKING_MIN_LEAD_MINUTES,
        max_booking_days=ONLINE_BOOKING_MAX_DAYS,
        editing=editing,
        appointment_id=appointment_id,
        follow_up=follow_up,
        vaccination=vaccination,
    )
    
# pet owner - appointment detail


@booking_bp.get("/appointments/<int:appointment_id>")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def appointment_detail(appointment_id, draft=None):

    owner = _require_pet_owner()

    if owner is None:
        abort(404)

    if not 0 < appointment_id <= 9223372036854775807:
        abort(404)

    # --------------------------------------------------
    # 1. Kiểm tra quyền sở hữu lịch hẹn
    # --------------------------------------------------

    appointment = (
        db.session.query(Appointment)
        .join(
            Pet,
            Appointment.petID == Pet.petID
        )
        .filter(
            Appointment.appointmentID == appointment_id,
            Pet.ownerID == owner.ownerID
        )
        .first_or_404()
    )

    pet = appointment.pet

    # --------------------------------------------------
    # 2. Thông tin dịch vụ
    # --------------------------------------------------

    service = Service.query.filter_by(
        serviceID=appointment.serviceID
    ).first()

    # --------------------------------------------------
    # 3. Thông tin bác sĩ
    # --------------------------------------------------

    veterinarian_ids = list({
        vet_id
        for vet_id in (
            appointment.preferredVeterinarianID,
            appointment.veterinarianID
        )
        if vet_id is not None
    })

    veterinarian_names = {}

    if veterinarian_ids:

        rows = db.session.execute(
            text("""
                SELECT
                    v."veterinarianID" AS id,
                    u."fullName" AS name
                FROM clinic."veterinarians" v

                JOIN clinic."clinicStaff" st
                    ON st."staffID" = v."staffID"

                JOIN auth."users" u
                    ON u."userID" = st."userID"

                WHERE v."veterinarianID" = ANY(:ids)
            """),
            {
                "ids": veterinarian_ids
            }
        ).mappings().all()

        veterinarian_names = {
            row["id"]: row["name"]
            for row in rows
        }

    preferred_veterinarian = (
        veterinarian_names.get(
            appointment.preferredVeterinarianID
        )
    )

    assigned_veterinarian = (
        veterinarian_names.get(
            appointment.veterinarianID
        )
    )

    # --------------------------------------------------
    # 4. Thời gian khám
    # --------------------------------------------------

    now = datetime.now(LOCAL_TZ)

    start_dt = datetime.combine(
        appointment.scheduledDate,
        appointment.startTime,
        tzinfo=LOCAL_TZ
    )

    duration_minutes = None

    if appointment.endTime is not None:

        end_dt = datetime.combine(
            appointment.scheduledDate,
            appointment.endTime,
            tzinfo=LOCAL_TZ
        )

        duration = int(
            (end_dt - start_dt).total_seconds() // 60
        )

        if duration > 0:
            duration_minutes = duration

    policy = get_appointment_policy(appointment, now)
    try:
        if expire_for_appointment(appointment):
            db.session.commit()
    except (RequestError, SQLAlchemyError):
        db.session.rollback()
        current_app.logger.exception('Request expiry reconciliation failed')
    active_request = pending_request(appointment.appointmentID)
    if active_request:
        policy.update(can_edit=False, can_cancel=False)
    is_overdue = policy["needs_attention"]
    queue_entry = appointment.queueEntry
    confirmed_staff = None
    if appointment.confirmedByStaffID is not None:
        confirmed_staff = db.session.execute(text("""
            SELECT u."fullName" AS name, st."staffCode" AS code, CASE WHEN st."status" = 'ACTIVE' AND u."status" = 'ACTIVE' AND st."staffType" = 'RECEPTIONIST' THEN u."phone" END AS phone
            FROM clinic."clinicStaff" st
            JOIN auth."users" u ON u."userID" = st."userID"
            WHERE st."staffID" = :id
        """), {"id": appointment.confirmedByStaffID}).mappings().first()

    # --------------------------------------------------
    # 5. Thông tin thời gian xử lý
    # --------------------------------------------------

    timestamps = {
        "created": _format_booking_datetime(
            appointment.createdAt
        ),
        "updated": _format_booking_datetime(
            appointment.updatedAt
        ),
        "confirmed": _format_booking_datetime(
            appointment.confirmedAt
        ),
        "checked_in": _format_booking_datetime(
            appointment.checkedInAt
        ),
        "cancelled": _format_booking_datetime(
            appointment.cancelledAt
        ),
    }

    # --------------------------------------------------
    # 6. Nội dung trạng thái
    # --------------------------------------------------

    timestamps.update({
        "called": _format_booking_datetime(queue_entry.calledAt) if queue_entry else None,
        "started": _format_booking_datetime(queue_entry.startedAt) if queue_entry else None,
        "completed": _format_booking_datetime(queue_entry.completedAt) if queue_entry else None,
    })
    status_messages = {

        "PENDING": {
            "title": "Yêu cầu đặt lịch đã được tiếp nhận",
            "message": (
                "Lễ tân đang kiểm tra thông tin "
                "và lịch làm việc của bác sĩ. "
                "Vui lòng theo dõi trạng thái lịch hẹn."
            ),
            "tone": "warning",
            "icon": "hourglass-split"
        },

        "CONFIRMED": {
            "title": "Lịch hẹn đã được xác nhận",
            "message": (
                "Phòng khám đã xác nhận lịch khám. "
                "Vui lòng đưa thú cưng đến đúng giờ."
            ),
            "tone": "success",
            "icon": "calendar-check"
        },

        "CHECKED_IN": {
            "title": "Thú cưng đã được tiếp nhận",
            "message": (
                "Thú cưng đã check-in tại phòng khám. "
                "Vui lòng chờ đến lượt thăm khám."
            ),
            "tone": "info",
            "icon": "clipboard2-check"
        },

        "IN_PROGRESS": {
            "title": "Thú cưng đang được thăm khám",
            "message": (
                "Lịch khám đang được thực hiện "
                "tại phòng khám."
            ),
            "tone": "info",
            "icon": "heart-pulse"
        },

        "COMPLETED": {
            "title": "Lịch khám đã hoàn thành",
            "message": (
                "Cảm ơn bạn đã tin tưởng "
                "và sử dụng dịch vụ của VetMate."
            ),
            "tone": "success",
            "icon": "check-circle"
        },

        "CANCELLED": {
            "title": "Lịch hẹn đã bị hủy",
            "message": (
                "Lịch hẹn này không còn hiệu lực. "
                "Bạn có thể đặt lịch mới nếu cần."
            ),
            "tone": "danger",
            "icon": "calendar-x"
        },

        "NO_SHOW": {
            "title": "Lịch hẹn được ghi nhận không đến",
            "message": (
                "Phòng khám đã ghi nhận thú cưng "
                "không đến theo lịch hẹn."
            ),
            "tone": "warning",
            "icon": "calendar-event"
        }
    }

    status_info = status_messages.get(
        appointment.status,
        {
            "title": "Thông tin lịch hẹn",
            "message": "Vui lòng theo dõi trạng thái lịch.",
            "tone": "info",
            "icon": "info-circle"
        }
    )

    if is_overdue:

        status_info = {
            "title": (
                policy["attention_label"]
                or "Lịch hẹn cần chú ý"
            ),
            "message": (
                (policy["attention_reason"] or "")
                + " Vui lòng liên hệ phòng khám "
                "để được hỗ trợ."
            ),
            "tone": "warning",
            "icon": "clock-history"
        }

    # --------------------------------------------------
    # 7. Tiến trình lịch hẹn
    # --------------------------------------------------

    workflow = [
        ("PENDING", "Chờ xác nhận"),
        ("CONFIRMED", "Đã xác nhận"),
        ("CHECKED_IN", "Đã check-in"),
        ("IN_PROGRESS", "Đang khám"),
        ("COMPLETED", "Hoàn thành"),
    ]

    timeline = [{
        "label": "Ghi nhận lịch hẹn",
        "time": timestamps["created"],
        "state": "done",
        "icon": "check-lg"
    }]

    workflow_codes = [
        item[0] for item in workflow
    ]

    terminal_status = appointment.status in (
        "CANCELLED",
        "NO_SHOW"
    )

    if appointment.status in workflow_codes:

        current_index = workflow_codes.index(
            appointment.status
        )

        for index, (code, label) in enumerate(workflow):

            if index < current_index:
                state = "done"

            elif index == current_index:

                state = (
                    "done"
                    if code == "COMPLETED"
                    else "current"
                )

            else:
                state = "waiting"

            event_time = None

            if code == "CONFIRMED":
                event_time = timestamps["confirmed"]

            elif code == "CHECKED_IN":
                event_time = timestamps["checked_in"]

            elif code == "IN_PROGRESS":
                event_time = timestamps["started"]
            elif code == "COMPLETED":
                event_time = timestamps["completed"]

            timeline.append({
                "label": label,
                "time": event_time,
                "state": state,
                "icon": (
                    "check-lg"
                    if state == "done"
                    else "clock"
                    if state == "current"
                    else "circle"
                )
            })

    elif terminal_status:

        # Chỉ hiển thị những mốc có dữ liệu thực tế.
        if timestamps["confirmed"]:

            timeline.append({
                "label": "Đã xác nhận",
                "time": timestamps["confirmed"],
                "state": "done",
                "icon": "check-lg"
            })

        if timestamps["checked_in"]:

            timeline.append({
                "label": "Đã check-in",
                "time": timestamps["checked_in"],
                "state": "done",
                "icon": "check-lg"
            })

        timeline.append({
            "label": (
                "Đã hủy lịch"
                if appointment.status == "CANCELLED"
                else "Không đến khám"
            ),
            "time": (
                timestamps["cancelled"]
                if appointment.status == "CANCELLED"
                else None
            ),
            "state": "stopped",
            "icon": "x-lg"
        })

    # --------------------------------------------------
    # 8. Hiển thị trang chi tiết
    # --------------------------------------------------

    from app.booking.follow_ups import linked_recommendation
    linked_follow_up = linked_recommendation(appointment.appointmentID)
    return render_template(
        "booking/detail.html",
        linked_follow_up=linked_follow_up,
        open_request=active_request,
        can_reschedule=reschedule_eligible(appointment),
        proposal_info=proposal_display(active_request),
        request_history=request_history(appointment.appointmentID),
        can_request_cancel=can_request_cancel(appointment),
        request_actor_id=current_user.userID,

        appointment=appointment,
        pet=pet,
        service=service,

        preferred_veterinarian=preferred_veterinarian,
        assigned_veterinarian=assigned_veterinarian,

        duration_minutes=duration_minutes,
        timestamps=timestamps,
        status_info=status_info,
        timeline=timeline,
        is_overdue=is_overdue,
        policy=policy, queue_entry=queue_entry,
        confirmed_staff=confirmed_staff, csrf_token=_booking_csrf_token(),
        edit_pets=([pet] if linked_follow_up else Pet.query.filter_by(ownerID=owner.ownerID, status="ACTIVE").order_by(Pet.name).all()) if policy["can_edit"] else [],
        edit_services=_online_bookable_services().order_by(Service.name).all() if policy["can_edit"] else [],
        edit_data=draft or {},
        today=now.date(), max_date=now.date()+timedelta(days=ONLINE_BOOKING_MAX_DAYS),
        clinic_phone=current_app.config.get("VETMATE_CLINIC_PHONE", "0999999999"),
        clinic_email=current_app.config.get("VETMATE_CLINIC_EMAIL", "contact@vetmate.vn"),
    )

@booking_bp.post("/appointments/<int:appointment_id>/cancel")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def cancel_appointment(appointment_id):
    owner = _require_pet_owner()
    if owner is None or not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    if not _valid_booking_csrf():
        abort(400)
    owner_id = owner.ownerID
    appointment = _owned_appointment(owner_id, appointment_id)
    target = url_for("booking.appointment_detail", appointment_id=appointment_id)
    reason = request.form.get("cancelReason", "").strip()
    if not reason or len(reason) > 2000:
        flash("Vui lòng nhập lý do hủy (tối đa 2000 ký tự).", "warning")
        return redirect(target)
    old_day = appointment.scheduledDate
    try:
        lock_booking_day(old_day)
        appointment = _owned_appointment(owner_id, appointment_id, lock=True)
        if appointment.scheduledDate != old_day or not can_owner_cancel(appointment) or appointment.queueEntry is not None:
            db.session.rollback()
            flash("Lịch không còn đủ điều kiện hủy trực tiếp.", "warning")
            return redirect(target)
        if pending_request(appointment_id):
            db.session.rollback()
            flash("Cần phản hồi đề xuất đang chờ trước khi hủy lịch.", "warning")
            return redirect(target)
        appointment.status = "CANCELLED"
        appointment.cancelReason = reason
        appointment.cancelledAt = datetime.now(timezone.utc)
        db.session.commit()
        flash("Đã hủy lịch hẹn thành công.", "success")
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Failed to cancel owner appointment")
        flash("Không thể hủy lịch. Vui lòng thử lại.", "danger")
    return redirect(target)


def _save_inline_edit(appointment_id):
    owner = _require_pet_owner()
    if owner is None or not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    if not _valid_booking_csrf():
        abort(400)
    owner_id = owner.ownerID
    a = _owned_appointment(owner_id, appointment_id)
    target = url_for("booking.appointment_detail", appointment_id=appointment_id)
    keys = ("petID", "serviceID", "scheduledDate", "startTime", "veterinarianID", "reason", "ownerNote", "version")
    data = {k: request.form.get(k, "").strip() for k in keys}
    def fail(message, keep=True):
        db.session.rollback()
        flash(message, "warning")
        if keep:
            return appointment_detail(appointment_id, draft={"id": appointment_id, **data})
        return redirect(target + ("?edit=1" if keep else ""))
    try:
        pet_id = _parse_booking_id(data["petID"])
        service_id = _parse_booking_id(data["serviceID"])
        day = date.fromisoformat(data["scheduledDate"])
        start = datetime.strptime(data["startTime"], "%H:%M").time()
        preferred = _parse_booking_id(data["veterinarianID"]) if data["veterinarianID"] else None
    except (ValueError, TypeError):
        return fail("Thông tin lịch khám không hợp lệ.")
    if not data["reason"] or len(data["reason"]) > 1000 or len(data["ownerNote"]) > 2000:
        return fail("Lý do khám bắt buộc (tối đa 1000 ký tự), ghi chú tối đa 2000 ký tự.")
    old_day = a.scheduledDate
    try:
        for d in sorted({old_day, day}):
            lock_booking_day(d)
        a = _owned_appointment(owner_id, appointment_id, lock=True)
        if a.scheduledDate != old_day or not can_owner_edit(a) or data["version"] != a.updatedAt.isoformat():
            return fail("Lịch đã thay đổi hoặc không còn được sửa. Vui lòng kiểm tra lại.", False)
        if pending_request(appointment_id):
            return fail("Cần phản hồi đề xuất đang chờ trước khi sửa lịch.", False)
        pet = Pet.query.filter_by(petID=pet_id, ownerID=owner_id, status="ACTIVE").populate_existing().first()
        if pet is None:
            return fail("Vui lòng chọn thú cưng đang hoạt động.")
        from app.booking.follow_ups import validate_linked_edit
        try:
            validate_linked_edit(a, pet_id, day)
        except ValueError as exc:
            return fail(str(exc))
        changed_time = day != a.scheduledDate or start != a.startTime
        changed_schedule = changed_time or pet_id != a.petID or service_id != a.serviceID or preferred != a.preferredVeterinarianID
        start_dt = datetime.combine(day, start, LOCAL_TZ)
        if changed_time and (not _online_booking_date_valid(day) or not is_valid_online_start(start_dt)):
            return fail("Giờ khám mới phải cách hiện tại ít nhất 60 phút và trong vòng 90 ngày.")
        if changed_schedule:
            service = _online_bookable_services().filter(Service.serviceID == service_id).populate_existing().first()
            if not service or not service.defaultDurationMinutes or service.defaultDurationMinutes <= 0:
                return fail("Dịch vụ không khả dụng.")
            duplicate = find_duplicate_service_appointment(pet_id, service_id, day, appointment_id)
            if duplicate:
                return fail(_duplicate_booking_message(appointment=duplicate, pet_name=pet.name, service_name=service.name))
            candidates = available_veterinarians(service_id, day, pet_id, exclude_appointment_id=appointment_id, min_lead_minutes=ONLINE_BOOKING_MIN_LEAD_MINUTES if changed_time else 0, start_time=start.strftime("%H:%M"))
            desired = preferred if preferred is not None else a.veterinarianID
            chosen = next((v for v in candidates if v["id"] == desired), None)
            if chosen is None and preferred is None and candidates:
                chosen = candidates[0]
            if chosen is None:
                return fail("Bác sĩ hoặc khung giờ không còn khả dụng.")
            end = start_dt + timedelta(minutes=configured_duration(service_id, chosen["id"]))
            pricing.quoted_price(service, start_dt)
            if end.date() != day:
                return fail("Thời lượng khám không hợp lệ.")
            a.petID, a.serviceID, a.scheduledDate, a.startTime = pet_id, service_id, day, start
            a.preferredVeterinarianID, a.veterinarianID, a.endTime = preferred, chosen["id"], end.time()
        if not can_owner_edit(a):
            return fail("Đã đến giờ khám.", False)
        if changed_time and not is_valid_online_start(start_dt):
            return fail("Giờ khám mới phải cách hiện tại ít nhất 60 phút.")
        if not changed_schedule and data["reason"] == a.reason and (data["ownerNote"] or None) == a.ownerNote:
            db.session.rollback()
            flash("Không có thay đổi.", "info")
            return redirect(target)
        a.reason, a.ownerNote = data["reason"], data["ownerNote"] or None
        a.updatedAt = datetime.now(timezone.utc)
        db.session.commit()
        flash("Đã cập nhật lịch hẹn.", "success")
        return redirect(target)
    except ValueError as exc:
        return fail(str(exc))
    except SQLAlchemyError:
        current_app.logger.exception("Owner edit failed")
        return fail("Không thể lưu lịch. Vui lòng thử lại.")


@booking_bp.post("/appointments/<int:appointment_id>/cancel-request")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def submit_cancel_request(appointment_id):
    return _owner_cancel_request_action(appointment_id, False)


@booking_bp.post("/appointments/<int:appointment_id>/cancel-request/withdraw")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def withdraw_cancel_request(appointment_id):
    return _owner_cancel_request_action(appointment_id, True)


def _owner_cancel_request_action(appointment_id, withdraw):
    owner = _require_pet_owner()
    if owner is None or not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    if not _valid_booking_csrf():
        abort(400)
    _owned_appointment(owner.ownerID, appointment_id)
    try:
        version = request.form.get("version", "")
        if withdraw:
            request_id = _parse_booking_id(request.form.get("request_id", ""))
            resolve_cancel_request(appointment_id, request_id, version,
                                   current_user, "WITHDRAWN")
        else:
            create_cancel_request(appointment_id, version, current_user,
                                  request.form.get("reason", ""))
        db.session.commit()
        flash("Đã rút yêu cầu hủy." if withdraw else "Đã gửi yêu cầu hủy. Lịch vẫn được giữ đến khi lễ tân chấp thuận.", "success")
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), "warning")
    except ValueError:
        db.session.rollback()
        flash("Thông tin yêu cầu không hợp lệ.", "warning")
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Cancellation request failed")
        flash("Không thể xử lý yêu cầu. Vui lòng thử lại.", "danger")
    return redirect(url_for("booking.appointment_detail", appointment_id=appointment_id))


@booking_bp.post("/appointments/<int:appointment_id>/proposal/<int:request_id>/respond/<action>")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def respond_change_proposal(appointment_id, request_id, action):
    owner = _require_pet_owner()
    if owner is None or not all(0 < x <= 9223372036854775807 for x in (appointment_id, request_id)):
        abort(404)
    if not _valid_booking_csrf() or action not in ("ACCEPTED", "REJECTED"):
        abort(400)
    _owned_appointment(owner.ownerID, appointment_id)
    try:
        result = resolve_change_proposal(appointment_id, request_id, request.form.get("version", ""), current_user, action, request.form.get("response_note", ""))
        db.session.commit()
        messages = {"ACCEPTED": "Đã xác nhận lịch mới.", "REJECTED": "Đã từ chối đề xuất. Lịch cũ giữ nguyên.", "EXPIRED": "Đề xuất đã hết hạn. Lịch cũ giữ nguyên.", "INVALIDATED": "Đề xuất không còn hợp lệ. Vui lòng liên hệ phòng khám."}
        flash(messages[result], "success" if result in ("ACCEPTED", "REJECTED") else "warning")
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), "warning")
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Proposal response failed")
        flash("Không thể xử lý đề xuất. Vui lòng thử lại.", "danger")
    return redirect(url_for("booking.appointment_detail", appointment_id=appointment_id))


from app.booking.appointment_request_service import reschedule_eligible, reschedule_options, create_reschedule_request

@booking_bp.get('/appointments/<int:appointment_id>/reschedule-options')
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def owner_reschedule_options(appointment_id):
    owner = _require_pet_owner()
    if owner is None or not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    a = _owned_appointment(owner.ownerID, appointment_id)
    try:
        if pending_request(appointment_id) or request.args.get('version') != a.updatedAt.isoformat():
            raise RequestError('Lịch vừa thay đổi hoặc đang có yêu cầu. Vui lòng tải lại trang.')
        day = date.fromisoformat(request.args.get('day', ''))
        vets, duration = reschedule_options(a, day)
        return jsonify(vets=vets, duration=duration), 200, {'Cache-Control': 'no-store'}
    except RequestError as exc:
        return jsonify(error=str(exc)), 400
    except ValueError:
        return jsonify(error='Ngày khám không hợp lệ.'), 400

@booking_bp.post('/appointments/<int:appointment_id>/reschedule-request')
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def submit_reschedule_request(appointment_id):
    owner = _require_pet_owner()
    if owner is None or not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    if not _valid_booking_csrf():
        abort(400)
    _owned_appointment(owner.ownerID, appointment_id)
    try:
        day = date.fromisoformat(request.form.get('day', ''))
        create_reschedule_request(appointment_id, request.form.get('version', ''), current_user, day, request.form.get('vet_id', ''), request.form.get('slot', ''), request.form.get('reason', ''))
        db.session.commit()
        flash('Đã gửi yêu cầu đổi lịch. Lịch hiện tại vẫn được giữ nguyên.', 'success')
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), 'warning')
    except ValueError:
        db.session.rollback()
        flash('Thông tin đổi lịch không hợp lệ.', 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Create reschedule request failed')
        flash('Không thể gửi yêu cầu. Vui lòng thử lại.', 'danger')
    return redirect(url_for('booking.appointment_detail', appointment_id=appointment_id))


from app.booking.appointment_request_service import withdraw_change_request, expire_for_appointment

@booking_bp.post('/appointments/<int:appointment_id>/requests/<int:request_id>/withdraw')
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def withdraw_reschedule(appointment_id, request_id):
    if not all(0 < v <= 9223372036854775807 for v in (appointment_id, request_id)):
        abort(404)
    owner = _require_pet_owner()
    if owner is None:
        abort(404)
    if not _valid_booking_csrf():
        abort(400)
    _owned_appointment(owner.ownerID, appointment_id)
    try:
        result = withdraw_change_request(appointment_id, request_id, request.form.get('version', ''), current_user, 'RESCHEDULE')
        db.session.commit()
        flash('Đã rút yêu cầu. Lịch hiện tại giữ nguyên.' if result == 'WITHDRAWN' else 'Yêu cầu đã hết hạn.', 'success' if result == 'WITHDRAWN' else 'warning')
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Withdraw change request failed')
        flash('Không thể rút yêu cầu. Vui lòng thử lại.', 'danger')
    return redirect(url_for('booking.appointment_detail', appointment_id=appointment_id))


@booking_bp.get("/appointments/price-quote")
@login_required
@permission_required("OWNER_APPOINTMENT_MANAGE")
def price_quote():
    _require_pet_owner()
    try:
        service_id = _parse_booking_id(request.args.get("serviceID"))
        day = date.fromisoformat(request.args.get("scheduledDate", ""))
        clock = datetime.strptime(request.args.get("startTime", ""), "%H:%M").time()
        if not _online_booking_date_valid(day):
            raise ValueError("Ngày không hợp lệ.")
        service = _online_bookable_services().filter(Service.serviceID == service_id).first_or_404()
        amount = pricing.quoted_price(service, datetime.combine(day, clock, LOCAL_TZ))
        return _booking_json({"estimatedPrice": str(amount) if amount is not None else None})
    except (ValueError, TypeError) as exc:
        return _booking_json({"error": str(exc)}, 400)
