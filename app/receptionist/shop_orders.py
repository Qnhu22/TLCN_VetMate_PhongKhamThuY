from app.auth.decorators import permission_required, permission_if_authenticated
import hmac
from app.shop.refunds import refund_info, refund_ready, return_checked
from app.shop.pagination import page_info
from app.shop.pickup import expire_pickups, extension, change_extension
from flask import abort, flash, jsonify, redirect, render_template, request, session, url_for, current_app
from sqlalchemy.exc import SQLAlchemyError
from app.auth.decorators import role_required
from app.extensions import db
from app.receptionist import receptionist_bp
from app.receptionist.overview import require_reception
from app.receptionist.csrf import get_customer_csrf_token, validate_customer_csrf
from app.manager.staff_service import lock_management
from app.shop.checkout import order_items, order_total
from app.shop.routes import money

from app.shop.workflow import LABELS, CANCELLABLE, latest_cancel, notify_order
from flask_login import current_user
from app.models import ClinicStaff
from app.shop.fulfillment import fulfill
from app.shop.returns import return_rows, inspect_return
from app.shop.sepay import (
    payment_review_required,
    expire_unpaid_sepay_orders,
    get_or_create_sepay_payment,
    is_sepay_configured,
    latest_payment_for_order,
    sepay_config,
    sync_sepay_transactions_for_order,
)
from app.shop.ghn import hybrid_enabled, is_hybrid_order, demo_enabled, apply_ghn_status_update, GHN_STATUS_LABELS, is_ghn_configured, sync_ghn_order_status, cancel_shipping_order
BASE = '''SELECT o.*, u."fullName" AS customer_name FROM billing.orders o JOIN medical."ownerProfiles" p ON p."ownerID"=o."ownerID" JOIN auth.users u ON u."userID"=p."userID"'''

def linked_invoice(order_id):
    from sqlalchemy import inspect
    if not inspect(db.session.connection()).has_table('invoiceOrders', schema='billing'):
        return None
    return db.session.execute(db.text("""SELECT i."invoiceID",i."visitID",i.status FROM billing."invoiceOrders" l JOIN billing.invoices i USING ("invoiceID") WHERE l."orderID"=:id AND i.status IN ('DRAFT','ISSUED')"""),dict(id=order_id)).mappings().first()


def guard_invoice(order_id):
    link=linked_invoice(order_id)
    if link:
        raise ValueError('Đơn đã gắn hóa đơn HD-%06d. Hãy xử lý tại Thanh toán và hóa đơn hoặc bỏ đơn khỏi bản nháp trước.' % link['invoiceID'])


@receptionist_bp.get('/shop-orders')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_orders():
    require_reception()
    if expire_pickups(): db.session.commit()
    if expire_unpaid_sepay_orders():
        db.session.commit()
    status=request.args.get('status','')
    if status and status not in LABELS and status != 'RETURNING': abort(400)
    q=request.args.get('q','').strip()[:100]
    listing = BASE.replace('SELECT o.*,', 'SELECT o.*, r.status AS return_status, r."reconciliationStatus" AS reconciliation_status,') + ' LEFT JOIN billing."shopReturnRequests" r ON r."orderID"=o."orderID"'
    where = """ WHERE (:status='' OR o.status=:status OR (:status='RETURNING' AND (r.status IN ('PENDING','APPROVED','RECEIVED','NEED_REFUND') OR r."reconciliationStatus"='PENDING_REVIEW' OR o."refundStatus"='NEED_REFUND'))) AND (:q='' OR o."orderCode" ILIKE :pattern OR u."fullName" ILIKE :pattern)"""
    args=dict(status=status,q=q,pattern='%'+q+'%')
    total=db.session.execute(db.text('SELECT count(*) FROM ('+listing+where+') AS filtered'),args).scalar_one()
    pager=page_info(total)
    records=db.session.execute(db.text(listing+where+' ORDER BY o."createdAt" DESC,o."orderID" DESC LIMIT :limit OFFSET :offset'),dict(args,**pager)).mappings().all()
    counts=dict(db.session.execute(db.text('SELECT status,count(*) FROM billing.orders GROUP BY status')).all())
    returning_count=db.session.execute(db.text("SELECT count(*) FROM ("+listing+" WHERE (r.status IN ('PENDING','APPROVED','RECEIVED','NEED_REFUND') OR r.\"reconciliationStatus\"='PENDING_REVIEW' OR o.\"refundStatus\"='NEED_REFUND') ) AS active_returns")).scalar_one()
    orders=[dict(r,total=order_total(r,order_items(r['orderID']))) for r in records]
    return render_template('receptionist/shop_orders/index.html',orders=orders,labels=LABELS,status=status,q=q,money=money,pager=pager,counts=counts,returning_count=returning_count)

