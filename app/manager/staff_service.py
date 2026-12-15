"""Employee business profiles only: never creates users or changes auth roles."""
import hashlib
import json
from datetime import date, datetime
from zoneinfo import ZoneInfo

from flask import abort, current_app, g
from itsdangerous import BadSignature, URLSafeSerializer

from app.audit import record_event
from app.booking.scheduling import lock_booking_day
from app.extensions import db
from app.manager.queries import audit_ready, table_ready
from app.models import (Appointment, ClinicStaff, MedicalVisit, Specialty, User,
                        Veterinarian, VeterinarianSpecialty, VisitVeterinarian, WorkingSchedule)


STAFF_TYPES = {"CLINIC_MANAGER": "Quản lý phòng khám", "RECEPTIONIST": "Lễ tân",
               "VETERINARIAN": "Bác sĩ thú y", "LAB_TECHNICIAN": "Kỹ thuật viên",
               "ASSISTANT": "Trợ lý", "OTHER": "Khác"}
# These are the employee login roles defined by the current five-role project.
CREATE_TYPES = {key: STAFF_TYPES[key] for key in ("CLINIC_MANAGER", "RECEPTIONIST", "VETERINARIAN")}
LIVE_STATUSES = ("PENDING", "CONFIRMED", "CHECKED_IN", "IN_PROGRESS")


def today():
    return datetime.now(ZoneInfo("Asia/Ho_Chi_Minh")).date()


def lock_management():
    """Small-clinic writes serialize before taking day/row locks; no effect on GET."""
    if db.session.get_bind().dialect.name == "postgresql":
        db.session.execute(db.text("SELECT pg_advisory_xact_lock(:namespace, :key)"),
                           {"namespace": 22093, "key": 2})


def require_schema(write=False):
    for model in (Veterinarian, Specialty, VeterinarianSpecialty):
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            abort(503, description="Thiếu cấu trúc nhân sự/chuyên môn. Kiểm tra database/schema/07_clinic.sql.")
    if write and not audit_ready():
        abort(503, description="Chưa có nhật ký dùng chung. Chạy database/migrations/QLPK_02_shared_audit.sql trước khi ghi hồ sơ.")


def profile(staff_id, lock=False):
    vet_query = db.select(Veterinarian).where(Veterinarian.staffID == staff_id)
    if lock:
        vet_query = vet_query.with_for_update(of=Veterinarian).execution_options(populate_existing=True)
    vet = db.session.scalar(vet_query)
    query = db.select(ClinicStaff).where(ClinicStaff.staffID == staff_id)
    if lock:
        query = query.with_for_update(of=ClinicStaff).execution_options(populate_existing=True)
    staff = db.session.scalar(query)
    if staff is None:
        abort(404)
    return staff, vet


def revision(kind, row):
    data = {c.name: str(getattr(row, c.name)) for c in row.__table__.columns}
    if isinstance(row, ClinicStaff):
        vet = db.session.scalar(db.select(Veterinarian).where(Veterinarian.staffID == row.staffID))
        data["vet"] = None if vet is None else {c.name: str(getattr(vet, c.name)) for c in vet.__table__.columns}
    if isinstance(row, Veterinarian):
        data["specialties"] = [(r.specialtyID, r.isPrimary) for r in db.session.scalars(
            db.select(VeterinarianSpecialty).where(VeterinarianSpecialty.veterinarianID == row.veterinarianID)
            .order_by(VeterinarianSpecialty.specialtyID))]
    digest = hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()
    return URLSafeSerializer(current_app.secret_key, salt="manager-staff").dumps([kind, digest])


def check_revision(kind, row, token):
    serializer = URLSafeSerializer(current_app.secret_key, salt="manager-staff")
    try:
        if serializer.loads(token) != serializer.loads(revision(kind, row)):
            raise ValueError
    except (BadSignature, ValueError, TypeError):
        abort(409, description="Hồ sơ vừa thay đổi hoặc phiên sửa không hợp lệ. Tải lại trang trước khi sửa tiếp.")


