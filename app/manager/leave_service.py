"""Leave review and administrative coordination. No clinical reassignment."""
from datetime import datetime, time, timedelta, timezone
import hashlib
import json

from flask import abort, g, current_app
from flask_login import current_user
from itsdangerous import URLSafeTimedSerializer, BadSignature, SignatureExpired
from sqlalchemy import inspect
from sqlalchemy.exc import SQLAlchemyError

from app.audit import record_event
from app.booking.leave_policy import aware, appointment_span, overlaps
from app.booking.scheduling import LOCAL_TZ, available_slots, lock_booking_day
from app.extensions import db
from app.manager.queries import table_ready, audit_ready
from app.manager.schedule_service import active_doctor, parse_day, positive_id, snapshot
from app.manager.staff_service import lock_management
from app import leave_rules as rules
from app.models import (Appointment, ClinicStaff, DiagnosticOrder, LeaveImpact, MedicalVisit,
    Pet, QueueEntry, StaffLeave, Veterinarian, VisitVeterinarian, WorkingSchedule)

LIVE = ("PENDING", "CONFIRMED", "CHECKED_IN", "IN_PROGRESS")


def now():
    return datetime.now(timezone.utc)


def require_schema(write=False):
    rules.require_schema()
    for model in (StaffLeave, LeaveImpact, WorkingSchedule, Appointment, QueueEntry,
                  MedicalVisit, VisitVeterinarian, DiagnosticOrder, Veterinarian):
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            abort(503, description="Thiếu cấu trúc nghỉ/tác động/ca khám. Kiểm tra SQL nền 007/009/010 và database/migrations/017_schedules_leaves.sql.")
    if write and not audit_ready():
        abort(503, description="Thiếu audit dùng chung. Chạy database/migrations/015_audit_log.sql.")


def token(row):
    digest = hashlib.sha256(json.dumps(snapshot(row), sort_keys=True).encode()).hexdigest()
    return URLSafeTimedSerializer(current_app.secret_key, salt="manager-leaves-v1").dumps([row.__tablename__, digest])


def verify(row, raw):
    signer = URLSafeTimedSerializer(current_app.secret_key, salt="manager-leaves-v1")
    try:
        if signer.loads(raw, max_age=3600) != signer.loads(token(row)):
            raise ValueError
    except (BadSignature, SignatureExpired, TypeError, ValueError):
        abort(409, description="Dữ liệu vừa thay đổi hoặc phiên đã hết hạn. Tải lại trang.")


def get_leave(leave_id, lock=False):
    query = db.select(StaffLeave).where(StaffLeave.leaveID == leave_id)
    if lock:
        query = query.with_for_update()
    row = db.session.scalar(query.execution_options(populate_existing=True))
    if row is None:
        abort(404)
    return row


def vet_for_leave(leave):
    return db.session.scalar(db.select(Veterinarian).where(Veterinarian.staffID == leave.staffID))


def appointment_affected(leave, appointment):
    vet = db.session.get(Veterinarian, appointment.veterinarianID) if appointment.veterinarianID else None
    return bool(vet and vet.staffID == leave.staffID and appointment.status in LIVE
                and overlaps(leave, *appointment_span(appointment)))


def schedule_affected(leave, schedule):
    vet = db.session.get(Veterinarian, schedule.veterinarianID)
    if not vet or vet.staffID != leave.staffID or not schedule.isEmergencyLead or schedule.status != "AVAILABLE":
        return False
    return any(overlaps(leave, datetime.combine(schedule.workDate, getattr(schedule, a), LOCAL_TZ),
        datetime.combine(schedule.workDate, getattr(schedule, b), LOCAL_TZ))
        for a,b in (("morningStartTime","morningEndTime"),("afternoonStartTime","afternoonEndTime")))


def affected(leave, lock=False):
    vet = vet_for_leave(leave)
    if vet is None:
        return [], []
    first = aware(leave.startAt).astimezone(LOCAL_TZ).date()
    last = aware(leave.endAt).astimezone(LOCAL_TZ).date()
    query = db.select(Appointment).where(Appointment.veterinarianID == vet.veterinarianID,
        Appointment.scheduledDate.between(first,last), Appointment.status.in_(LIVE)).order_by(Appointment.appointmentID)
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    appointments = [a for a in db.session.scalars(query) if appointment_affected(leave, a)]
    schedules = [s for s in db.session.scalars(db.select(WorkingSchedule).where(
        WorkingSchedule.veterinarianID == vet.veterinarianID, WorkingSchedule.workDate.between(first,last))) if schedule_affected(leave,s)]
    return appointments, schedules


