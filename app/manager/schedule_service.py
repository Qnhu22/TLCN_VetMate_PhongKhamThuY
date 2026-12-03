"""Manager schedule writes and signed previews. Never modifies appointments/leaves."""
from datetime import date, datetime, time, timedelta, timezone
from hashlib import sha256
import json

from flask import abort, current_app, g
from itsdangerous import URLSafeTimedSerializer, BadSignature, SignatureExpired

from app.audit import record_event
from app.booking.scheduling import LOCAL_TZ, lock_booking_day
from app.extensions import db
from app.manager.queries import table_ready, audit_ready
from app.manager.staff_service import lock_management, today
from app.models import (Appointment, ClinicStaff, DiagnosticOrder, MedicalVisit,
                        Service, ServiceCategory, ServiceSpecialty, Specialty, StaffLeave, StaffLeaveDay, Role, User,
                        Veterinarian, VeterinarianSpecialty, VisitVeterinarian, WorkingSchedule)
from app.models.schedule_team import ScheduleTeam, ScheduleTeamRule

TIME_KEYS = ("morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
DEFAULTS = dict(zip(TIME_KEYS, ("07:30", "11:30", "13:00", "17:00")))
LIVE = ("PENDING", "CONFIRMED", "CHECKED_IN", "IN_PROGRESS")


def require_schema(write=False, teams=False):
    models = [WorkingSchedule, Veterinarian, ClinicStaff, User, StaffLeave, Appointment,
              MedicalVisit, VisitVeterinarian, DiagnosticOrder, Specialty,
              VeterinarianSpecialty, Service, ServiceCategory, ServiceSpecialty]
    if teams:
        models += [ScheduleTeam, ScheduleTeamRule]
    for model in models:
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            abort(503, description="Thiếu cấu trúc lịch/chuyên môn/ca khám. Kiểm tra SQL 07, 10, 11 và QLPK_schedule_teams.sql (nhóm).")
    if write and not audit_ready():
        abort(503, description="Chưa có audit dùng chung. Chạy QLPK_shared_audit.sql.")


def parse_day(raw):
    try:
        value = date.fromisoformat(raw or "")
        if not 1900 <= value.year <= 9998:
            raise ValueError
        return value
    except (ValueError, TypeError):
        raise ValueError("Ngày không hợp lệ (năm 1900–9998).")


def positive_id(raw):
    try:
        value = int(raw)
        if not 0 < value <= 9223372036854775807:
            raise ValueError
        return value
    except (ValueError, TypeError):
        raise ValueError("Mã đối tượng không hợp lệ.")


def doctor_choices():
    return db.session.execute(db.select(Veterinarian, User.fullName)
        .join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID)
        .join(User, User.userID == ClinicStaff.userID)
        .order_by(User.fullName, Veterinarian.veterinarianID)).all()


def active_doctor(vet_id):
    vet = db.session.get(Veterinarian, vet_id)
    staff = db.session.get(ClinicStaff, vet.staffID) if vet else None
    user = db.session.get(User, staff.userID) if staff else None
    if (vet is None or vet.status != "ACTIVE" or staff is None or staff.status != "ACTIVE"
            or staff.staffType != "VETERINARIAN" or user is None or user.status != "ACTIVE"
            or not user.has_role("VETERINARIAN")):
        raise ValueError("Bác sĩ, hồ sơ nhân viên và tài khoản có role bác sĩ phải đang hoạt động.")
    return vet


def times(form):
    result = {}
    try:
        for key in TIME_KEYS:
            value = time.fromisoformat(form.get(key, ""))
            if value.tzinfo or value.second or value.microsecond or value.minute % 15:
                raise ValueError
            result[key] = value
        a, b, c, d = (result[key] for key in TIME_KEYS)
        if not time(7, 30) <= a < b <= time(11, 30) or not time(13) <= c < d <= time(17):
            raise ValueError
    except (ValueError, TypeError):
        raise ValueError("Hai buổi phải nằm trong 07:30–11:30 và 13:00–17:00, đầu < cuối, theo bước 15 phút.")
    return result


def snapshot(row):
    if row is None:
        return None
    return {c.name: str(getattr(row, c.name)) for c in row.__table__.columns}