@receptionist_bp.get('/shop-orders/<int:order_id>')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_detail(order_id):
    require_reception()
    if expire_pickups(order_id): db.session.commit()
    if expire_unpaid_sepay_orders(order_id):
        db.session.commit()
    order=db.session.execute(db.text(BASE+' WHERE o."orderID"=:id'),dict(id=order_id)).mappings().first()
    if order is None: abort(404)
    items=order_items(order_id)
    from app.shop.parcel import display_parcel
    reservations=db.session.execute(db.text('''SELECT r.*,b."lotNumber",b."expiryDate" FROM billing."orderStockReservations" r JOIN inventory."productBatches" b ON b."batchID"=r."batchID" WHERE r."orderID"=:id ORDER BY r."productID",r."batchID"'''),dict(id=order_id)).mappings().all()
    return render_template(
        'receptionist/shop_orders/detail.html',
        order=order,
        linked_bill=linked_invoice(order_id),
        return_status=db.session.execute(db.text('SELECT status FROM billing."shopReturnRequests" WHERE "orderID"=:id'),dict(id=order_id)).scalar(),
        refund=refund_info(order_id),
        refund_ready=refund_ready(order,refund_info(order_id)),
        return_checked=return_checked(order_id) if order["status"]=="DELIVERY_FAILED" else False,
        items=items,
        parcel=display_parcel(order,items) if order['deliveryMethod']=='DELIVERY' else None,
        total=order_total(order,items),
        reservations=reservations,
        events=db.session.execute(db.text('SELECT * FROM billing."shippingEvents" WHERE "orderID"=:id ORDER BY "eventID" DESC'),dict(id=order_id)).mappings().all(),
        return_rows=return_rows(order_id) if order["status"]=="DELIVERY_FAILED" else [],
        labels=LABELS,
        money=money,
        csrf=get_customer_csrf_token(),
        pickup_extension=extension(order_id),
        cancel=latest_cancel(order_id),
        cancel_warning=session.get("shop_cancel_warning", {}),
        sepay_payment=latest_payment_for_order(order_id),
        sepay_configured=is_sepay_configured(),
        sepay_has_api_token=bool(sepay_config()['api_token']),
        ghn_configured=is_ghn_configured(),
        demo_enabled=demo_enabled(),
        hybrid_enabled=hybrid_enabled(),
        ghn_status_labels=GHN_STATUS_LABELS,
        payment_exceptions=db.session.execute(db.text('SELECT "sepayTxId",amount,reason,"createdAt" FROM billing."sepayPaymentExceptions" WHERE "orderID"=:id ORDER BY "createdAt" DESC'),dict(id=order_id)).mappings().all(),
    )

