"""Catalog, doctor capability and versioned price transactions for managers."""
import hashlib
import json
from datetime import datetime
from zoneinfo import ZoneInfo

from flask import abort, current_app, g
from flask_login import current_user
from itsdangerous import BadSignature, URLSafeSerializer

from app import pricing
from app.audit import record_event
from app.booking.scheduling import lock_booking_day
from app.extensions import db
from app.manager.queries import audit_ready, table_ready
from app.manager.staff_service import lock_management, today
from app.models import (Appointment, DiagnosticOrder, MedicalVisit, PerformedService, Service,
    ServiceCategory, ServicePrice, ServiceSpecialty, Specialty, Veterinarian, VeterinarianService, WorkingSchedule)
from app.service_catalog import eligible_doctor_ids


def require_schema(write=False):
    for model in (Service, ServiceCategory, ServiceSpecialty, VeterinarianService, Specialty):
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            abort(503, description="Thiếu cấu trúc dịch vụ. Kiểm tra database/schema/07_clinic.sql.")
    if not pricing.enabled():
        abort(503, description="Quản lý bảng giá cần SERVICE_PRICING_ENABLED=true và database/migrations/QLPK_05_service_pricing.sql.")
    pricing.require_prices(snapshots=True)
    if write and not audit_ready():
        abort(503, description="Cần chạy database/migrations/QLPK_02_shared_audit.sql trước khi ghi nghiệp vụ.")


def event(action, kind, row_id, before=None, after=None, reason=None):
    record_event(action, kind, row_id, actor_role="CLINIC_MANAGER", before=before, after=after, reason=reason)


def get_service(service_id, lock=False):
    query = db.select(Service).where(Service.serviceID == service_id)
    if lock:
        query = query.with_for_update(of=Service).execution_options(populate_existing=True)
    row = db.session.scalar(query)
    if row is None:
        abort(404)
    return row


def revision(row):
    values = {c.name: str(getattr(row, c.name)) for c in row.__table__.columns}
    if isinstance(row, Service):
        values["specialties"] = list(db.session.scalars(db.select(ServiceSpecialty.specialtyID)
            .where(ServiceSpecialty.serviceID == row.serviceID).order_by(ServiceSpecialty.specialtyID)))
        for key, model, order in (("prices", ServicePrice, ServicePrice.servicePriceID),
                                  ("doctors", VeterinarianService, VeterinarianService.veterinarianID)):
            values[key] = [{c.name: str(getattr(item, c.name)) for c in model.__table__.columns}
                for item in db.session.scalars(db.select(model).where(model.serviceID == row.serviceID).order_by(order))]
    digest = hashlib.sha256(json.dumps(values, sort_keys=True).encode()).hexdigest()
    return URLSafeSerializer(current_app.secret_key, salt="manager-catalog").dumps(digest)


def check_revision(row, token):
    serializer = URLSafeSerializer(current_app.secret_key, salt="manager-catalog")
    try:
        if serializer.loads(token) != serializer.loads(revision(row)):
            raise ValueError
    except (BadSignature, ValueError, TypeError):
        abort(409, description="Dịch vụ/bảng giá vừa thay đổi. Hãy tải lại trước khi lưu.")


