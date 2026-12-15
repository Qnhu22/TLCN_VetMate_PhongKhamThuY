from app.service_catalog import duration_minutes, can_perform
from app.booking.leave_policy import staff_on_leave
"""Reception of existing scheduled appointments; caller owns transaction."""
from datetime import datetime, timedelta
from app.extensions import db
from app.models import Pet, ClinicStaff
from app.models.queue_entry import QueueEntry
from app.booking.scheduling import (LOCAL_TZ, SERVICES_SQL, VETS_SQL, BUSY_SQL, LEAVE_SQL,
    available_veterinarians, find_duplicate_service_appointment)
from app.booking.appointment_request_service import (RequestError, database_now, pending_request,
    lock_appointment, require_actor, ensure_no_pending_request, notify, owner_user_id)


def reception_options(a, now=None):
    now = (now or database_now()).astimezone(LOCAL_TZ)
    result = {'allowed': False, 'choices': [], 'message': ''}
    def blocked(message):
        result['message'] = message
        return result
    if (a.appointmentType != 'SCHEDULED' or a.status not in ('PENDING', 'CONFIRMED')
            or a.checkedInAt is not None or a.queueEntry is not None):
        return blocked('Lịch không đủ điều kiện tiếp nhận.')
    if a.scheduledDate != now.date():
        return blocked('Chỉ tiếp nhận vào đúng ngày khám.')
    if pending_request(a.appointmentID, now):
        return blocked('Cần giải quyết yêu cầu đang chờ.')
    if not a.pet or a.pet.status != 'ACTIVE':
        return blocked('Thú cưng không còn hoạt động.')
    if find_duplicate_service_appointment(a.petID, a.serviceID, a.scheduledDate, a.appointmentID):
        return blocked('Có lịch hoặc giữ chỗ trùng dịch vụ.')
    item = next((x for x in db.session.execute(SERVICES_SQL).mappings() if x['serviceID'] == a.serviceID), None)
    if not item or not item['defaultDurationMinutes'] or item['defaultDurationMinutes'] <= 0:
        return blocked('Dịch vụ không còn khả dụng.')
    day = a.scheduledDate
    original = datetime.combine(day, a.startTime, LOCAL_TZ)
    def add(v, start, end):
        result['choices'].append({'value': f"{v['id']}|{start.strftime('%H:%M')}",
            'label': f"{v['name']} · {start:%H:%M} – {end:%H:%M}",
            'end': end.time(), 'changed': v['id'] != a.veterinarianID or start != original or end.time() != a.endTime})
    # Preserve original slot only if the full service still fits before its end.
    for v in db.session.execute(VETS_SQL, {'day': day, 'service_id': a.serviceID}).mappings():
        if v['id'] != a.veterinarianID or now > original or not a.endTime or a.endTime <= a.startTime or not can_perform(a.serviceID, v["id"]):
            continue
        end = datetime.combine(day, a.endTime, LOCAL_TZ)
        if end.date() != day or not any(b and e and b <= original.time() and end.time() <= e for b,e in ((v['morning_start'],v['morning_end']),(v['afternoon_start'],v['afternoon_end']))):
            continue
        busy = db.session.execute(BUSY_SQL, {'day':day,'vet_id':v['id'],'pet_id':a.petID,'exclude_appointment_id':a.appointmentID}).mappings()
        if any(x['endTime'] is None or (original.time() < x['endTime'] and end.time() > x['startTime']) for x in busy):
            continue
        if staff_on_leave(v['staff_id'], original, end) or staff_on_leave(v['staff_id'], now, now+timedelta(microseconds=1)):
            continue
        if db.session.execute(db.text("""SELECT 1 FROM booking."appointments" a
            LEFT JOIN booking."queueEntries" q ON q."appointmentID"=a."appointmentID"
            WHERE a."appointmentID"<>:id AND (a."veterinarianID"=:vet OR a."petID"=:pet)
            AND (a."status"='IN_PROGRESS' OR q."status"='IN_SERVICE' OR
            (a."status"='CHECKED_IN' AND a."scheduledDate" + a."endTime" <= :now)) LIMIT 1"""),
            {'id':a.appointmentID,'vet':v['id'],'pet':a.petID,'now':now.replace(tzinfo=None)}).first():
            continue
        add(v, original, end)
    for v in available_veterinarians(a.serviceID, day, a.petID, a.appointmentID):
        for slot in v['slots']:
            start = datetime.combine(day, datetime.strptime(slot,'%H:%M').time(), LOCAL_TZ)
            add(v, start, start+timedelta(minutes=duration_minutes(a.serviceID, v['id'])))
    result['choices'] = list({x['value']:x for x in reversed(result['choices'])}.values())
    result['choices'].sort(key=lambda x: (x['changed'], x['value'].split('|')[0] != str(a.veterinarianID), x['value'].split('|')[1]))
    result['allowed'] = bool(result['choices'])
    result['message'] = 'Chọn khung giờ đủ thời lượng; số tiếp nhận không phải thứ tự khám.' if result['allowed'] else 'Không còn khung giờ phù hợp hôm nay. Liên hệ khách để thống nhất lịch khác.'
    return result


