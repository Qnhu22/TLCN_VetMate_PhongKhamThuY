"""Pickup deadlines; all mutations share the inventory/payment advisory lock."""
from app.extensions import db
from app.manager.staff_service import lock_management
from app.shop.workflow import notify_order, latest_cancel


def execute(sql, **params):
    return db.session.execute(db.text(sql), params)


def extension(oid):
    return execute('SELECT * FROM billing."pickupExtensions" WHERE "orderID"=:id', id=oid).mappings().first()


def both(oid, title, message):
    for reception in (False, True):
        notify_order(oid, 'SHOP_READY', title, message, reception=reception)


def expire_pickups(order_id=None):
    lock_management()
    query = '''SELECT * FROM billing.orders WHERE status='READY_PICKUP' AND "deliveryMethod"='PICKUP' AND "pickupExpiresAt" IS NOT NULL AND "pickupExpiresAt" <= now()+interval '24 hours' '''
    if order_id is not None:
        query += ' AND "orderID"=:id'
    rows = execute(query+' FOR UPDATE', **({'id':order_id} if order_id is not None else {})).mappings().all()
    count=0
    for order in rows:
        oid=order['orderID']
        expired=execute('SELECT :deadline <= now()', deadline=order['pickupExpiresAt']).scalar()
        if expired:
            if order['paidAt'] is not None:
                if not order['pickupPaidAlertAt']:
                    execute('UPDATE billing.orders SET "pickupPaidAlertAt"=now() WHERE "orderID"=:id',id=oid)
                    notify_order(oid,'SHOP_READY','Đơn đã thanh toán quá hạn nhận','Kiểm tra và bàn giao hoặc xử lý hoàn tiền.',reception=True)
                    count+=1
                continue
            execute('''UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Quá thời hạn nhận hàng tại phòng khám', "updatedAt"=now() WHERE "orderID"=:id''',id=oid)
            execute('''UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=:id AND status='RESERVED' ''',id=oid)
            execute('''UPDATE billing."paymentTransactions" SET status='EXPIRED', "updatedAt"=now() WHERE "orderID"=:id AND status='PENDING' ''',id=oid)
            execute('''UPDATE billing."pickupExtensions" SET status='EXPIRED', "resolvedAt"=now() WHERE "orderID"=:id AND status='PENDING' ''',id=oid)
            both(oid,'Đơn đã quá hạn nhận hàng','Đơn đã tự động hủy. Hàng giữ đã được giải phóng.')
            count+=1
        elif not order['pickupReminderAt']:
            execute('UPDATE billing.orders SET "pickupReminderAt"=now() WHERE "orderID"=:id',id=oid)
            both(oid,'Sắp hết hạn nhận hàng','Còn không quá 24 giờ để nhận hàng tại phòng khám.')
            count+=1
    return count


def change_extension(oid, action, reason, owner_id=None, user_id=None):
    lock_management()
    order=execute('SELECT * FROM billing.orders WHERE "orderID"=:id FOR UPDATE',id=oid).mappings().first()
    if not order or (owner_id is not None and order['ownerID']!=owner_id):
        from flask import abort
        abort(404)
    if order['status']!='READY_PICKUP' or order['deliveryMethod']!='PICKUP' or not order['pickupExpiresAt'] or execute('SELECT :deadline <= now()',deadline=order['pickupExpiresAt']).scalar():
        raise ValueError('Đơn không còn trong thời hạn gia hạn.')
    if order['paidAt'] is not None: raise ValueError('Đơn đã thanh toán, vui lòng liên hệ phòng khám.')
    cancel=latest_cancel(oid)
    if cancel and cancel['status']=='PENDING': raise ValueError('Đơn đang có yêu cầu hủy.')
    old=extension(oid)
    if len(reason)>500 or (action in ('request','direct','reject') and not reason): raise ValueError('Vui lòng nhập lý do (1–500 ký tự).')
    if action=='request' and owner_id is not None and not old:
        execute('''INSERT INTO billing."pickupExtensions" ("orderID",reason,status) VALUES (:id,:reason,'PENDING')''',id=oid,reason=reason)
        notify_order(oid,'SHOP_READY','Yêu cầu gia hạn nhận hàng','Vui lòng xét duyệt trước hạn nhận hàng.',reception=True)
        return
    if user_id is None: raise ValueError('Thao tác không hợp lệ.')
    if action=='direct' and not old:
        execute('''INSERT INTO billing."pickupExtensions" ("orderID",reason,status,"resolvedAt","resolvedBy") VALUES (:id,:reason,'APPROVED',now(),:uid)''',id=oid,reason=reason,uid=user_id)
    elif action in ('approve','reject') and old and old['status']=='PENDING':
        execute('''UPDATE billing."pickupExtensions" SET status=:status,"resolvedAt"=now(),"resolvedBy"=:uid,response=:reason WHERE "orderID"=:id''',id=oid,status='APPROVED' if action=='approve' else 'REJECTED',uid=user_id,reason=reason or None)
    else: raise ValueError('Yêu cầu đã được xử lý hoặc không còn hợp lệ.')
    if action!='reject':
        execute('''UPDATE billing.orders SET "pickupExpiresAt"="pickupExpiresAt"+interval '24 hours',"pickupReminderAt"=NULL WHERE "orderID"=:id''',id=oid)
    notify_order(oid,'SHOP_READY','Đã gia hạn nhận hàng' if action!='reject' else 'Yêu cầu gia hạn bị từ chối', 'Hạn nhận hàng tăng thêm 24 giờ.' if action!='reject' else reason)
