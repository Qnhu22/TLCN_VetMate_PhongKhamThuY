import json
import secrets
from app.extensions import db
from app.shop.workflow import notify_order
from app.shop.checkout import order_items, order_total


def fulfill(order, action, form, staff_id):
    oid=order['orderID']
    args={'id':oid,'staff':staff_id}
    status=order['status']
    pickup=action=='pickup' and status=='READY_PICKUP' and order['deliveryMethod']=='PICKUP'
    ship=action=='ship' and status=='READY_SHIP' and order['deliveryMethod']=='DELIVERY'
    delivered=action=='delivered' and status=='SHIPPING' and order['deliveryMethod']=='DELIVERY'
    failed=action=='failed' and status=='SHIPPING' and order['deliveryMethod']=='DELIVERY'
    create = action in ('create_ghn','create_ghn_demo') and status == 'READY_SHIP' and order['deliveryMethod']=='DELIVERY'
    if not any((pickup,ship,delivered,failed,create)):
        raise ValueError('Thao tác không phù hợp với trạng thái đơn.')
    if ship or delivered or failed or create:
        if order['paymentMethod'] not in ('COD', 'SEPAY'):
            raise ValueError('Phương thức thanh toán của đơn giao hàng không hợp lệ.')
        if order['paymentMethod'] == 'SEPAY' and order['paidAt'] is None:
            raise ValueError('Đơn thanh toán online chưa nhận được tiền từ SePay.')
    if create:
        replacing = bool(order.get("ghnOrderCode"))
        if replacing:
            if order.get("ghnStatus") != "cancel" or order.get("handedAt") or order.get("shippingSource") != "GHN_SANDBOX" or action != "create_ghn":
                raise ValueError("Không thể tạo lại vận đơn này.")
            from app.shop.ghn import ghn_request
            old = ghn_request("POST", "/v2/shipping-order/detail", {"order_code": order["ghnOrderCode"]}) or {}
            if old.get("status") != "cancel": raise ValueError("GHN chưa xác nhận hủy vận đơn cũ.")
            db.session.execute(db.text('UPDATE billing."shippingEvents" SET "trackingCode"=:code WHERE "orderID"=:id AND "trackingCode" IS NULL'), dict(args,code=order["ghnOrderCode"]))
        from app.shop.ghn import create_ghn_order, demo_enabled, record_shipping_event
        items = order_items(oid)
        from app.shop.parcel import order_parcel, override
        package=override(form,order_parcel(order,items))
        db.session.execute(db.text('UPDATE billing.orders SET "actualShippingParcel"=CAST(:p AS jsonb) WHERE "orderID"=:id'),dict(id=oid,p=json.dumps(package)))
        order=dict(order,actualShippingParcel=package)
        total = order_total(order, items)
        demo = action == 'create_ghn_demo'
        if demo and not demo_enabled(): raise ValueError('Chế độ kiểm thử đang tắt.')
        if demo:
            if not order.get('addressSnapshot') or not order.get('shippingFee'): raise ValueError('Thiếu địa chỉ hoặc phí giao hàng đã chốt.')
            ghn_res = dict(order_code='VM' + ''.join(secrets.choice('ABCDEFGHJKLMNPQRSTUVWXYZ23456789') for _ in range(8)), total_fee=order['shippingFee'], expected_delivery_time=None, raw={'simulation':True,'parcel':package})
        else:
            ghn_res = create_ghn_order(order, items, total)
        carrier = 'GHN (kiểm thử)' if demo else 'GHN'
        source = 'GHN_DEMO' if demo else 'GHN_SANDBOX'
        tracking = ghn_res['order_code']
        db.session.execute(
            db.text(
                'UPDATE billing.orders SET '
                '"shippingSource"=:source,carrier=:carrier,"trackingCode"=:tracking,"ghnOrderCode"=:gcode,'
                '"ghnStatus"=:gs,"ghnFee"=:gfee,'
                '"expectedDeliveryTime"=:eta,"ghnRawPayload"=CAST(:graw AS jsonb) '
                'WHERE "orderID"=:id'
            ),
            dict(
                args,
                source=source,
                carrier=carrier,
                tracking=tracking,
                gcode=tracking,
                gs=ghn_res.get("status", "ready_to_pick"),
                gfee=ghn_res['total_fee'],
                eta=ghn_res['expected_delivery_time'],
                graw=json.dumps(ghn_res['raw'], ensure_ascii=False),
            ),
        )
        record_shipping_event(oid, source, ghn_res.get("status", "ready_to_pick"), tracking)
        if replacing: notify_order(oid,"SHOP_READY","Đã cập nhật vận đơn","Đơn hàng đã được đăng ký lại vận chuyển.")
        return
    from app.shop.ghn import is_hybrid_order
    if is_hybrid_order(order):
        from app.shop.ghn import hybrid_enabled
        if not hybrid_enabled(): raise ValueError('Chế độ kiểm thử kết hợp đang tắt.')
    if order.get('shippingSource') == 'GHN_DEMO' and action in ('ship','delivered','failed'):
        from app.shop.ghn import demo_enabled
        if not demo_enabled(): raise ValueError('Chế độ kiểm thử đang tắt.')
    if ship and order.get('shippingSource') == 'GHN_SANDBOX':
        from app.shop.ghn import ghn_request, PICKED_STATES, apply_ghn_status_update, hybrid_enabled
        data = ghn_request('POST','/v2/shipping-order/detail',{'order_code':order['ghnOrderCode']}) or {}
        if hybrid_enabled() and data.get('status') in ('ready_to_pick','picking') and order.get('ghnStatus') in ('ready_to_pick','picking'):
            db.session.execute(db.text('UPDATE billing.orders SET "shippingSource"=:source WHERE "orderID"=:id'), dict(args,source='GHN_DEMO'))
            order=dict(order,shippingSource='GHN_DEMO')
        elif data.get('status') not in PICKED_STATES or order.get('ghnStatus') in ('cancel','returned','lost','damage'):
            raise ValueError('GHN chưa xác nhận lấy hàng hoặc vận đơn không còn hợp lệ. Hãy đồng bộ trạng thái.')
        if not is_hybrid_order(order): apply_ghn_status_update(order,data['status'],data)
    if ship and order.get('ghnOrderCode') and order.get('ghnStatus') in ('cancel','returned','lost','damage'):
        raise ValueError('Vận đơn GHN không còn hợp lệ.')
    if delivered and order.get('ghnOrderCode') and order.get('ghnStatus') != 'delivered':
        raise ValueError('Cần đồng bộ GHN giao thành công trước khi hoàn tất.')
    if failed and order.get('ghnOrderCode'):
        raise ValueError('Hãy đồng bộ trạng thái GHN thay vì ghi nhận thất bại thủ công.')
    ship_mode = form.get('ship_mode', 'manual')
    if ship and not order.get('ghnOrderCode') and (not form.get('carrier','').strip() or not form.get('tracking','').strip()):
        raise ValueError('Vui lòng nhập đơn vị vận chuyển và mã vận đơn.')
    already_paid = order['paidAt'] is not None
    need_collect_payment = (pickup and not already_paid) or (delivered and not already_paid)

    if need_collect_payment:
        via=form.get('paid_via') if pickup else 'COD'
        if pickup and via == 'TRANSFER':
            raise ValueError('Đơn chuyển khoản chưa được SePay xác nhận thanh toán. Vui lòng quét QR hoặc bấm Kiểm tra giao dịch.')
        if form.get('received')!='yes' or form.get('handed')!='yes' or via not in (('CASH',) if pickup else ('COD',)) or already_paid:
            raise ValueError('Cần xác nhận đã nhận đủ tiền và giao đủ hàng.')
        args.update(via=via,amount=order_total(order,order_items(oid)))
    elif (pickup or delivered) and already_paid:
        if form.get('handed')!='yes':
            raise ValueError('Cần xác nhận bàn giao đủ hàng.')
    if ship and already_paid and order['paymentMethod'] == 'COD':
        raise ValueError('Đơn COD đã ghi nhận thanh toán; cần kiểm tra đối soát.')
    if pickup or ship:
        if form.get('handed')!='yes': raise ValueError('Cần xác nhận bàn giao đủ hàng.')
        if order['handedAt'] is not None: raise ValueError('Đơn đã bàn giao.')
        valid=db.session.execute(db.text("""SELECT EXISTS(SELECT 1 FROM billing."orderItems" WHERE "orderID"=:id) AND NOT EXISTS(SELECT 1 FROM billing."orderItems" i WHERE i."orderID"=:id AND i.quantity <> (SELECT coalesce(sum(r.quantity),0) FROM billing."orderStockReservations" r JOIN inventory."productBatches" b ON b."batchID"=r."batchID" WHERE r."orderID"=i."orderID" AND r."productID"=i."productID" AND r.status='RESERVED' AND b.status='ACTIVE' AND (b."expiryDate" IS NULL OR b."expiryDate">=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)))"""),args).scalar()
        if not valid: raise ValueError('Hàng giữ không đủ hoặc lô không còn hợp lệ.')
        rows=db.session.execute(db.text("""UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=:id AND status='RESERVED' RETURNING "batchID",quantity"""),args).mappings().all()
        for r in rows:
            db.session.execute(db.text("""INSERT INTO inventory."inventoryTransactions" ("batchID","transactionType","quantityChange","referenceType","referenceID",reason,"performedByStaffID","operationKey") VALUES (:batch,'SALE',:qty,'SHOP_ORDER',:id,'Bàn giao đơn cửa hàng',:staff,:key)"""),dict(args,batch=r['batchID'],qty=-r['quantity'],key=f'SHOP-SALE-{oid}'))
        if ship and order.get('ghnOrderCode'):
            db.session.execute(db.text('UPDATE billing.orders SET "handedAt"=now(),"handedBy"=:staff WHERE "orderID"=:id'),args)
        else:
            carrier=form.get('carrier','').strip(); tracking=form.get('tracking','').strip()
            if len(carrier)>150 or len(tracking)>100: raise ValueError('Thông tin vận chuyển quá dài.')
            db.session.execute(db.text('UPDATE billing.orders SET "handedAt"=now(),"handedBy"=:staff,carrier=:carrier,"trackingCode"=:tracking WHERE "orderID"=:id'),dict(args,carrier=carrier or None if ship else None,tracking=tracking or None if ship else None))
    if pickup or delivered:
        if delivered and order['handedAt'] is None: raise ValueError('Chưa ghi nhận xuất hàng.')
        if need_collect_payment:
            db.session.execute(db.text("""UPDATE billing.orders SET status='COMPLETED',"paidAt"=now(),"paidBy"=:staff,"paidAmount"=:amount,"paidVia"=:via,"updatedAt"=now() WHERE "orderID"=:id"""),args)
        else:
            db.session.execute(db.text("""UPDATE billing.orders SET status='COMPLETED',"updatedAt"=now() WHERE "orderID"=:id"""),args)
        notify_order(oid,'SHOP_COMPLETED','Đơn hàng đã hoàn tất','Đã ghi nhận thanh toán và giao đủ hàng.')
    elif ship:
        if order.get('shippingSource') == 'GHN_DEMO':
            from app.shop.ghn import demo_enabled, apply_ghn_status_update
            if not demo_enabled(): raise ValueError('Chế độ kiểm thử đang tắt.')
            apply_ghn_status_update(order, 'picked', {'simulation':True})
        elif not order.get('ghnOrderCode'):
            db.session.execute(db.text('UPDATE billing.orders SET "shippingSource"=\'MANUAL\' WHERE "orderID"=:id'),args)
        db.session.execute(db.text("UPDATE billing.orders SET status='SHIPPING', \"updatedAt\"=now() WHERE \"orderID\"=:id"),args)
        notify_order(oid,'SHOP_SHIPPING','Đơn hàng đang được giao','Đơn đã bàn giao vận chuyển.')
    elif failed:
        reason=form.get('reason','').strip()
        if not 1<=len(reason)<=500: raise ValueError('Nhập lý do giao thất bại (1–500 ký tự).')
        refund_state = 'NEED_REFUND' if order['paidAt'] is not None else 'NONE'
        db.session.execute(db.text("UPDATE billing.orders SET status='DELIVERY_FAILED', \"deliveryFailure\"=:reason, \"refundStatus\"=:refund, \"updatedAt\"=now() WHERE \"orderID\"=:id"),dict(args,reason=reason,refund=refund_state))
        notify_order(oid,'SHOP_DELIVERY_FAILED','Giao hàng chưa thành công',reason + (' Vui lòng cung cấp tài khoản nhận hoàn tiền trong chi tiết đơn.' if order['paymentMethod']=='SEPAY' and order['paidAt'] is not None else ''))
        notify_order(oid,'SHOP_DELIVERY_FAILED','Đơn giao thất bại cần xử lý',reason,reception=True)