def active_role(user, role_code):
    if user is None or user.status != "ACTIVE" or not user.has_role(role_code):
        raise ValueError("Tài khoản phải ACTIVE và có role phù hợp do admin cấp.")


def validate_profile(form, creating=False):
    data = {}
    code = form.get("staffCode", "").strip()
    if not code or len(code) > 30 or not code.isascii() or not all(c.isalnum() or c in "_-" for c in code):
        raise ValueError("Mã nhân viên gồm 1–30 chữ/số, dấu _ hoặc -, không bắt buộc dấu gạch.")
    data["staffCode"] = code
    raw_date = form.get("hireDate", "").strip()
    try:
        data["hireDate"] = date.fromisoformat(raw_date) if raw_date else None
    except ValueError:
        raise ValueError("Ngày vào làm không hợp lệ.")
    for key, limit, label in (("note", 2000, "Ghi chú"), ("licenseNumber", 100, "Số giấy phép"),
                              ("bio", 2000, "Giới thiệu"), ("consultationNote", 2000, "Ghi chú tư vấn")):
        text = form.get(key, "").strip()
        if len(text) > limit:
            raise ValueError(f"{label} không được quá {limit} ký tự.")
        data[key] = text or None
    raw_years = form.get("yearsExperience", "").strip()
    try:
        data["yearsExperience"] = int(raw_years) if raw_years else None
        if data["yearsExperience"] is not None and not 0 <= data["yearsExperience"] <= 2147483647:
            raise ValueError
    except ValueError:
        raise ValueError("Số năm kinh nghiệm phải là số nguyên không âm.")
    if creating:
        try:
            data["userID"] = int(form.get("userID", ""))
            if not 0 < data["userID"] <= 9223372036854775807:
                raise ValueError
        except ValueError:
            raise ValueError("Chọn tài khoản nhân viên hợp lệ do admin tạo.")
        data["staffType"] = form.get("staffType", "")
        if data["staffType"] not in CREATE_TYPES:
            raise ValueError("Chọn loại nhân viên có role nghiệp vụ hiện tại của hệ thống.")
    return data


def _audit(action, kind, object_id, before=None, after=None, reason=None):
    return record_event(action, kind, object_id, actor_role="CLINIC_MANAGER", before=before, after=after, reason=reason)


def _staff_snapshot(staff):
    return {key: getattr(staff, key) for key in ("staffCode", "staffType", "hireDate", "status")}


def _vet_snapshot(vet):
    return {key: getattr(vet, key) for key in ("licenseNumber", "yearsExperience", "status")}