def record_impact(leave, item):
    is_appointment = isinstance(item, Appointment)
    key = "appointmentID" if is_appointment else "scheduleID"
    item_id = getattr(item, key)
    row = db.session.scalar(db.select(LeaveImpact).where(LeaveImpact.leaveID == leave.leaveID,
                                                      getattr(LeaveImpact,key) == item_id))
    opened = row is None or row.status == "RESOLVED"
    if row is None:
        row = LeaveImpact(leaveID=leave.leaveID, impactType="APPOINTMENT" if is_appointment else "EMERGENCY_LEAD", **{key:item_id}, status="OPEN")
        db.session.add(row)
        db.session.flush()
        record_event("CREATE", "LEAVE_IMPACT", row.impactID, actor_role="CLINIC_MANAGER",
                     after={"leaveID":leave.leaveID,"status":"OPEN","impactType":row.impactType})
    elif row.status == "RESOLVED":
        row.status, row.resolvedAt, row.resolutionNote = "OPEN", None, None
        record_event("UPDATE", "LEAVE_IMPACT", row.impactID, actor_role="CLINIC_MANAGER",
                     before={"status":"RESOLVED"},after={"status":"OPEN"})
    if opened:
        from app.notifications.services import leave_impact_opened
        leave_impact_opened(row)
    return row


def review_leave(leave_id, form):
    lock_management()
    leave = get_leave(leave_id)
    action = form.get("decision")
    note = form.get("reviewNote", "").strip()
    if action not in ("APPROVED", "REJECTED") or len(note)>500 or (action=="REJECTED" and not note):
        raise ValueError("Chọn duyệt/từ chối; nhận xét tối đa 500 ký tự, từ chối phải có lý do.")
    if action == "APPROVED":
        first = aware(leave.startAt).astimezone(LOCAL_TZ).date()
        last = aware(leave.endAt).astimezone(LOCAL_TZ).date()
        count = (last-first).days+1
        if not 1 <= count <= 366:
            raise ValueError("Một lần duyệt hỗ trợ tối đa 366 ngày; chia đơn dài hơn để kiểm tra/khóa an toàn.")
        for n in range(count):
            lock_booking_day(first+timedelta(days=n))
        appointments, schedules = affected(leave, lock=True)
    else:
        appointments, schedules = [], []
    # create_leave locks staff; cancel_leave locks leave only. Neither takes day/appointment locks.
    db.session.scalar(db.select(ClinicStaff).where(ClinicStaff.staffID == leave.staffID).with_for_update())
    leave = get_leave(leave_id, True)
    verify(leave, form.get("revision"))
    if rules.effective_status(leave)=='EXPIRED':
        if leave.status=='PENDING':
            leave.status='EXPIRED'
            record_event('STATUS_CHANGE','STAFF_LEAVE',leave.leaveID,actor_role='CLINIC_MANAGER',
                         before={'status':'PENDING'},after={'status':'EXPIRED'})
            db.session.commit()
        abort(409,description='Đơn đã hết hạn lúc bắt đầu ngày làm đầu tiên; không được xét duyệt nữa.')
    if leave.status != "PENDING":
        abort(409, description="Chỉ xét duyệt đơn PENDING; đơn có thể vừa được hủy/duyệt.")
    if leave.staffID == g.manager_staff.staffID:
        abort(403, description="Không được tự duyệt đơn nghỉ của mình.")
    if action == "APPROVED":
        rules.validate_snapshots(leave)
        source=vet_for_leave(leave)
        if source is None:raise ValueError('Không còn hồ sơ bác sĩ phù hợp.')
        active_doctor(source.veterinarianID)
        if leave.leaveType!='NORMAL' or rules.aware(leave.createdAt)>rules.deadline(leave)-timedelta(hours=24):
            raise ValueError('Đơn thường không đáp ứng thời hạn gửi 24 giờ; không duyệt như ngoại lệ.')
        if aware(leave.endAt) <= now():
            raise ValueError("Không duyệt hồi tố đơn đã kết thúc.")
        rules.ensure_no_overlap(leave.staffID,[{'startAt':rules.aware(d.startAt),'endAt':rules.aware(d.endAt)}
                                             for d in rules.days(leave)],leave.leaveID)
        if any(a.status in ('CHECKED_IN','IN_PROGRESS') for a in appointments):
            raise ValueError('Có khách CHECKED_IN hoặc ca IN_PROGRESS bị ảnh hưởng; phải xử lý quy trình tiếp nhận/bàn giao trước.')
        vet = vet_for_leave(leave)
        current_overlap = aware(leave.startAt) <= now() < aware(leave.endAt)
        if vet and current_overlap:
            open_case = db.session.scalar(db.select(MedicalVisit.visitID).join(VisitVeterinarian,
                VisitVeterinarian.visitID == MedicalVisit.visitID).where(VisitVeterinarian.veterinarianID == vet.veterinarianID,
                MedicalVisit.status == "DRAFT").limit(1))
            processing = db.session.scalar(db.select(DiagnosticOrder.diagnosticOrderID).where(
                DiagnosticOrder.performedByStaffID == leave.staffID, DiagnosticOrder.status == "PROCESSING").limit(1))
            if open_case or processing:
                raise ValueError("Bác sĩ còn ca/chỉ định đang thực hiện trong thời gian nghỉ; chưa được duyệt.")
        for item in (*appointments,*schedules):
            record_impact(leave,item)
        from app.manager.leave_coverage import validate_and_save
        validate_and_save(leave,appointments,schedules,form)
    before = {"status":leave.status}
    leave.status, leave.reviewNote = action, note or None
    leave.reviewedByStaffID, leave.reviewedAt = g.manager_staff.staffID, now()
    record_event("APPROVE" if action=="APPROVED" else "REJECT", "STAFF_LEAVE", leave.leaveID,
        actor_role="CLINIC_MANAGER", before=before, after={"status":action,"reviewedByStaffID":leave.reviewedByStaffID,
                                                          "reviewedAt":leave.reviewedAt},reason=note or None)
    from app.notifications.services import leave_reviewed
    leave_reviewed(leave)
    db.session.commit()


