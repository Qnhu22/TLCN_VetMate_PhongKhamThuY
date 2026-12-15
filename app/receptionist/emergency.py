"""In-hours emergency intake, assignment and temporary identities. No SQL execution."""
import secrets
from functools import wraps
from types import SimpleNamespace

from flask import abort, current_app, flash, g, redirect, render_template, request, url_for
from flask_login import current_user
from itsdangerous import BadSignature, URLSafeTimedSerializer
from sqlalchemy import inspect, text
from sqlalchemy.exc import SQLAlchemyError

from app.extensions import db
from app.models import (Appointment, AppointmentRequest, Breed, ClinicStaff, FollowUp, MedicalVisit,
    OwnerProfile, Pet, PetWeightHistory, QueueEntry, Role, Service, ServiceCategory, Species, User,
    VaccinationRecord, Veterinarian, WorkingSchedule)
from app.receptionist import receptionist_bp
from app.receptionist.csrf import get_customer_csrf_token, validate_customer_csrf
from app.booking.scheduling import lock_booking_day, LOCAL_TZ
from app.service_catalog import eligible_doctor_ids, can_perform
from app.veterinarian import emergency as policy
from app.audit import record_event


@receptionist_bp.app_template_filter("emergency_handoff")
def emergency_handoff(row):
    """Display-only handoff states; retain the existing database workflow."""
    if row.status == "CHECKED_IN":
        return "Đã phân công — Chờ bác sĩ" if row.veterinarianID else "Cấp cứu — Chờ phân công"
    return {"IN_PROGRESS": "Đang khám", "COMPLETED": "Hoàn tất",
        "CANCELLED": "Đã ngừng tiếp nhận"}.get(row.status, row.status)


def emergency_access(write=False):
    if not current_user.is_authenticated or current_user.status != "ACTIVE":
        abort(403)
    staff = ClinicStaff.query.filter_by(userID=current_user.userID, status="ACTIVE").first()
    receptionist = staff and staff.staffType == "RECEPTIONIST" and current_user.has_role("RECEPTIONIST")
    manager = (staff and staff.staffType == "CLINIC_MANAGER" and current_user.has_role("CLINIC_MANAGER")
        and current_user.has_permission("QLPK_APPOINTMENT_VIEW"))
    if not receptionist and (write or not manager):
        abort(403)
    g.emergency_staff = staff
    g.emergency_write = bool(receptionist)


