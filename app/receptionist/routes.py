from app.auth.decorators import permission_required, permission_if_authenticated
from app.service_catalog import duration_minutes, bookable_services, service_option
from app import pricing
from app.models.queue_entry import QUEUE_STATUSES
from app.booking.reception_service import reception_options, check_in
from app.booking.request_display import display_policy, pending_cancel_expression, pending_proposal_expression, pending_reschedule_expression, request_history
import re
import uuid
import secrets
from flask import (
    abort,
    current_app,
    flash,
    redirect,
    render_template,
    request,
    url_for,
)

from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from app.auth.activation_service import (
    create_activation_link,
)

from flask_login import current_user
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from werkzeug.security import generate_password_hash

from app.booking.appointment_request_service import (
    pending_request, resolve_cancel_request, RequestError, proposal_display,
    proposal_eligible, proposal_options, create_change_proposal, require_actor, database_now, resolve_reschedule,
)

from app.booking.scheduling import (
    SERVICES_SQL,
    VETS_SQL,
    LOCAL_TZ,
    ONLINE_BOOKING_MAX_DAYS,
    available_slots,
    available_veterinarians,
    lock_booking_day,
    find_duplicate_service_appointment,
)

from app.booking.appointment_policy import (
    local_now,
    can_receptionist_confirm,
    can_receptionist_mark_no_show,
    has_appointment_started,
    get_appointment_policy,
)

from app.auth.otp_service import (
    CUSTOMER_ACTIVATION,
    create_otp_token,
)

from app.auth.email_service import (
    send_customer_activation_otp,
)

from app.receptionist.csrf import (
    get_customer_csrf_token,
    validate_customer_csrf,
)

from app.auth.decorators import role_required
from app.extensions import db
from app.models import OwnerProfile, Pet, User, Role, Species, Breed, Appointment, Service
from app.receptionist import receptionist_bp
from app.models.queue_entry import QueueEntry

from sqlalchemy import func, or_, text, bindparam
from app.pets.validation import (
    PetValidationError,
    validate_pet_form,
)

from app.pets.image_utils import (
    PetImageError,
    save_pet_image,
    delete_pet_image,
)

from app.pets.csrf import (
    pet_csrf_token,
    validate_pet_csrf,
)


from app.receptionist.overview import overview_data, vet_rows, service_rows, require_reception


@receptionist_bp.get("/")
@role_required("RECEPTIONIST")
@permission_required("REC_DASHBOARD_VIEW")
def dashboard():
    require_reception()
    return render_template("receptionist/dashboard.html", **overview_data())


@receptionist_bp.get("/overview/fragment")
@role_required("RECEPTIONIST")
@permission_required("REC_DASHBOARD_VIEW")
def overview_fragment():
    require_reception()
    return render_template("receptionist/_overview.html", **overview_data()), 200, {"Cache-Control": "no-store"}


@receptionist_bp.get("/reference/veterinarians")
@role_required("RECEPTIONIST")
@permission_required("REC_DASHBOARD_VIEW")
def reference_vets():
    require_reception()
    return render_template("receptionist/reference.html", kind="vets", rows=vet_rows(local_now().date()), today=local_now().date())


@receptionist_bp.get("/reference/services")
@role_required("RECEPTIONIST")
@permission_required("REC_DASHBOARD_VIEW")
def reference_services():
    require_reception()
    return render_template("receptionist/reference.html", kind="services", rows=service_rows(), today=local_now().date())


@receptionist_bp.get("/customers")
@role_required("RECEPTIONIST")
@permission_required("REC_CUSTOMER_VIEW")
def customers():
    if current_user.status != "ACTIVE":
        abort(403)

    keyword = request.args.get("q", "").strip()[:100]

    try:
        page = max(
            int(request.args.get("page", 1)),
            1,
        )
    except (ValueError, TypeError):
        page = 1

    # Đếm số thú cưng của từng chủ nuôi.
    pet_counts = (
        db.session.query(
            Pet.ownerID.label("owner_id"),
            func.count(Pet.petID).label("pet_count"),
        )
        .group_by(Pet.ownerID)
        .subquery()
    )

    query = (
        db.session.query(
            OwnerProfile,
            User,
            func.coalesce(
                pet_counts.c.pet_count, 0
            ).label("pet_count"),
        )
        .join(
            User,
            OwnerProfile.userID == User.userID,
        )
        .outerjoin(
            pet_counts,
            OwnerProfile.ownerID == pet_counts.c.owner_id,
        )
        .filter(
            User.roles.any(
                # Chỉ hiển thị tài khoản có vai trò PET_OWNER.
                # Điều kiện được kiểm tra theo roleCode.
                Role.roleCode == "PET_OWNER"
            )
        )
    )

    if keyword:
        search_term = f"%{keyword}%"

        query = query.filter(
            or_(
                User.fullName.ilike(search_term),
                User.email.ilike(search_term),
                User.phone.ilike(search_term),
            )
        )

    pagination = query.order_by(
        User.createdAt.desc(),
        User.userID.desc(),
    ).paginate(
        page=page,
        per_page=10,
        error_out=False,
    )

    return render_template(
        "receptionist/customers/index.html",
        customers=pagination.items,
        pagination=pagination,
        keyword=keyword,
    )


@receptionist_bp.get("/customers/<int:owner_id>")
@role_required("RECEPTIONIST")
@permission_required("REC_CUSTOMER_VIEW")
def customer_detail(owner_id):
    if current_user.status != "ACTIVE":
        abort(403)

    customer = (
        db.session.query(OwnerProfile, User)
        .join(
            User,
            OwnerProfile.userID == User.userID,
        )
        .filter(
            OwnerProfile.ownerID == owner_id,
            User.roles.any(
                Role.roleCode == "PET_OWNER"
            ),
        )
        .first()
    )

    if customer is None:
        abort(404)

    owner, user = customer

    pets = (
        Pet.query
        .filter(Pet.ownerID == owner.ownerID)
        .order_by(Pet.createdAt.desc(), Pet.petID.desc())
        .all()
    )

    return render_template(
        "receptionist/customers/detail.html",
        owner=owner,
        customer=user,
        pets=pets,
    )


@receptionist_bp.route(
    "/customers/create",
    methods=["GET", "POST"],
)
@role_required("RECEPTIONIST")
@permission_required("REC_CUSTOMER_MANAGE")
def customer_create():
    if current_user.status != "ACTIVE":
        abort(403)

    from_booking = request.args.get("from_booking") == "1"
    from_pos = request.args.get("from_pos") == "1" or request.form.get("from_pos") == "1"
    errors = {}

    form_data = {
        "fullName": "",
        "email": "",
        "phone": "",
        "address": "",
        "emergencyPhone": "",
        "note": "",
    }

    if request.method == "POST":
        validate_customer_csrf()

        for field in form_data:
            form_data[field] = (
                request.form.get(field, "").strip()
            )

        full_name = form_data["fullName"]
        email = form_data["email"].lower()
        phone = form_data["phone"]
        address = form_data["address"]
        emergency_phone = form_data["emergencyPhone"]
        note = form_data["note"]

        form_data["email"] = email

        if not 2 <= len(full_name) <= 150:
            errors["fullName"] = (
                "Họ tên phải từ 2 đến 150 ký tự."
            )

        if (
            len(email) > 255
            or not re.fullmatch(
                r"[^@\s]+@[^@\s]+\.[^@\s]+",
                email,
            )
        ):
            errors["email"] = (
                "Vui lòng nhập email hợp lệ."
            )

        if phone and not re.fullmatch(
            r"0\d{9}", phone
        ):
            errors["phone"] = (
                "Số điện thoại phải gồm 10 chữ số "
                "và bắt đầu bằng 0."
            )

        if emergency_phone and not re.fullmatch(
            r"0\d{9}", emergency_phone
        ):
            errors["emergencyPhone"] = (
                "Số điện thoại khẩn cấp không hợp lệ."
            )

        if len(address) > 500:
            errors["address"] = (
                "Địa chỉ không được vượt quá 500 ký tự."
            )

        if len(note) > 2000:
            errors["note"] = (
                "Ghi chú không được vượt quá 2000 ký tự."
            )

        if "email" not in errors:
            existing_user = User.query.filter(
                db.func.lower(User.email) == email
            ).first()

            if existing_user:
                errors["email"] = (
                    "Email này đã được sử dụng."
                )

        if not errors:
            try:
                pet_owner_role = Role.query.filter_by(
                    roleCode="PET_OWNER",
                    isActive=True,
                ).first()

                if pet_owner_role is None:
                    raise RuntimeError(
                        "Không tìm thấy vai trò PET_OWNER."
                    )

                # Hash của mật khẩu ngẫu nhiên,
                # không chia sẻ với khách hàng.
                random_password = secrets.token_urlsafe(48)

                user = User(
                    fullName=full_name,
                    email=email,
                    phone=phone or None,
                    passwordHash=generate_password_hash(
                        random_password
                    ),
                    status="PENDING_VERIFICATION",
                )

                db.session.add(user)
                db.session.flush()

                user.roles.append(pet_owner_role)

                owner = OwnerProfile(
                    userID=user.userID,
                    address=address or None,
                    emergencyPhone=emergency_phone or None,
                    note=note or None,
                )

                db.session.add(owner)

                otp, _ = create_otp_token(
                    user.userID,
                    CUSTOMER_ACTIVATION,
                )

                raw_token, activation_link = create_activation_link(
                    user.userID
                )

                db.session.commit()

            except IntegrityError:
                db.session.rollback()
                errors["email"] = (
                    "Email này đã được sử dụng "
                    "hoặc dữ liệu không hợp lệ."
                )

            except Exception:
                db.session.rollback()
                current_app.logger.exception(
                    "Không thể tạo khách hàng."
                )
                errors["general"] = (
                    "Không thể tạo khách hàng lúc này."
                )

            else:

                activation_url = url_for(
                    "auth.customer_activation",
                    token=raw_token,
                    _external=True,
                )

                try:
                    send_customer_activation_otp(
                        recipient_email=user.email,
                        full_name=user.fullName,
                        otp=otp,
                        activation_url=activation_url,
                    )

                except Exception:
                    current_app.logger.exception(
                        "Không thể gửi OTP kích hoạt."
                    )

                    flash(
                        "Đã tạo hồ sơ khách hàng nhưng "
                        "chưa gửi được email kích hoạt.",
                        "warning",
                    )

                else:
                    flash(
                        "Đã tạo khách hàng và gửi email "
                        "hướng dẫn kích hoạt.",
                        "success",
                    )

                if from_pos:
                    return redirect(url_for("receptionist.billing_pos", owner=owner.ownerID))
                if from_booking:
                    return redirect(url_for("receptionist.appointment_create_select_pet", owner_id=owner.ownerID))
                return redirect(
                    url_for(
                        "receptionist.customer_detail",
                        owner_id=owner.ownerID,
                    )
                )

    return render_template(
        "receptionist/customers/create.html",
        errors=errors,
        from_booking=from_booking,
        from_pos=from_pos,
        form_data=form_data,
        csrf_token=get_customer_csrf_token(),
    )


