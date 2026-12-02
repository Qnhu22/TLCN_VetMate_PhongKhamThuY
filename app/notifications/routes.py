import secrets
from datetime import datetime, timezone
from flask import abort, jsonify, request, session, url_for
from flask_login import current_user, login_required
from app.extensions import db
from app.models import Notification, Appointment, Pet, OwnerProfile, ClinicStaff
from app.notifications import notifications_bp


def role():
    if current_user.status != "ACTIVE":
        abort(403)
    if request.args.get("view") == "receptionist":
        if current_user.has_role("RECEPTIONIST") and ClinicStaff.query.filter_by(userID=current_user.userID, status="ACTIVE", staffType="RECEPTIONIST").first():
            return "receptionist"
    elif current_user.has_role("PET_OWNER"):
        return "booking"
    abort(403)


def owned():
    return Notification.query.filter_by(userID=current_user.userID)


def target(n, view):
    if n.referenceType != "APPOINTMENT" or not n.referenceID:
        return None
    q = Appointment.query.filter_by(appointmentID=n.referenceID)
    if view == "booking":
        q = q.join(Pet, Appointment.petID == Pet.petID).join(OwnerProfile, Pet.ownerID == OwnerProfile.ownerID).filter(OwnerProfile.userID == current_user.userID)
    if q.first() is None:
        return None
    return url_for(view + ".appointment_detail", appointment_id=n.referenceID)


def response(data):
    r = jsonify(data)
    r.headers["Cache-Control"] = "no-store"
    return r


@notifications_bp.get("")
@login_required
def index():
    view = role()
    token = session.get("notification_csrf")
    if not token:
        token = secrets.token_urlsafe(32)
        session["notification_csrf"] = token
    page = min(max(request.args.get("page", 1, type=int) or 1, 1), 100000)
    q = owned()
    unread = q.filter_by(isRead=False).count()
    rows = q.order_by(Notification.createdAt.desc(), Notification.notificationID.desc()).offset((page-1)*20).limit(21).all()
    return response(dict(csrf=token, unread=unread, more=len(rows)>20, items=[dict(id=str(n.notificationID), title=n.title, content=n.content, read=n.isRead, created=n.createdAt.isoformat(), url=target(n, view)) for n in rows[:20]]))


@notifications_bp.post("/read")
@login_required
def mark_read():
    view = role()
    expected = session.get("notification_csrf", "")
    supplied = request.headers.get("X-CSRF-Token", "")
    if not expected or not secrets.compare_digest(expected, supplied):
        abort(403)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        abort(400)
    q = owned()
    if data.get("all") is not True:
        raw = data.get("id")
        if not isinstance(raw, str) or not raw.isascii() or not raw.isdecimal() or len(raw)>19 or not 0<int(raw)<=9223372036854775807:
            abort(400)
        q = q.filter_by(notificationID=int(raw))
        if q.first() is None:
            abort(404)
    q.filter_by(isRead=False).update({Notification.isRead: True, Notification.readAt: db.func.greatest(db.func.now(), Notification.createdAt)}, synchronize_session=False)
    db.session.commit()
    return response(dict(ok=True))