def emergency_ready(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        emergency_access(write=request.method == "POST")
        columns = {c["name"] for c in inspect(db.session.connection()).get_columns("pets", schema="medical")}
        if not {"isTemporary", "temporaryContactName", "temporaryContactPhone"} <= columns:
            return "Cần người phụ trách chạy database/migrations/QLPK_17_emergency_temporary_pets.sql trước khi dùng tiếp nhận cấp cứu.", 503
        return view(*args, **kwargs)
    return wrapped


def layout():
    return "layouts/receptionist.html" if g.emergency_write else "layouts/manager.html"


@receptionist_bp.context_processor
def emergency_manager_context():
    if request.endpoint and request.endpoint.startswith("receptionist.emergency") and not getattr(g,"emergency_write",True):
        from app.manager.csrf import csrf_token as manager_csrf_token
        g.manager_staff=g.emergency_staff
        return {"manager_csrf_token":manager_csrf_token}
    return {}


def positive(raw, label, optional=False):
    if not raw and optional:
        return None
    try:
        value = int(raw)
        if not 0 < value <= 9223372036854775807:
            raise ValueError
        return value
    except (ValueError, TypeError):
        raise ValueError(f"{label} không hợp lệ.")


def phone_matches(keyword, *columns):
    """Compare contact numbers without formatting; support local 0 / +84 forms."""
    separators=" .-()+\t\r\n"
    if any(c not in "0123456789"+separators for c in keyword):
        return []
    digits="".join(c for c in keyword if c in "0123456789")
    if len(digits)<3:
        return []
    variants={digits}
    if digits.startswith("0") and len(digits)>=4:
        variants.add("84"+digits[1:])
    elif digits.startswith("84") and len(digits)>=5:
        variants.add("0"+digits[2:])
    conditions=[]
    for column in columns:
        normalized=db.func.coalesce(column,"")
        for separator in separators:
            normalized=db.func.replace(normalized,separator,"")
        conditions.extend(normalized.like("%"+value+"%") for value in sorted(variants))
    return conditions


def lookup_pets(query, keyword):
    term="%"+keyword.replace("\\","\\\\").replace("%","\\%").replace("_","\\_")+"%"
    return query.outerjoin(OwnerProfile).outerjoin(User).filter(db.or_(
        Pet.name.ilike(term,escape="\\"),Pet.petCode.ilike(term,escape="\\"),
        User.fullName.ilike(term,escape="\\"),Pet.temporaryContactName.ilike(term,escape="\\"),
        *phone_matches(keyword,User.phone,OwnerProfile.emergencyPhone,Pet.temporaryContactPhone)))


def pet_identity(pet):
    owner = pet.owner
    user = owner.user if owner else None
    return {
        "name": pet.name,
        "species_id": pet.speciesID,
        "species_name": pet.species.name if pet.species else "",
        "contact_name": (user.fullName if user else "") or pet.temporaryContactName or "",
        "contact_phone": ((user.phone if user else "") or (owner.emergencyPhone if owner else "")
                          or pet.temporaryContactPhone or ""),
    }


def intake_token():
    return URLSafeTimedSerializer(current_app.secret_key, salt="emergency-intake").dumps(
        {"nonce": secrets.token_hex(12), "actor": current_user.userID})


def intake_code(token):
    try:
        data = URLSafeTimedSerializer(current_app.secret_key, salt="emergency-intake").loads(token, max_age=28800)
        nonce = data.get("nonce", "")
        if data.get("actor") != current_user.userID or len(nonce) != 24 or any(c not in "0123456789abcdef" for c in nonce):
            raise BadSignature("Invalid intake")
        return "ER" + nonce.upper()
    except (BadSignature, AttributeError, TypeError):
        abort(400, description="Phiên tiếp nhận không hợp lệ hoặc hết hạn. Mở lại form.")


def emergency_service(raw):
    service = db.session.scalar(db.select(Service).join(ServiceCategory).where(Service.serviceID == positive(raw,"Dịch vụ"),ServiceCategory.isActive.is_(True))
        .with_for_update(of=Service).execution_options(populate_existing=True))
    if not service or service.status != "ACTIVE" or not service.isEmergency or service.isBookable or not service.requiresVeterinarian:
        raise ValueError("Chọn dịch vụ cấp cứu đang hoạt động, không đặt online.")
    return service


def services_query():
    return Service.query.join(ServiceCategory).filter(Service.status=="ACTIVE",Service.isEmergency.is_(True),
        Service.isBookable.is_(False),Service.requiresVeterinarian.is_(True),ServiceCategory.isActive.is_(True))


def doctor_choices(service_id, pet_id=None, exclude_id=None, *, at=None):
    at = at or policy.utc_now()
    vets = db.session.execute(db.select(Veterinarian, User.fullName, WorkingSchedule.isEmergencyLead)
        .join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID).join(User, User.userID == ClinicStaff.userID)
        .outerjoin(WorkingSchedule, db.and_(WorkingSchedule.veterinarianID == Veterinarian.veterinarianID,
            WorkingSchedule.workDate == at.astimezone(LOCAL_TZ).date()))
        .where(Veterinarian.veterinarianID.in_(eligible_doctor_ids(service_id))).order_by(User.fullName)).all()
    choices = []
    for vet, name, lead in vets:
        probe = SimpleNamespace(veterinarianID=vet.veterinarianID, serviceID=service_id,
            appointmentID=exclude_id or 0, petID=pet_id, bookingSource="RECEPTION", priority="URGENT",
            scheduledDate=at.astimezone(LOCAL_TZ).date(), checkedInAt=at)
        issue = policy.emergency_issue(probe, vet.veterinarianID)
        reserved = Appointment.query.filter(Appointment.veterinarianID == vet.veterinarianID,
            Appointment.scheduledDate == at.astimezone(LOCAL_TZ).date(),
            Appointment.appointmentType == "EMERGENCY", Appointment.status == "CHECKED_IN",
            Appointment.appointmentID != (exclude_id or 0)).first()
        if not issue and reserved:
            issue = f"Đã được phân công ca cấp cứu {reserved.appointmentCode} chưa bắt đầu."
        choices.append(dict(id=vet.veterinarianID, name=name, lead=bool(lead), issue=issue))
    return sorted(choices, key=lambda c: (bool(c["issue"]), not c["lead"], c["name"]))


def assign_doctor(appointment, vet_id):
    previous = appointment.veterinarianID
    if vet_id:
        # Share the same doctor/pet start locks as the clinical workflow.
        db.session.scalar(db.select(Veterinarian.veterinarianID).where(Veterinarian.veterinarianID == vet_id).with_for_update())
        if not can_perform(appointment.serviceID, vet_id):
            raise ValueError("Bác sĩ không còn đủ chuyên môn/năng lực hoặc hồ sơ đang không hoạt động.")
        choice = next((c for c in doctor_choices(appointment.serviceID, appointment.petID,
            appointment.appointmentID) if c["id"] == vet_id), None)
        if not choice or choice["issue"]:
            raise ValueError(choice["issue"] if choice else "Bác sĩ chưa có lịch/năng lực phù hợp.")
        appointment.veterinarianID = vet_id
        issue = policy.emergency_issue(appointment, vet_id, lock=True)
        if issue:
            raise ValueError(issue)
    else:
        appointment.veterinarianID = None
    if previous != vet_id:
        from app.notifications.services import emergency_assigned
        emergency_assigned(appointment, previous)