def save_profile(form, staff_id=None):
    require_schema(write=True)
    lock_management()
    data = validate_profile(form, creating=staff_id is None)
    if staff_id is None:
        user = db.session.scalar(db.select(User).where(User.userID == data["userID"])
                                 .with_for_update(of=User).execution_options(populate_existing=True))
        active_role(user, data["staffType"])
        if db.session.scalar(db.select(ClinicStaff.staffID).where(ClinicStaff.userID == user.userID)):
            raise ValueError("Tài khoản này đã có hồ sơ nhân viên.")
        staff = ClinicStaff(userID=user.userID, staffType=data["staffType"], staffCode=data["staffCode"], status="ACTIVE")
        db.session.add(staff)
        vet, before = None, None
    else:
        staff, vet = profile(staff_id, lock=True)
        check_revision("staff", staff, form.get("revision", ""))
        if form.get("staffType", staff.staffType) != staff.staffType:
            raise ValueError("Không đổi loại nhân viên trên hồ sơ đã liên kết. Nhờ admin phối hợp nếu đổi vai trò.")
        before = _staff_snapshot(staff)
    with db.session.no_autoflush:
        duplicate = db.session.scalar(db.select(ClinicStaff.staffID).where(
            ClinicStaff.staffCode == data["staffCode"], ClinicStaff.staffID != (staff.staffID or -1)))
    if duplicate:
        raise ValueError("Mã nhân viên đã được sử dụng.")
    note_changed = staff.note != data["note"]
    for key in ("staffCode", "hireDate", "note"):
        setattr(staff, key, data[key])
    db.session.flush()
    after = _staff_snapshot(staff)
    after["noteChanged"] = note_changed
    _audit("CREATE" if before is None else "UPDATE", "CLINIC_STAFF", staff.staffID, before, after)
    if vet is not None or staff.staffType == "VETERINARIAN":
        if vet is None:
            user = db.session.get(User, staff.userID)
            active_role(user, "VETERINARIAN")
            vet = Veterinarian(staffID=staff.staffID, status=staff.status)
            db.session.add(vet)
            vet_before = None
        else:
            vet_before = _vet_snapshot(vet)
        flags = {"bioChanged": vet.bio != data["bio"], "consultationNoteChanged": vet.consultationNote != data["consultationNote"]}
        for key in ("licenseNumber", "yearsExperience", "bio", "consultationNote"):
            setattr(vet, key, data[key])
        db.session.flush()
        _audit("CREATE" if vet_before is None else "UPDATE", "VETERINARIAN", vet.veterinarianID,
               vet_before, {**_vet_snapshot(vet), **flags})
    db.session.commit()
    return staff.staffID


def impact(vet_ids):
    """Administrative preview only; never returns clinical content."""
    if not vet_ids:
        return {"appointments": [], "visits": [], "schedules": []}
    for model in (Appointment, MedicalVisit, VisitVeterinarian, WorkingSchedule):
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            script = "database/schema/06_booking.sql / database/migrations/09_booking_workflow.sql" if model is Appointment else (
                "database/schema/07_clinic.sql" if model is WorkingSchedule else "database/schema/10_medical_visits.sql")
            abort(503, description=f"Thiếu nguồn kiểm tra tác động lịch/ca khám. Kiểm tra {script}; chưa thể thay đổi năng lực an toàn.")
    appointments = db.session.execute(db.select(Appointment.appointmentCode, Appointment.scheduledDate, Appointment.status)
        .where(Appointment.veterinarianID.in_(vet_ids), Appointment.status.in_(LIVE_STATUSES),
               db.or_(Appointment.scheduledDate >= today(), Appointment.status.in_(("CHECKED_IN", "IN_PROGRESS"))))
        .order_by(Appointment.scheduledDate, Appointment.appointmentID)).all()
    visits = db.session.execute(db.select(MedicalVisit.visitCode, MedicalVisit.visitDate)
        .where(MedicalVisit.status == "DRAFT", db.or_(
            MedicalVisit.visitID.in_(db.select(VisitVeterinarian.visitID).where(VisitVeterinarian.veterinarianID.in_(vet_ids))),
            MedicalVisit.appointmentID.in_(db.select(Appointment.appointmentID).where(Appointment.veterinarianID.in_(vet_ids)))))
        .order_by(MedicalVisit.visitID)).all()
    schedules = db.session.scalars(db.select(WorkingSchedule.workDate).where(
        WorkingSchedule.veterinarianID.in_(vet_ids), WorkingSchedule.workDate >= today(), WorkingSchedule.status == "AVAILABLE")
        .distinct().order_by(WorkingSchedule.workDate)).all()
    return {"appointments": appointments, "visits": visits, "schedules": schedules}


def lock_days(vet_ids):
    preview = impact(vet_ids)
    days = {today(), *preview["schedules"], *(row.scheduledDate for row in preview["appointments"])}
    for day in sorted(days):
        lock_booking_day(day)


def reject_impact(vet_ids, schedules=False):
    found = impact(vet_ids)
    if found["appointments"] or found["visits"] or (schedules and found["schedules"]):
        raise ValueError("Chưa thể thay đổi: còn lịch hẹn hiệu lực, ca đang mở hoặc lịch làm AVAILABLE bị ảnh hưởng. "
                         "Cần phối hợp điều phối/lịch làm trước; hệ thống không tự đổi hay hủy lịch.")