def service_impact(service_ids, vet_id=None):
    if not service_ids:
        return {"appointments": [], "diagnostics": [], "visits": []}
    for model in (Appointment, DiagnosticOrder, MedicalVisit):
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            abort(503, description="Thiếu nguồn kiểm tra tác động. Kiểm tra SQL 06/09, 10 và 11 trước khi đổi cấu hình.")
    appointments_query = db.select(Appointment.appointmentCode, Appointment.scheduledDate, Appointment.status)
    appointments_query = appointments_query.where(Appointment.serviceID.in_(service_ids),
        Appointment.status.in_(("PENDING","CONFIRMED","CHECKED_IN","IN_PROGRESS")),
        db.or_(Appointment.scheduledDate >= today(), Appointment.status.in_(("CHECKED_IN","IN_PROGRESS"))))
    diagnostic_query = db.select(DiagnosticOrder.diagnosticOrderID).where(
        DiagnosticOrder.serviceID.in_(service_ids), DiagnosticOrder.status.in_(("PENDING","PROCESSING")))
    visit_query = db.select(MedicalVisit.visitCode).join(Appointment,
        Appointment.appointmentID == MedicalVisit.appointmentID).where(
        Appointment.serviceID.in_(service_ids), MedicalVisit.status == "DRAFT")
    if vet_id is not None:
        appointments_query = appointments_query.where(Appointment.veterinarianID == vet_id)
        diagnostic_query = diagnostic_query.where(DiagnosticOrder.performedByStaffID.in_(
            db.select(Veterinarian.staffID).where(Veterinarian.veterinarianID == vet_id)))
        visit_query = visit_query.where(Appointment.veterinarianID == vet_id)
    appointments = db.session.execute(appointments_query.order_by(Appointment.scheduledDate)).all()
    diagnostics = list(db.session.scalars(diagnostic_query))
    visits = list(db.session.scalars(visit_query))
    return {"appointments": appointments, "diagnostics": diagnostics, "visits": visits}


def reject_impact(service_ids, vet_id=None):
    data = service_impact(service_ids, vet_id)
    if any(data.values()):
        raise ValueError("Còn lịch hẹn, ca đang mở hoặc chỉ định chờ/đang làm. Cần điều phối trước khi đổi cấu hình; không tự đổi lịch cũ.")


def lock_days():
    # Existing future work dates cover the dates on which reception can create bookings.
    for model in (Appointment, WorkingSchedule):
        if not table_ready(model.__table__, model.__table__.columns.keys()):
            abort(503, description="Thiếu bảng lịch để kiểm tra thay đổi dịch vụ an toàn.")
    days = set(db.session.scalars(db.select(WorkingSchedule.workDate).where(WorkingSchedule.workDate >= today())))
    days.update(db.session.scalars(db.select(Appointment.scheduledDate).where(
        Appointment.status.in_(("PENDING","CONFIRMED","CHECKED_IN","IN_PROGRESS")))))
    for day in sorted(days | {today()}):
        lock_booking_day(day)


def reason_from(form):
    value = form.get("reason", "").strip()
    if not value or len(value) > 500:
        raise ValueError("Nhập lý do 1–500 ký tự.")
    return value


def save_category(form, category_id=None):
    require_schema(write=True)
    lock_management()
    lock_days()
    name, description = form.get("name", "").strip(), form.get("description", "").strip()
    if not name or len(name) > 150 or len(description) > 2000:
        raise ValueError("Tên danh mục cần 1–150 ký tự, mô tả tối đa 2.000 ký tự.")
    active = form.get("isActive") == "1"
    row = db.session.scalar(db.select(ServiceCategory).where(ServiceCategory.categoryID == category_id)
        .with_for_update().execution_options(populate_existing=True)) if category_id else ServiceCategory(isActive=active)
    if row is None:
        abort(404)
    before = None
    reason = None
    if category_id:
        check_revision(row, form.get("revision", ""))
        before = {"name": row.name, "isActive": row.isActive}
        if row.isActive != active:
            reason = reason_from(form)
        if row.isActive and not active:
            ids = list(db.session.scalars(db.select(Service.serviceID).where(Service.categoryID == category_id)
                .order_by(Service.serviceID).with_for_update(of=Service)))
            reject_impact(ids)
    if db.session.scalar(db.select(ServiceCategory.categoryID).where(
        db.func.lower(ServiceCategory.name) == name.lower(), ServiceCategory.categoryID != (category_id or -1))):
        raise ValueError("Tên danh mục đã tồn tại.")
    changed = row.description != (description or None)
    row.name, row.description, row.isActive = name, description or None, active
    db.session.add(row)
    db.session.flush()
    event("UPDATE" if category_id else "CREATE", "SERVICE_CATEGORY", row.categoryID, before,
          {"name": name, "isActive": active, "descriptionChanged": changed}, reason)
    db.session.commit()
    return row.categoryID