def check_in(appointment_id, version, actor, choice, present, consent):
    if not present:
        raise RequestError('Cần xác nhận khách và thú cưng đã có mặt.')
    a = lock_appointment(appointment_id, version)
    require_actor(a, actor, 'RECEPTIONIST')
    ensure_no_pending_request(a)
    pet = Pet.query.filter_by(petID=a.petID).populate_existing().with_for_update(of=Pet).first()
    if not pet or pet.status != 'ACTIVE':
        raise RequestError('Thú cưng không còn hoạt động.')
    # Stabilize duration while validating and writing.
    db.session.execute(db.text('SELECT "serviceID" FROM clinic."services" WHERE "serviceID"=:id FOR SHARE'), {'id':a.serviceID})
    options = reception_options(a)
    selected = next((x for x in options['choices'] if x['value']==choice), None)
    if not selected:
        raise RequestError('Khung giờ không còn phù hợp. Vui lòng tải lại và chọn lại.')
    if selected['changed'] and not consent:
        raise RequestError('Cần xác nhận khách đồng ý thay đổi bác sĩ hoặc giờ khám.')
    vid, slot = choice.split('|')
    vid = int(vid)
    start = datetime.combine(a.scheduledDate, datetime.strptime(slot,'%H:%M').time(), LOCAL_TZ)
    item = next(x for x in db.session.execute(SERVICES_SQL).mappings() if x['serviceID']==a.serviceID)
    end = datetime.combine(a.scheduledDate, selected['end'], LOCAL_TZ)
    now = database_now()
    if now.astimezone(LOCAL_TZ).date()!=a.scheduledDate or now > start:
        raise RequestError('Khung giờ đã bắt đầu. Vui lòng chọn lại.')
    staff = ClinicStaff.query.filter_by(userID=actor.userID,status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
    if not staff:
        raise RequestError('Nhân viên không còn hoạt động.')
    if a.status=='PENDING' or selected['changed']:
        a.confirmedByStaffID, a.confirmedAt = staff.staffID, now
    if a.preferredVeterinarianID is not None and a.preferredVeterinarianID != vid:
        if not consent:
            raise RequestError('Cần xác nhận khách đồng ý đổi bác sĩ mong muốn.')
        a.preferredVeterinarianID = vid
    previous_vet_id = a.veterinarianID
    a.veterinarianID, a.startTime, a.endTime = vid, start.time(), end.time()
    number = (db.session.query(db.func.max(QueueEntry.queueNumber)).filter_by(queueDate=a.scheduledDate).scalar() or 0)+1
    a.status, a.checkedInAt, a.updatedAt = 'CHECKED_IN', now, now
    db.session.add(QueueEntry(appointmentID=a.appointmentID,queueDate=a.scheduledDate,queueNumber=number,checkedInAt=now,status='WAITING'))
    notify(owner_user_id(a), a, 'APPOINTMENT_CHECKED_IN', 'Đã tiếp nhận thú cưng', f'Lịch {a.appointmentCode}: {start:%H:%M} – {end:%H:%M}, số tiếp nhận {number:03d}.')
    if selected['changed']:
        from app.manager.leave_service import refresh_appointment_impacts
        refresh_appointment_impacts(a, "RECEPTIONIST", staff.staffID)
        from app.notifications.services import appointment_coordinated
        appointment_coordinated(a, previous_vet_id)
    db.session.flush()
    return number