def appointment_snapshot(row):
    return {key: getattr(row,key) for key in ("status","veterinarianID","serviceID","appointmentType","priority")}


def admit(form):
    code = intake_code(form.get("intake_token", ""))
    at = policy.utc_now()
    day = at.astimezone(LOCAL_TZ).date()
    lock_booking_day(day)
    existing = Appointment.query.filter_by(appointmentCode=code, createdByUserID=current_user.userID).first()
    if existing:
        return existing
    if not policy.clinic_open(at):
        raise ValueError("Ngoài giờ hoạt động; không mở lượt cấp cứu mới.")
    reason = form.get("reason", "").strip()
    if not reason or len(reason) > 2000:
        raise ValueError("Ghi nhanh tình trạng trình báo, tối đa 2.000 ký tự.")
    service = emergency_service(form.get("serviceID"))
    vet_id = positive(form.get("veterinarianID"), "Bác sĩ", True)
    if vet_id:
        db.session.scalar(db.select(Veterinarian.veterinarianID).where(Veterinarian.veterinarianID == vet_id).with_for_update())
    mode = form.get("identityMode")
    if mode == "existing":
        pet = db.session.scalar(db.select(Pet).where(Pet.petID == positive(form.get("petID"),"Thú cưng"))
            .with_for_update(of=Pet).execution_options(populate_existing=True))
        if not pet or pet.status != "ACTIVE":
            raise ValueError("Hồ sơ không còn hoạt động. Kiểm tra đúng hồ sơ trước khi tiếp nhận.")
        duplicate = Appointment.query.filter(Appointment.petID == pet.petID,
            Appointment.status.in_(("CHECKED_IN","IN_PROGRESS"))).first()
        if duplicate:
            raise ValueError(f"Thú cưng đã có lượt {duplicate.appointmentCode} được tiếp nhận/đang khám. Mở lượt đó để điều phối hoặc chuyển cấp cứu, không tạo trùng.")
    elif mode == "temporary":
        name, contact, phone = (form.get(k,"").strip() for k in ("petName","contactName","contactPhone"))
        if len(name)>150 or len(contact)>150 or len(phone)>30 or (phone and (sum(c.isdigit() for c in phone)<7 or any(c not in "+-() 0123456789" for c in phone))):
            raise ValueError("Tên tối đa 150 ký tự; số liên hệ tối đa 30 ký tự, cần đúng định dạng nếu có.")
        species_id = positive(form.get("speciesID"),"Loài", True)
        if species_id and not Species.query.filter_by(speciesID=species_id,isActive=True).first():
            raise ValueError("Loài không còn hoạt động.")
        pet = Pet(name=name or f"Hồ sơ tạm {code}", speciesID=species_id, ownerID=None,
            isTemporary=True, temporaryContactName=contact or None, temporaryContactPhone=phone or None, status="ACTIVE")
        db.session.add(pet)
        db.session.flush()
        record_event("CREATE","PET",pet.petID,actor_role="RECEPTIONIST",after={"isTemporary":True,"speciesID":species_id})
    else:
        raise ValueError("Chọn hồ sơ đã có hoặc hồ sơ tạm.")
    row = Appointment(appointmentCode=code, petID=pet.petID, serviceID=service.serviceID,
        veterinarianID=None, appointmentType="EMERGENCY", bookingSource="RECEPTION", priority="URGENT",
        scheduledDate=day, startTime=at.astimezone(LOCAL_TZ).time().replace(tzinfo=None),
        endTime=None, reason=reason, status="CHECKED_IN", checkedInAt=at,
        createdByUserID=current_user.userID, updatedAt=at)
    db.session.add(row)
    db.session.flush()
    number = (db.session.query(db.func.max(QueueEntry.queueNumber)).filter_by(queueDate=day).scalar() or 0)+1
    db.session.add(QueueEntry(appointmentID=row.appointmentID,queueDate=day,queueNumber=number,checkedInAt=at,status="WAITING"))
    assign_doctor(row,vet_id)
    record_event("CREATE","APPOINTMENT",row.appointmentID,actor_role="RECEPTIONIST",after=appointment_snapshot(row))
    if not vet_id:
        from app.notifications.services import emergency_waiting
        emergency_waiting(row)
    return row