@receptionist_bp.get("/pets")
@role_required("RECEPTIONIST")
@permission_required("REC_PET_VIEW")
def pets():
    """Danh sách thú cưng dành cho lễ tân."""

    if current_user.status != "ACTIVE":
        abort(403)

    keyword = request.args.get(
        "q", ""
    ).strip()[:100]

    status = request.args.get(
        "status", ""
    ).strip().upper()

    if status not in {"", "ACTIVE", "INACTIVE"}:
        status = ""

    page = request.args.get(
        "page", 1, type=int
    )

    page = max(page or 1, 1)

    query = (
        db.session.query(Pet)
        .outerjoin(
            OwnerProfile,
            Pet.ownerID == OwnerProfile.ownerID,
        )
        .outerjoin(
            User,
            OwnerProfile.userID == User.userID,
        )
        .filter(
            or_(db.and_(Pet.isTemporary.is_(True),Pet.status=="ACTIVE"),User.roles.any(
                Role.roleCode == "PET_OWNER"
            ))
        )
    )

    if keyword:
        term = f"%{keyword}%"

        query = query.filter(
            or_(
                Pet.name.ilike(term),
                Pet.petCode.ilike(term),
                User.fullName.ilike(term),
                User.email.ilike(term),
            )
        )

    if status:
        query = query.filter(
            Pet.status == status
        )

    pagination = query.order_by(
        Pet.createdAt.desc(),
        Pet.petID.desc(),
    ).paginate(
        page=page,
        per_page=10,
        error_out=False,
    )

    return render_template(
        "receptionist/pets/index.html",
        pets=pagination.items,
        pagination=pagination,
        keyword=keyword,
        selected_status=status,
    )


@receptionist_bp.get("/pets/<int:pet_id>")
@role_required("RECEPTIONIST")
@permission_required("REC_PET_VIEW")
def pet_detail(pet_id):
    """Xem chi tiết thú cưng."""

    if current_user.status != "ACTIVE":
        abort(403)

    pet = db.session.get(Pet, pet_id)

    if pet is None:
        abort(404)
    if pet.isTemporary:
        return redirect(url_for("receptionist.emergency_complete_pet",pet_id=pet_id))

    if (
        pet.owner is None
        or pet.owner.user is None
        or not pet.owner.user.has_role("PET_OWNER")
    ):
        abort(404)

    return render_template(
        "receptionist/pets/detail.html",
        pet=pet,
        owner=pet.owner,
        customer=pet.owner.user,
    )


@receptionist_bp.get("/pets/create")
@role_required("RECEPTIONIST")
@permission_required("REC_PET_MANAGE")
def pet_create_select_owner():
    """Chọn chủ nuôi trước khi tạo hồ sơ thú cưng."""

    if current_user.status != "ACTIVE":
        abort(403)

    keyword = request.args.get("q", "").strip()[:100]
    page = max(request.args.get("page", 1, type=int) or 1, 1)

    query = (
        db.session.query(OwnerProfile, User)
        .join(
            User,
            OwnerProfile.userID == User.userID,
        )
        .filter(
            User.roles.any(
                Role.roleCode == "PET_OWNER"
            )
        )
    )

    if keyword:
        term = f"%{keyword}%"

        query = query.filter(
            or_(
                User.fullName.ilike(term),
                User.email.ilike(term),
                User.phone.ilike(term),
            )
        )

    pagination = query.order_by(
        User.fullName.asc(),
        OwnerProfile.ownerID.asc(),
    ).paginate(
        page=page,
        per_page=10,
        error_out=False,
    )

    return render_template(
        "receptionist/pets/select_owner.html",
        customers=pagination.items,
        pagination=pagination,
        keyword=keyword,
    )


@receptionist_bp.route(
    "/customers/<int:owner_id>/pets/create",
    methods=["GET", "POST"],
)
@role_required("RECEPTIONIST")
@permission_required("REC_PET_MANAGE")
def customer_pet_create(owner_id):
    """Lễ tân thêm thú cưng cho khách hàng."""
    from_booking = request.args.get("from_booking") == "1"

    if current_user.status != "ACTIVE":
        abort(403)

    # Chỉ cho phép tạo thú cưng cho chủ nuôi hợp lệ.
    customer_record = (
        db.session.query(OwnerProfile, User)
        .join(User, OwnerProfile.userID == User.userID)
        .filter(
            OwnerProfile.ownerID == owner_id,
            User.roles.any(
                Role.roleCode == "PET_OWNER"
            ),
        )
        .first()
    )

    if customer_record is None:
        abort(404)

    owner, customer = customer_record

    species_list = (
        Species.query
        .filter_by(isActive=True)
        .order_by(Species.name)
        .all()
    )

    breeds = (
        Breed.query
        .filter_by(isActive=True)
        .order_by(Breed.name)
        .all()
    )

    if request.method == "POST":
        validate_pet_csrf()

        new_photo = None

        try:
            data = validate_pet_form(request.form)

            photo_file = request.files.get("photo")

            if photo_file and photo_file.filename:
                new_photo = save_pet_image(photo_file)

            pet = Pet(
                ownerID=owner.ownerID,
                **data,
                photoUrl=new_photo,
            )

            db.session.add(pet)
            db.session.commit()

        except (PetValidationError, PetImageError) as exc:
            db.session.rollback()
            flash(str(exc), "error")

        except IntegrityError:
            db.session.rollback()
            current_app.logger.exception(
                "Lỗi ràng buộc khi thêm thú cưng."
            )
            flash(
                "Dữ liệu thú cưng bị trùng hoặc không hợp lệ.",
                "error",
            )

        except Exception:
            db.session.rollback()
            current_app.logger.exception(
                "Không thể thêm thú cưng cho khách hàng."
            )
            flash(
                "Không thể thêm thú cưng. Vui lòng thử lại.",
                "error",
            )

        else:
            flash(
                "Đã thêm thú cưng cho khách hàng thành công!",
                "success",
            )

            if from_booking:
                return redirect(url_for("receptionist.appointment_create_form", pet_id=pet.petID))
            return redirect(
                url_for(
                    "receptionist.pet_detail",
                    pet_id=pet.petID,
                )
            )

        if new_photo:
            delete_pet_image(new_photo)

    return render_template(
        "receptionist/pets/create.html",
        from_booking=from_booking,
        owner=owner,
        customer=customer,
        species_list=species_list,
        breeds=breeds,
        form_data=(
            request.form
            if request.method == "POST"
            else {}
        ),
        csrf_token=pet_csrf_token(),
    )


