from functools import wraps

from flask import abort, current_app, flash, redirect, render_template, request, url_for
from flask_login import current_user
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from app import pricing
from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager import service_service as service
from app.manager.staff_routes import pagination
from app.models import (ClinicStaff, Service, ServiceCategory, ServicePrice, ServiceSpecialty,
                        Specialty, User, Veterinarian, VeterinarianService)
from app.service_catalog import eligible_doctor_ids


def catalog_required(permission):
    def decorate(view):
        @wraps(view)
        @manager_required(permission)
        def wrapped(*args, **kwargs):
            service.require_schema(write=request.method == "POST")
            return view(*args, **kwargs)
        return wrapped
    return decorate


def failure(exc):
    db.session.rollback()
    if isinstance(exc, IntegrityError):
        return "Mã/tên/mốc giá bị trùng hoặc có dữ liệu vừa thay đổi. Tải lại để kiểm tra."
    if isinstance(exc, SQLAlchemyError):
        current_app.logger.exception("Không thể lưu nghiệp vụ dịch vụ/bảng giá")
        return "Không thể lưu; thay đổi và nhật ký đã hoàn tác. Vui lòng thử lại."
    return str(exc)


@manager_bp.get("/services")
@catalog_required("QLPK_SERVICE_VIEW")
def services():
    if not request.args.get("category"):
        return render_category_list()
    return render_service_list()


def render_service_list():
    keyword,status=request.args.get("q","").strip(),request.args.get("status","")
    if len(keyword)>100 or status not in ("","ACTIVE","INACTIVE"):
        abort(400)
    query=db.select(Service,ServiceCategory.name).join(ServiceCategory).where(db.or_(
        Service.name.ilike(f"%{keyword}%"),Service.serviceCode.ilike(f"%{keyword}%")))
    if status:
        query=query.where(Service.status==status)
    category=request.args.get("category",type=int)
    if request.args.get("category") and (category is None or not 0<category<=9223372036854775807):
        abort(400)
    if category:
        group=db.session.get(ServiceCategory,category)
        if group is None:
            abort(404)
        query=query.where(Service.categoryID==category)
    rows=pagination(query.order_by(Service.serviceID.desc()),request.args.get("page",1,type=int) or 1)
    prices={}
    for row,label in rows.items:
        try:
            prices[row.serviceID]=pricing.price_at(row.serviceID,pricing.now()).price
        except ValueError:
            prices[row.serviceID]=None
    return render_template("manager/services.html",pagination=rows,prices=prices,keyword=keyword,
        selected_status=status,selected_category=category,group=group,
        list_endpoint="manager.services" if current_user.has_permission("QLPK_SERVICE_VIEW") else "manager.prices")


@manager_bp.get("/service-categories")
@catalog_required("QLPK_SERVICE_VIEW")
def service_categories():
    return render_category_list()


def render_category_list():
    keyword=request.args.get("q","").strip()
    if len(keyword)>100:
        abort(400)
    query=db.select(ServiceCategory).where(ServiceCategory.name.ilike(f"%{keyword}%")).order_by(ServiceCategory.name)
    return render_template("manager/service_categories.html",keyword=keyword,
        list_endpoint="manager.services" if current_user.has_permission("QLPK_SERVICE_VIEW") else "manager.prices",
        pagination=pagination(query,request.args.get("page",1,type=int) or 1))


@manager_bp.route("/service-categories/create",methods=["GET","POST"])
@manager_bp.route("/service-categories/<int:category_id>/edit",methods=["GET","POST"])
@catalog_required("QLPK_SERVICE_MANAGE")
def category_edit(category_id=None):
    error=None
    if request.method=="POST":
        try:
            category_id=service.save_category(request.form,category_id)
        except (ValueError,SQLAlchemyError) as exc:
            error=failure(exc)
        else:
            flash("Đã lưu danh mục dịch vụ.","success")
            return redirect(url_for("manager.category_edit",category_id=category_id),code=303)
    row=db.session.get(ServiceCategory,category_id) if category_id else None
    if category_id and row is None:
        abort(404)
    return render_template("manager/category_form.html",row=row,error=error,
        values=request.form if request.method=="POST" else {"name":row.name if row else "",
            "description":row.description or "" if row else "", "isActive":"1" if row is None or row.isActive else ""},
        revision=service.revision(row) if row else None)