def digest(row):
    return sha256(json.dumps(snapshot(row), sort_keys=True).encode()).hexdigest()


def serializer():
    return URLSafeTimedSerializer(current_app.secret_key, salt="manager-schedules-v1")


def revision(row):
    return serializer().dumps(["schedule", digest(row)])


def verify_revision(row, token):
    try:
        if serializer().loads(token, max_age=3600) != ["schedule", digest(row)]:
            raise ValueError
    except (BadSignature, SignatureExpired, ValueError, TypeError):
        abort(409, description="Lịch vừa thay đổi hoặc phiên sửa đã hết hạn. Tải lại trang.")


def get_schedule(vet_id, day, lock=False):
    query = db.select(WorkingSchedule).where(WorkingSchedule.veterinarianID == vet_id, WorkingSchedule.workDate == day)
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    return db.session.scalar(query.execution_options(populate_existing=True))


def lock_appointments(proposals):
    """Day advisory locks first, appointments next, schedule rows last.

    Emergency admission already locks appointment before schedule; never invert it.
    """
    keys = {(p["veterinarianID"], p["workDate"]) for p in proposals}
    if keys:
        db.session.scalars(db.select(Appointment).where(db.or_(*[
            db.and_(Appointment.veterinarianID == vet_id, Appointment.scheduledDate == day)
            for vet_id, day in sorted(keys)]), Appointment.status.in_(LIVE))
            .order_by(Appointment.appointmentID).with_for_update()
            .execution_options(populate_existing=True)).all()


def leave_overlaps(vet, day, values):
    from app.booking.leave_policy import staff_on_leave
    for start_key, end_key in ((TIME_KEYS[0], TIME_KEYS[1]), (TIME_KEYS[2], TIME_KEYS[3])):
        start = datetime.combine(day, values[start_key], LOCAL_TZ).astimezone(timezone.utc)
        end = datetime.combine(day, values[end_key], LOCAL_TZ).astimezone(timezone.utc)
        if staff_on_leave(vet.staffID,start,end):
            return True
    return False


def schedule_data(form):
    data = times(form)
    data.update(veterinarianID=positive_id(form.get("veterinarianID")), workDate=parse_day(form.get("workDate")),
                status=form.get("status", "AVAILABLE"), isEmergencyLead=form.get("isEmergencyLead") in (True, "1"))
    if data["workDate"] < today():
        raise ValueError("Không lập hoặc sửa lịch trong quá khứ.")
    if data["status"] not in ("AVAILABLE", "UNAVAILABLE") or (data["isEmergencyLead"] and data["status"] != "AVAILABLE"):
        raise ValueError("Người phụ trách cấp cứu phải có lịch AVAILABLE.")
    note = (form.get("note") or "").strip()
    if len(note) > 2000:
        raise ValueError("Ghi chú tối đa 2000 ký tự.")
    data["note"] = note or None
    return data


def structural_change(row, values):
    return row is None or any(getattr(row, k) != values[k] for k in (*TIME_KEYS, "status", "isEmergencyLead"))