@receptionist_bp.route(
    "/pets/<int:pet_id>/edit",
    methods=["GET", "POST"],
)
@role_required("RECEPTIONIST")
@permission_required("REC_PET_MANAGE")
def pet_edit(pet_id):
    """Chỉnh sửa hồ sơ thú cưng dành cho lễ tân."""

    if current_user.status != "ACTIVE":
        abort(403)

    pet = db.session.get(Pet, pet_id)
    if pet and pet.isTemporary:
        return redirect(url_for("receptionist.emergency_complete_pet",pet_id=pet_id))

    if (
        pet is None
        or pet.owner is None
        or pet.owner.user is None
        or not pet.owner.user.has_role("PET_OWNER")
    ):
        abort(404)

    species_list = (
        Species.query
        .filter_by(isActive=True)
        .order_by(Species.name)
        .all()
    )

    breeds = (
        Breed.query
        .filter_by(isActive=True)
        .order_by(Breed.name)
        .all()
    )

    if request.method == "GET":
        form_data = {
            "name": pet.name,
            "speciesID": str(pet.speciesID),
            "breedID": str(pet.breedID or ""),
            "sex": pet.sex or "UNKNOWN",
            "dateOfBirth": (
                pet.dateOfBirth.isoformat()
                if pet.dateOfBirth else ""
            ),
            "color": pet.color or "",
            "sterilized": (
                "" if pet.sterilized is None
                else "true" if pet.sterilized else "false"
            ),
            "microchipNumber": pet.microchipNumber or "",
            "allergies": pet.allergies or "",
            "chronicConditions": pet.chronicConditions or "",
            "note": pet.note or "",
        }

    else:
        validate_pet_csrf()
        form_data = request.form
        new_photo = None
        old_photo = pet.photoUrl

        try:
            data = validate_pet_form(
                request.form,
                current_pet=pet,
            )

            photo_file = request.files.get("photo")

            if photo_file and photo_file.filename:
                new_photo = save_pet_image(photo_file)

            for field, value in data.items():
                setattr(pet, field, value)

            if new_photo:
                pet.photoUrl = new_photo

            db.session.commit()

        except (PetValidationError, PetImageError) as exc:
            db.session.rollback()
            if new_photo:
                delete_pet_image(new_photo)
            flash(str(exc), "error")

        except IntegrityError:
            db.session.rollback()
            if new_photo:
                delete_pet_image(new_photo)
            current_app.logger.exception(
                "Dữ liệu thú cưng không hợp lệ."
            )
            flash(
                "Dữ liệu không hợp lệ hoặc mã microchip bị trùng.",
                "error",
            )

        except Exception:
            db.session.rollback()
            if new_photo:
                delete_pet_image(new_photo)
            current_app.logger.exception(
                "Không thể cập nhật thú cưng %s.",
                pet_id,
            )
            flash(
                "Không thể cập nhật hồ sơ. Vui lòng thử lại.",
                "error",
            )

        else:
            if new_photo and old_photo:
                delete_pet_image(old_photo)

            flash(
                "Đã cập nhật hồ sơ thú cưng thành công!",
                "success",
            )

            return redirect(
                url_for(
                    "receptionist.pet_detail",
                    pet_id=pet.petID,
                )
            )

    return render_template(
        "receptionist/pets/edit.html",
        pet=pet,
        owner=pet.owner,
        customer=pet.owner.user,
        species_list=species_list,
        breeds=breeds,
        form_data=form_data,
        csrf_token=pet_csrf_token(),
    )

@receptionist_bp.get("/appointments")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_VIEW")
def appointments():
    """Danh sách lịch hẹn: chỉ xem, không thay đổi trạng thái."""
    if current_user.status != "ACTIVE":
        abort(403)

    keyword = request.args.get("q", "").strip()[:100]
    selected_status = request.args.get("status", "").strip().upper()
    allowed_statuses = {
        "PENDING", "CONFIRMED", "CHECKED_IN", "IN_PROGRESS",
        "COMPLETED", "CANCELLED", "NO_SHOW",
    }
    if selected_status not in allowed_statuses:
        selected_status = ""

    selected_type = request.args.get("type", "").strip().upper()
    if selected_type not in {"SCHEDULED", "WALK_IN", "EMERGENCY"}:
        selected_type = ""

    date_text = request.args.get("date", "").strip()
    from datetime import date as date_type
    try:
        selected_date = date_type.fromisoformat(date_text) if date_text else None
    except ValueError:
        selected_date = None
        date_text = ""

    page = max(request.args.get("page", 1, type=int) or 1, 1)

    query = (
        db.session.query(Appointment)
        .join(Pet, Appointment.petID == Pet.petID)
        .outerjoin(OwnerProfile, Pet.ownerID == OwnerProfile.ownerID)
        .outerjoin(User, OwnerProfile.userID == User.userID)
    )

    # Thống kê toàn bộ lịch, độc lập với bộ lọc.
    now = datetime.now(ZoneInfo("Asia/Ho_Chi_Minh"))
    started = or_(Appointment.scheduledDate < now.date(),
        db.and_(Appointment.scheduledDate == now.date(),
                Appointment.startTime <= now.time().replace(tzinfo=None)))
    future = db.not_(started)
    pending = db.and_(Appointment.status == "PENDING", future)
    confirmed = db.and_(Appointment.status == "CONFIRMED", future)
    onsite = Appointment.status.in_(["CHECKED_IN", "IN_PROGRESS"])
    has_request = pending_cancel_expression(Appointment.appointmentID)
    has_proposal = pending_proposal_expression(Appointment.appointmentID, now)
    has_reschedule = pending_reschedule_expression(Appointment.appointmentID, now)
    attention = or_(db.and_(Appointment.status == "CONFIRMED", has_reschedule), db.and_(Appointment.status.in_(["PENDING", "CONFIRMED"]), has_proposal), db.and_(Appointment.status.in_(["PENDING", "CONFIRMED"]), started), db.and_(Appointment.status == "CONFIRMED", has_request))
    history = Appointment.status.in_(["COMPLETED", "CANCELLED", "NO_SHOW"])
    scopes = {"pending": db.and_(pending, db.not_(attention)),
              "confirmed": db.and_(confirmed, db.not_(attention)), "onsite": onsite,
              "attention": attention, "upcoming": db.and_(or_(pending, confirmed, onsite), db.not_(attention)),
              "history": history}
    stats = {"all": query.count()}
    for key in ("pending", "confirmed", "onsite", "attention"):
        stats[key] = query.filter(scopes[key]).count()
    scope = request.args.get("scope", "all")
    if scope not in scopes:
        scope = "all"
    else:
        query = query.filter(scopes[scope])

    if keyword:
        term = f"%{keyword}%"
        query = query.filter(or_(
            Appointment.appointmentCode.ilike(term),
            Pet.name.ilike(term),
            Pet.petCode.ilike(term),
            User.fullName.ilike(term),
            User.phone.ilike(term),
        ))
    if selected_status:
        query = query.filter(Appointment.status == selected_status)
    if selected_type:
        if selected_type == "WALK_IN":
            query = query.filter(or_(Appointment.appointmentType == "WALK_IN", db.and_(Appointment.appointmentType == "SCHEDULED", Appointment.intakeMode == "WALK_IN")))
        elif selected_type == "SCHEDULED":
            query = query.filter(Appointment.appointmentType == "SCHEDULED", Appointment.intakeMode != "WALK_IN")
        else:
            query = query.filter(Appointment.appointmentType == selected_type)
    if selected_date:
        query = query.filter(Appointment.scheduledDate == selected_date)

    pagination = query.order_by(
        db.case((attention, 0), (history, 2), else_=1),
        Appointment.scheduledDate.desc(),
        Appointment.startTime.desc(),
        Appointment.appointmentID.desc(),
    ).paginate(page=page, per_page=10, error_out=False)

    if page > max(1, pagination.pages):
        pagination = query.order_by(
            db.case((attention, 0), (history, 2), else_=1),
            Appointment.scheduledDate.desc(), Appointment.startTime.desc(),
            Appointment.appointmentID.desc(),
        ).paginate(page=max(1, pagination.pages), per_page=10, error_out=False)

    pending_ids = {row[0] for row in db.session.query(Appointment.appointmentID).filter(Appointment.appointmentID.in_([a.appointmentID for a in pagination.items]), has_request).all()}
    proposal_ids = {row[0] for row in db.session.query(Appointment.appointmentID).filter(Appointment.appointmentID.in_([a.appointmentID for a in pagination.items]), has_proposal).all()}
    reschedule_ids = {row[0] for row in db.session.query(Appointment.appointmentID).filter(Appointment.appointmentID.in_([a.appointmentID for a in pagination.items]), has_reschedule).all()}
    return render_template(
        "receptionist/appointments/index.html",
        appointments=pagination.items,
        pagination=pagination,
        keyword=keyword,
        selected_status=selected_status,
        selected_type=selected_type,
        stats=stats,
        scope=scope,
        appointment_policies={
            a.appointmentID: display_policy(a, now, a.appointmentID in pending_ids, a.appointmentID in proposal_ids, a.appointmentID in reschedule_ids)
            for a in pagination.items
        },
        selected_date=date_text,
    )
    
