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
        if current_user.has_role("RECEPTIONIST") and ClinicStaff.query.filter_by(userID=current_user.userID, status="ACTIVE").filter(ClinicStaff.has_job_role("RECEPTIONIST")).first():
            if not current_user.has_permission("REC_NOTIFICATION_MANAGE"):
                abort(403)
            return "receptionist"
    elif current_user.has_role("PET_OWNER"):
        if not current_user.has_permission("OWNER_NOTIFICATION_MANAGE"):
            abort(403)
        return "booking"
    abort(403)


def owned():
    return Notification.query.filter_by(userID=current_user.userID)


def target(n, view):
    if n.referenceType == "SHOP_ORDER" and n.referenceID:
        sql='SELECT 1 FROM billing.orders o JOIN medical."ownerProfiles" p ON p."ownerID"=o."ownerID" WHERE o."orderID"=:id'
        if view == 'booking': sql+=' AND p."userID"=:uid'
        if not db.session.execute(db.text(sql),dict(id=n.referenceID,uid=current_user.userID)).scalar(): return None
        if n.type == 'SHOP_RETURN_REQUEST':
            return url_for('shop.return_request' if view=='booking' else 'receptionist.return_review',oid=n.referenceID)
        return url_for('shop.order_detail' if view=='booking' else 'receptionist.shop_order_detail',order_id=n.referenceID)
    if n.referenceType != "APPOINTMENT" or not n.referenceID:
        return None
    q = Appointment.query.filter_by(appointmentID=n.referenceID)
    if view == "booking":
        q = q.join(Pet, Appointment.petID == Pet.petID).join(OwnerProfile, Pet.ownerID == OwnerProfile.ownerID).filter(OwnerProfile.userID == current_user.userID)
    if q.first() is None:
        return None
    return url_for(view + ".appointment_detail", appointment_id=n.referenceID)


def notification_item(n, view):
    url = target(n, view)
    item = dict(id=str(n.notificationID), title=n.title, kind=n.referenceType,
                content=n.content, read=n.isRead, created=n.createdAt.isoformat(), url=url)
    if n.referenceType == 'SHOP_ORDER' and url:
        order = db.session.execute(db.text('SELECT "orderCode", "deliveryMethod", "createdAt" FROM billing.orders WHERE "orderID"=:id'), {'id': n.referenceID}).mappings().first()
        if order:
            lines = db.session.execute(db.text('SELECT "productName", "variantLabel", quantity FROM billing."orderItems" WHERE "orderID"=:id ORDER BY "productID"'), {'id': n.referenceID}).mappings().all()
            item['order'] = dict(id=str(n.referenceID), code=order['orderCode'], method=order['deliveryMethod'], created=order['createdAt'].isoformat(), lines=[dict(name=r['productName'], variant=r['variantLabel'], quantity=int(r['quantity'])) for r in lines[:2]], extra=max(0,len(lines)-2))
            prefix = f"Đơn {order['orderCode']}: "
            if item['content'].startswith(prefix):
                item['content'] = item['content'][len(prefix):]
    return item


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
    return response(dict(csrf=token, unread=unread, more=len(rows)>20, items=[notification_item(n, view) for n in rows[:20]]))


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