def emergency_leave(form,save=False):
    from types import SimpleNamespace
    from app.manager.leave_coverage import requirements,validate_and_save
    vet_id=positive_id(form.get('veterinarianID'))
    vet=active_doctor(vet_id)
    if vet.staffID==g.manager_staff.staffID:abort(403,description='Không tự ghi nhận/duyệt nghỉ của mình.')
    reason=form.get('reason','').strip()
    if not 1<=len(reason)<=2000:raise ValueError('Bắt buộc lý do nghỉ đột xuất từ 1–2000 ký tự.')
    raw=form.get('effectiveFrom','').strip()
    at=rules.now()
    if raw:
        try:
            parsed=datetime.fromisoformat(raw)
            if parsed.tzinfo is not None:raise ValueError
            at=parsed.replace(tzinfo=LOCAL_TZ).astimezone(timezone.utc)
            if at<rules.now():raise ValueError
        except (ValueError,OverflowError):raise ValueError('Thời điểm hiệu lực không hợp lệ hoặc đã qua. Để trống để dùng thời điểm ghi nhận thực tế.')
    first=at.astimezone(LOCAL_TZ).date()
    last=parse_day(form.get('endDate'))
    if save:
        lock_management()
        rules.lock_dates(first,last)
        if not raw:at=rules.now()
        elif at<rules.now():raise ValueError('Thời điểm hiệu lực đã qua trong lúc chờ; chọn lại hoặc để trống để dùng giờ thực tế.')
    proposed=rules.build_days(vet.staffID,first,last,at)
    row=StaffLeave(staffID=vet.staffID,leaveType='EMERGENCY',policyVersion=1,status='PENDING',
        startAt=proposed[0]['startAt'],endAt=proposed[-1]['endAt'],deadlineAt=proposed[0]['startAt'],
        reason=reason,createdAt=rules.now(),requestedStartDate=first,requestedEndDate=last,recordedByStaffID=g.manager_staff.staffID)
    row._proposed_days=proposed
    appointments,schedules=affected(row,lock=save)
    if any(a.status in ('CHECKED_IN','IN_PROGRESS') for a in appointments):
        raise ValueError('Có khách đã check-in hoặc ca đang khám; chưa được ghi nhận nghỉ đột xuất qua luồng này.')
    if first==rules.now().astimezone(LOCAL_TZ).date():
        arrived=db.session.scalar(db.select(Appointment.appointmentID).where(Appointment.veterinarianID==vet_id,
            Appointment.scheduledDate==first,Appointment.status.in_(('CHECKED_IN','IN_PROGRESS'))).limit(1))
        if arrived:raise ValueError('Bác sĩ còn khách đã check-in/ca đang khám trong ngày, kể cả đã quá giờ hẹn; cần xử lý trước.')
        open_case=db.session.scalar(db.select(MedicalVisit.visitID).join(VisitVeterinarian,
            VisitVeterinarian.visitID==MedicalVisit.visitID).where(VisitVeterinarian.veterinarianID==vet_id,MedicalVisit.status=='DRAFT').limit(1))
        processing=db.session.scalar(db.select(DiagnosticOrder.diagnosticOrderID).where(
            DiagnosticOrder.performedByStaffID==vet.staffID,DiagnosticOrder.status=='PROCESSING').limit(1))
        if open_case or processing:raise ValueError('Bác sĩ còn ca/chỉ định đang thực hiện; cần xử lý bàn giao hợp lệ trước.')
    if save:
        db.session.scalar(db.select(ClinicStaff).where(ClinicStaff.staffID==vet.staffID).with_for_update())
        rules.ensure_no_overlap(vet.staffID,proposed)
        row.status='APPROVED'
        row.reviewedByStaffID=g.manager_staff.staffID
        row.reviewedAt=rules.now()
        row.reviewNote=form.get('reviewNote','').strip() or None
        if row.reviewNote and len(row.reviewNote)>500:raise ValueError('Nhận xét tối đa 500 ký tự.')
        db.session.add(row);rules.add_days(row,proposed)
        validate_and_save(row,appointments,schedules,form)
        for item in (*appointments,*schedules):record_impact(row,item)
        record_event('APPROVE','STAFF_LEAVE',row.leaveID,actor_role='CLINIC_MANAGER',after={
            'status':'APPROVED','leaveType':'EMERGENCY','recordedByStaffID':row.recordedByStaffID,
            'reviewedByStaffID':row.reviewedByStaffID,'reviewedAt':row.reviewedAt,'startAt':row.startAt,'endAt':row.endAt})
        from app.notifications.services import leave_reviewed
        leave_reviewed(row)
        db.session.commit()
        return row
    return row,proposed,requirements(row,appointments,schedules,[SimpleNamespace(**p) for p in proposed])