@receptionist_bp.get('/appointments/create')
@role_required('RECEPTIONIST')
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_create_select_owner():
    if current_user.status != 'ACTIVE':
        abort(403)

    keyword = request.args.get('q', '').strip()[:100]
    page = max(request.args.get('page', 1, type=int) or 1, 1)
    query = (
        db.session.query(OwnerProfile, User)
        .join(User, OwnerProfile.userID == User.userID)
        .filter(User.roles.any(Role.roleCode == 'PET_OWNER'))
    )
    if keyword:
        term = f'%{keyword}%'
        query = query.filter(or_(
            User.fullName.ilike(term),
            User.email.ilike(term),
            User.phone.ilike(term),
        ))
    pagination = query.order_by(User.fullName.asc(), OwnerProfile.ownerID.asc()).paginate(
        page=page, per_page=10, error_out=False
    )
    return render_template(
        'receptionist/appointments/select_owner.html',
        customers=pagination.items, pagination=pagination, keyword=keyword,
    )


@receptionist_bp.get('/appointments/create/owners/<int:owner_id>/pets')
@role_required('RECEPTIONIST')
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_create_select_pet(owner_id):
    if current_user.status != 'ACTIVE':
        abort(403)

    owner = (
        OwnerProfile.query.join(User, OwnerProfile.userID == User.userID)
        .filter(OwnerProfile.ownerID == owner_id)
        .filter(User.roles.any(Role.roleCode == 'PET_OWNER'))
        .first()
    )
    if owner is None:
        abort(404)

    pets = (
        Pet.query.filter_by(ownerID=owner.ownerID, status='ACTIVE')
        .order_by(Pet.name.asc(), Pet.petID.asc()).all()
    )
    return render_template(
        'receptionist/appointments/select_pet.html', owner=owner,
        customer=owner.user, pets=pets,
    )
    
@receptionist_bp.route('/appointments/create/pets/<int:pet_id>', methods=['GET', 'POST'])
@role_required('RECEPTIONIST')

@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_create_form(pet_id):
    if current_user.status != "ACTIVE":
        abort(403)

    if request.method == "POST":
        validate_customer_csrf()

    pet = _booking_active_pet(pet_id)
    if pet is None:
        abort(404)

    from app.booking.follow_ups import booking_context, can_book, pet_recommendations
    raw_follow_id = (request.form if request.method == "POST" else request.args).get("followUpID")
    follow_up = booking_context(raw_follow_id, pet_id=pet_id)
    from app.booking.vaccinations import booking_context as vaccine_context, pet_choices as vaccine_choices
    from app.vaccination import can_book as can_book_vaccine
    vaccination = vaccine_context((request.form if request.method == 'POST' else request.args).get('vaccinationID'),pet_id=pet_id)
    if vaccination:
        if follow_up:
            abort(400, description='Chỉ chọn một đề nghị tái khám hoặc một mũi tiêm.')
        if not can_book_vaccine(vaccination):
            if vaccination.nextAppointment:
                return redirect(url_for('receptionist.appointment_detail',appointment_id=vaccination.nextAppointmentID))
            abort(409, description='Mũi tiêm không còn cần đặt lịch.')
    if follow_up and request.method == "GET" and not can_book(follow_up):
        if follow_up.appointment and follow_up.appointment.status not in ("CANCELLED", "NO_SHOW"):
            return redirect(url_for("receptionist.appointment_detail", appointment_id=follow_up.appointmentID))
        abort(409, description="Đề nghị tái khám đã kết thúc.")

    services = bookable_services()
    data = request.form if request.method == "POST" else request.args
    if follow_up and request.method == "GET":
        from werkzeug.datastructures import MultiDict
        from app.models import MedicalVisit
        source_visit = db.session.get(MedicalVisit, follow_up.visitID)
        data = MultiDict(request.args)
        data.setdefault("serviceID", str(source_visit.appointment.serviceID) if source_visit.appointment and any(s["serviceID"] == source_visit.appointment.serviceID for s in services) else "")
        data.setdefault("scheduledDate", max(follow_up.scheduledDate, datetime.now(LOCAL_TZ).date()).isoformat())
        data.setdefault("veterinarianID", str(follow_up.veterinarianID or ""))
        data.setdefault("reason", ("Tái khám: " + follow_up.reason)[:2000])
    mode = data.get("intakeMode", "SCHEDULED")
    if vaccination and request.method == 'GET':
        from werkzeug.datastructures import MultiDict
        from app.booking.vaccinations import suggested_service_id
        data = MultiDict(data)
        data.setdefault('serviceID', suggested_service_id(vaccination, services))
        data.setdefault('scheduledDate',max(vaccination.nextDueDate,datetime.now(LOCAL_TZ).date()).isoformat())
        data.setdefault('reason','Tiêm phòng tiếp theo: '+vaccination.vaccine.name)
    service_id = data.get("serviceID", type=int)
    vet_id = data.get("veterinarianID", type=int)
    day_str = data.get("scheduledDate", "").strip()
    try:
        day = date.fromisoformat(day_str)
    except ValueError:
        day = None

    error = None
    if request.method == "POST":
        start = data.get("startTime", "")
        reason = data.get("reason", "").strip()
        source = data.get("bookingSource", "")
        if mode not in ("SCHEDULED", "WALK_IN"):
            error = "Hình thức tiếp nhận không hợp lệ."
        elif mode == "WALK_IN" and (source != "RECEPTION" or day != datetime.now(LOCAL_TZ).date()):
            error = "Khám trực tiếp chỉ áp dụng tại quầy trong ngày hôm nay."
        elif source not in ("RECEPTION", "PHONE"):
            error = "Nguồn đặt lịch không hợp lệ."
        elif not _reception_booking_day_valid(day):
            error = f"Ngày khám phải từ hôm nay đến {ONLINE_BOOKING_MAX_DAYS} ngày tới."
        elif not all(x is not None and 0 < x <= 9223372036854775807 for x in (service_id, vet_id)):
            error = "Vui lòng chọn dịch vụ và bác sĩ hợp lệ."
        elif not reason or len(reason) > 2000:
            error = "Vui lòng nhập lý do khám (tối đa 2000 ký tự)."
        else:
            try:
                start_at = datetime.combine(day, datetime.strptime(start, "%H:%M").time(), LOCAL_TZ)
                if start_at.strftime("%H:%M") != start:
                    raise ValueError()
            except ValueError:
                error = "Giờ khám không hợp lệ."

        if not error:
            try:
                lock_booking_day(day)
                pet = _booking_active_pet(pet_id, lock=True)
                if pet is None:
                    db.session.rollback()
                    flash("Thú cưng không còn khả dụng.", "warning")
                    return redirect(url_for("receptionist.appointment_create_select_owner"))

                # Khóa dòng dịch vụ để thời lượng không đổi giữa kiểm tra và lưu.
                selected = db.session.execute(text("""
                    SELECT "serviceID", "defaultDurationMinutes"
                    FROM clinic."services"
                    WHERE "serviceID" = :id AND "status" = 'ACTIVE'
                      AND "isBookable" = true AND "isEmergency" = false
                      AND "requiresVeterinarian" = true
                    FOR SHARE
                """), {"id": service_id}).mappings().first()
                if not selected or not selected["defaultDurationMinutes"] or selected["defaultDurationMinutes"] <= 0:
                    error = "Dịch vụ không còn khả dụng hoặc thời lượng không hợp lệ."
                elif mode == "WALK_IN" and day != datetime.now(LOCAL_TZ).date():
                    error = "Ngày tiếp nhận đã thay đổi. Vui lòng chọn lại."
                elif not _reception_booking_day_valid(day):
                    error = "Ngày khám không còn hợp lệ."
                else:
                    duplicate = find_duplicate_service_appointment(pet_id, service_id, day)
                    if duplicate is not None:
                        error = _reception_duplicate_message(duplicate)
                    elif start not in available_slots(service_id, day, pet_id, vet_id):
                        error = "Khung giờ vừa được đặt hoặc giữ chỗ. Vui lòng chọn lại."
                    else:
                        end_at = start_at + timedelta(minutes=duration_minutes(service_id, vet_id))
                        pricing.quoted_price(db.session.get(Service, service_id), start_at)
                        staff_id = db.session.execute(text("""
                            SELECT "staffID" FROM clinic."clinicStaff"
                            WHERE "userID" = :uid AND "status" = 'ACTIVE'
                        """), {"uid": current_user.userID}).scalar()
                        if not staff_id:
                            db.session.rollback()
                            abort(403)
                        if end_at.date() != day or start_at <= datetime.now(LOCAL_TZ):
                            error = "Giờ khám đã qua hoặc thời lượng không hợp lệ."
                        else:
                            appointment = Appointment(
                                appointmentCode="VM" + uuid.uuid4().hex[:16].upper(),
                                petID=pet_id, serviceID=service_id, veterinarianID=vet_id,
                                appointmentType="SCHEDULED", bookingSource=source, intakeMode=mode,
                                priority="NORMAL", scheduledDate=day,
                                startTime=start_at.time(), endTime=end_at.time(),
                                reason=reason, status="CONFIRMED",
                                confirmedByStaffID=staff_id,
                                confirmedAt=datetime.now(timezone.utc),
                                createdByUserID=current_user.userID,
                            )
                            db.session.add(appointment)
                            db.session.flush()
                            appointment_id = appointment.appointmentID
                            if follow_up:
                                from app.booking.follow_ups import attach
                                attach(str(follow_up.followUpID), appointment)
                            if vaccination:
                                from app.booking.vaccinations import attach as attach_vaccine
                                attach_vaccine(str(vaccination.vaccinationID),appointment)
                            db.session.commit()
                            if mode == "WALK_IN":
                                flash("Đã tạo lịch khám trực tiếp. Xác nhận khách có mặt để tiếp nhận vào hàng đợi.", "success")
                                return redirect(url_for("receptionist.appointment_detail", appointment_id=appointment_id))
                            flash("Đã tạo và xác nhận lịch hẹn thành công.", "success")
                            return redirect(url_for("receptionist.appointments"))
                db.session.rollback()
            except ValueError as exc:
                db.session.rollback()
                error = str(exc)
            except SQLAlchemyError:
                db.session.rollback()
                current_app.logger.exception("Failed to create appointment")
                error = "Không thể lưu lịch hẹn. Vui lòng thử lại."

    # Đọc lại dữ liệu hiển thị sau lỗi; JavaScript tải bác sĩ và giờ qua API.
    pet = _booking_active_pet(pet_id)
    if pet is None:
        flash("Thú cưng không còn khả dụng.", "warning")
        return redirect(url_for("receptionist.appointment_create_select_owner"))
    services = bookable_services()
    today = datetime.now(LOCAL_TZ).date()
    return render_template(
        "receptionist/appointments/create.html",
        pet=pet, services=services, vets=[], slots=[],
        selected_service=service_id, selected_vet=vet_id,
        selected_date=day_str, selected_time=data.get("startTime", ""),
        selected_source=data.get("bookingSource", "RECEPTION"),
        selected_mode=mode,
        reason=data.get("reason", ""), error=error,
        follow_up=follow_up, follow_up_choices=pet_recommendations(pet_id),
        vaccination=vaccination, vaccination_choices=vaccine_choices(pet_id),
        today=today, max_date=today + timedelta(days=ONLINE_BOOKING_MAX_DAYS),
        max_booking_days=ONLINE_BOOKING_MAX_DAYS,
        csrf_token=get_customer_csrf_token(),
    )