def validate_schedule(values, row=None, proposals=None, lock=False):
    from app.leave_rules import guard_schedule_change
    guard_schedule_change(row,values)
    vet_id, day = values["veterinarianID"], values["workDate"]
    vet = active_doctor(vet_id)
    if values["status"] == "AVAILABLE" and leave_overlaps(vet, day, values):
        raise ValueError("Lịch AVAILABLE chồng thời gian nghỉ đã duyệt.")
    if values["isEmergencyLead"]:
        other = db.session.scalar(db.select(WorkingSchedule).where(WorkingSchedule.workDate == day,
            WorkingSchedule.veterinarianID != vet_id, WorkingSchedule.isEmergencyLead.is_(True),
            WorkingSchedule.status == "AVAILABLE"))
        # Preview cannot transfer lead implicitly; edit the old lead explicitly first.
        if other or any(p["workDate"] == day and p["veterinarianID"] != vet_id and p["isEmergencyLead"] for p in (proposals or [])):
            raise ValueError("Ngày này đã có bác sĩ khác phụ trách cấp cứu.")
    if not structural_change(row, values):
        return
    query = db.select(Appointment).where(Appointment.veterinarianID == vet_id,
        Appointment.scheduledDate == day, Appointment.status.in_(LIVE))
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    appointments = db.session.scalars(query).all()
    for item in appointments:
        if (values["status"] != "AVAILABLE" or item.endTime is None
                or not any(values[a] <= item.startTime < item.endTime <= values[b]
                           for a, b in ((TIME_KEYS[0], TIME_KEYS[1]), (TIME_KEYS[2], TIME_KEYS[3])))
                or (item.appointmentType == "EMERGENCY" and not values["isEmergencyLead"])):
            raise ValueError(f"Thay đổi làm mất khả dụng lịch hẹn #{item.appointmentID}; cần điều phối trước.")
    open_visit = db.session.scalar(db.select(MedicalVisit.visitID).join(VisitVeterinarian,
        VisitVeterinarian.visitID == MedicalVisit.visitID).where(VisitVeterinarian.veterinarianID == vet_id,
        MedicalVisit.status == "DRAFT", MedicalVisit.visitDate <= day if day == today() else MedicalVisit.visitDate == day).limit(1))
    # A case from a preceding day may still be open; never infer that it has ended.
    open_diagnostic = db.session.scalar(db.select(DiagnosticOrder.diagnosticOrderID).where(
        DiagnosticOrder.performedByStaffID == vet.staffID, DiagnosticOrder.status == "PROCESSING").limit(1))
    if open_visit or (open_diagnostic and day == today()):
        raise ValueError("Bác sĩ có ca/chỉ định đang mở; chưa được thay đổi cấu trúc lịch hôm nay.")


def write_schedule(values, row):
    note_changed = (row.note if row else None) != values.get("note")
    before = {k: getattr(row, k) for k in (*TIME_KEYS, "workDate", "veterinarianID", "status", "isEmergencyLead")} if row else None
    if row is None:
        row = WorkingSchedule()
        db.session.add(row)
    for key, value in values.items():
        setattr(row, key, value)
    row.assignedByStaffID = g.manager_staff.staffID
    db.session.flush()
    after = {k: getattr(row, k) for k in (*TIME_KEYS, "workDate", "veterinarianID", "status", "isEmergencyLead")}
    after["noteChanged"] = note_changed
    record_event("CREATE" if before is None else "UPDATE", "WORKING_SCHEDULE", row.scheduleID,
        actor_role="CLINIC_MANAGER", before=before, after=after)
    return row


def save_schedule(form):
    values = schedule_data(form)
    lock_management()
    lock_booking_day(values["workDate"])
    lock_appointments([values])
    row = get_schedule(values["veterinarianID"], values["workDate"], True)
    verify_revision(row, form.get("revision"))
    validate_schedule(values, row, lock=True)
    row = write_schedule(values, row)
    db.session.commit()
    return row


def team_revision(team):
    rules = db.session.scalars(db.select(ScheduleTeamRule).where(ScheduleTeamRule.teamID == team.teamID)
                              .order_by(ScheduleTeamRule.ruleID)).all()
    return sha256(json.dumps([snapshot(team), [snapshot(r) for r in rules]], sort_keys=True).encode()).hexdigest()


def verify_team(team, token):
    try:
        if serializer().loads(token, max_age=3600) != ["team", team.teamID, team_revision(team)]:
            raise ValueError
    except (BadSignature, SignatureExpired, ValueError, TypeError):
        abort(409, description="Nhóm vừa thay đổi hoặc phiên sửa hết hạn. Tải lại trang.")


def team_token(team):
    return serializer().dumps(["team", team.teamID, team_revision(team)])


def get_team(team_id):
    team = db.session.get(ScheduleTeam, team_id)
    if team is None:
        abort(404)
    return team