def selected_ids(form):
    try:
        ids = {int(value) for value in form.getlist("specialtyIDs")}
        if any(not 0 < value <= 9223372036854775807 for value in ids):
            raise ValueError
    except ValueError:
        raise ValueError("Chuyên môn không hợp lệ.")
    if ids and set(db.session.scalars(db.select(Specialty.specialtyID).where(
            Specialty.specialtyID.in_(ids), Specialty.isActive.is_(True)))) != ids:
        raise ValueError("Chỉ chọn chuyên môn đang hoạt động.")
    return ids


def save_service(form, service_id=None):
    require_schema(write=True)
    lock_management()
    lock_days()
    row = get_service(service_id, lock=True) if service_id else None
    if row:
        check_revision(row, form.get("revision", ""))
    if not row and not current_user.has_permission("QLPK_PRICE_MANAGE"):
        abort(403, description="Tạo dịch vụ kèm giá đầu tiên cần thêm quyền QLPK_PRICE_MANAGE.")
    code, name, description = (form.get(key, "").strip() for key in ("serviceCode","name","description"))
    if not code or len(code) > 30 or not name or len(name) > 200 or len(description) > 2000:
        raise ValueError("Mã cần 1–30 ký tự, tên 1–200 ký tự và mô tả tối đa 2.000 ký tự.")
    try:
        duration, category_id = int(form.get("defaultDurationMinutes", "")), int(form.get("categoryID", ""))
        if not 0 < duration <= 2147483647 or duration % 15 or not 0 < category_id <= 9223372036854775807:
            raise ValueError
    except ValueError:
        raise ValueError("Chọn danh mục và thời lượng nguyên dương, bội số 15 phút.")
    category = db.session.get(ServiceCategory, category_id)
    if category is None or not category.isActive:
        raise ValueError("Danh mục phải đang hoạt động.")
    status = form.get("status", "ACTIVE")
    if status not in ("ACTIVE", "INACTIVE"):
        raise ValueError("Trạng thái dịch vụ không hợp lệ.")
    flags = {key: form.get(key) == "1" for key in ("requiresVeterinarian","isBookable","isEmergency")}
    ids = selected_ids(form)
    if flags["isBookable"] and (flags["isEmergency"] or not flags["requiresVeterinarian"] or not ids):
        raise ValueError("Đặt online cần bác sĩ, chuyên môn phù hợp và không phải dịch vụ cấp cứu.")
    if flags["isEmergency"] and not flags["requiresVeterinarian"]:
        raise ValueError("Dịch vụ tiếp nhận cấp cứu phải yêu cầu bác sĩ.")
    old_ids = set(db.session.scalars(db.select(ServiceSpecialty.specialtyID).where(
        ServiceSpecialty.serviceID == service_id))) if row else set()
    fields = {"categoryID": category_id, "serviceCode": code, "name": name, "description": description or None,
              "defaultDurationMinutes": duration, "status": status, **flags}
    snapshot_fields = ("categoryID","serviceCode","name","defaultDurationMinutes","status","requiresVeterinarian","isBookable","isEmergency")
    before = {key: getattr(row,key) for key in snapshot_fields} if row else None
    if row and (old_ids != ids or any(getattr(row,key) != fields[key] for key in
        ("categoryID","defaultDurationMinutes","status","requiresVeterinarian","isBookable","isEmergency"))):
        reason_from(form)
        reject_impact([row.serviceID])
    if row and status == "ACTIVE":
        pricing.price_at(row.serviceID, pricing.now())
    if db.session.scalar(db.select(Service.serviceID).where(Service.serviceCode == code,
                                                          Service.serviceID != (service_id or -1))):
        raise ValueError("Mã dịch vụ đã tồn tại.")
    if row is None:
        initial_price = pricing.money(form.get("initialPrice", ""))
        row = Service(**fields, price=initial_price)
        db.session.add(row)
    else:
        for key,value in fields.items():
            setattr(row,key,value)
    db.session.flush()
    for sid in sorted(old_ids - ids):
        db.session.delete(db.session.get(ServiceSpecialty, (row.serviceID,sid)))
    for sid in sorted(ids - old_ids):
        db.session.add(ServiceSpecialty(serviceID=row.serviceID,specialtyID=sid))
    event("UPDATE" if service_id else "CREATE", "SERVICE", row.serviceID, before,
          {key: getattr(row,key) for key in snapshot_fields})
    for sid in sorted(ids ^ old_ids):
        event("ASSIGN", "SERVICE_SPECIALTY", row.serviceID,
              {"specialtyID":sid,"isAssigned":sid in old_ids}, {"specialtyID":sid,"isAssigned":sid in ids})
    if service_id is None:
        price = ServicePrice(serviceID=row.serviceID,price=initial_price,effectiveFrom=pricing.now(),
            createdByStaffID=g.manager_staff.staffID,reason="Giá đầu tiên khi tạo dịch vụ")
        db.session.add(price)
        db.session.flush()
        event("CREATE","SERVICE_PRICE",price.servicePriceID,after={"serviceID":row.serviceID,"price":price.price,"effectiveFrom":price.effectiveFrom})
    db.session.commit()
    return row.serviceID