def _booking_active_pet(pet_id, lock=False):
    if not 0 < pet_id <= 9223372036854775807:
        return None
    query = (Pet.query.join(OwnerProfile, Pet.ownerID == OwnerProfile.ownerID)
             .join(User, OwnerProfile.userID == User.userID)
             .filter(Pet.petID == pet_id, Pet.status == "ACTIVE",
                     User.roles.any(Role.roleCode == "PET_OWNER")))
    if lock:
        query = query.populate_existing().with_for_update(of=Pet)
    return query.first()


def _reception_booking_day_valid(day):
    today = datetime.now(LOCAL_TZ).date()
    return day is not None and today <= day <= today + timedelta(days=ONLINE_BOOKING_MAX_DAYS)


def _reception_duplicate_message(duplicate):
    if duplicate["status"] == "TEMPORARY_HOLD":
        return ("Thú cưng đang có yêu cầu đổi lịch giữ chỗ cho cùng dịch vụ "
                "trong ngày. Vui lòng xử lý yêu cầu hiện tại.")
    return "Thú cưng đã có lịch cho cùng dịch vụ trong ngày. Vui lòng chọn ngày khác."


@receptionist_bp.get("/appointments/create/pets/<int:pet_id>/availability")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_create_availability(pet_id):
    from flask import jsonify

    def reply(payload, status=200):
        response = jsonify(payload)
        response.status_code = status
        response.headers["Cache-Control"] = "no-store"
        return response

    if current_user.status != "ACTIVE":
        return reply({"error": "Phiên đăng nhập không hợp lệ."}, 403)
    if _booking_active_pet(pet_id) is None:
        return reply({"error": "Thú cưng không còn khả dụng."}, 404)

    service_id = request.args.get("serviceID", type=int)
    vet_id = request.args.get("veterinarianID", type=int)
    day_str = request.args.get("scheduledDate", "").strip()
    if not service_id or not day_str:
        return reply({"vets": [], "slots": [], "message": "Vui lòng chọn dịch vụ và ngày khám."})
    try:
        day = date.fromisoformat(day_str)
    except ValueError:
        return reply({"error": "Ngày khám không hợp lệ."}, 400)
    if not _reception_booking_day_valid(day):
        return reply({"error": f"Ngày khám phải từ hôm nay đến {ONLINE_BOOKING_MAX_DAYS} ngày tới."}, 400)
    if not 0 < service_id <= 9223372036854775807:
        return reply({"error": "Dịch vụ không hợp lệ."}, 400)
    try:
        service = next((s for s in db.session.execute(SERVICES_SQL).mappings()
                        if s["serviceID"] == service_id), None)
        if not service or not service["defaultDurationMinutes"] or service["defaultDurationMinutes"] <= 0:
            return reply({"error": "Dịch vụ không còn khả dụng."}, 400)
        duplicate = find_duplicate_service_appointment(pet_id, service_id, day)
        if duplicate is not None:
            return reply({"vets": [], "slots": [], "selectedVet": None,
                          "duplicateBooking": True, "message": _reception_duplicate_message(duplicate)})
        vets = available_veterinarians(service_id, day, pet_id)
        selected = next((v for v in vets if v["id"] == vet_id), None)
        return reply({"vets": [{"id": str(v["id"]), "name": v["name"]} for v in vets],
                      "slots": selected["slots"] if selected else [],
                      "selectedVet": str(selected["id"]) if selected else None})
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Failed to load receptionist availability")
        return reply({"error": "Không thể tải lịch khám. Vui lòng thử lại."}, 500)