@receptionist_bp.get("/emergencies")
@emergency_ready
def emergency_index():
    day = policy.utc_now().astimezone(LOCAL_TZ).date()
    query = Appointment.query.filter_by(appointmentType="EMERGENCY")
    temporary_mode=request.args.get("temporary")=="1"
    pending_mode=not temporary_mode and request.args.get("pending")=="1"
    unresolved_mode=not temporary_mode and not pending_mode and request.args.get("unresolved")=="1"
    pending_count=query.filter(Appointment.status=="CHECKED_IN", Appointment.veterinarianID.is_(None)).count()
    unresolved_count=query.filter(Appointment.scheduledDate < day,
        Appointment.status.in_(("CHECKED_IN", "IN_PROGRESS"))).count()
    if temporary_mode:
        query=Pet.query.filter_by(isTemporary=True,status="ACTIVE")
    elif pending_mode:
        query = query.filter(Appointment.veterinarianID.is_(None),Appointment.status=="CHECKED_IN")
    elif unresolved_mode:
        query = query.filter(Appointment.scheduledDate < day, Appointment.status.in_(("CHECKED_IN", "IN_PROGRESS")))
    else:
        query = query.filter(Appointment.scheduledDate==day)
    query=query.order_by(Pet.createdAt.desc(),Pet.petID.desc()) if temporary_mode else query.order_by(
        db.and_(Appointment.status=="CHECKED_IN",Appointment.veterinarianID.is_(None)).desc(),
        Appointment.createdAt.asc() if pending_mode or unresolved_mode else Appointment.createdAt.desc(),Appointment.appointmentID.desc())
    pagination = query.paginate(
        page=max(request.args.get("page",1,type=int) or 1,1),per_page=10,error_out=False)
    temporary = Pet.query.filter_by(isTemporary=True,status="ACTIVE").count()
    vet_ids={r.veterinarianID for r in pagination.items if not temporary_mode and r.veterinarianID}
    names=dict(db.session.execute(db.select(Veterinarian.veterinarianID,User.fullName)
        .join(ClinicStaff,ClinicStaff.staffID==Veterinarian.staffID)
        .join(User,User.userID==ClinicStaff.userID).where(Veterinarian.veterinarianID.in_(vet_ids))).all()) if vet_ids else {}
    return render_template("receptionist/emergency_index.html",base_layout=layout(),pagination=pagination,
        temporary_count=temporary,temporary_mode=temporary_mode,clinic_open=policy.clinic_open(policy.utc_now()),
        pending_mode=pending_mode,unresolved_mode=unresolved_mode,pending_count=pending_count,
        unresolved_count=unresolved_count,current_day=day,doctor_names=names)


@receptionist_bp.route("/emergencies/create",methods=["GET","POST"])
@emergency_ready
def emergency_create():
    emergency_access(write=True)
    data = request.form if request.method == "POST" else request.args
    error = None
    if request.method == "POST":
        validate_customer_csrf()
        try:
            row = admit(data)
            db.session.commit()
            flash("Đã tiếp nhận cấp cứu." if row.veterinarianID else "Đã tiếp nhận. Cần điều phối bác sĩ ngay; đã gửi cảnh báo.","success")
            return redirect(url_for("receptionist.emergency_detail",appointment_id=row.appointmentID),code=303)
        except ValueError as exc:
            db.session.rollback(); error=str(exc)
        except SQLAlchemyError:
            db.session.rollback(); current_app.logger.exception("Emergency intake failed")
            error="Chưa lưu được lượt cấp cứu; vui lòng kiểm tra và thử lại."
    keyword=data.get("q","").strip()[:100]
    pets=Pet.query.filter_by(status="ACTIVE")
    if keyword:
        pets=lookup_pets(pets,keyword)
    lookup_count=pets.count() if keyword else None
    pet_rows=pets.order_by(Pet.petID.desc()).limit(20).all()
    temporary_mode = data.get("identityMode") == "temporary"
    try:
        selected_id = None if temporary_mode else positive(data.get("petID"), "Thú cưng", True)
    except ValueError:
        selected_id = None
    auto_selected = (request.method == "GET" and not temporary_mode and not data.get("petID")
                     and lookup_count == 1 and len(pet_rows) == 1)
    if auto_selected:
        selected_id = pet_rows[0].petID
    if selected_id and all(pet.petID != selected_id for pet in pet_rows):
        chosen = db.session.get(Pet, selected_id)
        if chosen and chosen.status == "ACTIVE":
            pet_rows = [chosen, *pet_rows[:19]]
        else:
            selected_id = None
    identities = {pet.petID: pet_identity(pet) for pet in pet_rows}
    species = Species.query.filter_by(isActive=True).all()
    services=services_query().order_by(Service.name).all()
    selected_service=next((s.serviceID for s in services if str(s.serviceID)==data.get("serviceID")),services[0].serviceID if services else None)
    return render_template("receptionist/emergency_create.html",base_layout=layout(),error=error,data=data,
        pets=pet_rows,lookup_count=lookup_count,services=services,selected_service=selected_service,species=species,
        temporary_mode=temporary_mode, auto_selected=auto_selected, identities=identities,
        selected_id=selected_id, identity=identities.get(selected_id, {}),
        doctors=doctor_choices(selected_service,selected_id) if selected_service else [],csrf_token=get_customer_csrf_token(),
        intake_token=data.get("intake_token") or intake_token(),clinic_open=policy.clinic_open(policy.utc_now())), (422 if error else 200)


