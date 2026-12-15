from app.auth.decorators import permission_required, permission_if_authenticated
from app.shop.refunds import BANKS, refund_info, save_refund, failed_refund, return_checked
from app.shop.workflow import LABELS, CANCELLABLE, latest_cancel, notify_order
from app.shop.pagination import page_info
from app.shop.pickup import expire_pickups, extension, change_extension
"""Address book, checkout review and transactional order placement."""
import hmac
import re
from decimal import Decimal
from flask import abort, jsonify, request, session, render_template, url_for, redirect, flash
from uuid import UUID, uuid4
import json
from sqlalchemy.exc import SQLAlchemyError
from app.models.cart import CartItem
from app.models.inventory import Product
from app.manager.staff_service import lock_management
from itsdangerous import URLSafeTimedSerializer, BadSignature
from flask import current_app
from app.extensions import db
from app.shop import shop_bp
from app.shop.cart import owner, locked_cart, read_items, snapshot
from app.shop.catalog import positive_id
from app.shop.routes import money


def authorized():
    oid = owner()
    if oid is None:
        abort(401)
    return oid


def rows(oid):
    return [dict(r) for r in db.session.execute(db.text('SELECT * FROM billing."ownerAddresses" WHERE "ownerID"=:oid ORDER BY "isDefault" DESC,"addressID"'), {'oid':oid}).mappings()]


def public_rows(oid):
    return [dict(r, addressID=str(r['addressID']), ownerID=str(oid)) for r in rows(oid)]


def payload():
    expected = session.get('activation_csrf_token','')
    if not expected or not hmac.compare_digest(expected, request.headers.get('X-CSRF-Token','')):
        abort(400)
    data = request.get_json(silent=True)
    if not isinstance(data,dict): abort(400)
    return data


@shop_bp.get('/addresses')
@permission_if_authenticated("OWNER_SHOP_ADDRESS_MANAGE")
def addresses():
    oid = authorized()
    return_id = request.args.get('return_order', type=int)
    back_url = url_for('shop.index')
    back_label = 'Cửa hàng'
    if return_id and return_id > 0:
        from app.shop.return_requests import order_row
        order_row(return_id, oid)
        back_url = url_for('shop.return_request', oid=return_id)
        back_label = 'Yêu cầu trả hàng'
    return render_template('shop/addresses.html', back_url=back_url, back_label=back_label)


@shop_bp.route('/addresses/api', methods=['GET','POST'])
@permission_if_authenticated("OWNER_SHOP_ADDRESS_MANAGE")
def address_api():
    oid = authorized()
    if request.method == 'GET':
        return jsonify(addresses=public_rows(oid)),200,{'Cache-Control':'no-store'}
    data = payload()
    try:
        db.session.execute(db.text('SELECT "ownerID" FROM medical."ownerProfiles" WHERE "ownerID"=:oid FOR UPDATE'),{'oid':oid})
        existing = rows(oid)
        action = data.get('action')
        aid = positive_id(data.get('addressID')) if action != 'add' else None
        if action != 'add' and not any(r['addressID']==aid for r in existing): abort(404)
        args = {'oid':oid,'aid':aid}
        if action in ('add','edit'):
            for key,limit in [('recipientName',150),('phone',20),('province',100),('ward',100),('addressLine',300)]:
                val = data.get(key)
                if not isinstance(val,str) or not val.strip() or len(val.strip())>limit: raise ValueError('Vui lòng nhập đầy đủ thông tin địa chỉ hợp lệ.')
                args[key]=val.strip()
            if not re.fullmatch(r'0[0-9]{9}',args['phone']): raise ValueError('Số điện thoại cần gồm 10 chữ số, bắt đầu bằng 0.')
            from app.shop.ghn import get_provinces, get_wards
            ghn_pid = data.get('ghnProvinceId')
            ghn_wcode = str(data.get('ghnWardCode') or '')
            if not str(ghn_pid or '').isdigit() or not ghn_wcode.isdigit():
                raise ValueError('Vui lòng chọn tỉnh/thành và phường/xã từ danh mục GHN.')
            pid = int(ghn_pid)
            province = next((p for p in get_provinces() if p['id'] == pid), None)
            ward = next((w for w in get_wards(pid) if w['code'] == ghn_wcode), None) if province else None
            if not province or not ward:
                raise ValueError('Địa chỉ không hợp lệ. Vui lòng chọn lại.')
            args.update(province=province['name'], ward=ward['name'], ghnProvinceId=pid,
                        ghnWardCode=ghn_wcode, ghnDistrictId=None, ghnDistrictName=None)
            if action=='add':
                if len(existing)>=20: raise ValueError('Tối đa 20 địa chỉ.')
                aid=db.session.execute(db.text('INSERT INTO billing."ownerAddresses" ("ownerID","recipientName",phone,province,ward,"addressLine","ghnProvinceId","ghnDistrictId","ghnWardCode","ghnDistrictName") VALUES (:oid,:recipientName,:phone,:province,:ward,:addressLine,:ghnProvinceId,:ghnDistrictId,:ghnWardCode,:ghnDistrictName) RETURNING "addressID"'),args).scalar_one()
            else:
                db.session.execute(db.text('UPDATE billing."ownerAddresses" SET "recipientName"=:recipientName,phone=:phone,province=:province,ward=:ward,"addressLine"=:addressLine,"ghnProvinceId"=:ghnProvinceId,"ghnDistrictId"=:ghnDistrictId,"ghnWardCode"=:ghnWardCode,"ghnDistrictName"=:ghnDistrictName WHERE "ownerID"=:oid AND "addressID"=:aid'),args)
        elif action=='delete':
            db.session.execute(db.text('DELETE FROM billing."ownerAddresses" WHERE "ownerID"=:oid AND "addressID"=:aid'),args)
        elif action!='default': raise ValueError('Thao tác không hợp lệ.')
        if action == 'default' or action in ('add','edit'):
            enabled = data.get('isDefault') is True
            if enabled:
                db.session.execute(db.text('UPDATE billing."ownerAddresses" SET "isDefault"=false WHERE "ownerID"=:oid AND "isDefault"'),args)
            db.session.execute(db.text('UPDATE billing."ownerAddresses" SET "isDefault"=:enabled WHERE "ownerID"=:oid AND "addressID"=:aid'),dict(oid=oid,aid=aid,enabled=enabled))
        result=public_rows(oid)
        db.session.commit()
        return jsonify(addresses=result)
    except (ValueError,TypeError) as exc:
        db.session.rollback()
        return jsonify(error=str(exc)),400