@manager_bp.route("/services/create",methods=["GET","POST"])
@manager_bp.route("/services/<int:service_id>/edit",methods=["GET","POST"])
@catalog_required("QLPK_SERVICE_MANAGE")
def service_edit(service_id=None):
    error=None
    if request.method=="POST":
        try:
            service_id=service.save_service(request.form,service_id)
        except (ValueError,SQLAlchemyError) as exc:
            error=failure(exc)
        else:
            flash("Đã lưu dịch vụ và cấu hình chuyên môn.","success")
            return redirect(url_for("manager.service_detail" if current_user.has_permission("QLPK_SERVICE_VIEW") else "manager.service_edit",
                                    service_id=service_id),code=303)
    row=service.get_service(service_id) if service_id else None
    ids=set(db.session.scalars(db.select(ServiceSpecialty.specialtyID).where(ServiceSpecialty.serviceID==service_id))) if row else set()
    if request.method=="POST":
        ids={int(x) for x in request.form.getlist("specialtyIDs") if x.isascii() and x.isdigit() and len(x)<20}
    values=request.form if request.method=="POST" else ({c.name:getattr(row,c.name) for c in row.__table__.columns} if row else {})
    if request.method=="GET" and row is None and request.args.get("category"):
        raw=request.args["category"]
        if not raw.isascii() or not raw.isdigit() or len(raw)>19 or not 0<int(raw)<=9223372036854775807:
            abort(400)
        if db.session.get(ServiceCategory,int(raw)) is None:
            abort(404)
        values={"categoryID":int(raw)}
    return render_template("manager/service_form.html",row=row,error=error,values=values,selected_ids=ids,
        categories=db.session.scalars(db.select(ServiceCategory).order_by(ServiceCategory.name)).all(),
        specialties=db.session.scalars(db.select(Specialty).order_by(Specialty.name)).all(),
        revision=service.revision(row) if row else None)


@manager_bp.get("/services/<int:service_id>")
@catalog_required("QLPK_SERVICE_VIEW")
def service_detail(service_id):
    row=service.get_service(service_id)
    doctors=db.session.execute(db.select(Veterinarian,User.fullName,VeterinarianService)
        .join(ClinicStaff,ClinicStaff.staffID==Veterinarian.staffID).join(User,User.userID==ClinicStaff.userID)
        .outerjoin(VeterinarianService,db.and_(VeterinarianService.veterinarianID==Veterinarian.veterinarianID,
                                             VeterinarianService.serviceID==service_id)).order_by(User.fullName)).all()
    qualified=set(db.session.scalars(eligible_doctor_ids(service_id,ignore_override=True,ignore_service_status=True)))
    return render_template("manager/service_detail.html",row=row,category=db.session.get(ServiceCategory,row.categoryID),
        doctors=doctors,qualified=qualified,revision=service.revision(row),impact=service.service_impact([service_id]),
        specialties=db.session.scalars(db.select(Specialty.name).join(ServiceSpecialty,
            ServiceSpecialty.specialtyID==Specialty.specialtyID).where(ServiceSpecialty.serviceID==service_id)).all())


@manager_bp.post("/services/<int:service_id>/doctors")
@catalog_required("QLPK_SERVICE_MANAGE")
def service_doctors(service_id):
    try:
        service.save_capability(service_id,request.form)
    except (ValueError,SQLAlchemyError) as exc:
        flash(failure(exc),"error")
    else:
        flash("Đã cập nhật năng lực và thời lượng riêng.","success")
    return redirect(url_for("manager.service_detail" if current_user.has_permission("QLPK_SERVICE_VIEW") else "manager.service_edit",
                            service_id=service_id),code=303)


@manager_bp.get("/prices")
@catalog_required("QLPK_PRICE_MANAGE")
def prices():
    if request.args.get("category"):
        return render_service_list()
    return render_category_list()


@manager_bp.get("/services/<int:service_id>/prices")
@catalog_required("QLPK_PRICE_MANAGE")
def service_prices(service_id):
    row=service.get_service(service_id)
    return render_template("manager/service_prices.html",row=row,revision=service.revision(row),now=pricing.now(),aware=pricing.aware,
        prices=db.session.scalars(db.select(ServicePrice).where(ServicePrice.serviceID==service_id)
                                 .order_by(ServicePrice.effectiveFrom.desc(),ServicePrice.servicePriceID.desc())).all())


@manager_bp.post("/services/<int:service_id>/prices", endpoint="price_create")
@manager_bp.post("/services/<int:service_id>/prices/<int:price_id>/edit", endpoint="price_update")
@manager_bp.post("/services/<int:service_id>/prices/<int:price_id>/cancel", endpoint="price_cancel")
@catalog_required("QLPK_PRICE_MANAGE")
def price_write(service_id,price_id=None):
    try:
        service.price_change(service_id,request.form,price_id,cancel=request.endpoint=="manager.price_cancel")
    except (ValueError,SQLAlchemyError) as exc:
        flash(failure(exc),"error")
    else:
        flash("Đã lưu thay đổi bảng giá; giá đã thực hiện không bị tính lại.","success")
    return redirect(url_for("manager.service_prices",service_id=service_id),code=303)