def _appointment_confirmation_options(appointment):
    """
    Kiểm tra điều kiện xác nhận và danh sách
    bác sĩ có thể tiếp nhận lịch hiện tại.
    """

    result = {
        "allowed": False,
        "message": "",
        "candidates": [],
        "selected_id": None,
    }

    if pending_request(appointment.appointmentID) is not None:
        result["message"] = "Lịch đang có yêu cầu chờ xử lý."
        return result

    if not can_receptionist_confirm(appointment):
        result["message"] = (
            "Lịch hẹn không còn đủ điều kiện xác nhận."
        )
        return result

    if not appointment.pet or appointment.pet.status != "ACTIVE":
        result["message"] = (
            "Thú cưng không còn ở trạng thái hoạt động."
        )
        return result

    duplicate = find_duplicate_service_appointment(
        pet_id=appointment.petID,
        service_id=appointment.serviceID,
        day=appointment.scheduledDate,
        exclude_appointment_id=appointment.appointmentID,
    )

    if duplicate:
        result["message"] = (
            "Thú cưng đã có lịch cùng dịch vụ trong ngày."
        )
        return result

    services = db.session.execute(
        SERVICES_SQL
    ).mappings().all()

    service = next(
        (
            item for item in services
            if item["serviceID"] == appointment.serviceID
        ),
        None,
    )

    if not service or not service["defaultDurationMinutes"]:
        result["message"] = (
            "Dịch vụ không còn khả dụng."
        )
        return result

    start_at = datetime.combine(appointment.scheduledDate, appointment.startTime, LOCAL_TZ)
    if not appointment.endTime or appointment.endTime <= appointment.startTime:
        result["message"] = "Lịch chưa có thời lượng hợp lệ; cần điều phối lại."
        return result
    duration = int((datetime.combine(appointment.scheduledDate, appointment.endTime, LOCAL_TZ)-start_at).total_seconds()//60)
    from app.booking.scheduling import available_doctors
    candidates = []
    for doctor, _, name in available_doctors(appointment.serviceID, appointment.scheduledDate):
        vid = doctor.veterinarianID
        if vid != appointment.veterinarianID and duration_minutes(appointment.serviceID, vid) != duration:
            continue
        if appointment.startTime.strftime("%H:%M") in available_slots(appointment.serviceID, appointment.scheduledDate, appointment.petID, vid, appointment.appointmentID, reserved_minutes=duration):
            if not any(v["id"] == vid for v in candidates):
                candidates.append({"id": vid, "name": name})

    preferred_id = appointment.preferredVeterinarianID

    if preferred_id is not None:
        candidates = [
            vet for vet in candidates
            if vet["id"] == preferred_id
        ]

        if not candidates:
            result["message"] = (
                "Bác sĩ chủ nuôi mong muốn không còn khả dụng. "
                "Cần liên hệ chủ nuôi để thống nhất thay đổi."
            )
            return result

    if not candidates:
        result["message"] = (
            "Không còn bác sĩ phù hợp tại khung giờ đã chọn."
        )
        return result

    candidate_ids = {
        vet["id"] for vet in candidates
    }

    if appointment.veterinarianID in candidate_ids:
        selected_id = appointment.veterinarianID
    else:
        selected_id = candidates[0]["id"]

    result.update({
        "allowed": True,
        "message": "Lịch hẹn đủ điều kiện xác nhận.",
        "candidates": candidates,
        "selected_id": selected_id,
    })

    return result

@receptionist_bp.get("/appointments/<int:appointment_id>")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_VIEW")
def appointment_detail(appointment_id):
    if current_user.status != "ACTIVE":
        abort(403)

    appointment = db.session.get(
        Appointment, appointment_id
    )

    if appointment is None:
        abort(404)

    service_row = db.session.get(Service, appointment.serviceID)
    service = service_option(service_row, datetime.combine(appointment.scheduledDate, appointment.startTime,
        ZoneInfo("Asia/Ho_Chi_Minh"))) if service_row else None

    veterinarian = db.session.execute(
        text("""
            SELECT u."fullName"
            FROM clinic."veterinarians" v
            JOIN clinic."clinicStaff" st
              ON st."staffID" = v."staffID"
            JOIN auth."users" u
              ON u."userID" = st."userID"
            WHERE v."veterinarianID" = :vet_id
        """),
        {"vet_id": appointment.veterinarianID}
    ).mappings().first() if appointment.veterinarianID else None

    preferred_veterinarian = None

    if appointment.preferredVeterinarianID is not None:
        preferred_veterinarian = db.session.execute(
            text("""
                SELECT u."fullName"
                FROM clinic."veterinarians" v
                JOIN clinic."clinicStaff" st
                  ON st."staffID" = v."staffID"
                JOIN auth."users" u
                  ON u."userID" = st."userID"
                WHERE v."veterinarianID" = :vet_id
            """),
            {
                "vet_id": appointment.preferredVeterinarianID
            }
        ).mappings().first()

    now = local_now()

    policy = get_appointment_policy(
        appointment,
        now
    )

    confirmation_options = (
        _appointment_confirmation_options(appointment)
    )
    
    try:
        if expire_for_appointment(appointment):
            db.session.commit()
    except (RequestError, SQLAlchemyError):
        db.session.rollback()
        current_app.logger.exception('Request expiry reconciliation failed')
    active_request = pending_request(appointment.appointmentID)
    from app.receptionist.emergency import services_query as emergency_services_query
    from app.booking.follow_ups import linked_recommendation
    return render_template(
        "receptionist/appointments/detail.html",
        linked_follow_up=linked_recommendation(appointment.appointmentID),
        proposal_info=proposal_display(active_request),
        can_propose=proposal_eligible(appointment, now),
        proposal_max_date=now.date() + timedelta(days=90),
        open_request=active_request,
        request_history=request_history(appointment.appointmentID),

        appointment=appointment,
        service=service,
        veterinarian=veterinarian,
        preferred_veterinarian=preferred_veterinarian,

        queue_entry=appointment.queueEntry,
        emergency_services=emergency_services_query().all()
            if appointment.status=="CHECKED_IN" and appointment.appointmentType!="EMERGENCY" else [],
        reception_options=reception_options(appointment),

        policy=policy,
        confirmation_options=confirmation_options,

        appointment_version=appointment.updatedAt.isoformat(),

        today=now.date(),
        csrf_token=get_customer_csrf_token(),
    )

@receptionist_bp.post("/appointments/<int:appointment_id>/check-in")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_check_in(appointment_id):
    validate_customer_csrf()
    if current_user.status != "ACTIVE":
        abort(403)
    if not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    try:
        number = check_in(appointment_id, request.form.get('appointment_version',''), current_user,
                          request.form.get('choice',''), request.form.get('present')=='1', request.form.get('consent')=='1')
        db.session.commit()
        flash(f"Đã tiếp nhận. Số thứ tự: {number:03d}.", "success")
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), "warning")
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Check-in failed")
        flash("Không thể tiếp nhận. Vui lòng thử lại.", "danger")
    return redirect(url_for('receptionist.appointment_detail', appointment_id=appointment_id))


@receptionist_bp.get("/appointments/queue")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_VIEW")
def appointment_queue():
    if current_user.status != "ACTIVE":
        abort(403)

    # Ngày hiện tại theo múi giờ Việt Nam
    vietnam_tz = ZoneInfo("Asia/Ho_Chi_Minh")
    today = datetime.now(vietnam_tz).date()

    # Lấy điều kiện lọc
    day_str = request.args.get("date", "").strip()
    selected_status = request.args.get("status", "").strip().upper()

    try:
        selected_day = (
            date.fromisoformat(day_str)
            if day_str else today
        )
    except ValueError:
        selected_day = today

    allowed_statuses = QUEUE_STATUSES

    if selected_status not in allowed_statuses:
        selected_status = ""

    # Lấy danh sách hàng đợi theo ngày
    query = (
        db.session.query(QueueEntry)
        .join(Appointment,Appointment.appointmentID==QueueEntry.appointmentID)
        .filter(QueueEntry.queueDate == selected_day)
    )

    if selected_status:
        query = query.filter(
            QueueEntry.status == selected_status
        )

    entries = (
        query.order_by(
            (Appointment.appointmentType=="EMERGENCY").desc(),
            QueueEntry.queueNumber.asc(),
            QueueEntry.queueEntryID.asc()
        ).all()
    )

    # Thống kê theo trạng thái (không phụ thuộc bộ lọc)
    counts = dict(
        db.session.query(
            QueueEntry.status,
            func.count(QueueEntry.queueEntryID)
        )
        .filter(QueueEntry.queueDate == selected_day)
        .group_by(QueueEntry.status)
        .all()
    )

    # Lấy danh sách ID bác sĩ từ các lịch hẹn
    vet_ids = list({
        entry.appointment.veterinarianID
        for entry in entries
        if entry.appointment.veterinarianID is not None
    })

    vet_names = {}

    if vet_ids:
        vet_rows = db.session.execute(
            text("""
                SELECT
                    v."veterinarianID" AS id,
                    u."fullName" AS name
                FROM clinic."veterinarians" v
                JOIN clinic."clinicStaff" st
                    ON st."staffID" = v."staffID"
                JOIN auth."users" u
                    ON u."userID" = st."userID"
                WHERE v."veterinarianID" IN :vet_ids
            """).bindparams(
                bindparam("vet_ids", expanding=True)
            ),
            {"vet_ids": vet_ids}
        ).mappings().all()

        vet_names = {
            row["id"]: row["name"]
            for row in vet_rows
        }

    # Render giao diện hàng đợi
    emergency_entries = [entry for entry in entries if entry.appointment.appointmentType == "EMERGENCY"]
    routine_entries = [entry for entry in entries if entry.appointment.appointmentType != "EMERGENCY"]
    emergency_pending_count = Appointment.query.filter_by(appointmentType="EMERGENCY",
        status="CHECKED_IN", veterinarianID=None).count()
    return render_template(
        "receptionist/appointments/queue.html",
        entries=entries,
        emergency_entries=emergency_entries,
        routine_entries=routine_entries,
        emergency_pending_count=emergency_pending_count,
        selected_day=selected_day,
        selected_status=selected_status,
        total_count=sum(counts.values()),
        waiting_count=counts.get("WAITING", 0),
        in_progress_count=counts.get("IN_SERVICE", 0),
        vet_names=vet_names,
        vietnam_tz=vietnam_tz,
    )