def validated(oid,data, allow_missing_fee=False):
    ids=data.get('ids')
    if not isinstance(ids,list) or not 1<=len(ids)<=100: raise ValueError('Chọn sản phẩm trong giỏ hàng.')
    ids=set(positive_id(x) for x in ids)
    cart=locked_cart(oid)
    items=read_items(cart)
    if not ids.issubset(items): raise ValueError('Giỏ hàng đã thay đổi. Vui lòng kiểm tra lại.')
    result=snapshot({pid:items[pid] for pid in sorted(ids)})
    if not result['valid']: raise ValueError('Sản phẩm đã thay đổi hoặc không đủ tồn kho.')
    method=data.get('method')
    if method not in ('PICKUP','DELIVERY'): raise ValueError('Chọn hình thức nhận hàng.')
    address=None
    if method=='DELIVERY':
        if not all(r['shippable'] for r in result['items']): raise ValueError('Có sản phẩm chỉ nhận tại phòng khám.')
        aid=positive_id(data.get('addressID'))
        address=next((r for r in public_rows(oid) if r['addressID']==str(aid)),None)
        if address is None: raise ValueError('Chọn địa chỉ nhận hàng hợp lệ.')
        address={k:address.get(k) for k in ('addressID','recipientName','phone','province','ward','addressLine','ghnProvinceId','ghnDistrictId','ghnWardCode','ghnDistrictName')}
        payment = data.get('paymentMethod') or 'COD'
        if payment not in ('COD', 'SEPAY'):
            raise ValueError('Chọn phương thức thanh toán hợp lệ.')
    else:
        payment = 'AT_CLINIC'
    subtotal=sum((Decimal(r['subtotal_minor'])/100 for r in result['items']),Decimal(0))
    from app.shop.parcel import product_spec, parcel
    for item in result['items']: item['shippingSpec']=product_spec(item['id'])
    package=None
    shipping_error=None
    if method=='DELIVERY':
        from app.shop.ghn import calculate_shipping_fee
        try:
            package = parcel(result['items'])
            fee = calculate_shipping_fee(address, package, int(subtotal))
        except (ValueError, TypeError) as exc:
            if not allow_missing_fee: raise
            shipping_error = str(exc)
            fee = None
    else:
        fee = Decimal(0)
    return cart, ids, dict(shippingError=shipping_error,parcel=package,items=result['items'],subtotal=money(subtotal),fee=money(fee) if fee is not None else None,total=money(subtotal+fee) if fee is not None else None,method=method,payment=payment,address=address), fee


def signer():
    return URLSafeTimedSerializer(current_app.secret_key,salt='shop-order-review-v1')


def fingerprint(review):
    return [review['method'],review['payment'],review['address'],[(r['id'],r['quantity'],r['subtotal_minor'],r['name'],r['variant']) for r in review['items']],review['fee'],review['parcel'],[r['shippingSpec'] for r in review['items']]]