@receptionist_bp.post('/shop-orders/<int:order_id>/confirm')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_confirm(order_id):
    require_reception(); validate_customer_csrf()
    try:
        lock_management()
        require_reception()
        if expire_unpaid_sepay_orders(order_id):
            db.session.commit()
            flash('Đơn hàng đã tự hủy do quá hạn thanh toán QR 15 phút.','warning')
            return redirect(url_for('receptionist.shop_order_detail',order_id=order_id))
        order_row=db.session.execute(db.text('SELECT status, "paymentMethod", "paidAt" FROM billing.orders WHERE "orderID"=:id FOR UPDATE'),dict(id=order_id)).mappings().first()
        if order_row is None: abort(404)
        if order_row['status']!='PENDING':
            db.session.rollback(); flash('Đơn không còn chờ xác nhận.','warning')
        elif order_row['paymentMethod']=='SEPAY' and order_row['paidAt'] is None:
            db.session.rollback(); flash('Đơn thanh toán online chưa nhận được tiền từ SePay (đang chờ khách quét QR).','warning')
        else:
            valid=db.session.execute(db.text('''SELECT EXISTS(SELECT 1 FROM billing."orderItems" WHERE "orderID"=:id) AND NOT EXISTS(SELECT 1 FROM billing."orderItems" i WHERE i."orderID"=:id AND i.quantity <> (SELECT coalesce(sum(r.quantity),0) FROM billing."orderStockReservations" r JOIN inventory."productBatches" b ON b."batchID"=r."batchID" WHERE r."orderID"=i."orderID" AND r."productID"=i."productID" AND r.status='RESERVED' AND b.status='ACTIVE' AND (b."expiryDate" IS NULL OR b."expiryDate">=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)))'''),dict(id=order_id)).scalar()
            if not valid:
                db.session.rollback(); flash('Hàng giữ không đủ hoặc lô không còn hợp lệ.','error')
            else:
                db.session.execute(db.text('UPDATE billing.orders SET status=\'CONFIRMED\', "updatedAt"=now() WHERE "orderID"=:id'),dict(id=order_id))
                notify_order(order_id,'SHOP_CONFIRMED','Đơn hàng đã được xác nhận','Phòng khám đang chuẩn bị hàng.')
                db.session.commit(); flash('Đã xác nhận đơn.','success')
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('Shop confirmation failed'); flash('Không thể xác nhận đơn lúc này.','error')
    return redirect(url_for('receptionist.shop_order_detail',order_id=order_id))