def impact_is_active(impact):
    leave = get_leave(impact.leaveID)
    if leave.status != "APPROVED":
        return False
    if impact.appointmentID:
        item = db.session.get(Appointment, impact.appointmentID)
        return bool(item and appointment_affected(leave,item))
    item = db.session.get(WorkingSchedule, impact.scheduleID)
    if item is None:
        return False
    if datetime.combine(item.workDate,item.afternoonEndTime,LOCAL_TZ) <= now():
        return False  # No new emergency admission in this past working day.
    lead=db.session.scalar(db.select(WorkingSchedule).where(WorkingSchedule.workDate==item.workDate,
        WorkingSchedule.status=="AVAILABLE",WorkingSchedule.isEmergencyLead.is_(True)))
    if lead is None:
        return True  # Removing the flag alone has not filled the coverage gap.
    try:
        vet=active_doctor(lead.veterinarianID)
    except ValueError:
        return True
    from app.manager.schedule_service import leave_overlaps, TIME_KEYS
    return leave_overlaps(vet,lead.workDate,{key:getattr(lead,key) for key in TIME_KEYS})


def settle_impact(impact, *, actor_role="CLINIC_MANAGER", staff_id=None):
    active = impact_is_active(impact)
    status = "OPEN" if active and impact.status=="RESOLVED" else impact.status if active else "RESOLVED"
    if status != impact.status:
        before = impact.status
        impact.status = status
        impact.resolvedAt = now() if status=="RESOLVED" else None
        impact.handledByStaffID = staff_id
        impact.resolutionNote = "Đối chiếu dữ liệu: không còn xung đột." if status=="RESOLVED" else None
        record_event("UPDATE", "LEAVE_IMPACT", impact.impactID, actor_role=actor_role,
                     before={"status":before},after={"status":status})