@shop_bp.post('/checkout/preview')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def checkout_preview():
    oid=authorized(); data=payload()
    try:
        _,_,review,fee=validated(oid,data, allow_missing_fee=True)
        from app.shop.voucher_checkout import checkout_vouchers
        review['vouchers']=checkout_vouchers(oid,review['items'],fee,review['payment'],review['method'])
        review['grossAmount']=int(sum(Decimal(i['subtotal_minor'])/100 for i in review['items'])+fee) if fee is not None else None
        review['token']=signer().dumps([oid,fingerprint(review),review['vouchers']]) if fee is not None else None
        return jsonify(review),200,{'Cache-Control':'no-store'}
    except (ValueError,TypeError) as exc:
        return jsonify(error=str(exc)),400
    finally:
        db.session.rollback()

@shop_bp.post('/checkout/place')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def place_order():
    oid=authorized(); data=payload()
    try:
        key=str(UUID(str(data.get('key'))))
        lock_management()
        previous=db.session.execute(db.text('SELECT "orderID" FROM billing.orders WHERE "requestKey"=:key AND "ownerID"=:oid'),dict(key=key,oid=oid)).scalar()
        if previous is not None:
            db.session.rollback()
            return jsonify(url=url_for('shop.order_success',order_id=previous))
        cart,ids,review,fee=validated(oid,data)
        from app.shop.voucher_checkout import checkout_vouchers
        available=checkout_vouchers(oid,review['items'],fee,review['payment'],review['method'])
        signed=signer().loads(data.get('token',''),max_age=900)
        if signed!=json.loads(json.dumps([oid,fingerprint(review),available])):
            raise ValueError('Thông tin đơn đã thay đổi. Vui lòng kiểm tra lại.')
        selected=[]
        for field,bucket in [('productVoucher','PRODUCT'),('shippingVoucher','SHIPPING')]:
            vid=str(data.get(field) or '')
            if not vid: continue
            match=next((v for v in available if v['id']==vid and v['bucket']==bucket and v['status']=='AVAILABLE'),None)
            if not match: raise ValueError('Voucher không còn khả dụng.')
            selected.append(match)
        discounts={v['bucket']:v['discount'] for v in selected}
        if sum(Decimal(i['subtotal_minor'])/100 for i in review['items'])+fee-sum(discounts.values())<=0:
            raise ValueError('Đơn hàng phải có số tiền thanh toán lớn hơn 0.')
        order_id=db.session.execute(db.text('''INSERT INTO billing.orders ("orderCode","ownerID","requestKey","deliveryMethod","paymentMethod","shippingFee","addressSnapshot","paymentExpiresAt") VALUES (:code,:oid,:key,:method,:payment,:fee,CAST(:address AS jsonb), CASE WHEN :method = 'DELIVERY' AND :payment = 'SEPAY' THEN now() + interval '15 minutes' ELSE NULL END) RETURNING "orderID"'''),dict(code='VM-'+uuid4().hex,oid=oid,key=key,method=review['method'],payment=review['payment'],fee=fee,address=json.dumps(review['address']))).scalar_one()
        db.session.execute(db.text('UPDATE billing.orders SET "shippingParcel"=CAST(:p AS jsonb) WHERE "orderID"=:id'),dict(p=json.dumps(review['parcel']),id=order_id))
        for item in review['items']:
            pid=int(item['id']); qty=item['quantity']; product=db.session.get(Product,pid)
            db.session.refresh(product, with_for_update=True)
            if product.salePrice * item['quantity'] * 100 != Decimal(item['subtotal_minor']):
                raise ValueError('Giá sản phẩm đã thay đổi.')
            db.session.execute(db.text('''INSERT INTO billing."orderItems" ("orderID","productID","productName","variantLabel",unit,quantity,"unitPrice","shippingSpec") VALUES (:oid,:pid,:name,:variant,:unit,:qty,:price,CAST(:spec AS jsonb))'''),dict(oid=order_id,pid=pid,name=product.name,variant=product.variantLabel,unit=product.unit,qty=qty,price=product.salePrice,spec=json.dumps(item['shippingSpec'])))
            lots=db.session.execute(db.text('''SELECT b."batchID", floor(coalesce((SELECT sum(t."quantityChange") FROM inventory."inventoryTransactions" t WHERE t."batchID"=b."batchID"),0)-coalesce((SELECT sum(r.quantity) FROM billing."orderStockReservations" r WHERE r."batchID"=b."batchID" AND r.status='RESERVED'),0)) AS available FROM inventory."productBatches" b WHERE b."productID"=:pid AND b.status='ACTIVE' AND (b."expiryDate" IS NULL OR b."expiryDate">=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date) ORDER BY b."expiryDate" NULLS LAST,b."receivedAt",b."batchID" FOR UPDATE OF b'''),dict(pid=pid)).all()
            for lot in lots:
                take=min(qty,max(0,int(lot.available)))
                if take:
                    db.session.execute(db.text('''INSERT INTO billing."orderStockReservations" ("orderID","productID","batchID",quantity) VALUES (:oid,:pid,:bid,:qty)'''),dict(oid=order_id,pid=pid,bid=lot.batchID,qty=take)); qty-=take
                if not qty: break
            if qty: raise ValueError('Không đủ tồn khả dụng. Vui lòng kiểm tra lại.')
        db.session.execute(db.text('UPDATE billing.orders SET "productVoucherDiscount"=:p,"shippingVoucherDiscount"=:s WHERE "orderID"=:id'),dict(p=discounts.get('PRODUCT',0),s=discounts.get('SHIPPING',0),id=order_id))
        for v in selected:
            db.session.execute(db.text('''INSERT INTO billing."shopOrderVouchers" ("orderID","voucherID","ownerID",bucket,discount,snapshot) VALUES (:id,:vid,:oid,:bucket,:discount,CAST(:snapshot AS jsonb))'''),dict(id=order_id,vid=int(v['id']),oid=oid,bucket=v['bucket'],discount=v['discount'],snapshot=json.dumps(v)))
            for pid,amount in v['allocations'].items():
                db.session.execute(db.text('''INSERT INTO billing."shopOrderVoucherAllocations" ("orderID","voucherID","productID",discount) VALUES (:id,:vid,:pid,:amount)'''),dict(id=order_id,vid=int(v['id']),pid=int(pid),amount=amount))
        CartItem.query.filter(CartItem.cartID==cart.cartID,CartItem.productID.in_(ids)).delete(synchronize_session=False)
        if review['payment'] == 'SEPAY':
            from app.shop.sepay import get_or_create_sepay_payment
            order_row = db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id'), dict(id=order_id)).mappings().one()
            get_or_create_sepay_payment(order_row, order_total(order_row, order_items(order_id)), staff_id=None)
        notify_order(order_id,"SHOP_PLACED","Đặt hàng thành công","Đơn đang chờ xác nhận." if review['payment'] != 'SEPAY' else "Vui lòng quét mã QR SePay để thanh toán trong 15 phút.")
        notify_order(order_id,"SHOP_NEW","Có đơn hàng mới","Vui lòng kiểm tra và xác nhận.",reception=True)
        db.session.commit()
        return jsonify(url=url_for('shop.order_success',order_id=order_id))
    except (ValueError,TypeError,BadSignature):
        db.session.rollback(); return jsonify(error='Không thể đặt hàng. Vui lòng kiểm tra lại đơn và tồn kho.'),409
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('Order placement failed'); return jsonify(error='Không thể tạo đơn lúc này. Vui lòng thử lại.'),409

