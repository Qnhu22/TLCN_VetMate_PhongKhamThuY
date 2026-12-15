from app.extensions import db
from app.models import Notification, User, Role, ClinicStaff

LABELS = {'PENDING':'Chờ xác nhận','CONFIRMED':'Đã xác nhận','READY_PICKUP':'Chờ nhận hàng','READY_SHIP':'Chờ giao hàng','SHIPPING':'Đang giao hàng','DELIVERY_FAILED':'Giao chưa thành công','COMPLETED':'Hoàn tất','CANCELLED':'Đã hủy'}
CANCELLABLE = ('CONFIRMED','READY_PICKUP','READY_SHIP')

def latest_cancel(order_id):
    return db.session.execute(db.text('SELECT * FROM billing."orderCancelRequests" WHERE "orderID"=:id ORDER BY "requestID" DESC LIMIT 1'), {'id':order_id}).mappings().first()

def notify_order(order_id, kind, title, message, reception=False):
    order = db.session.execute(db.text('SELECT o."orderCode", p."userID" FROM billing.orders o JOIN medical."ownerProfiles" p ON p."ownerID"=o."ownerID" WHERE o."orderID"=:id'), {'id':order_id}).mappings().one()
    users = [order['userID']]
    if reception:
        users = [u.userID for u in User.query.join(ClinicStaff, ClinicStaff.userID==User.userID).filter(User.status=='ACTIVE', ClinicStaff.status=='ACTIVE', ClinicStaff.has_job_role("RECEPTIONIST"), User.roles.any(db.and_(Role.roleCode=='RECEPTIONIST', Role.isActive.is_(True)))).all()]
    for uid in set(users):
        db.session.add(Notification(userID=uid,type=kind,title=title,content=f"Đơn {order['orderCode']}: {message}",referenceType='SHOP_ORDER',referenceID=order_id,isRead=False))