@receptionist_bp.route("/emergencies/<int:appointment_id>",methods=["GET","POST"])
@emergency_ready
def emergency_detail(appointment_id):
    row=Appointment.query.filter_by(appointmentID=appointment_id,appointmentType="EMERGENCY").first_or_404()
    error=None
    if request.method=="POST":
        validate_customer_csrf()
        try:
            lock_booking_day(row.scheduledDate)
            row=Appointment.query.filter_by(appointmentID=appointment_id).populate_existing().with_for_update(of=Appointment).first()
            if request.form.get("version") != row.updatedAt.isoformat(): raise ValueError("Lượt đã thay đổi, mở lại trước khi phân công.")
            if row.status!="CHECKED_IN" or MedicalVisit.query.filter_by(appointmentID=row.appointmentID).first():
                raise ValueError("Ca đã bắt đầu/kết thúc; không đổi phân công bằng luồng tiếp nhận.")
            queue=QueueEntry.query.filter_by(appointmentID=row.appointmentID).populate_existing().with_for_update(of=QueueEntry).first()
            if not queue or queue.status not in ("WAITING","CALLED"):
                raise ValueError("Hàng đợi không còn phù hợp để phân công hoặc ngừng tiếp nhận.")
            if request.form.get("action")=="cancel":
                note=request.form.get("coordinationReason","").strip()
                queue=QueueEntry.query.filter_by(appointmentID=row.appointmentID).populate_existing().with_for_update(of=QueueEntry).first()
                if request.form.get("confirmDeparture")!="1" or not note or len(note)>500:
                    raise ValueError("Xác nhận đã đối chiếu việc ngừng tiếp nhận và ghi lý do, tối đa 500 ký tự.")
                if not queue or queue.status not in ("WAITING","CALLED"):
                    raise ValueError("Hàng đợi không còn ở trạng thái có thể ngừng tiếp nhận.")
                before=appointment_snapshot(row)
                row.status="CANCELLED"; row.cancelReason=note
                row.cancelledAt=policy.utc_now(); row.updatedAt=row.cancelledAt
                queue.status="CANCELLED"
                record_event("CANCEL","APPOINTMENT",row.appointmentID,actor_role="RECEPTIONIST",before=before,after=appointment_snapshot(row),reason=note)
                from app.notifications.services import emergency_cancelled
                emergency_cancelled(row)
                db.session.commit(); flash("Đã ghi nhận ngừng tiếp nhận trước khi khám, giữ lịch sử và lý do.","success")
                return redirect(request.url,code=303)
            service=emergency_service(request.form.get("serviceID"))
            vet_id=positive(request.form.get("veterinarianID"),"Bác sĩ",True)
            if row.scheduledDate != policy.utc_now().astimezone(LOCAL_TZ).date():
                raise ValueError("Lượt tiếp nhận thuộc ngày trước; không phân công lại hoặc tự đổi ngày. Cần đối chiếu tình trạng thực tế; nếu đã ngừng tiếp nhận, ghi nhận lý do ở mục bên dưới.")
            if row.serviceID==service.serviceID and row.veterinarianID==vet_id:
                db.session.rollback(); flash("Không có thay đổi.","info")
                return redirect(request.url,code=303)
            note=request.form.get("coordinationReason","").strip()
            if not note or len(note)>500: raise ValueError("Nhập lý do phân công/điều phối, tối đa 500 ký tự.")
            before=appointment_snapshot(row)
            previous=row.veterinarianID
            row.serviceID=service.serviceID
            assign_doctor(row,vet_id)
            if queue.status=="CALLED":
                queue.status="WAITING"; queue.calledAt=None
            row.updatedAt=policy.utc_now()
            record_event("ASSIGN","APPOINTMENT",row.appointmentID,actor_role="RECEPTIONIST",before=before,after=appointment_snapshot(row),reason=note)
            if previous and not vet_id:
                from app.notifications.services import emergency_waiting
                emergency_waiting(row)
            db.session.commit(); flash("Đã cập nhật phân công cấp cứu.","success")
            return redirect(request.url,code=303)
        except ValueError as exc: db.session.rollback(); error=str(exc)
        except SQLAlchemyError:
            db.session.rollback(); current_app.logger.exception("Emergency assignment failed"); error="Chưa lưu phân công, vui lòng thử lại."
    services=services_query().order_by(Service.name).all()
    selected_service=next((s.serviceID for s in services if str(s.serviceID)==request.form.get("serviceID")),row.serviceID) if error else row.serviceID
    related=[]
    if row.scheduledDate==policy.utc_now().astimezone(LOCAL_TZ).date() and row.status in ("CHECKED_IN","IN_PROGRESS"):
        related=Appointment.query.filter(Appointment.appointmentID!=row.appointmentID,
            Appointment.scheduledDate==row.scheduledDate,Appointment.status.in_(("PENDING","CONFIRMED")),
            db.or_(Appointment.petID==row.petID,Appointment.veterinarianID==row.veterinarianID if row.veterinarianID else db.false())).order_by(Appointment.startTime).limit(20).all()
    current_day=policy.utc_now().astimezone(LOCAL_TZ).date()
    assigned_name=db.session.scalar(db.select(User.fullName).join(ClinicStaff,ClinicStaff.userID==User.userID)
        .join(Veterinarian,Veterinarian.staffID==ClinicStaff.staffID)
        .where(Veterinarian.veterinarianID==row.veterinarianID)) if row.veterinarianID else None
    return render_template("receptionist/emergency_detail.html",base_layout=layout(),row=row,error=error,
        service=db.session.get(Service,row.serviceID),services=services,selected_service=selected_service,
        doctors=doctor_choices(selected_service,row.petID,row.appointmentID) if row.status=="CHECKED_IN" and row.scheduledDate==current_day else [],related_appointments=related,
        current_day=current_day,assigned_doctor=assigned_name,
        csrf_token=get_customer_csrf_token()), (422 if error else 200)