def save_capability(service_id, form):
    require_schema(write=True)
    lock_management()
    lock_days()
    row = get_service(service_id,lock=True)
    check_revision(row,form.get("revision",""))
    try:
        vet_id = int(form.get("veterinarianID",""))
        if not 0 < vet_id <= 9223372036854775807:
            raise ValueError
        raw_duration = form.get("customDurationMinutes","").strip()
        duration = int(raw_duration) if raw_duration else None
        if duration is not None and (not 0 < duration <= 2147483647 or duration % 15):
            raise ValueError
    except ValueError:
        raise ValueError("Chọn bác sĩ và thời lượng riêng hợp lệ, bội số 15 phút.")
    mode = form.get("mode","")
    if mode not in ("INHERIT","ENABLED","DISABLED") or db.session.get(Veterinarian,vet_id) is None:
        raise ValueError("Bác sĩ hoặc chế độ năng lực không hợp lệ.")
    if mode == "INHERIT" and duration is not None:
        raise ValueError("Kế thừa dùng thời lượng mặc định; chọn cấu hình riêng để đổi thời lượng.")
    if mode == "ENABLED" and db.session.scalar(eligible_doctor_ids(service_id,
            ignore_override=True,ignore_service_status=True).where(Veterinarian.veterinarianID == vet_id)) is None:
        raise ValueError("Bác sĩ phải hoạt động, có role và chuyên môn phù hợp; cấu hình không thể vượt điều kiện chuyên môn.")
    old = db.session.get(VeterinarianService,(vet_id,service_id))
    before = {"veterinarianID":vet_id,"mode":"INHERIT" if old is None else "ENABLED" if old.isActive else "DISABLED",
              "customDurationMinutes":old.customDurationMinutes if old else None}
    after = {"veterinarianID":vet_id,"mode":mode,"customDurationMinutes":duration if mode=="ENABLED" else None}
    if before != after:
        reject_impact([service_id], vet_id)
    if mode == "INHERIT":
        if old:
            db.session.delete(old)
    else:
        if old is None:
            old=VeterinarianService(veterinarianID=vet_id,serviceID=service_id)
            db.session.add(old)
        old.isActive,old.customDurationMinutes=mode=="ENABLED",after["customDurationMinutes"]
    event("UPDATE","VETERINARIAN_SERVICE",service_id,before,after,reason_from(form))
    db.session.commit()