@receptionist_bp.post('/shop-orders/<int:order_id>/workflow')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_workflow(order_id):
    require_reception(); validate_customer_csrf()
    action=request.form.get('action'); reason=request.form.get('reason','').strip()
    try:
        lock_management(); require_reception()
        if expire_pickups(order_id): db.session.commit(); lock_management()
        order=db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id FOR UPDATE'),dict(id=order_id)).mappings().first()
        if order is None: abort(404)
        cancel=latest_cancel(order_id); pending=cancel and cancel['status']=='PENDING'
        if action=='ready' and order['status']=='CONFIRMED' and not pending and order['deliveryMethod'] in ('PICKUP','DELIVERY'):
            valid=db.session.execute(db.text("""SELECT EXISTS(SELECT 1 FROM billing."orderItems" WHERE "orderID"=:id) AND NOT EXISTS(SELECT 1 FROM billing."orderItems" i WHERE i."orderID"=:id AND i.quantity <> (SELECT coalesce(sum(r.quantity),0) FROM billing."orderStockReservations" r JOIN inventory."productBatches" b ON b."batchID"=r."batchID" WHERE r."orderID"=i."orderID" AND r."productID"=i."productID" AND r.status='RESERVED' AND b.status='ACTIVE' AND (b."expiryDate" IS NULL OR b."expiryDate">=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)))"""),dict(id=order_id)).scalar()
            if not valid: raise ValueError('Lô hàng giữ không còn hợp lệ.')
            pickup=order['deliveryMethod']=='PICKUP'
            db.session.execute(
                db.text("""
                    UPDATE billing.orders
                    SET status = :status,
                        "updatedAt" = now(),
                        "pickupExpiresAt" = CASE
                            WHEN :is_pickup THEN now() + interval '72 hours'
                            ELSE NULL
                        END
                    WHERE "orderID" = :id
                """),
                dict(
                    id=order_id,
                    status='READY_PICKUP' if pickup else 'READY_SHIP',
                    is_pickup=bool(pickup)
                )
            )
            notify_order(order_id,'SHOP_READY','Bạn có thể đến nhận hàng' if pickup else 'Đơn hàng đã đóng gói','Hàng đã sẵn sàng tại phòng khám.' if pickup else 'Đơn đang chờ bàn giao vận chuyển.')
        elif action in ('pickup_request_approve','pickup_request_reject','pickup_direct'):
            change_extension(order_id, {'pickup_request_approve':'approve','pickup_request_reject':'reject','pickup_direct':'direct'}[action], reason, user_id=current_user.userID)
        elif action in ('approve','reject') and pending and order['status'] in CANCELLABLE:
            if len(reason)>500 or (action=='reject' and not reason): raise ValueError('Vui lòng nhập phản hồi hợp lệ (1–500 ký tự khi từ chối).')
            approved=action=='approve'
            if approved:
                if order['handedAt'] is not None:
                    raise ValueError('Đơn hàng đã bàn giao, không thể hủy theo luồng chưa xuất kho.')
                if order['refundStatus'] != 'NONE':
                    raise ValueError('Đơn hàng đã phát sinh trạng thái hoàn tiền.')
                if order['paidAt'] is not None and not refund_info(order_id):
                    raise ValueError('Thiếu thông tin tài khoản nhận hoàn tiền.')
            if approved and order.get('ghnOrderCode'):
                try:
                    cancel_shipping_order(order)
                except ValueError as exc:
                    session["shop_cancel_warning"] = {"order_id": order_id, "request_id": cancel["requestID"], "message": str(exc)}
                    raise
            db.session.execute(db.text('UPDATE billing."orderCancelRequests" SET status=:status,"resolvedAt"=now(),"resolvedBy"=:uid,response=:reason WHERE "requestID"=:rid'),dict(status='APPROVED' if approved else 'REJECTED',uid=current_user.userID,reason=reason or None,rid=cancel['requestID']))
            if approved:
                refund_state = 'NEED_REFUND' if order['paidAt'] is not None else 'NONE'
                db.session.execute(db.text("UPDATE billing.orders SET status='CANCELLED', \"cancelReason\"=:reason, \"refundStatus\"=:refund, \"updatedAt\"=now() WHERE \"orderID\"=:id"),dict(id=order_id,reason=cancel['reason'],refund=refund_state))
                db.session.execute(db.text("UPDATE billing.\"orderStockReservations\" SET status='RELEASED' WHERE \"orderID\"=:id AND status='RESERVED'"),dict(id=order_id))
                db.session.execute(db.text("UPDATE billing.\"paymentTransactions\" SET status='CANCELLED', \"updatedAt\"=now() WHERE \"orderID\"=:id AND status='PENDING'"),dict(id=order_id))
            else:
                db.session.execute(db.text('DELETE FROM billing."orderRefunds" WHERE "orderID"=:id AND "outTxId" IS NULL'), dict(id=order_id))
            notify_order(order_id,'SHOP_CANCEL_RESULT','Yêu cầu hủy đã được chấp nhận' if approved else 'Yêu cầu hủy bị từ chối',reason or ('Đơn hàng đã được hủy.' if approved else 'Đơn hàng tiếp tục được xử lý.'))
        elif action in ('pickup','ship','delivered','failed','create_ghn','create_ghn_demo','inspect_return') and not pending:
            staff=ClinicStaff.query.filter_by(userID=current_user.userID,status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
            if not staff: abort(403)
            if action=="inspect_return": inspect_return(order,request.form,staff.staffID)
            else:
                if action == 'pickup': guard_invoice(order_id)
                if action == 'pickup' and order['paidAt'] is None:
                    if payment_review_required(order_id): raise ValueError('Giao dịch cần đối soát.')
                    if request.form.get('paid_via') == 'CASH' and db.session.execute(db.text("""SELECT 1 FROM billing."paymentTransactions" WHERE "orderID"=:id AND status='PENDING' LIMIT 1"""),dict(id=order_id)).scalar():
                        raise ValueError('Cần hủy yêu cầu QR trước khi thu tiền mặt.')
                fulfill(order,action,request.form,staff.staffID)
        else: raise ValueError('Thao tác không còn phù hợp với trạng thái đơn.')
        db.session.commit(); flash('Đã cập nhật đơn hàng.','success')
        if action in ('approve', 'reject') and session.get('shop_cancel_warning', {}).get('order_id') == order_id:
            session.pop('shop_cancel_warning', None)
    except ValueError as e:
        db.session.rollback(); flash(str(e),'warning')
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('Shop workflow failed'); flash('Không thể cập nhật đơn lúc này.','error')
    return redirect(url_for('receptionist.shop_order_detail',order_id=order_id)+('#pickup-window' if (action or '').startswith('pickup_') else '#cancel-request' if action in ('approve','reject') else ''))


def _validate_shop_ajax_csrf():
    expected = session.get('customer_create_csrf', '')
    submitted = request.headers.get('X-CSRF-Token', '') or request.form.get('csrf_token', '')
    if not expected or not submitted or not hmac.compare_digest(expected, submitted):
        abort(400, description='CSRF token không hợp lệ.')


@receptionist_bp.post('/shop-orders/<int:order_id>/sepay-cancel')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_sepay_cancel(order_id):
    require_reception(); _validate_shop_ajax_csrf()
    try:
        lock_management()
        order = db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id FOR UPDATE'), dict(id=order_id)).mappings().first()
        if order is None: abort(404)
        if order['paidAt'] is not None:
            db.session.rollback()
            return jsonify(ok=True, paid=True, paidAmount=float(order['paidAmount'] or 0))
        if order['status'] != 'READY_PICKUP' or order['deliveryMethod'] != 'PICKUP' or order['paymentMethod'] != 'AT_CLINIC':
            raise ValueError('Đơn không hỗ trợ đổi phương thức.')
        if payment_review_required(order_id):
            raise ValueError('Giao dịch cần đối soát. Không thu thêm tiền.')
        db.session.execute(db.text("""UPDATE billing."paymentTransactions" SET status='CANCELLED', "updatedAt"=now() WHERE "orderID"=:id AND status='PENDING'"""), dict(id=order_id))
        db.session.commit()
        return jsonify(ok=True, paid=False)
    except ValueError as e:
        db.session.rollback(); return jsonify(ok=False,error=str(e)),400
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('QR cancellation failed')
        return jsonify(ok=False,error='Không thể đổi phương thức.'),500


@receptionist_bp.post('/shop-orders/<int:order_id>/sepay-qr')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_sepay_qr(order_id):
    require_reception()
    _validate_shop_ajax_csrf()
    staff = ClinicStaff.query.filter_by(userID=current_user.userID,  status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
    if not staff:
        abort(403)
    try:
        lock_management()
        require_reception()
        order = db.session.execute(
            db.text('SELECT * FROM billing.orders WHERE "orderID" = :id FOR UPDATE'),
            {'id': order_id},
        ).mappings().first()
        if order is None:
            abort(404)
        guard_invoice(order_id)
        if order['paidAt'] is not None:
            db.session.rollback()
            return jsonify(
                ok=True,
                paid=True,
                paidAmount=float(order['paidAmount'] or 0),
                paidVia=order['paidVia'],
                payment=latest_payment_for_order(order_id),
            )
        if order["deliveryMethod"]=="PICKUP" and order["pickupExpiresAt"] and db.session.execute(db.text("SELECT :deadline <= now()"), {"deadline":order["pickupExpiresAt"]}).scalar():
            raise ValueError("Đã quá hạn nhận hàng.")
        if payment_review_required(order_id):
            raise ValueError("Giao dịch cần đối soát. Không thu thêm tiền.")
        total = order_total(order, order_items(order_id))
        payment = get_or_create_sepay_payment(order, total, staff.staffID)
        db.session.commit()
        return jsonify(ok=True, paid=False, payment=payment)
    except ValueError as e:
        db.session.rollback()
        return jsonify(ok=False, error=str(e)), 400
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('SePay QR generation failed')
        return jsonify(ok=False, error='Không thể tạo mã QR thanh toán lúc này.'), 500


@receptionist_bp.get('/shop-orders/<int:order_id>/payment-status')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_payment_status(order_id):
    require_reception()
    if expire_pickups(order_id): db.session.commit()
    if expire_unpaid_sepay_orders(order_id):
        db.session.commit()
    order = db.session.execute(
        db.text('SELECT "orderID", status, "paidAt", "paidVia", "paidAmount" FROM billing.orders WHERE "orderID" = :id'),
        {'id': order_id},
    ).mappings().first()
    if order is None:
        abort(404)
    return (
        jsonify(
            paid=order['paidAt'] is not None,
            paidAt=order['paidAt'].isoformat() if order['paidAt'] else None,
            paidVia=order['paidVia'],
            paidAmount=float(order['paidAmount']) if order['paidAmount'] is not None else None,
            status=order['status'],
            payment=latest_payment_for_order(order_id),
        ),
        200,
        {'Cache-Control': 'no-store'},
    )


@receptionist_bp.post('/shop-orders/<int:order_id>/sepay-sync')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_sepay_sync(order_id):
    require_reception()
    _validate_shop_ajax_csrf()
    try:
        lock_management()
        require_reception()
        order = db.session.execute(
            db.text('SELECT * FROM billing.orders WHERE "orderID" = :id FOR UPDATE'),
            {'id': order_id},
        ).mappings().first()
        if order is None:
            abort(404)
        guard_invoice(order_id)
        if order['paidAt'] is not None:
            db.session.rollback()
            return jsonify(ok=True, paid=True, message='Đơn hàng đã được xác nhận thanh toán.')
        result = sync_sepay_transactions_for_order(order_id)
        db.session.commit()
        if result.get('matched'):
            return jsonify(ok=True, paid=True, message='Đã tìm thấy giao dịch và xác nhận thanh toán!')
        return jsonify(ok=True, paid=False, message='Chưa thấy giao dịch chuyển khoản khớp mã đơn.')
    except ValueError as e:
        db.session.rollback()
        return jsonify(ok=False, error=str(e)), 400
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('SePay manual sync failed')
        return jsonify(ok=False, error='Không thể kiểm tra giao dịch lúc này.'), 500


@receptionist_bp.post('/shop-orders/<int:order_id>/ghn-sync')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_ghn_sync(order_id):
    require_reception()
    validate_customer_csrf()
    try:
        lock_management()
        require_reception()
        order = db.session.execute(
            db.text('SELECT * FROM billing.orders WHERE "orderID" = :id FOR UPDATE'),
            {'id': order_id},
        ).mappings().first()
        if order is None:
            abort(404)
        res = sync_ghn_order_status(order)
        db.session.commit()
        label = GHN_STATUS_LABELS.get(res.get('ghn_status'), res.get('ghn_status'))
        flash(f'Đã đồng bộ trạng thái GHN: {label}.', 'success')
    except ValueError as e:
        db.session.rollback()
        flash(str(e), 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('GHN sync failed')
        flash('Không thể đồng bộ trạng thái GHN lúc này.', 'error')
    return redirect(url_for('receptionist.shop_order_detail', order_id=order_id))


@receptionist_bp.post('/shop-orders/<int:order_id>/refund-done')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_refund_done(order_id):
    require_reception()
    validate_customer_csrf()
    staff = ClinicStaff.query.filter_by(userID=current_user.userID,  status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
    if not staff:
        abort(403)
    reference = request.form.get('refund_reference', '').strip()
    if request.form.get('refund_verified') != '1':
        flash('Vui lòng xác nhận đã kiểm tra chứng từ.', 'warning')
        return redirect(url_for('receptionist.shop_order_detail', order_id=order_id))
    try:
        lock_management()
        require_reception()
        order = db.session.execute(
            db.text('SELECT * FROM billing.orders WHERE "orderID" = :id FOR UPDATE'),
            {'id': order_id},
        ).mappings().first()
        if order is None:
            abort(404)
        if order['refundStatus'] != 'NEED_REFUND':
            db.session.rollback()
            flash('Đơn hàng không ở trạng thái cần hoàn tiền.', 'warning')
        elif not refund_ready(order, refund_info(order_id)):
            db.session.rollback()
            flash('Chưa đủ điều kiện hoàn tiền.', 'warning')
        else:
            recorded = db.session.execute(db.text(
                'SELECT "outTxId", "bankReference" FROM billing."orderRefunds" WHERE "orderID" = :id FOR UPDATE'
            ), {'id': order_id}).mappings().first()
            if recorded and recorded['outTxId'] and recorded['bankReference']:
                reference = recorded['bankReference']
            if not reference or len(reference) > 120:
                db.session.rollback()
                flash('Vui lòng nhập mã giao dịch ngân hàng.', 'warning')
                return redirect(url_for('receptionist.shop_order_detail', order_id=order_id))
            dup = db.session.execute(db.text("""
                SELECT 1 WHERE EXISTS (
                    SELECT 1 FROM billing."orderRefunds" WHERE "bankReference" = :ref AND "orderID" <> :oid
                ) OR EXISTS (
                    SELECT 1 FROM billing."shopReturnRefunds" WHERE "bankReference" = :ref
                ) OR EXISTS (
                    SELECT 1 FROM billing."shopReturnRequests" WHERE "refundReference" = :ref
                ) OR EXISTS (
                    SELECT 1 FROM billing.orders WHERE "refundNote" = :note AND "orderID" <> :oid
                )
            """), {'ref': reference, 'note': 'Mã giao dịch: ' + reference, 'oid': order_id}).scalar()
            from app.receptionist.billing_returns import bill06_schema_ready
            if not dup and bill06_schema_ready():
                dup = db.session.execute(db.text('SELECT 1 FROM billing."invoiceRefunds" WHERE "bankReference"=:ref'), {"ref": reference}).scalar()
            if dup:
                db.session.rollback()
                flash('Mã giao dịch ngân hàng này đã được sử dụng cho một giao dịch hoàn tiền khác.', 'warning')
                return redirect(url_for('receptionist.shop_order_detail', order_id=order_id))
            note = 'Mã giao dịch: ' + reference
            db.session.execute(
                db.text(
                    'UPDATE billing.orders SET "refundStatus" = \'REFUNDED\', '
                    '"refundNote" = :note, "refundedAt" = now(), "refundedBy" = :staff, '
                    '"updatedAt" = now() WHERE "orderID" = :id'
                ),
                {'id': order_id, 'note': note or None, 'staff': staff.staffID},
            )
            from app.receptionist.billing_returns import sync_shop_refund_to_invoice
            sync_shop_refund_to_invoice(
                order_id,
                amount=order['paidAmount'],
                reason='Hoàn tiền hủy / giao thất bại đơn Shop',
                actor_staff_id=staff.staffID,
                source_return_id=order_id,
                bank_reference=reference,
            )
            notify_order(order_id, 'SHOP_REFUNDED', 'Đã hoàn tiền đơn hàng', 'Phòng khám đã hoàn tiền chuyển khoản cho đơn hàng của bạn.')
            db.session.commit()
            flash('Đã ghi nhận hoàn tiền cho khách hàng.', 'success')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Refund mark failed')
        flash('Không thể cập nhật trạng thái hoàn tiền lúc này.', 'error')
    return redirect(url_for('receptionist.shop_order_detail', order_id=order_id))


DEMO_NEXT = {'ready_to_pick':['picking','cancel'], 'picking':['cancel'], 'picked':['transporting'], 'transporting':['delivering'], 'delivering':['delivered','delivery_fail'], 'delivery_fail':['delivering','returning'], 'returning':['returned']}

@receptionist_bp.route('/ghn-simulator', methods=['GET','POST'])
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def ghn_simulator():
    require_reception()
    if not demo_enabled(): abort(404)
    if request.method == 'POST':
        validate_customer_csrf()
        try:
            lock_management()
            require_reception()
            order = db.session.execute(db.text("SELECT * FROM billing.orders WHERE \"orderID\"=:id AND \"shippingSource\"='GHN_DEMO' FOR UPDATE"), {'id':request.form.get('order_id',type=int)}).mappings().first()
            if not order: abort(404)
            if is_hybrid_order(order) and not hybrid_enabled(): abort(403)
            target=request.form.get('target')
            if target == 'cancel_test':
                mode=request.form.get('cancel_test')
                if mode not in ('success','failure','timeout') or order['status'] != 'READY_SHIP' or order['ghnStatus'] not in ('ready_to_pick','picking'):
                    raise ValueError('Cấu hình kiểm thử không hợp lệ.')
                db.session.execute(db.text("""UPDATE billing.orders SET "ghnRawPayload"=jsonb_set(COALESCE("ghnRawPayload", '{}'::jsonb), '{cancel_test}', to_jsonb(CAST(:mode AS text)), true) WHERE "orderID"=:id"""),dict(mode=mode,id=order['orderID']))
                db.session.commit(); flash('Đã lưu phản hồi hủy vận đơn kiểm thử.','success')
                return redirect(url_for('receptionist.ghn_simulator',order_id=order['orderID']))
            shortcuts = {'picked': {'attempt_failed': ['transporting','delivering','delivery_fail'], 'attempt_success': ['transporting','delivering','delivered']}, 'transporting': {'attempt_failed':['delivering','delivery_fail'], 'attempt_success':['delivering','delivered']}, 'delivery_fail': {'return_done':['returning','returned'], 'retry_failed':['delivering','delivery_fail'], 'retry_success':['delivering','delivered']}}
            # The journey UI submits attempt_* even when a retry is already delivering.
            if order['ghnStatus'] == 'delivering':
                target = {'attempt_failed': 'delivery_fail', 'attempt_success': 'delivered'}.get(target, target)
            failures = db.session.execute(db.text("""SELECT count(*) FROM billing."shippingEvents"
                WHERE "orderID"=:id AND source='GHN_DEMO' AND status='delivery_fail'"""),
                {'id': order['orderID']}).scalar_one()
            if failures >= 2 and target in ('delivering','delivery_fail','delivered','attempt_failed','attempt_success','retry_failed','retry_success'):
                raise ValueError('Đã hết số lần giao lại. Vui lòng xử lý hoàn hàng.')
            path=shortcuts.get(order['ghnStatus'],{}).get(target)
            if path:
                if order['status'] != 'SHIPPING': raise ValueError('Cần bàn giao hàng trước.')
                for step in path:
                    apply_ghn_status_update(order,step,{'simulation':True,'OrderCode':order['ghnOrderCode'],'Status':step})
                    order=dict(order,ghnStatus=step)
                db.session.commit(); flash('Đã cập nhật hành trình kiểm thử.','success')
                return redirect(url_for('receptionist.shop_order_detail',order_id=order['orderID']) if path[-1]=='returned' else url_for('receptionist.ghn_simulator',order_id=order['orderID']))
            if order['status'] not in ('READY_SHIP','SHIPPING') or target not in DEMO_NEXT.get(order['ghnStatus'],[]): raise ValueError('Chuyển trạng thái không hợp lệ.')
            if target not in ('picking','cancel') and order['status'] != 'SHIPPING': raise ValueError('Cần bàn giao hàng trước.')
            apply_ghn_status_update(order,target,{'simulation':True,'OrderCode':order['ghnOrderCode'],'Status':target})
            db.session.commit(); flash('Đã mô phỏng sự kiện vận chuyển.','success')
        except ValueError as e:
            db.session.rollback(); flash(str(e),'warning')
        except SQLAlchemyError:
            db.session.rollback(); current_app.logger.exception('Simulator failed'); flash('Không thể cập nhật.','error')
        return redirect(url_for('receptionist.ghn_simulator',order_id=request.form.get('order_id',type=int)))
    orders=db.session.execute(db.text("SELECT * FROM billing.orders WHERE \"shippingSource\"='GHN_DEMO' ORDER BY \"orderID\" DESC")).mappings().all()
    selected=request.args.get('order_id',type=int)
    if selected is not None: orders=[o for o in orders if o['orderID']==selected]
    events=db.session.execute(db.text("SELECT * FROM billing.\"shippingEvents\" WHERE source='GHN_DEMO' ORDER BY \"eventID\" DESC")).mappings().all()
    return render_template('receptionist/shop_orders/simulator.html',orders=orders,events=events,labels=GHN_STATUS_LABELS,next_states=DEMO_NEXT,csrf=get_customer_csrf_token(),money=money)


@receptionist_bp.get('/shop-orders/<int:order_id>/refund-status')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_ORDER_MANAGE")
def shop_order_refund_status(order_id):
    require_reception()
    order = db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id'), {'id': order_id}).mappings().first()
    if order is None: abort(404)
    refund = refund_info(order_id)
    ready=refund_ready(order,refund)
    checked=return_checked(order_id) if order['status']=='DELIVERY_FAILED' else False
    response = jsonify(ready=ready, checked=checked, has_account=bool(refund), status=order['refundStatus'], observed=bool(refund and refund['outTxId']), reference=(refund['bankReference'] or '') if refund else '', html=render_template('receptionist/shop_orders/_refund.html', order=order, refund=refund, refund_ready=ready, return_checked=checked, money=money, csrf=get_customer_csrf_token()))
    response.headers['Cache-Control'] = 'no-store'
    return response