@receptionist_bp.route("/emergencies/pets/<int:pet_id>/complete",methods=["GET","POST"])
@emergency_ready
def emergency_complete_pet(pet_id):
    emergency_access(write=True)
    pet=Pet.query.filter_by(petID=pet_id,isTemporary=True,status="ACTIVE").first_or_404()
    error=None
    if request.method=="POST":
        validate_customer_csrf()
        try:
            mode=request.form.get("mode")
            if mode=="merge":
                destination=merge_pet(pet,request.form)
                db.session.commit()
                flash("Đã đối chiếu và liên kết hồ sơ; giữ mã lượt, bệnh án và nội dung khám.","success")
                return redirect(url_for("receptionist.pet_detail",pet_id=destination),code=303)
            pet=Pet.query.filter_by(petID=pet_id).populate_existing().with_for_update(of=Pet).first()
            if not pet.isTemporary or pet.status!="ACTIVE" or request.form.get("version")!=pet.updatedAt.isoformat():
                raise ValueError("Hồ sơ đã thay đổi; mở lại để đối chiếu.")
            name=request.form.get("petName","").strip()
            contact=request.form.get("contactName","").strip()
            phone=request.form.get("contactPhone","").strip()
            if not name or len(name)>150 or len(contact)>150 or len(phone)>30 or (phone and (sum(c.isdigit() for c in phone)<7 or any(c not in "+-() 0123456789" for c in phone))):
                raise ValueError("Tên thú cưng bắt buộc, tối đa 150 ký tự; thông tin liên hệ cần hợp lệ nếu có.")
            species_id=positive(request.form.get("speciesID"),"Loài",True)
            if species_id and not Species.query.filter_by(speciesID=species_id,isActive=True).first(): raise ValueError("Loài không còn hoạt động.")
            before={"ownerID":pet.ownerID,"speciesID":pet.speciesID,"isTemporary":pet.isTemporary}
            if mode=="complete":
                owner_id=positive(request.form.get("ownerID"),"Chủ nuôi")
                owner=OwnerProfile.query.join(User).filter(OwnerProfile.ownerID==owner_id,
                    User.roles.any(db.and_(Role.roleCode=="PET_OWNER",Role.isActive.is_(True)))).first()
                if not owner or not species_id: raise ValueError("Chọn hồ sơ chủ nuôi thật và loài trước khi hoàn thiện.")
                if request.form.get("confirmIdentity")!="1": raise ValueError("Cần xác nhận đã đối chiếu đúng chủ nuôi và thú cưng.")
                pet.ownerID=owner_id; pet.isTemporary=False
            elif mode!="supplement": raise ValueError("Thao tác không hợp lệ.")
            if pet.speciesID!=species_id: pet.breedID=None
            pet.name=name; pet.speciesID=species_id
            pet.temporaryContactName=contact or None; pet.temporaryContactPhone=phone or None
            pet.updatedAt=policy.utc_now()
            record_event("UPDATE","PET",pet.petID,actor_role="RECEPTIONIST",before=before,
                after={"ownerID":pet.ownerID,"speciesID":pet.speciesID,"isTemporary":pet.isTemporary})
            if not pet.isTemporary:
                link_emergency_invoices(pet.petID, pet.ownerID)
                publish_care_recommendations(pet.petID)
            db.session.commit(); flash("Đã bổ sung hồ sơ." if pet.isTemporary else "Đã hoàn thiện hồ sơ thú cưng.","success")
            return redirect(url_for("receptionist.emergency_index"),code=303)
        except ValueError as exc: db.session.rollback(); error=str(exc)
        except SQLAlchemyError:
            db.session.rollback(); current_app.logger.exception("Emergency identity update failed")
            error="Chưa lưu được thông tin; không thay đổi bệnh án, vui lòng thử lại."
    keyword=request.args.get("q","").strip()[:100]
    owners=OwnerProfile.query.join(User).filter(User.roles.any(db.and_(Role.roleCode=="PET_OWNER",Role.isActive.is_(True))))
    pets=Pet.query.filter(Pet.isTemporary.is_(False),Pet.status=="ACTIVE")
    if keyword:
        term="%"+keyword.replace("\\","\\\\").replace("%","\\%").replace("_","\\_")+"%"
        owners=owners.filter(db.or_(User.fullName.ilike(term,escape="\\"),
            *phone_matches(keyword,User.phone,OwnerProfile.emergencyPhone)))
        pets=lookup_pets(pets,keyword)
    return render_template("receptionist/emergency_pet.html",base_layout=layout(),pet=pet,error=error,
        data=request.form if request.method=="POST" else {},owners=owners.order_by(OwnerProfile.ownerID.desc()).limit(20).all(),
        matches=pets.order_by(Pet.petID.desc()).limit(20).all(),species=Species.query.filter_by(isActive=True).all(),
        csrf_token=get_customer_csrf_token()), (422 if error else 200)


