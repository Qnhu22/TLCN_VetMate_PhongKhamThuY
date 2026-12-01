from functools import wraps
from math import ceil
from types import SimpleNamespace

from flask import abort, current_app, flash, redirect, render_template, request, url_for
from flask_login import current_user
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager import staff_service as service
from app.models import ClinicStaff, Role, Specialty, User, Veterinarian, VeterinarianSpecialty


def staff_required(permission):
    def decorate(view):
        @wraps(view)
        @manager_required(permission)
        def wrapped(*args, **kwargs):
            service.require_schema(write=request.method == "POST")
            return view(*args, **kwargs)
        return wrapped
    return decorate


def pagination(query, page, per_page=10):
    total = db.session.scalar(db.select(db.func.count()).select_from(query.order_by(None).subquery()))
    pages = max(1, ceil(total / per_page))
    page = min(max(page, 1), pages)
    return SimpleNamespace(items=db.session.execute(query.offset((page - 1) * per_page).limit(per_page)).all(),
                           page=page, pages=pages, total=total, has_prev=page > 1, has_next=page < pages)


def failure(error):
    db.session.rollback()
    if isinstance(error, IntegrityError):
        return "Dữ liệu bị trùng hoặc vừa thay đổi. Kiểm tra mã/tài khoản/tên chuyên môn rồi thử lại."
    if isinstance(error, SQLAlchemyError):
        current_app.logger.exception("Không thể lưu nghiệp vụ nhân sự quản lý")
        return "Không thể lưu hồ sơ. Dữ liệu và nhật ký đã được hoàn tác; hãy thử lại."
    return str(error)


def profile_destination(staff_id):
    return url_for("manager.staff_detail" if current_user.has_permission("QLPK_STAFF_VIEW")
                   else "manager.staff_edit", staff_id=staff_id)


@manager_bp.get("/staff")
@staff_required("QLPK_STAFF_VIEW")
def staff_list():
    return render_roster(False)


@manager_bp.get("/veterinarians")
@staff_required("QLPK_STAFF_VIEW")
def veterinarians():
    return render_roster(True)


def render_roster(doctors_only):
    keyword = request.args.get("q", "").strip()
    staff_type = "VETERINARIAN" if doctors_only else request.args.get("type", "")
    status = request.args.get("status", "")
    if len(keyword) > 100 or (staff_type and staff_type not in service.STAFF_TYPES) or status not in ("", "ACTIVE", "INACTIVE"):
        abort(400, description="Bộ lọc nhân sự không hợp lệ.")
    query = db.select(ClinicStaff, User.fullName, User.email, Veterinarian).join(User, User.userID == ClinicStaff.userID)
    query = query.outerjoin(Veterinarian, Veterinarian.staffID == ClinicStaff.staffID)
    if keyword:
        query = query.where(db.or_(ClinicStaff.staffCode.ilike(f"%{keyword}%"), User.fullName.ilike(f"%{keyword}%")))
    if staff_type:
        query = query.where(ClinicStaff.staffType == staff_type)
    if status:
        query = query.where(ClinicStaff.status == status)
    selected_specialty = request.args.get("specialty", "")
    if selected_specialty:
        try:
            specialty_id = int(selected_specialty)
            if not 0 < specialty_id <= 9223372036854775807:
                raise ValueError
        except ValueError:
            abort(400, description="Bộ lọc chuyên môn không hợp lệ.")
        query = query.where(db.exists(db.select(1).where(VeterinarianSpecialty.veterinarianID == Veterinarian.veterinarianID,
                                                         VeterinarianSpecialty.specialtyID == specialty_id)))
    rows = pagination(query.order_by(ClinicStaff.staffID.desc()), request.args.get("page", 1, type=int) or 1)
    return render_template("manager/staff_list.html", pagination=rows, doctors_only=doctors_only,
        staff_types=service.STAFF_TYPES, keyword=keyword, selected_type=staff_type, selected_status=status,
        selected_specialty=selected_specialty, specialties=db.session.scalars(db.select(Specialty).order_by(Specialty.name)).all())


def render_profile_form(staff_id=None, error=None):
    staff, vet = service.profile(staff_id) if staff_id else (None, None)
    if staff:
        user = db.session.get(User, staff.userID)
        choices = []
    else:
        user = None
        choices = db.session.scalars(db.select(User).where(User.status == "ACTIVE",
            User.roles.any(db.and_(Role.isActive.is_(True), Role.roleCode.in_(service.CREATE_TYPES))),
            ~db.exists(db.select(1).where(ClinicStaff.userID == User.userID))).order_by(User.fullName)).all()
    values = request.form if request.method == "POST" else {
        **({key: getattr(staff, key) or "" for key in ("staffCode", "hireDate", "note", "staffType")} if staff else {}),
        **({key: getattr(vet, key) if getattr(vet, key) is not None else "" for key in
            ("licenseNumber", "yearsExperience", "bio", "consultationNote")} if vet else {})}
    return render_template("manager/staff_form.html", staff=staff, vet=vet, user=user, users=choices,
        values=values, error=error, create_types=service.CREATE_TYPES, staff_types=service.STAFF_TYPES,
        revision=service.revision("staff", staff) if staff else None)


@manager_bp.route("/staff/create", methods=["GET", "POST"])
@staff_required("QLPK_STAFF_MANAGE")
def staff_create():
    error = None
    if request.method == "POST":
        try:
            staff_id = service.save_profile(request.form)
        except (ValueError, SQLAlchemyError) as exc:
            error = failure(exc)
        else:
            flash("Đã tạo hồ sơ nhân viên và nhật ký nghiệp vụ.", "success")
            return redirect(profile_destination(staff_id), code=303)
    return render_profile_form(error=error)