def save_team(form, team_id=None):
    lock_management()
    team = get_team(team_id) if team_id else None
    if team:
        verify_team(team, form.get("revision"))
    name = form.get("name", "").strip()
    note = form.get("note", "").strip()
    anchor = parse_day(form.get("anchorMonday"))
    if not name or len(name) > 150 or len(note) > 2000 or anchor.weekday() != 0:
        raise ValueError("Tên nhóm 1–150 ký tự, ghi chú tối đa 2000; mốc luân phiên phải là thứ Hai.")
    if db.session.scalar(db.select(ScheduleTeam.teamID).where(db.func.lower(ScheduleTeam.name) == name.lower(),
        ScheduleTeam.teamID != (team_id or 0))):
        raise ValueError("Tên nhóm đã tồn tại.")
    values = times(form)
    keys = ("name", "isActive", "anchorMonday", *TIME_KEYS)
    before = {k: getattr(team, k) for k in keys} if team else None
    note_changed = (team.note if team else None) != (note or None)
    if team is None:
        team = ScheduleTeam()
        db.session.add(team)
    for key, value in values.items():
        setattr(team, key, value)
    team.name, team.note, team.anchorMonday = name, note or None, anchor
    team.isActive = form.get("isActive") == "1"
    db.session.flush()
    after = {k: getattr(team, k) for k in keys}
    after["noteChanged"] = note_changed
    record_event("UPDATE" if before else "CREATE", "SCHEDULE_TEAM", team.teamID, actor_role="CLINIC_MANAGER",
                 before=before, after=after)
    db.session.commit()
    return team


def change_rule(team_id, form, rule_id=None):
    lock_management()
    team = get_team(team_id)
    verify_team(team, form.get("revision"))
    if rule_id:
        rule = db.session.get(ScheduleTeamRule, rule_id)
        if rule is None or rule.teamID != team_id:
            abort(404)
        data = {k: getattr(rule, k) for k in ("teamID", "veterinarianID", "weekday", "weekParity", "isEmergencyLead")}
        record_event("CANCEL", "SCHEDULE_TEAM_RULE", rule.ruleID, actor_role="CLINIC_MANAGER", before=data)
        db.session.delete(rule)
    else:
        vet_id = positive_id(form.get("veterinarianID"))
        active_doctor(vet_id)
        try:
            parity, weekday = int(form.get("weekParity", "")), int(form.get("weekday", ""))
            if parity not in (0, 1) or weekday not in range(7):
                raise ValueError
        except (ValueError, TypeError):
            raise ValueError("Chọn tuần A/B và ngày trong tuần hợp lệ.")
        lead = form.get("isEmergencyLead") == "1"
        if lead and db.session.scalar(db.select(ScheduleTeamRule.ruleID).where(ScheduleTeamRule.teamID == team_id,
            ScheduleTeamRule.weekParity == parity, ScheduleTeamRule.weekday == weekday, ScheduleTeamRule.isEmergencyLead.is_(True))):
            raise ValueError("Mỗi ngày trong tuần A/B chỉ có một người phụ trách cấp cứu trong nhóm.")
        rule = ScheduleTeamRule(teamID=team_id, veterinarianID=vet_id, weekParity=parity, weekday=weekday, isEmergencyLead=lead)
        db.session.add(rule)
        db.session.flush()
        data = {k: getattr(rule, k) for k in ("teamID", "veterinarianID", "weekday", "weekParity", "isEmergencyLead")}
        record_event("CREATE", "SCHEDULE_TEAM_RULE", rule.ruleID, actor_role="CLINIC_MANAGER", after=data)
    db.session.commit()


def pack(values):
    return {k: v.isoformat() if isinstance(v, (date, time)) else v for k, v in values.items()}


def unpack(values):
    return schedule_data({**values, "isEmergencyLead": "1" if values["isEmergencyLead"] else "0"})