def merge_pet(source,form):
    target_id=positive(form.get("targetPetID"),"Hồ sơ đích")
    if target_id==source.petID or form.get("confirmIdentity")!="1":
        raise ValueError("Chọn hồ sơ thật khác và xác nhận đã đối chiếu cùng một thú cưng.")
    ids=(source.petID,target_id)
    # Lock all affected booking days, then appointments/queues/visits, then pets;
    # do not migrate identity under a clinical writer or change clinical text.
    days=db.session.scalars(db.select(Appointment.scheduledDate).where(Appointment.petID.in_(ids)).distinct()).all()
    for day in sorted(days): lock_booking_day(day)
    appointments=db.session.scalars(db.select(Appointment).where(Appointment.petID.in_(ids))
        .order_by(Appointment.appointmentID).with_for_update(of=Appointment).execution_options(populate_existing=True)).all()
    if appointments:
        db.session.scalars(db.select(QueueEntry).where(QueueEntry.appointmentID.in_([a.appointmentID for a in appointments]))
            .order_by(QueueEntry.queueEntryID).with_for_update(of=QueueEntry)).all()
    visits=db.session.scalars(db.select(MedicalVisit).where(MedicalVisit.petID.in_(ids))
        .order_by(MedicalVisit.visitID).with_for_update(of=MedicalVisit).execution_options(populate_existing=True)).all()
    pets={p.petID:p for p in db.session.scalars(db.select(Pet).where(Pet.petID.in_(ids)).order_by(Pet.petID)
        .with_for_update(of=Pet).execution_options(populate_existing=True))}
    source,target=pets.get(source.petID),pets.get(target_id)
    if not source or not source.isTemporary or source.status!="ACTIVE" or form.get("version")!=source.updatedAt.isoformat():
        raise ValueError("Hồ sơ tạm đã thay đổi hoặc đã được xử lý.")
    if not target or target.isTemporary or target.status!="ACTIVE" or not target.ownerID or not target.speciesID:
        raise ValueError("Hồ sơ đích phải là hồ sơ thật đang hoạt động, có chủ nuôi và loài.")
    if any(v.status=="DRAFT" for v in visits) or any(a.status=="IN_PROGRESS" for a in appointments):
        raise ValueError("Có ca đang khám. Bổ sung thông tin trên hồ sơ tạm trước; chỉ gộp sau khi bác sĩ hoàn tất.")
    if source.speciesID and source.speciesID!=target.speciesID:
        raise ValueError("Hai hồ sơ khác loài; cần kiểm tra nhận diện, không tự gộp.")
    if sum(a.status=="CHECKED_IN" for a in appointments)>1:
        raise ValueError("Có nhiều lượt đã đến; xử lý trùng lượt trước khi liên kết hồ sơ.")
    inspector=inspect(db.session.connection())
    if inspector.has_table("appointmentRequests",schema="booking") and AppointmentRequest.query.filter_by(originalPetID=source.petID).first():
        raise ValueError("Hồ sơ có lịch sử yêu cầu đổi/hủy; cần đối chiếu riêng, không sửa snapshot cũ.")
    source_id=source.petID
    link_emergency_invoices(source_id, target.ownerID)
    for model in (Appointment,MedicalVisit,PetWeightHistory,VaccinationRecord,FollowUp):
        if inspector.has_table(model.__tablename__,schema=model.__table__.schema):
            db.session.query(model).filter(model.petID==source_id).update({model.petID:target_id},synchronize_session="fetch")
    source.status="INACTIVE"; source.updatedAt=policy.utc_now()
    record_event("UPDATE","PET",source_id,actor_role="RECEPTIONIST",before={"isTemporary":True},
        after={"isTemporary":True,"linkedPetID":target_id},reason="Đã đối chiếu cùng thú cưng; chuyển liên kết hành chính, giữ nội dung bệnh án.")
    publish_care_recommendations(target_id)
    return target_id