@shop_bp.get('/orders/<int:order_id>/success')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def order_success(order_id):
    oid=authorized()
    from app.shop.sepay import expire_unpaid_sepay_orders, latest_payment_for_order, payment_review_required
    if expire_unpaid_sepay_orders(order_id):
        db.session.commit()
    order=db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid'),dict(id=order_id,oid=oid)).mappings().first()
    if order is None: abort(404)
    if order['deliveryMethod'] == 'DELIVERY' and order['paymentMethod'] == 'SEPAY':
        if order['status'] == 'PENDING' and not order['paidAt'] and not payment_review_required(order_id):
            session['shop_sepay_placed_order'] = order_id
        return redirect(url_for('shop.order_detail', order_id=order_id))
    return render_template('shop/order_success.html',shipping_events=shipping_events(order_id),order=order,items=order_items(order_id),total=order_total(order,order_items(order_id)),sepay_payment=latest_payment_for_order(order_id), payment_review=payment_review_required(order_id))


def shipping_events(order_id):
    return db.session.execute(db.text('SELECT * FROM billing."shippingEvents" WHERE "orderID"=:id ORDER BY "eventID" DESC'),dict(id=order_id)).mappings().all()


def order_items(order_id):
    rows = db.session.execute(db.text('SELECT * FROM billing."orderItems" WHERE "orderID"=:id ORDER BY "productID"'), {'id':order_id}).mappings().all()
    products = {p.productID:p for p in db.session.scalars(db.select(Product).where(Product.productID.in_([r['productID'] for r in rows])))}
    return [dict(r, image_product=products.get(r['productID'])) for r in rows]


def order_total(order, items):
    return sum((i['quantity'] * i['unitPrice'] for i in items), Decimal(0)) + (order['shippingFee'] or Decimal(0)) - order.get('productVoucherDiscount',0) - order.get('shippingVoucherDiscount',0)