def update_impact(impact_id, form):
    lock_management()
    # Day locks and appointment locks are not needed for CONTACTING (never closes work).
    # Recheck locks the affected day/object before taking the impact lock.
    impact = db.session.get(LeaveImpact, impact_id)
    if impact is None:
        abort(404)
    if impact.appointmentID:
        day = db.session.scalar(db.select(Appointment.scheduledDate).where(Appointment.appointmentID==impact.appointmentID))
        lock_booking_day(day)
        db.session.scalar(db.select(Appointment).where(Appointment.appointmentID==impact.appointmentID).with_for_update())
    elif impact.scheduleID:
        day = db.session.scalar(db.select(WorkingSchedule.workDate).where(WorkingSchedule.scheduleID==impact.scheduleID))
        lock_booking_day(day)
    impact = db.session.scalar(db.select(LeaveImpact).where(LeaveImpact.impactID==impact_id)
                              .with_for_update().execution_options(populate_existing=True))
    verify(impact,form.get("revision"))
    action = form.get("action")
    note = form.get("note", "").strip()
    if len(note)>500:
        raise ValueError("Ghi chú tối đa 500 ký tự.")
    if action == "CONTACTING":
        if not note or impact.status == "RESOLVED":
            raise ValueError("Chỉ ghi liên hệ cho tác động chưa giải quyết và phải có ghi chú.")
        before = impact.status
        impact.status, impact.resolutionNote, impact.handledByStaffID = "CONTACTING", note, g.manager_staff.staffID
        record_event("UPDATE", "LEAVE_IMPACT", impact.impactID, actor_role="CLINIC_MANAGER",
                     before={"status":before},after={"status":"CONTACTING"})
    elif action == "RECHECK":
        settle_impact(impact,staff_id=g.manager_staff.staffID)
    else:
        raise ValueError("Thao tác không hợp lệ.")
    db.session.commit()
    return action == "CONTACTING" or impact.status == "RESOLVED"


def refresh_appointment_impacts(appointment, actor_role, staff_id):
    """Called in the same write transaction; optional until user installs DDL."""
    inspector=inspect(db.session.connection())
    if not inspector.has_table("leaveImpacts",schema="clinic"):
        return
    if not set(LeaveImpact.__table__.columns.keys()) <= {c["name"] for c in inspector.get_columns("leaveImpacts",schema="clinic")}:
        raise SQLAlchemyError("Cấu trúc leaveImpacts chưa đầy đủ; không được bỏ qua đồng bộ tác động.")
    rows = db.session.scalars(db.select(LeaveImpact).where(LeaveImpact.appointmentID==appointment.appointmentID)
        .order_by(LeaveImpact.impactID).with_for_update().execution_options(populate_existing=True)).all()
    for impact in rows:
        settle_impact(impact,actor_role=actor_role,staff_id=staff_id)


def appointment_snapshot(row):
    return {key:getattr(row,key) for key in ("status","scheduledDate","startTime","endTime","veterinarianID")}