@receptionist_bp.post("/appointments/<int:appointment_id>/confirm")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_confirm(appointment_id):

    if current_user.status != "ACTIVE":
        abort(403)

    validate_customer_csrf()

    detail_url = url_for(
        "receptionist.appointment_detail",
        appointment_id=appointment_id,
    )

    submitted_version = request.form.get(
        "appointment_version", ""
    )

    selected_vet_id = request.form.get(
        "veterinarianID",
        type=int,
    )

    try:
        # Lấy ngày khám hiện tại từ database.
        appointment_day = db.session.execute(
            db.select(Appointment.scheduledDate)
            .where(
                Appointment.appointmentID == appointment_id
            )
        ).scalar_one_or_none()

        if appointment_day is None:
            abort(404)

        # Dùng chung khóa với chức năng đặt và sửa lịch.
        lock_booking_day(appointment_day)

        # Đọc lại dữ liệu mới nhất sau khi khóa.
        appointment = (
            db.session.query(Appointment)
            .filter(
                Appointment.appointmentID == appointment_id
            )
            .populate_existing()
            .with_for_update(of=Appointment)
            .first()
        )

        if appointment is None:
            db.session.rollback()
            abort(404)

        # Chủ nuôi có thể vừa đổi ngày khám.
        if appointment.scheduledDate != appointment_day:
            db.session.rollback()

            flash(
                "Ngày khám đã được thay đổi. "
                "Vui lòng kiểm tra lại thông tin lịch hẹn.",
                "warning",
            )

            return redirect(detail_url)

        # Kiểm tra dữ liệu mà lễ tân đã xem.
        if (
            not submitted_version
            or submitted_version
            != appointment.updatedAt.isoformat()
        ):
            db.session.rollback()

            flash(
                "Thông tin lịch hẹn vừa được cập nhật. "
                "Vui lòng kiểm tra lại trước khi xác nhận.",
                "warning",
            )

            return redirect(detail_url)

        # Kiểm tra lại toàn bộ điều kiện nghiệp vụ.
        options = _appointment_confirmation_options(
            appointment
        )

        if not options["allowed"]:
            db.session.rollback()

            flash(
                options["message"],
                "warning",
            )

            return redirect(detail_url)

        candidate_ids = {
            vet["id"]
            for vet in options["candidates"]
        }

        # Không tin ID bác sĩ gửi từ trình duyệt.
        if selected_vet_id not in candidate_ids:
            db.session.rollback()

            flash(
                "Bác sĩ đã chọn không còn khả dụng. "
                "Vui lòng kiểm tra và chọn lại bác sĩ.",
                "warning",
            )

            return redirect(detail_url)

        # Xác định nhân viên lễ tân đang xử lý.
        staff_id = db.session.execute(
            text("""
                SELECT "staffID"
                FROM clinic."clinicStaff"
                WHERE "userID" = :user_id
                  AND "status" = 'ACTIVE'
            """),
            {
                "user_id": current_user.userID
            }
        ).scalar()

        if staff_id is None:
            db.session.rollback()
            abort(403)

        # Kiểm tra thời gian lần cuối trước khi cập nhật.
        if not can_receptionist_confirm(appointment):
            db.session.rollback()

            flash(
                "Lịch hẹn đã đến hoặc quá giờ khám.",
                "warning",
            )

            return redirect(detail_url)

        now = datetime.now(timezone.utc)

        # Chính thức phân công bác sĩ.
        previous_vet_id = appointment.veterinarianID
        appointment.veterinarianID = selected_vet_id

        appointment.status = "CONFIRMED"
        appointment.confirmedByStaffID = staff_id
        appointment.confirmedAt = now
        appointment.updatedAt = now

        from app.manager.leave_service import refresh_appointment_impacts
        refresh_appointment_impacts(appointment, "RECEPTIONIST", staff_id)
        from app.notifications.services import appointment_coordinated
        appointment_coordinated(appointment, previous_vet_id, confirmed=True)
        db.session.commit()

        flash(
            "Đã xác nhận lịch hẹn và phân công "
            "bác sĩ thành công.",
            "success",
        )

    except SQLAlchemyError:

        db.session.rollback()

        current_app.logger.exception(
            "Failed to confirm appointment %s",
            appointment_id,
        )

        flash(
            "Không thể xác nhận lịch hẹn. "
            "Vui lòng thử lại.",
            "danger",
        )

    return redirect(detail_url)


@receptionist_bp.post("/appointments/<int:appointment_id>/reject")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_reject(appointment_id):

    if current_user.status != "ACTIVE":
        abort(403)

    validate_customer_csrf()

    if not 0 < appointment_id <= 9223372036854775807:
        abort(404)

    detail_url = url_for(
        "receptionist.appointment_detail",
        appointment_id=appointment_id,
    )

    submitted_version = request.form.get(
        "appointment_version", ""
    )

    reason = request.form.get(
        "cancelReason", ""
    ).strip()

    if not reason or len(reason) > 2000:
        flash(
            "Vui lòng nhập lý do từ chối hoặc hủy lịch "
            "(tối đa 2000 ký tự).",
            "warning",
        )
        return redirect(detail_url)

    try:
        old_day = (
            db.session.query(Appointment.scheduledDate)
            .filter(
                Appointment.appointmentID == appointment_id
            )
            .scalar()
        )

        if old_day is None:
            db.session.rollback()
            abort(404)

        lock_booking_day(old_day)

        appointment = (
            db.session.query(Appointment)
            .filter(
                Appointment.appointmentID == appointment_id
            )
            .populate_existing()
            .with_for_update(of=Appointment)
            .populate_existing()
            .first()
        )

        if appointment is None:
            db.session.rollback()
            abort(404)

        if appointment.scheduledDate != appointment_day:
            db.session.rollback()
            abort(409, description="Ngày hẹn vừa thay đổi. Vui lòng mở lại lịch trước khi xác nhận.")

        if (
            appointment.scheduledDate != old_day
            or not submitted_version
            or submitted_version
            != appointment.updatedAt.isoformat()
        ):
            db.session.rollback()
            flash(
                "Thông tin lịch hẹn vừa thay đổi. "
                "Vui lòng kiểm tra lại.",
                "warning",
            )
            return redirect(detail_url)

        if (
            appointment.status != "PENDING"
            or appointment.bookingSource != "ONLINE"
            or appointment.appointmentType != "SCHEDULED"
            or appointment.checkedInAt is not None
            or appointment.queueEntry is not None
        ):
            db.session.rollback()
            flash(
                "Lịch không còn đủ điều kiện "
                "từ chối hoặc hủy.",
                "warning",
            )
            return redirect(detail_url)

        staff_id = db.session.execute(
            text("""
                SELECT "staffID"
                FROM clinic."clinicStaff"
                WHERE "userID" = :user_id
                  AND "status" = 'ACTIVE'
            """),
            {"user_id": current_user.userID}
        ).scalar()

        if staff_id is None:
            db.session.rollback()
            abort(403)

        now = local_now()

        if pending_request(appointment_id) is not None:
            db.session.rollback()
            flash("Cần giải quyết yêu cầu hiện tại trước khi hủy lịch.", "warning")
            return redirect(detail_url)

        is_overdue = has_appointment_started(
            appointment, now
        )

        appointment.status = "CANCELLED"
        appointment.cancelReason = reason
        appointment.cancelledAt = now.astimezone(
            timezone.utc
        )
        appointment.updatedAt = appointment.cancelledAt

        from app.manager.leave_service import refresh_appointment_impacts
        db.session.flush()
        refresh_appointment_impacts(appointment,"RECEPTIONIST",staff_id)

        db.session.commit()

        flash(
            "Đã hủy lịch hẹn quá giờ."
            if is_overdue
            else "Đã từ chối yêu cầu đặt lịch.",
            "success",
        )

    except HTTPException:
        db.session.rollback()
        raise
    except SQLAlchemyError:
        db.session.rollback()

        current_app.logger.exception(
            "Failed to reject/cancel appointment %s",
            appointment_id,
        )

        flash(
            "Không thể xử lý lịch hẹn. "
            "Vui lòng thử lại.",
            "danger",
        )

    return redirect(detail_url)


# receptionist - mark appointment no_show