@shop_bp.get('/orders')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def orders():
    oid=authorized()
    from app.shop.sepay import expire_unpaid_sepay_orders, payment_review_required
    if expire_pickups(): db.session.commit()
    if expire_unpaid_sepay_orders():
        db.session.commit()
    status=request.args.get('status','')
    q=request.args.get('q','').strip()[:120]
    if status and status not in LABELS and status not in ('TRANSPORT','RETURNING'): abort(400)
    where = """ WHERE o."ownerID"=:oid AND (:status='' OR o.status=:status OR (:status='TRANSPORT' AND o.status IN ('READY_SHIP','SHIPPING')) OR (:status='RETURNING' AND (r.status IN ('PENDING','APPROVED','RECEIVED','NEED_REFUND') OR o."refundStatus"='NEED_REFUND'))) AND (:q='' OR strpos(lower(o."orderCode"),lower(:q))>0 OR strpos(CAST(o."orderID" AS text),:q)>0 OR EXISTS (SELECT 1 FROM billing."orderItems" i WHERE i."orderID"=o."orderID" AND strpos(lower(i."productName"),lower(:q))>0))"""
    source=' FROM billing.orders o LEFT JOIN billing."shopReturnRequests" r ON r."orderID"=o."orderID"'
    args=dict(oid=oid,status=status,q=q)
    pager=page_info(db.session.execute(db.text('SELECT count(*)'+source+where),args).scalar_one())
    records=db.session.execute(db.text('SELECT o.*, r.status AS return_status'+source+where+' ORDER BY o."createdAt" DESC,o."orderID" DESC LIMIT :limit OFFSET :offset'),dict(args,**pager)).mappings().all()
    cards=[]
    for record in records:
        items=order_items(record['orderID'])
        cards.append(dict(record,items_list=items,total=order_total(record,items),payment_review=payment_review_required(record['orderID'])))
    return render_template('shop/orders.html',orders=cards,status=status,q=q,pager=pager,labels=LABELS)


@shop_bp.post('/orders/<int:order_id>/reorder')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def reorder(order_id):
    oid = authorized()
    expected = session.get('activation_csrf_token', '')
    if not expected or not hmac.compare_digest(expected, request.form.get('csrf_token', '')):
        abort(400)
    record = db.session.execute(db.text('SELECT status, "ghnStatus" FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid'), dict(id=order_id, oid=oid)).mappings().first()
    if record is None: abort(404)
    if record['status'] not in ('COMPLETED','CANCELLED','DELIVERY_FAILED') or (record['status']=='DELIVERY_FAILED' and record['ghnStatus'] not in (None,'returned','lost','damage','cancel')):
        abort(409)
    try:
        cart = locked_cart(oid)
        existing = {r.productID:r for r in CartItem.query.filter_by(cartID=cart.cartID).all()}
        added = skipped = 0
        for item in order_items(order_id):
            pid = item['productID']
            old = existing.get(pid)
            qty = old.quantity if old else 0
            check = snapshot({pid:qty+item['quantity']})['items'][0]
            if check.get('issue') and not check.get('stock'):
                skipped += 1
                continue
            # Only direct-sale items can be added, even when stock exists.
            if check.get('issue') and check['issue'] != 'Số lượng vượt tồn kho hiện tại.':
                skipped += 1
                continue
            increase = min(item['quantity'], max(0, check.get('stock',0)-qty), 999-qty)
            if not increase or (old is None and len(existing)>=100):
                skipped += 1
                continue
            if old:
                old.quantity += increase
                old.updatedAt = db.func.now()
            else:
                row = CartItem(cartID=cart.cartID,productID=pid,quantity=increase)
                db.session.add(row)
                existing[pid] = row
            added += increase
            if increase < item['quantity']: skipped += 1
        db.session.commit()
        flash(f'Đã thêm {added} sản phẩm vào giỏ hàng.' + (f' {skipped} mặt hàng không thể thêm đủ do tồn kho hoặc điều kiện bán.' if skipped else ''), 'success' if added else 'warning')
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception('Reorder failed')
        flash('Không thể đặt lại lúc này. Vui lòng thử lại.', 'warning')
    return redirect(url_for('shop.cart_page'))


@shop_bp.get('/orders/<int:order_id>')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def order_detail(order_id):
    oid=authorized()
    if expire_pickups(order_id): db.session.commit()
    from app.shop.sepay import expire_unpaid_sepay_orders, latest_payment_for_order, payment_review_required
    if expire_unpaid_sepay_orders(order_id):
        db.session.commit()
    order=db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid'),dict(id=order_id,oid=oid)).mappings().first()
    if order is None: abort(404)
    items=order_items(order_id)
    just_placed = session.get('shop_sepay_placed_order') == order_id
    if just_placed:
        session.pop('shop_sepay_placed_order', None)
    cancel = latest_cancel(order_id)
    cancel_staff = None
    if cancel and cancel['resolvedBy'] is not None:
        cancel_staff = db.session.execute(db.text('''
            SELECT u."fullName" AS name,
                   CASE WHEN st.status='ACTIVE' AND u.status='ACTIVE'
                        AND st."staffType"='RECEPTIONIST' THEN u.phone END AS phone
            FROM auth.users u
            LEFT JOIN clinic."clinicStaff" st ON st."userID"=u."userID"
            WHERE u."userID"=:uid
        '''), {'uid': cancel['resolvedBy']}).mappings().first()
    from app.shop.return_requests import eligible, order_row, info
    return_available = order['status']=='COMPLETED' and order['deliveryMethod'] in ('PICKUP','DELIVERY') and (info(order_id) is not None or eligible(order_row(order_id, oid)))
    from app.account.invoices import linked_invoice
    return render_template('shop/order_detail.html', invoice_link=linked_invoice('order', order_id),return_available=return_available,return_exists=bool(info(order_id)) if return_available else False,cancel_staff=cancel_staff,clinic_phone=current_app.config.get('VETMATE_CLINIC_PHONE'),clinic_email=current_app.config.get('VETMATE_CLINIC_EMAIL'),banks=BANKS,failed_refund=failed_refund(order),return_checked=return_checked(order_id) if order["status"]=="DELIVERY_FAILED" else False,refund=refund_info(order_id),just_placed=just_placed,shipping_events=shipping_events(order_id),order=order,items=items,total=order_total(order,items),cancel=cancel,pickup_extension=extension(order_id),sepay_payment=latest_payment_for_order(order_id), payment_review=payment_review_required(order_id))