def coordinate(appointment_id, form, action):
    if action not in ("MOVE","CANCEL"):
        raise ValueError("Thao tác điều phối không hợp lệ.")
    lock_management()
    old = db.session.get(Appointment, appointment_id)
    if old is None:
        abort(404)
    original_day = old.scheduledDate
    new_day = parse_day(form.get("scheduledDate")) if action=="MOVE" else original_day
    for day in sorted({original_day,new_day}):
        lock_booking_day(day)
    row = db.session.scalar(db.select(Appointment).where(Appointment.appointmentID==appointment_id)
        .with_for_update().execution_options(populate_existing=True))
    verify(row,form.get("revision"))
    if row.scheduledDate != original_day or row.status not in ("PENDING","CONFIRMED"):
        abort(409, description="Chỉ điều phối PENDING/CONFIRMED. Không đổi lịch đã check-in/đang khám hoặc lịch sử.")
    if db.session.scalar(db.select(QueueEntry.queueEntryID).where(QueueEntry.appointmentID==row.appointmentID)) or db.session.scalar(
        db.select(MedicalVisit.visitID).where(MedicalVisit.appointmentID==row.appointmentID)):
        abort(409, description="Lịch đã có tiếp nhận/ca khám; không sửa qua điều phối thông thường.")
    reason = form.get("reason", "").strip()
    if not 1<=len(reason)<=500:
        raise ValueError("Lý do điều phối phải từ 1–500 ký tự.")
    before = appointment_snapshot(row)
    if action=="CANCEL":
        if not current_user.has_permission("QLPK_APPOINTMENT_CANCEL"):
            abort(403)
        row.status, row.cancelReason, row.cancelledAt = "CANCELLED",reason,now()
    else:
        vet_id = positive_id(form.get("veterinarianID"))
        from app.booking.vaccinations import validate_linked_edit as validate_vaccine
        validate_vaccine(row, row.petID, new_day)
        try:
            start = time.fromisoformat(form.get("startTime",""))
            if start.tzinfo or start.second or start.microsecond or start.minute%15:
                raise ValueError
        except (ValueError,TypeError):
            raise ValueError("Giờ bắt đầu phải hợp lệ, theo bước 15 phút.")
        date_changed = new_day != row.scheduledDate or start != row.startTime
        doctor_changed = vet_id != row.veterinarianID
        if date_changed and not current_user.has_permission("QLPK_APPOINTMENT_RESCHEDULE"):
            abort(403)
        if doctor_changed and not current_user.has_permission("QLPK_APPOINTMENT_REASSIGN"):
            abort(403)
        if not date_changed and not doctor_changed:
            raise ValueError("Chưa thay đổi thời gian hoặc bác sĩ.")
        if date_changed and form.get("customerAgreed") != "1":
            raise ValueError("Cần xác nhận đã thống nhất giờ mới với khách trước khi đổi lịch.")
        if not db.session.scalar(db.select(Pet.petID).where(Pet.petID==row.petID,Pet.status=="ACTIVE")):
            raise ValueError("Thú cưng không còn hoạt động.")
        active_doctor(vet_id)
        if row.endTime is None or row.endTime <= row.startTime:
            raise ValueError("Lịch cũ thiếu khoảng thời gian hợp lệ; không tự suy đoán để đổi hẹn.")
        duration = datetime.combine(original_day,row.endTime)-datetime.combine(original_day,row.startTime)
        from app.service_catalog import duration_minutes
        if doctor_changed and duration_minutes(row.serviceID,vet_id) != int(duration.total_seconds()//60):
            if not current_user.has_permission("QLPK_APPOINTMENT_RESCHEDULE"):
                abort(403)
            if form.get("customerAgreed") != "1":
                raise ValueError("Bác sĩ mới có thời lượng khác; cần thống nhất cả giờ kết thúc mới với khách.")
            duration=timedelta(minutes=duration_minutes(row.serviceID,vet_id))
        finish = datetime.combine(new_day,start)+duration
        if finish.date()!=new_day:
            raise ValueError("Khoảng khám không được qua ngày.")
        slots = available_slots(row.serviceID,new_day,row.petID,vet_id,exclude_appointment_id=row.appointmentID,
                                reserved_minutes=int(duration.total_seconds()//60),internal=True)
        if start.strftime("%H:%M") not in slots:
            raise ValueError("Giờ/bác sĩ không khả dụng: kiểm tra lịch, chuyên môn, nghỉ và hẹn trùng.")
        from app import pricing
        if pricing.enabled():
            pricing.price_at(row.serviceID,datetime.combine(new_day,start,LOCAL_TZ))
        row.scheduledDate,row.startTime,row.endTime,row.veterinarianID = new_day,start,finish.time(),vet_id
    row.updatedAt = now()
    record_event("CANCEL" if action=="CANCEL" else "UPDATE", "APPOINTMENT", row.appointmentID,
        actor_role="CLINIC_MANAGER",before=before,after=appointment_snapshot(row),reason=reason)
    db.session.flush()
    refresh_appointment_impacts(row,"CLINIC_MANAGER",g.manager_staff.staffID)
    from app.notifications.services import appointment_coordinated
    appointment_coordinated(row, before["veterinarianID"])
    db.session.commit()
    return row