def make_preview(form):
    """No schedule mutation here. Signed rows are revalidated on confirm."""
    mode = form.get("mode")
    target = parse_day(form.get("targetWeek"))
    if target.weekday() != 0:
        raise ValueError("Tuần đích phải bắt đầu vào thứ Hai.")
    proposals, meta = [], {"mode": mode}
    if mode == "COPY":
        source = parse_day(form.get("sourceWeek"))
        if source.weekday() != 0 or source == target:
            raise ValueError("Tuần nguồn phải bắt đầu thứ Hai và khác tuần đích.")
        rows = db.session.scalars(db.select(WorkingSchedule).where(WorkingSchedule.workDate >= source,
            WorkingSchedule.workDate < source + timedelta(days=7)).order_by(WorkingSchedule.workDate, WorkingSchedule.veterinarianID)).all()
        meta["sources"] = [[row.veterinarianID, row.workDate.isoformat(), digest(row)] for row in rows]
        for row in rows:
            proposals.append({**{k: getattr(row, k) for k in (*TIME_KEYS, "veterinarianID", "status", "isEmergencyLead", "note")},
                              "workDate": target + (row.workDate - source)})
    elif mode == "TEAM":
        team = get_team(positive_id(form.get("teamID")))
        if not team.isActive:
            raise ValueError("Nhóm đã ngừng hoạt động.")
        try:
            weeks = int(form.get("weeks", "1"))
            if not 1 <= weeks <= 4:
                raise ValueError
        except (ValueError, TypeError):
            raise ValueError("Chỉ tạo từ 1 đến 4 tuần mỗi lần.")
        meta.update(teamID=team.teamID, teamRevision=team_revision(team))
        rules = db.session.scalars(db.select(ScheduleTeamRule).where(ScheduleTeamRule.teamID == team.teamID)
                                   .order_by(ScheduleTeamRule.weekParity, ScheduleTeamRule.weekday, ScheduleTeamRule.veterinarianID)).all()
        for n in range(weeks * 7):
            day = target + timedelta(days=n)
            parity = ((day - team.anchorMonday).days // 7) % 2
            for rule in rules:
                if rule.weekParity == parity and rule.weekday == day.weekday():
                    proposals.append({**{k: getattr(team, k) for k in TIME_KEYS}, "veterinarianID": rule.veterinarianID,
                                      "workDate": day, "status": "AVAILABLE", "isEmergencyLead": rule.isEmergencyLead, "note": None})
    else:
        raise ValueError("Nguồn tạo lịch không hợp lệ.")
    if not proposals:
        raise ValueError("Nguồn không có lịch/quy tắc phù hợp để tạo.")
    if len(proposals) > 500:
        raise ValueError("Quá 500 ô lịch. Hãy chia nhỏ lần tạo.")
    replace = form.get("replace") == "1"
    rows, candidates = [], []
    for proposal in proposals:
        row = get_schedule(proposal["veterinarianID"], proposal["workDate"])
        item = dict(values=pack(proposal), expected=digest(row), state="SKIP" if row and not replace else "WRITE", error="")
        rows.append(item)
        if item["state"] == "WRITE":
            candidates.append(proposal)
    for item in rows:
        if item["state"] == "SKIP":
            continue
        try:
            values = unpack(item["values"])
            validate_schedule(values, get_schedule(values["veterinarianID"], values["workDate"]), candidates)
        except ValueError as error:
            item["state"], item["error"] = "BLOCKED", str(error)
    payload = {"rows": rows, "meta": meta}
    return payload, serializer().dumps(payload)


def apply_preview(token):
    try:
        payload = serializer().loads(token, max_age=900)
    except (BadSignature, SignatureExpired, TypeError):
        abort(409, description="Preview hết hạn hoặc không hợp lệ. Tạo preview mới.")
    rows, meta = payload["rows"], payload["meta"]
    if any(r["state"] == "BLOCKED" for r in rows) or not any(r["state"] == "WRITE" for r in rows):
        raise ValueError("Preview còn xung đột hoặc không có lịch mới. Điều chỉnh rồi xem trước lại.")
    lock_management()
    for vet_id, raw_day, expected in meta.get("sources", []):
        if digest(get_schedule(vet_id, parse_day(raw_day))) != expected:
            abort(409, description="Lịch nguồn đã đổi sau preview. Xem trước lại.")
    if meta["mode"] == "TEAM" and team_revision(get_team(meta["teamID"])) != meta["teamRevision"]:
        abort(409, description="Nhóm đã đổi sau preview. Xem trước lại.")
    proposals = [unpack(r["values"]) for r in rows if r["state"] == "WRITE"]
    for day in sorted({p["workDate"] for p in proposals}):
        lock_booking_day(day)
    lock_appointments(proposals)
    current = []
    for item, values in zip((r for r in rows if r["state"] == "WRITE"), proposals):
        row = get_schedule(values["veterinarianID"], values["workDate"], True)
        if digest(row) != item["expected"]:
            abort(409, description="Lịch đích đã đổi sau preview. Xem trước lại; chưa ghi lịch nào.")
        validate_schedule(values, row, proposals, lock=True)
        current.append(row)
    for values, row in zip(proposals, current):
        write_schedule(values, row)
    db.session.commit()
    return len(proposals)


def approved_leave_windows(staff_ids, first, last):
    """Bulk equivalent of staff_on_leave, including its conservative legacy fallback."""
    from app.booking.leave_policy import aware
    if not staff_ids:
        return {}
    start = datetime.combine(first, time.min, LOCAL_TZ).astimezone(timezone.utc)
    end = datetime.combine(last + timedelta(days=1), time.min, LOCAL_TZ).astimezone(timezone.utc)
    query = db.select(StaffLeave.staffID, StaffLeave.startAt, StaffLeave.endAt, StaffLeave.policyVersion,
        StaffLeaveDay.startAt, StaffLeaveDay.endAt).outerjoin(StaffLeaveDay, StaffLeaveDay.leaveID == StaffLeave.leaveID)
    query = query.where(StaffLeave.staffID.in_(set(staff_ids)), StaffLeave.status == 'APPROVED',
        db.or_(db.and_(StaffLeave.startAt < end, StaffLeave.endAt > start),
               db.and_(StaffLeaveDay.startAt < end, StaffLeaveDay.endAt > start)))
    windows = {}
    for staff_id, parent_start, parent_end, policy, saved_start, saved_end in db.session.execute(query):
        spans = windows.setdefault(staff_id, set())
        if saved_start is not None:
            spans.add((aware(saved_start), aware(saved_end)))
        if policy == 0 or saved_start is None:
            spans.add((aware(parent_start), aware(parent_end)))
    return windows


def leave_overlaps_windows(staff_id, day, values, windows):
    for start_key, end_key in ((TIME_KEYS[0], TIME_KEYS[1]), (TIME_KEYS[2], TIME_KEYS[3])):
        start = datetime.combine(day, values[start_key], LOCAL_TZ).astimezone(timezone.utc)
        end = datetime.combine(day, values[end_key], LOCAL_TZ).astimezone(timezone.utc)
        if any(a < end and b > start for a, b in windows.get(staff_id, ())):
            return True
    return False


def coverage(days, schedules):
    """Advisory only: no invented staffing minimum and no promise of free slots."""
    from app.service_catalog import eligible_doctor_ids
    if not days:
        return []
    services = db.session.scalars(db.select(Service).join(ServiceCategory, ServiceCategory.categoryID == Service.categoryID)
        .where(Service.status == "ACTIVE", ServiceCategory.isActive.is_(True), Service.requiresVeterinarian.is_(True))).all()
    eligible = {item.serviceID: set(db.session.scalars(eligible_doctor_ids(item.serviceID))) for item in services}
    identities = dict(db.session.execute(db.select(Veterinarian.veterinarianID, ClinicStaff.staffID)
        .join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID).join(User, User.userID == ClinicStaff.userID)
        .where(Veterinarian.status == 'ACTIVE', ClinicStaff.status == 'ACTIVE', ClinicStaff.staffType == 'VETERINARIAN',
               User.status == 'ACTIVE', User.roles.any(db.and_(Role.roleCode == 'VETERINARIAN', Role.isActive.is_(True))))).all())
    windows = approved_leave_windows(list(identities.values()), min(days), max(days))
    warnings = []
    for day in days:
        ready = [s for s in schedules if s.workDate == day and s.status == "AVAILABLE"
                 and s.veterinarianID in identities
                 and not leave_overlaps_windows(identities[s.veterinarianID], day,
                     {k: getattr(s, k) for k in TIME_KEYS}, windows)]
        if not any(s.isEmergencyLead for s in ready):
            warnings.append((day, "Chưa có bác sĩ phụ trách cấp cứu khả dụng."))
        for item in services:
            if not any(s.veterinarianID in eligible[item.serviceID] for s in ready):
                warnings.append((day, f"Chưa có bác sĩ được xếp lịch đủ năng lực: {item.name}."))
    return warnings