@shop_bp.get('/orders/<int:order_id>/payment-status')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def customer_order_payment_status(order_id):
    oid=authorized()
    from datetime import datetime, timezone
    from app.shop.sepay import expire_unpaid_sepay_orders, latest_payment_for_order, payment_review_required
    if expire_unpaid_sepay_orders(order_id):
        db.session.commit()
    order=db.session.execute(db.text('SELECT "orderID", status, "paymentMethod", "paidAt", "paidVia", "paidAmount", "paymentExpiresAt" FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid'),dict(id=order_id,oid=oid)).mappings().first()
    if order is None: abort(404)
    remaining = 0
    if order['paymentExpiresAt'] and order['paidAt'] is None and order['status'] == 'PENDING':
        remaining = max(0, int((order['paymentExpiresAt'] - datetime.now(timezone.utc)).total_seconds()))
    return jsonify(
        paid=order['paidAt'] is not None,
        expired=order['status'] == 'CANCELLED' and order['paymentMethod'] == 'SEPAY' and order['paidAt'] is None,
        status=order['status'],
        paidVia=order['paidVia'],
        paidAmount=float(order['paidAmount']) if order['paidAmount'] is not None else None,
        remainingSeconds=remaining,
        reviewRequired=payment_review_required(order_id),
        payment=latest_payment_for_order(order_id),
    ), 200, {'Cache-Control': 'no-store'}


@shop_bp.post('/orders/<int:order_id>/sepay-sync')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def customer_order_sepay_sync(order_id):
    oid=authorized(); payload()
    from app.shop.sepay import expire_unpaid_sepay_orders, sync_sepay_transactions_for_order
    try:
        lock_management()
        if expire_unpaid_sepay_orders(order_id):
            db.session.commit()
            return jsonify(ok=True, paid=False, expired=True, message='Đơn hàng đã quá hạn thanh toán 15 phút.')
        order=db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid FOR UPDATE'),dict(id=order_id,oid=oid)).mappings().first()
        if order is None: abort(404)
        if order['paidAt'] is not None:
            db.session.rollback()
            return jsonify(ok=True, paid=True, message='Đơn hàng đã được xác nhận thanh toán.')
        from app.shop.sepay import payment_review_required
        if payment_review_required(order_id):
            db.session.rollback()
            return jsonify(ok=True, paid=False, reviewRequired=True)
        result = sync_sepay_transactions_for_order(order_id)
        review = payment_review_required(order_id)
        db.session.commit()
        if review:
            return jsonify(ok=True, paid=False, reviewRequired=True)
        if db.session.execute(db.text('SELECT "paidAt" FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid'),dict(id=order_id,oid=oid)).scalar():
            return jsonify(ok=True, paid=True, message='Đã xác nhận thanh toán chuyển khoản!')
        return jsonify(ok=True, paid=False, message='Chưa thấy giao dịch chuyển khoản khớp mã đơn.')
    except ValueError as exc:
        db.session.rollback()
        return jsonify(ok=False, error=str(exc)), 400
    except SQLAlchemyError:
        db.session.rollback()
        return jsonify(ok=False, error='Không thể kiểm tra giao dịch lúc này.'), 500


