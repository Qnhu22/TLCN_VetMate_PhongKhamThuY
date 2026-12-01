
import secrets
from flask import abort, current_app, jsonify, render_template, request, flash, redirect, session, url_for
from flask_login import current_user, login_required
from zoneinfo import ZoneInfo

from app.booking import booking_bp
from app.extensions import db
from app.models import Appointment, OwnerProfile, Pet, Service
from datetime import date, timedelta, datetime
from sqlalchemy import or_
from sqlalchemy.exc import SQLAlchemyError
from app.booking.scheduling import LOCAL_TZ
from app.booking.services import create_online, online_choices
from app.service_catalog import bookable_services
from app import pricing


@booking_bp.get('/appointments')
@login_required
def my_appointments():
    if current_user.status != 'ACTIVE' or not current_user.has_role('PET_OWNER'):
        abort(403)

    owner = OwnerProfile.query.filter_by(userID=current_user.userID).first()
    keyword = request.args.get('q', '').strip()[:100]
    status = request.args.get('status', '').strip().upper()
    source = request.args.get('source', '').strip().upper()
    date_text = request.args.get('date', '').strip()
    sort = request.args.get('sort', 'upcoming').strip()
    group = request.args.get('group', 'all').strip()

    statuses = {'PENDING', 'CONFIRMED', 'CHECKED_IN', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED', 'NO_SHOW'}
    sources = {'ONLINE', 'PHONE', 'RECEPTION'}
    if status not in statuses: status = ''
    if source not in sources: source = ''
    if sort not in {'upcoming', 'newest', 'oldest', 'created'}: sort = 'upcoming'
    if group not in {'all', 'upcoming', 'history'}: group = 'all'
    try:
        selected_day = date.fromisoformat(date_text) if date_text else None
    except ValueError:
        selected_day, date_text = None, ''

    today = datetime.now(ZoneInfo('Asia/Ho_Chi_Minh')).date()
    stats = {s: 0 for s in statuses}
    total = 0
    items = []
    service_names = {}
    if owner:
        base = (db.session.query(Appointment)
                .join(Pet, Appointment.petID == Pet.petID)
                .filter(Pet.ownerID == owner.ownerID))
        for appointment_status, count in (base.with_entities(Appointment.status, db.func.count(Appointment.appointmentID))
                                           .group_by(Appointment.status).all()):
            stats[appointment_status] = count
            total += count

        query = base
        if keyword:
            term = '%' + keyword.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') + '%'
            query = query.filter(or_(Appointment.appointmentCode.ilike(term, escape='\\'),
                                     Pet.name.ilike(term, escape='\\'),
                                     Pet.petCode.ilike(term, escape='\\')))
        if status: query = query.filter(Appointment.status == status)
        if source: query = query.filter(Appointment.bookingSource == source)
        if selected_day: query = query.filter(Appointment.scheduledDate == selected_day)
        if group == 'upcoming':
            query = query.filter(Appointment.scheduledDate >= today,
                                 Appointment.status.in_(['PENDING', 'CONFIRMED', 'CHECKED_IN', 'IN_PROGRESS']))
        elif group == 'history':
            query = query.filter(or_(Appointment.scheduledDate < today,
                                     Appointment.status.in_(['COMPLETED', 'CANCELLED', 'NO_SHOW'])))

        if sort == 'oldest':
            query = query.order_by(Appointment.scheduledDate.asc(), Appointment.startTime.asc(), Appointment.appointmentID.asc())
        elif sort == 'created':
            query = query.order_by(Appointment.createdAt.desc(), Appointment.appointmentID.desc())
        elif sort == 'newest':
            query = query.order_by(Appointment.scheduledDate.desc(), Appointment.startTime.desc(), Appointment.appointmentID.desc())
        else:
            query = query.order_by(Appointment.scheduledDate.asc(), Appointment.startTime.asc(), Appointment.appointmentID.asc())

        items = query.all()
        ids = list({a.serviceID for a in items})
        if ids:
            # serviceID luôn lấy từ lịch của chính chủ nuôi, không phải dữ liệu nhập từ URL.
            rows = db.session.execute(db.select(Service.serviceID, Service.name).where(Service.serviceID.in_(ids))).all()
            service_names = dict(rows)

    return render_template('booking/index.html', appointments=items,
                           service_names=service_names, total=total, stats=stats,
                           keyword=keyword, selected_status=status, selected_source=source,
                           selected_date=date_text, selected_sort=sort, selected_group=group,
                           today=today)



# ==========================================================
# PET OWNER - ONLINE APPOINTMENT BOOKING
# ==========================================================
def _require_pet_owner():
    if current_user.status != "ACTIVE" or not current_user.has_role("PET_OWNER"):
        abort(403)
    return OwnerProfile.query.filter_by(userID=current_user.userID).first_or_404()


def _booking_csrf_token():
    if not session.get("booking_csrf_token"):
        session["booking_csrf_token"] = secrets.token_urlsafe(32)
    return session["booking_csrf_token"]


def _valid_booking_csrf():
    expected = session.get("booking_csrf_token", "")
    submitted = request.form.get("csrf_token", "")
    return bool(expected and submitted and secrets.compare_digest(expected, submitted))


@booking_bp.route("/appointments/create", methods=["GET", "POST"])
@login_required
def create_appointment():
    owner = _require_pet_owner()
    values = {key: request.form.get(key, "").strip() for key in
              ("petID", "serviceID", "veterinarianID", "scheduledDate", "startTime", "reason", "ownerNote")}
    error = None
    if request.method == "POST":
        if not _valid_booking_csrf():
            abort(400, description="CSRF token không hợp lệ.")
        try:
            create_online(owner, current_user.userID, values)
        except ValueError as exc:
            db.session.rollback()
            error = str(exc)
        except SQLAlchemyError:
            db.session.rollback()
            current_app.logger.exception("Không thể lưu yêu cầu đặt lịch online")
            error = "Chưa thể lưu lịch hẹn. Vui lòng thử lại."
        else:
            flash("Đã gửi yêu cầu, tạm giữ giờ với bác sĩ phù hợp. Chờ lễ tân xác nhận.", "success")
            return redirect(url_for("booking.my_appointments"), code=303)
        flash(error, "danger")
    now = datetime.now(LOCAL_TZ)
    return render_template("booking/create.html", form_data=values,
        pets=Pet.query.filter_by(ownerID=owner.ownerID, status="ACTIVE").order_by(Pet.name).all(),
        services=bookable_services(), booking_slots=[],
        today=now.date(), max_date=now.date()+timedelta(days=90), csrf_token=_booking_csrf_token()), (422 if error else 200)


@booking_bp.get("/appointments/availability")
@login_required
def availability():
    owner = _require_pet_owner()
    pet_id, service_id = request.args.get("petID", type=int), request.args.get("serviceID", type=int)
    vet_id = request.args.get("veterinarianID", type=int)
    try:
        day = date.fromisoformat(request.args.get("scheduledDate", ""))
        if not datetime.now(LOCAL_TZ).date() <= day <= datetime.now(LOCAL_TZ).date()+timedelta(days=90):
            raise ValueError
        if any(value is not None and not 0 < value <= 9223372036854775807 for value in (pet_id,service_id,vet_id)):
            raise ValueError
        if request.args.get("veterinarianID") and vet_id is None:
            raise ValueError
    except ValueError:
        abort(400, description="Ngày hoặc mã lựa chọn không hợp lệ.")
    Pet.query.filter_by(petID=pet_id, ownerID=owner.ownerID, status="ACTIVE").first_or_404()
    Service.query.filter_by(serviceID=service_id,status="ACTIVE",isBookable=True,isEmergency=False,
        requiresVeterinarian=True).first_or_404()
    doctors, slots = online_choices(service_id,day,pet_id,vet_id)
    raw_time = request.args.get("startTime", "")
    try:
        clock = datetime.strptime(raw_time, "%H:%M").time() if raw_time else (
            datetime.strptime(slots[0], "%H:%M").time() if slots else datetime.now(LOCAL_TZ).time())
    except ValueError:
        abort(400)
    estimated = None
    try:
        estimated = pricing.quoted_price(db.session.get(Service, service_id), datetime.combine(day, clock, LOCAL_TZ))
    except ValueError:
        pass
    response = jsonify(doctors=[{"id":row["id"],"name":row["name"]} for row in doctors],slots=slots,
                       estimatedPrice=str(estimated) if estimated is not None else None)
    response.headers["Cache-Control"] = "private, no-store"
    return response