def set_status(staff_id, status, token, reason, veterinarian_only=False):
    require_schema(write=True)
    lock_management()
    if status not in ("ACTIVE", "INACTIVE") or not reason.strip() or len(reason) > 500:
        raise ValueError("Chọn trạng thái hợp lệ và nhập lý do 1–500 ký tự.")
    staff, vet = profile(staff_id)
    if staff.staffID == g.manager_staff.staffID and status == "INACTIVE":
        raise ValueError("Không được tự ngừng hoạt động hồ sơ quản lý đang sử dụng.")
    ids = [vet.veterinarianID] if vet else []
    lock_days(ids)
    staff, vet = profile(staff_id, lock=True)
    check_revision("staff", staff, token)
    target = vet if veterinarian_only else staff
    if target is None:
        abort(404)
    if target.status == status:
        db.session.rollback()
        return staff.staffID
    if status == "INACTIVE":
        reject_impact(ids, schedules=True)
    else:
        user = db.session.scalar(db.select(User).where(User.userID == staff.userID)
                                 .with_for_update(of=User).execution_options(populate_existing=True))
        active_role(user, "VETERINARIAN" if veterinarian_only else staff.staffType)
        if veterinarian_only and staff.status != "ACTIVE":
            raise ValueError("Cần kích hoạt hồ sơ nhân viên trước hồ sơ bác sĩ.")
    before = {"status": target.status}
    target.status = status
    _audit("STATUS_CHANGE", "VETERINARIAN" if veterinarian_only else "CLINIC_STAFF",
           vet.veterinarianID if veterinarian_only else staff.staffID, before, {"status": status}, reason)
    db.session.commit()
    return staff.staffID


def save_specialty(form, specialty_id=None):
    require_schema(write=True)
    lock_management()
    name, description = form.get("name", "").strip(), form.get("description", "").strip()
    if not name or len(name) > 150 or len(description) > 2000:
        raise ValueError("Tên chuyên môn cần 1–150 ký tự, mô tả tối đa 2.000 ký tự.")
    row = db.session.get(Specialty, specialty_id) if specialty_id else Specialty(isActive=True)
    if row is None:
        abort(404)
    if specialty_id:
        row = db.session.scalar(db.select(Specialty).where(Specialty.specialtyID == specialty_id)
                                .with_for_update().execution_options(populate_existing=True))
        check_revision("specialty", row, form.get("revision", ""))
    duplicate = db.session.scalar(db.select(Specialty.specialtyID).where(
        db.func.lower(Specialty.name) == name.lower(), Specialty.specialtyID != (specialty_id or -1)))
    if duplicate:
        raise ValueError("Tên chuyên môn đã tồn tại.")
    before = {"name": row.name, "isActive": row.isActive} if specialty_id else None
    changed = row.description != (description or None)
    row.name, row.description = name, description or None
    db.session.add(row)
    db.session.flush()
    _audit("UPDATE" if specialty_id else "CREATE", "SPECIALTY", row.specialtyID, before,
           {"name": name, "isActive": row.isActive, "descriptionChanged": changed})
    db.session.commit()
    return row.specialtyID