@shop_bp.post('/orders/<int:order_id>/switch-cod')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def customer_switch_cod(order_id):
    oid=authorized(); payload()
    from app.shop.sepay import expire_unpaid_sepay_orders
    try:
        lock_management()
        if expire_unpaid_sepay_orders(order_id):
            db.session.commit()
            return jsonify(error='Đơn hàng đã quá hạn thanh toán 15 phút và tự động hủy.'), 409
        order=db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid FOR UPDATE'),dict(id=order_id,oid=oid)).mappings().first()
        if order is None: abort(404)
        from app.shop.sepay import payment_review_required
        if payment_review_required(order_id):
            db.session.rollback()
            return jsonify(error='Giao dịch đang chờ đối soát.'), 409
        if order['status'] != 'PENDING' or order['paymentMethod'] != 'SEPAY' or order['paidAt'] is not None:
            db.session.rollback()
            return jsonify(error='Không thể chuyển sang COD ở trạng thái hiện tại.'), 409
        if db.session.execute(db.text("SELECT 1 FROM billing.\"shopOrderVouchers\" WHERE \"orderID\"=:id AND snapshot->>'payment' NOT IN ('ALL','COD')"),dict(id=order_id)).first():
            db.session.rollback()
            return jsonify(error='Voucher không áp dụng cho COD.'),409
        db.session.execute(db.text('UPDATE billing.orders SET "paymentMethod"=\'COD\', "paymentExpiresAt"=NULL, "updatedAt"=now() WHERE "orderID"=:id'), dict(id=order_id))
        db.session.execute(db.text('UPDATE billing."paymentTransactions" SET status=\'CANCELLED\', "updatedAt"=now() WHERE "orderID"=:id AND status=\'PENDING\''), dict(id=order_id))
        notify_order(order_id, 'SHOP_PLACED', 'Đã chuyển sang thanh toán COD', 'Đơn hàng đã chuyển sang thanh toán khi nhận hàng (COD).')
        db.session.commit()
        return jsonify(ok=True)
    except SQLAlchemyError:
        db.session.rollback()
        return jsonify(error='Không thể đổi phương thức thanh toán lúc này.'), 500


@shop_bp.get('/ghn/provinces')
@permission_if_authenticated("OWNER_SHOP_ADDRESS_MANAGE")
def ghn_provinces():
    authorized()
    from app.shop.ghn import get_provinces, is_ghn_configured
    if not is_ghn_configured():
        return jsonify(configured=False, provinces=[])
    try:
        return jsonify(configured=True, provinces=get_provinces())
    except ValueError as exc:
        return jsonify(configured=True, error=str(exc), provinces=[]), 502


@shop_bp.get('/ghn/wards')
@permission_if_authenticated("OWNER_SHOP_ADDRESS_MANAGE")
def ghn_wards():
    authorized()
    from app.shop.ghn import get_wards, is_ghn_configured
    if not is_ghn_configured():
        return jsonify(configured=False, wards=[])
    pid = request.args.get('province_id', type=int)
    if not pid:
        return jsonify(wards=[]), 400
    try:
        return jsonify(configured=True, wards=get_wards(pid))
    except ValueError as exc:
        return jsonify(configured=True, error=str(exc), wards=[]), 502


@shop_bp.post('/orders/<int:order_id>/cancel')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def cancel_order(order_id):
    oid=authorized(); data=payload()
    reason=data.get('reason','')
    if not isinstance(reason,str) or not reason.strip() or len(reason)>500:
        return jsonify(error='Nhập lý do hủy (tối đa 500 ký tự).'),400
    try:
        lock_management()
        order_row=db.session.execute(db.text('SELECT status, "paidAt", "paidAmount", "paymentMethod" FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid FOR UPDATE'),dict(id=order_id,oid=oid)).mappings().first()
        from app.shop.sepay import payment_review_required
        if order_row and payment_review_required(order_id):
            db.session.rollback()
            return jsonify(error='Đơn đã nhận giao dịch, vui lòng liên hệ phòng khám.'),409
        status=order_row['status'] if order_row else None
        if order_row and latest_cancel(order_id) is not None:
            db.session.rollback()
            return jsonify(error='Mỗi đơn hàng chỉ được gửi một yêu cầu hủy. Nếu cần hỗ trợ thêm, vui lòng liên hệ lễ tân.'),409
        if order_row and order_row['paidAt'] is not None and (status=='PENDING' or status in CANCELLABLE):
            save_refund(order_id,data,order_row['paidAmount'])
        if status=='PENDING':
            refund_state = 'NEED_REFUND' if order_row['paidAt'] is not None else 'NONE'
            db.session.execute(db.text("UPDATE billing.orders SET status='CANCELLED', \"cancelReason\"=:reason, \"refundStatus\"=:refund, \"updatedAt\"=now() WHERE \"orderID\"=:id"),dict(id=order_id,reason=reason.strip(),refund=refund_state))
            db.session.execute(db.text("UPDATE billing.\"orderStockReservations\" SET status='RELEASED' WHERE \"orderID\"=:id AND status='RESERVED'"),dict(id=order_id))
            db.session.execute(db.text("UPDATE billing.\"paymentTransactions\" SET status='CANCELLED', \"updatedAt\"=now() WHERE \"orderID\"=:id AND status='PENDING'"),dict(id=order_id))
            notify_order(order_id,'SHOP_CANCELLED','Đơn hàng đã hủy','Bạn đã hủy đơn thành công.')
            notify_order(order_id,'SHOP_CANCELLED','Chủ nuôi đã hủy đơn','Đơn không tiếp tục xử lý.',reception=True)
        elif status in CANCELLABLE:
            db.session.execute(db.text('INSERT INTO billing."orderCancelRequests" ("orderID",reason) VALUES (:id,:reason)'),dict(id=order_id,reason=reason.strip()))
            notify_order(order_id,'SHOP_CANCEL_REQUEST','Đã tiếp nhận yêu cầu hủy','Vui lòng chờ phòng khám phản hồi.')
            notify_order(order_id,'SHOP_CANCEL_REQUEST','Có yêu cầu hủy đơn','Vui lòng xem xét yêu cầu.',reception=True)
        else:
            db.session.rollback(); return jsonify(error='Đơn không thể hủy hoặc đã có yêu cầu đang chờ.'),409
        db.session.commit(); return jsonify(ok=True)
    except ValueError as exc:
        db.session.rollback(); return jsonify(error=str(exc)),400
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('Order cancellation failed'); return jsonify(error='Không thể hủy đơn lúc này.'),409