def price_change(service_id,form,price_id=None,cancel=False):
    require_schema(write=True)
    lock_management()
    row=get_service(service_id,lock=True)
    check_revision(row,form.get("revision",""))
    reason=reason_from(form)
    at=pricing.now()  # after the parent lock
    timeline=list(db.session.scalars(db.select(ServicePrice).where(ServicePrice.serviceID==service_id,
        ServicePrice.isCancelled.is_(False)).order_by(ServicePrice.effectiveFrom).with_for_update()))
    if price_id is not None:
        target=next((p for p in timeline if p.servicePriceID==price_id),None)
        if target is None:
            abort(404)
        if pricing.aware(target.effectiveFrom)<=at or db.session.scalar(db.select(PerformedService.performedServiceID)
                .where(PerformedService.servicePriceID==price_id).limit(1)):
            raise ValueError("Chỉ sửa/hủy mức giá tương lai chưa được tham chiếu; không đổi giá đã hiệu lực.")
        before={"serviceID":service_id,"price":target.price,"effectiveFrom":target.effectiveFrom,"effectiveTo":target.effectiveTo,"isCancelled":False}
        if cancel:
            preceding=next((p for p in timeline if p.effectiveTo is not None and pricing.aware(p.effectiveTo)==pricing.aware(target.effectiveFrom)),None)
            if preceding is None:
                raise ValueError("Không hủy giá đầu tiên vì sẽ tạo khoảng trống.")
            target.isCancelled=True
            db.session.flush()  # remove its range before extending the previous price
            preceding.effectiveTo=target.effectiveTo
        else:
            target.price=pricing.money(form.get("price",""))
        target.reason=reason
        event("CANCEL" if cancel else "UPDATE","SERVICE_PRICE",target.servicePriceID,before,
            {"serviceID":service_id,"price":target.price,"isCancelled":target.isCancelled},reason)
    else:
        amount=pricing.money(form.get("price",""))
        if form.get("timing") == "NOW":
            start=at
        elif form.get("timing") == "FUTURE":
            try:
                naive=datetime.fromisoformat(form.get("effectiveFrom",""))
                if naive.tzinfo is not None:
                    raise ValueError
                start=pricing.aware(naive.replace(tzinfo=ZoneInfo("Asia/Ho_Chi_Minh")))
                if start <= at:
                    raise ValueError
            except (ValueError, OverflowError):
                raise ValueError("Chọn ngày giờ tương lai hợp lệ theo giờ Việt Nam.")
        else:
            raise ValueError("Chọn áp dụng ngay hoặc đặt mốc tương lai.")
        if any(pricing.aware(p.effectiveFrom)==start for p in timeline):
            raise ValueError("Mốc giá đã tồn tại. Dùng thao tác sửa giá tương lai.")
        containing=next((p for p in timeline if pricing.aware(p.effectiveFrom)<start and
            (p.effectiveTo is None or pricing.aware(p.effectiveTo)>start)),None)
        if timeline and containing is None:
            raise ValueError("Bảng giá đang có khoảng trống. Cần đối chiếu dữ liệu trước khi thêm mốc.")
        if not timeline and start > at:
            raise ValueError("Giá đầu tiên phải áp dụng ngay để không để trống giá hiện tại.")
        end=containing.effectiveTo if containing else None
        if containing:
            containing.effectiveTo=start
            db.session.flush()  # shorten old range before inserting (exclusion constraint)
        target=ServicePrice(serviceID=service_id,price=amount,effectiveFrom=start,effectiveTo=end,
            createdByStaffID=g.manager_staff.staffID,reason=reason)
        db.session.add(target)
        db.session.flush()
        event("CREATE","SERVICE_PRICE",target.servicePriceID,after={"serviceID":service_id,"price":amount,
              "effectiveFrom":start,"effectiveTo":end},reason=reason)
    db.session.commit()