def link_emergency_invoices(pet_id, owner_id):
    """Link only previously unowned clinical invoices, in the identity transaction."""
    if not owner_id:
        raise ValueError("Cần xác định chủ nuôi trước khi liên kết hóa đơn.")
    if not inspect(db.session.connection()).has_table("invoices", schema="billing"):
        return
    invoices = db.session.execute(text('''
        SELECT i."invoiceID", i."ownerID"
        FROM billing.invoices i
        JOIN medical."medicalVisits" v ON v."visitID"=i."visitID"
        WHERE v."petID"=:pet AND i."invoiceType"='CLINIC'
        ORDER BY i."invoiceID" FOR UPDATE OF i
    '''), {"pet": pet_id}).mappings().all()
    for invoice in invoices:
        if invoice["ownerID"] is not None:
            if invoice["ownerID"] != owner_id:
                raise ValueError("Hóa đơn đã liên kết chủ nuôi khác; cần đối chiếu riêng.")
            continue
        db.session.execute(text('''UPDATE billing.invoices SET "ownerID"=:owner
            WHERE "invoiceID"=:invoice AND "ownerID" IS NULL'''),
            {"owner": owner_id, "invoice": invoice["invoiceID"]})
        record_event("UPDATE", "INVOICE", invoice["invoiceID"], actor_role="RECEPTIONIST",
            before={"ownerID": None}, after={"ownerID": owner_id},
            reason="Liên kết hóa đơn cấp cứu sau khi đối chiếu hồ sơ thú cưng; giữ nguyên snapshot và thanh toán.")


def publish_care_recommendations(pet_id):
    inspector=inspect(db.session.connection())
    if not inspector.has_table("followUps",schema="medical"):
        return
    from app.notifications.services import follow_up_recommended
    rows=FollowUp.query.join(MedicalVisit,MedicalVisit.visitID==FollowUp.visitID).filter(
        FollowUp.petID==pet_id,MedicalVisit.petID==pet_id,MedicalVisit.status=="COMPLETED",
        FollowUp.status.in_(("UPCOMING","OVERDUE"))).all()
    for row in rows: follow_up_recommended(row)


@receptionist_bp.post("/emergencies/<int:appointment_id>/escalate")
@emergency_ready
def emergency_escalate(appointment_id):
    validate_customer_csrf()
    try:
        row=db.session.get(Appointment,appointment_id)
        if not row: abort(404)
        lock_booking_day(row.scheduledDate)
        row=Appointment.query.filter_by(appointmentID=appointment_id).populate_existing().with_for_update(of=Appointment).first()
        if row.appointmentType=="EMERGENCY":
            db.session.rollback(); return redirect(url_for("receptionist.emergency_detail",appointment_id=appointment_id),code=303)
        at=policy.utc_now()
        if request.form.get("version")!=row.updatedAt.isoformat(): raise ValueError("Lượt đã thay đổi, mở lại trước khi chuyển cấp cứu.")
        queue=QueueEntry.query.filter_by(appointmentID=row.appointmentID).populate_existing().with_for_update(of=QueueEntry).first()
        if (not policy.clinic_open(at) or row.scheduledDate!=at.astimezone(LOCAL_TZ).date()
                or row.status!="CHECKED_IN" or not queue or queue.status not in ("WAITING","CALLED")
                or not row.checkedInAt or not policy.clinic_open(row.checkedInAt)
                or MedicalVisit.query.filter_by(appointmentID=appointment_id).first()):
            raise ValueError("Chỉ chuyển lượt đã đến, chưa bắt đầu ca, trong giờ hoạt động.")
        from app.booking.appointment_request_service import pending_request
        if pending_request(appointment_id):
            raise ValueError("Còn yêu cầu đổi/hủy chưa xử lý; cần giải quyết trước khi chuyển lượt.")
        if request.form.get("confirmEmergency")!="1": raise ValueError("Cần xác nhận chuyển lượt này sang tiếp nhận cấp cứu.")
        service=emergency_service(request.form.get("serviceID"))
        before=appointment_snapshot(row); previous=row.veterinarianID
        row.appointmentType="EMERGENCY"; row.priority="URGENT"; row.bookingSource="RECEPTION"
        row.serviceID=service.serviceID; row.endTime=None; row.veterinarianID=None; row.updatedAt=at
        record_event("UPDATE","APPOINTMENT",row.appointmentID,actor_role="RECEPTIONIST",before=before,after=appointment_snapshot(row),reason="Chuyển lượt đã đến sang cấp cứu theo xác nhận tại quầy.")
        from app.notifications.services import emergency_assigned, emergency_waiting
        emergency_assigned(row,previous); emergency_waiting(row)
        db.session.commit(); flash("Đã chuyển lượt sang cấp cứu, giữ nguyên mã và thời điểm đến. Cần phân công bác sĩ phù hợp.","success")
        return redirect(url_for("receptionist.emergency_detail",appointment_id=appointment_id),code=303)
    except ValueError as exc: db.session.rollback(); flash(str(exc),"warning")
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception("Emergency escalation failed"); flash("Chưa chuyển được lượt, vui lòng thử lại.","danger")
    return redirect(url_for("receptionist.appointment_detail",appointment_id=appointment_id),code=303)