@shop_bp.post('/orders/<int:order_id>/pickup-extension')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def pickup_extension_request(order_id):
    oid=authorized(); data=payload(); reason=data.get('reason')
    if not isinstance(reason,str): return jsonify(error='Vui lòng nhập lý do.'),400
    try:
        change_extension(order_id,'request',reason.strip(),owner_id=oid)
        db.session.commit(); return jsonify(ok=True)
    except ValueError as exc:
        db.session.rollback(); return jsonify(error=str(exc)),409
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('Pickup extension failed'); return jsonify(error='Không thể gửi yêu cầu.'),500

@shop_bp.post('/orders/<int:order_id>/refund-account')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def refund_account(order_id):
    oid=authorized(); data=payload()
    try:
        lock_management()
        order=db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid FOR UPDATE'),dict(id=order_id,oid=oid)).mappings().first()
        if not order: abort(404)
        if not failed_refund(order) or refund_info(order_id):
            db.session.rollback()
            return jsonify(error='Không thể cung cấp hoặc thay đổi thông tin hoàn tiền lúc này.'),409
        save_refund(order_id,data,order['paidAmount'])
        notify_order(order_id,'SHOP_DELIVERY_FAILED','Đã có thông tin nhận hoàn tiền','Có thể thực hiện hoàn tiền.' if return_checked(order_id) else 'Chờ hoàn tất kiểm tra hàng hoàn.',reception=True)
        db.session.commit()
        return jsonify(ok=True)
    except ValueError as exc:
        db.session.rollback(); return jsonify(error=str(exc)),400
    except SQLAlchemyError:
        db.session.rollback(); current_app.logger.exception('Refund account failed')
        return jsonify(error='Không thể lưu thông tin lúc này.'),500


@shop_bp.post('/orders/<int:order_id>/refund-lookup')
@permission_if_authenticated("OWNER_SHOP_ORDER_MANAGE")
def refund_lookup(order_id):
    import os, time
    from urllib.request import Request, urlopen
    oid = authorized()
    data = payload()
    row = db.session.execute(db.text('SELECT * FROM billing.orders WHERE "orderID"=:id AND "ownerID"=:oid'), dict(id=order_id, oid=oid)).mappings().first()
    from app.shop.return_requests import eligible, order_row, info
    return_lookup = bool(row and eligible(order_row(order_id, oid)) and not info(order_id))
    if not return_lookup and (not row or not row['paidAt'] or (not failed_refund(row) and row['status'] not in ('PENDING','CONFIRMED','READY_PICKUP','READY_SHIP'))):
        abort(403)
    if not return_lookup and ((failed_refund(row) and refund_info(order_id)) or (not failed_refund(row) and latest_cancel(order_id) is not None)):
        return jsonify(error='Đơn hàng đã có yêu cầu hủy.'),409
    bank, account = str(data.get('bank','')), str(data.get('account',''))
    if bank not in BANKS or not re.fullmatch(r'[0-9]{6,24}', account):
        return jsonify(error='Kiểm tra ngân hàng và số tài khoản.'), 400
    client, key = os.getenv('VIETQR_CLIENT_ID'), os.getenv('VIETQR_API_KEY')
    if not client or not key:
        return jsonify(error='Tra cứu chưa được cấu hình. Vui lòng nhập tên thủ công.'), 503
    now = time.time()
    if now - session.get('refund_lookup_at', 0) < 5:
        return jsonify(error='Vui lòng chờ vài giây trước khi tra cứu lại.'), 429
    session['refund_lookup_at'] = now
    try:
        req = Request('https://api.vietqr.io/v2/lookup', data=json.dumps({'bin':bank,'accountNumber':account}).encode(), headers={'Content-Type':'application/json','x-client-id':client,'x-api-key':key}, method='POST')
        with urlopen(req, timeout=6) as response:
            result = json.loads(response.read(65536))
        holder = str((result.get('data') or {}).get('accountName') or '').strip()
        if result.get('code') == '00' and 2 <= len(holder) <= 100:
            return jsonify(holder=holder)
    except Exception:
        current_app.logger.warning('VietQR account lookup unavailable')
    return jsonify(error='Không tra cứu được tên. Vui lòng kiểm tra hoặc nhập thủ công.'), 502