def set_specialty_status(specialty_id, status, token, reason):
    require_schema(write=True)
    lock_management()
    if status not in ("ACTIVE", "INACTIVE") or not reason.strip() or len(reason) > 500:
        raise ValueError("Chọn trạng thái và nhập lý do 1–500 ký tự.")
    ids = list(db.session.scalars(db.select(VeterinarianSpecialty.veterinarianID).where(
        VeterinarianSpecialty.specialtyID == specialty_id).order_by(VeterinarianSpecialty.veterinarianID)))
    lock_days(ids)
    # Serialize with membership changes, which take the veterinarian lock first.
    list(db.session.scalars(db.select(Veterinarian).where(Veterinarian.veterinarianID.in_(ids))
                           .order_by(Veterinarian.veterinarianID).with_for_update(of=Veterinarian)))
    row = db.session.scalar(db.select(Specialty).where(Specialty.specialtyID == specialty_id)
                            .with_for_update(of=Specialty).execution_options(populate_existing=True))
    if row is None:
        abort(404)
    check_revision("specialty", row, token)
    current_ids = list(db.session.scalars(db.select(VeterinarianSpecialty.veterinarianID).where(
        VeterinarianSpecialty.specialtyID == specialty_id).order_by(VeterinarianSpecialty.veterinarianID)))
    if ids != current_ids:
        abort(409, description="Phân công chuyên môn vừa thay đổi. Tải lại trang trước khi tiếp tục.")
    if status == "INACTIVE":
        reject_impact(ids)
    before = {"isActive": row.isActive}
    row.isActive = status == "ACTIVE"
    _audit("STATUS_CHANGE", "SPECIALTY", specialty_id, before, {"isActive": row.isActive}, reason)
    db.session.commit()


def save_assignments(staff_id, form):
    require_schema(write=True)
    lock_management()
    staff, vet = profile(staff_id)
    if vet is None:
        abort(404)
    lock_days([vet.veterinarianID])
    staff, vet = profile(staff_id, lock=True)
    check_revision("vet", vet, form.get("revision", ""))
    try:
        selected = {int(value) for value in form.getlist("specialtyIDs")}
        primary = int(form.get("primarySpecialtyID", "")) if selected else None
        if any(not 0 < value <= 9223372036854775807 for value in selected) or (selected and primary not in selected):
            raise ValueError
    except ValueError:
        raise ValueError("Chọn chuyên môn hợp lệ và một chuyên môn chính trong danh sách đã chọn.")
    old = {r.specialtyID: r.isPrimary for r in db.session.scalars(db.select(VeterinarianSpecialty).where(
        VeterinarianSpecialty.veterinarianID == vet.veterinarianID))}
    for specialty_id in sorted(selected | set(old)):
        specialty = db.session.scalar(db.select(Specialty).where(Specialty.specialtyID == specialty_id)
                                       .with_for_update(of=Specialty).execution_options(populate_existing=True))
        if specialty_id in selected and (specialty is None or (not specialty.isActive and specialty_id not in old)):
            raise ValueError("Chỉ được gán mới chuyên môn đang hoạt động.")
        if specialty_id == primary and not specialty.isActive and not old.get(specialty_id, False):
            raise ValueError("Không chọn chuyên môn đã ngừng hoạt động làm chuyên môn chính mới.")
    if set(old) - selected:
        reject_impact([vet.veterinarianID])
    # Clear primary flags before setting the new primary (partial unique index).
    db.session.execute(db.update(VeterinarianSpecialty).where(
        VeterinarianSpecialty.veterinarianID == vet.veterinarianID).values(isPrimary=False))
    db.session.flush()
    for specialty_id in sorted(set(old) | selected):
        link = db.session.get(VeterinarianSpecialty, (vet.veterinarianID, specialty_id), populate_existing=True)
        if specialty_id not in selected:
            db.session.delete(link)
        elif link is None:
            db.session.add(VeterinarianSpecialty(veterinarianID=vet.veterinarianID,
                                               specialtyID=specialty_id, isPrimary=specialty_id == primary))
        else:
            link.isPrimary = specialty_id == primary
        before = {"specialtyID": specialty_id, "isAssigned": specialty_id in old, "isPrimary": old.get(specialty_id, False)}
        after = {"specialtyID": specialty_id, "isAssigned": specialty_id in selected, "isPrimary": specialty_id == primary}
        if before != after:
            _audit("ASSIGN", "VETERINARIAN_SPECIALTY", vet.veterinarianID, before, after)
    db.session.commit()