@receptionist_bp.post(
    "/appointments/<int:appointment_id>/no-show"
)
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_no_show(appointment_id):

    if current_user.status != "ACTIVE":
        abort(403)

    validate_customer_csrf()

    if not 0 < appointment_id <= 9223372036854775807:
        abort(404)

    detail_url = url_for(
        "receptionist.appointment_detail",
        appointment_id=appointment_id,
    )

    submitted_version = request.form.get(
        "appointment_version", ""
    )

    if request.form.get("confirm_no_show") != "1":
        flash(
            "Vui lòng xác nhận khách và thú cưng "
            "không đến phòng khám.",
            "warning",
        )
        return redirect(detail_url)

    try:
        # 1. Lấy ngày khám trước khi khóa giao dịch.
        old_day = (
            db.session.query(Appointment.scheduledDate)
            .filter(
                Appointment.appointmentID == appointment_id
            )
            .scalar()
        )

        if old_day is None:
            db.session.rollback()
            abort(404)

        # 2. Khóa theo ngày, sau đó khóa lịch hẹn.
        lock_booking_day(old_day)

        appointment = (
            db.session.query(Appointment)
            .filter(
                Appointment.appointmentID == appointment_id
            )
            .populate_existing()
            .with_for_update(of=Appointment)
            .first()
        )

        if appointment is None:
            db.session.rollback()
            abort(404)

        # 3. Kiểm tra dữ liệu cũ.
        if (
            appointment.scheduledDate != old_day
            or not submitted_version
            or submitted_version
            != appointment.updatedAt.isoformat()
        ):
            db.session.rollback()
            flash(
                "Lịch hẹn vừa thay đổi. "
                "Vui lòng kiểm tra lại.",
                "warning",
            )
            return redirect(detail_url)

        # 4. Kiểm tra nhân viên lễ tân.
        staff_id = db.session.execute(
            text("""
                SELECT "staffID"
                FROM clinic."clinicStaff"
                WHERE "userID" = :user_id
                  AND "status" = 'ACTIVE'
            """),
            {"user_id": current_user.userID}
        ).scalar()

        if staff_id is None:
            db.session.rollback()
            abort(403)

        if pending_request(appointment_id) is not None:
            db.session.rollback()
            flash("Cần giải quyết yêu cầu lịch hẹn đang chờ trước khi tiếp nhận hoặc ghi nhận không đến.", "warning")
            return redirect(url_for("receptionist.appointment_detail", appointment_id=appointment_id))

        # 5. Kiểm tra bản ghi hàng đợi thực tế.
        existing_queue = (
            db.session.query(QueueEntry.queueEntryID)
            .filter(
                QueueEntry.appointmentID == appointment_id
            )
            .first()
        )

        if existing_queue is not None:
            db.session.rollback()
            flash(
                "Lịch hẹn đã có thông tin tiếp nhận. "
                "Không thể ghi nhận khách không đến.",
                "warning",
            )
            return redirect(detail_url)

        # 6. Kiểm tra lại nghiệp vụ tại thời điểm lưu.
        now = local_now()

        if not can_receptionist_mark_no_show(
            appointment, now
        ):
            db.session.rollback()
            flash(
                "Lịch hẹn không đủ điều kiện "
                "ghi nhận khách không đến.",
                "warning",
            )
            return redirect(detail_url)

        # 7. Chỉ cập nhật trạng thái và thời gian cập nhật.
        appointment.status = "NO_SHOW"
        appointment.updatedAt = now.astimezone(
            timezone.utc
        )

        db.session.commit()

        flash(
            "Đã ghi nhận khách không đến. "
            "Lịch hẹn được chuyển vào lịch sử.",
            "success",
        )

    except SQLAlchemyError:
        db.session.rollback()

        current_app.logger.exception(
            "Failed to mark appointment NO_SHOW %s",
            appointment_id,
        )

        flash(
            "Không thể ghi nhận khách không đến. "
            "Vui lòng thử lại.",
            "danger",
        )

    return redirect(detail_url)



@receptionist_bp.post("/appointments/<int:appointment_id>/cancel-request/<int:request_id>/resolve")
@role_required("RECEPTIONIST")
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_resolve_cancel_request(appointment_id, request_id):
    if current_user.status != "ACTIVE":
        abort(403)
    validate_customer_csrf()
    if not all(0 < value <= 9223372036854775807 for value in (appointment_id, request_id)):
        abort(404)
    action = request.form.get("action", "")
    if action not in ("ACCEPTED", "REJECTED", "INVALIDATED"):
        abort(400)
    try:
        resolve_cancel_request(
            appointment_id, request_id,
            request.form.get("appointment_version", ""), current_user,
            action, request.form.get("response_note", ""),
            consent=request.form.get("consent") == "1",
        )
        db.session.commit()
        flash({"ACCEPTED": "Đã chấp thuận hủy lịch.",
               "REJECTED": "Đã từ chối yêu cầu hủy.",
               "INVALIDATED": "Đã đóng yêu cầu hủy. Kiểm tra điều kiện tiếp nhận trước khi check-in."}[action], "success")
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), "warning")
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Resolve cancellation request failed")
        flash("Không thể xử lý yêu cầu. Vui lòng thử lại.", "danger")
    return redirect(url_for("receptionist.appointment_detail", appointment_id=appointment_id))


@receptionist_bp.get('/appointments/<int:appointment_id>/proposal-options')
@role_required('RECEPTIONIST')
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_proposal_options(appointment_id):
    from flask import jsonify
    if not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    a = db.session.get(Appointment, appointment_id)
    if a is None:
        abort(404)
    try:
        require_actor(a, current_user, 'RECEPTIONIST')
        active = pending_request(appointment_id)
        parent = request.args.get('parent_id', '')
        if active and not (active.requestType == 'RESCHEDULE' and parent == str(active.requestID)):
            raise RequestError('Lịch đang có yêu cầu chờ xử lý.')
        if parent and not active:
            raise RequestError('Yêu cầu không còn hiệu lực.')
        if request.args.get('version') != a.updatedAt.isoformat():
            raise RequestError('Lịch vừa thay đổi. Vui lòng tải lại trang.')
        day = date.fromisoformat(request.args.get('day', ''))
        from app.booking.appointment_request_policy import calculate_request_timing, current_work_session, LOCAL_TZ, local
        now = database_now()
        vets, duration = proposal_options(a, day, now, browse=True)
        original = datetime.combine(a.scheduledDate, a.startTime, LOCAL_TZ)
        for vet in vets:
            vet['sendable'] = [slot for slot in vet['slots'] if calculate_request_timing(
                'CHANGE_PROPOSAL', now, original,
                datetime.combine(day, datetime.strptime(slot, '%H:%M').time(), LOCAL_TZ), a.status)]
        return jsonify(vets=vets, duration=duration, in_session=current_work_session(now) is not None), 200, {'Cache-Control': 'no-store'}
    except RequestError as exc:
        return jsonify(error=str(exc)), 400
    except ValueError:
        return jsonify(error='Ngày khám không hợp lệ.'), 400


@receptionist_bp.post('/appointments/<int:appointment_id>/change-proposal')
@role_required('RECEPTIONIST')
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_change_proposal(appointment_id):
    validate_customer_csrf()
    if not 0 < appointment_id <= 9223372036854775807:
        abort(404)
    try:
        day = date.fromisoformat(request.form.get('day', ''))
        vet_id = int(request.form.get('vet_id', ''))
        if not 0 < vet_id <= 9223372036854775807:
            raise ValueError()
        parent = request.form.get('parent_id', '')
        parent_id = int(parent) if parent else None
        if parent_id is not None and not 0 < parent_id <= 9223372036854775807:
            raise ValueError()
        create_change_proposal(appointment_id, request.form.get('appointment_version', ''), current_user, day, vet_id, request.form.get('slot', ''), request.form.get('reason', ''), parent_id=parent_id)
        db.session.commit()
        flash('Đã gửi đề xuất thay đổi lịch cho chủ nuôi.', 'success')
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), 'warning')
    except ValueError:
        db.session.rollback()
        flash('Thông tin đề xuất không hợp lệ.', 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Create change proposal failed')
        flash('Không thể gửi đề xuất. Vui lòng thử lại.', 'danger')
    return redirect(url_for('receptionist.appointment_detail', appointment_id=appointment_id))


@receptionist_bp.post('/appointments/<int:appointment_id>/reschedule/<int:request_id>/resolve')
@role_required('RECEPTIONIST')
@permission_required("REC_APPOINTMENT_MANAGE")
def appointment_resolve_reschedule(appointment_id, request_id):
    validate_customer_csrf()
    if not all(0 < v <= 9223372036854775807 for v in (appointment_id, request_id)):
        abort(404)
    try:
        action = resolve_reschedule(appointment_id, request_id, request.form.get('appointment_version', ''), current_user, request.form.get('action', ''), request.form.get('response_note', ''))
        db.session.commit()
        flash('Đã chấp thuận đổi lịch.' if action == 'ACCEPTED' else 'Đã từ chối yêu cầu đổi lịch.', 'success')
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Resolve reschedule failed')
        flash('Không thể xử lý yêu cầu. Vui lòng thử lại.', 'danger')
    return redirect(url_for('receptionist.appointment_detail', appointment_id=appointment_id))


from app.booking.appointment_request_service import withdraw_change_request, expire_for_appointment

@receptionist_bp.post('/appointments/<int:appointment_id>/requests/<int:request_id>/withdraw')
@role_required('RECEPTIONIST')
@permission_required("REC_APPOINTMENT_MANAGE")
def withdraw_proposal(appointment_id, request_id):
    if not all(0 < v <= 9223372036854775807 for v in (appointment_id, request_id)):
        abort(404)
    validate_customer_csrf()
    try:
        result = withdraw_change_request(appointment_id, request_id, request.form.get('appointment_version', ''), current_user, 'CHANGE_PROPOSAL')
        db.session.commit()
        flash('Đã rút yêu cầu. Lịch hiện tại giữ nguyên.' if result == 'WITHDRAWN' else 'Yêu cầu đã hết hạn.', 'success' if result == 'WITHDRAWN' else 'warning')
    except RequestError as exc:
        db.session.rollback()
        flash(str(exc), 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Withdraw change request failed')
        flash('Không thể rút yêu cầu. Vui lòng thử lại.', 'danger')
    return redirect(url_for('receptionist.appointment_detail', appointment_id=appointment_id))