@manager_bp.route("/staff/<int:staff_id>/edit", methods=["GET", "POST"])
@staff_required("QLPK_STAFF_MANAGE")
def staff_edit(staff_id):
    error = None
    if request.method == "POST":
        try:
            service.save_profile(request.form, staff_id)
        except (ValueError, SQLAlchemyError) as exc:
            error = failure(exc)
        else:
            flash("Đã cập nhật hồ sơ nghiệp vụ; tài khoản đăng nhập được giữ nguyên.", "success")
            return redirect(profile_destination(staff_id), code=303)
    return render_profile_form(staff_id, error)


@manager_bp.get("/staff/<int:staff_id>")
@staff_required("QLPK_STAFF_VIEW")
def staff_detail(staff_id):
    staff, vet = service.profile(staff_id)
    links = [] if vet is None else db.session.execute(db.select(Specialty, VeterinarianSpecialty.isPrimary)
        .join(VeterinarianSpecialty, VeterinarianSpecialty.specialtyID == Specialty.specialtyID)
        .where(VeterinarianSpecialty.veterinarianID == vet.veterinarianID).order_by(Specialty.name)).all()
    return render_template("manager/staff_detail.html", staff=staff, vet=vet, user=db.session.get(User, staff.userID),
        staff_types=service.STAFF_TYPES, impact=service.impact([vet.veterinarianID]) if vet else service.impact([]),
        links=links, all_specialties=db.session.scalars(db.select(Specialty).order_by(Specialty.name)).all(),
        assigned_ids={row[0].specialtyID for row in links}, primary_id=next((s.specialtyID for s, p in links if p), None),
        revision=service.revision("staff", staff), vet_revision=service.revision("vet", vet) if vet else None)


@manager_bp.post("/staff/<int:staff_id>/status")
@staff_required("QLPK_STAFF_MANAGE")
def staff_status(staff_id):
    return change_staff_status(staff_id, False)


@manager_bp.post("/staff/<int:staff_id>/veterinarian-status")
@staff_required("QLPK_STAFF_MANAGE")
def veterinarian_status(staff_id):
    return change_staff_status(staff_id, True)


def change_staff_status(staff_id, vet_only):
    try:
        service.set_status(staff_id, request.form.get("status", ""), request.form.get("revision", ""),
                           request.form.get("reason", ""), veterinarian_only=vet_only)
    except (ValueError, SQLAlchemyError) as exc:
        flash(failure(exc), "error")
    else:
        flash("Đã xử lý trạng thái hồ sơ nghiệp vụ.", "success")
    return redirect(profile_destination(staff_id), code=303)


@manager_bp.post("/staff/<int:staff_id>/specialties")
@staff_required("QLPK_STAFF_MANAGE")
def veterinarian_specialties(staff_id):
    try:
        service.save_assignments(staff_id, request.form)
    except (ValueError, SQLAlchemyError) as exc:
        flash(failure(exc), "error")
    else:
        flash("Đã cập nhật chuyên môn và chuyên môn chính của bác sĩ.", "success")
    return redirect(profile_destination(staff_id), code=303)


@manager_bp.get("/specialties")
@staff_required("QLPK_STAFF_VIEW")
def specialties():
    # List is read-only; creation uses a separate manage-only endpoint.
    keyword = request.args.get("q", "").strip()
    if len(keyword) > 100:
        abort(400)
    query = db.select(Specialty).where(Specialty.name.ilike(f"%{keyword}%")).order_by(Specialty.name)
    rows = pagination(query, request.args.get("page", 1, type=int) or 1)
    return render_template("manager/specialties.html", pagination=rows, keyword=keyword)


@manager_bp.route("/specialties/create", methods=["GET", "POST"])
@manager_bp.route("/specialties/<int:specialty_id>/edit", methods=["GET", "POST"])
@staff_required("QLPK_STAFF_MANAGE")
def specialty_edit(specialty_id=None):
    error = None
    if request.method == "POST":
        try:
            specialty_id = service.save_specialty(request.form, specialty_id)
        except (ValueError, SQLAlchemyError) as exc:
            error = failure(exc)
        else:
            flash("Đã lưu chuyên môn.", "success")
            endpoint = "manager.specialties" if current_user.has_permission("QLPK_STAFF_VIEW") else "manager.specialty_edit"
            return redirect(url_for(endpoint, **({"specialty_id": specialty_id} if endpoint.endswith("specialty_edit") else {})), code=303)
    row = db.session.get(Specialty, specialty_id) if specialty_id else None
    if specialty_id and row is None:
        abort(404)
    ids = [] if row is None else list(db.session.scalars(db.select(VeterinarianSpecialty.veterinarianID)
                                                       .where(VeterinarianSpecialty.specialtyID == row.specialtyID)))
    return render_template("manager/specialty_form.html", row=row, error=error,
        values=request.form if request.method == "POST" else {"name": row.name if row else "", "description": row.description or "" if row else ""},
        impact=service.impact(ids), revision=service.revision("specialty", row) if row else None)


@manager_bp.post("/specialties/<int:specialty_id>/status")
@staff_required("QLPK_STAFF_MANAGE")
def specialty_status(specialty_id):
    try:
        service.set_specialty_status(specialty_id, request.form.get("status", ""), request.form.get("revision", ""),
                                    request.form.get("reason", ""))
    except (ValueError, SQLAlchemyError) as exc:
        flash(failure(exc), "error")
    else:
        flash("Đã cập nhật trạng thái chuyên môn.", "success")
    return redirect(url_for("manager.specialty_edit", specialty_id=specialty_id), code=303)
