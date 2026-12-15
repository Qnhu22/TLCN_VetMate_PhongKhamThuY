"""Post-completion pickup order return requests; no stock or payment mutation."""
from app.auth.decorators import permission_required, permission_if_authenticated
import hmac, json, re
from decimal import Decimal, InvalidOperation
from io import BytesIO
from flask import abort, jsonify, request, session, render_template, redirect, url_for, flash, send_file, current_app
from flask_login import current_user
from sqlalchemy.exc import SQLAlchemyError
from app.extensions import db
from app.models import ClinicStaff
from app.shop import shop_bp
from app.shop.checkout import authorized, order_items, rows
from app.shop.refunds import BANKS
from app.shop.routes import money, image_url
from app.shop import return_ghn
from app.shop.workflow import notify_order
from app.shop.return_processing import (
    ACTUAL_CAUSES,
    CORRECT_PART_CAUSES,
    DISPOSITIONS,
    RETURN_STATUS_LABELS,
    active_products_with_batches,
    confirm_return_refund,
    consumed_lots_for_order,
    inspect_return_request,
    lot_inspections_for_order,
    process_return_deadlines,
    recent_adjustments_for_batches,
    receive_return,
    reconciliations_for_order,
    record_return_event,
    resolve_pending_reconciliation,
    return_events,
    return_refund_info,
    switch_return_refund_method,
    sync_return_sepay_outgoing,
    verify_clinic_shortage,
)
from app.receptionist import receptionist_bp
from app.auth.decorators import role_required
from app.receptionist.overview import require_reception
from app.receptionist.csrf import get_customer_csrf_token, validate_customer_csrf
REASONS={'DEFECT':'Lỗi / hư hỏng','EXPIRED':'Hết hạn','WRONG':'Sai sản phẩm','DESCRIPTION':'Sai mô tả','UNUSED':'Không còn nhu cầu','OTHER':'Khác'}
CAUSES={'CLINIC':'Lỗi phòng khám / sản phẩm','OWNER':'Thay đổi nhu cầu, đủ điều kiện trả','INELIGIBLE':'Không đủ điều kiện trả'}
def sql(statement, /, **p): return db.session.execute(db.text(statement),p)
def order_row(oid, owner=None):
    row=sql('SELECT *, ((CASE WHEN "deliveryMethod"=\'DELIVERY\' THEN "updatedAt" ELSE "handedAt" END) + interval \'7 days\' >= now()) AS return_open FROM billing.orders WHERE "orderID"=:id',id=oid).mappings().first()
    if not row or (owner is not None and row['ownerID']!=owner): abort(404)
    return row
from app.shop.return_voucher import refund_lines, net_value, net_shipping

def eligible(o): return o['status']=='COMPLETED' and o['deliveryMethod'] in ('PICKUP','DELIVERY') and o['paidAt'] is not None and o['refundStatus']=='NONE' and bool(o['return_open'])
def info(oid):
    return sql(
        'SELECT r.*, u."fullName" AS staff_name, '
        'CASE WHEN u.status=\'ACTIVE\' AND EXISTS (SELECT 1 FROM clinic."clinicStaff" st WHERE st."userID"=u."userID" AND st.status=\'ACTIVE\' AND st."staffType"=\'RECEPTIONIST\') THEN u.phone END AS staff_phone, '
        'ru."fullName" AS received_by_name, iu."fullName" AS inspected_by_name, fu."fullName" AS refunded_by_name '
        'FROM billing."shopReturnRequests" r '
        'LEFT JOIN auth.users u ON u."userID"=r."resolvedBy" '
        'LEFT JOIN clinic."clinicStaff" rs ON rs."staffID"=r."receivedByStaffID" LEFT JOIN auth.users ru ON ru."userID"=rs."userID" '
        'LEFT JOIN clinic."clinicStaff" isf ON isf."staffID"=r."inspectedByStaffID" LEFT JOIN auth.users iu ON iu."userID"=isf."userID" '
        'LEFT JOIN clinic."clinicStaff" fs ON fs."staffID"=r."refundedByStaffID" LEFT JOIN auth.users fu ON fu."userID"=fs."userID" '
        'WHERE r."orderID"=:id',
        id=oid,
    ).mappings().first()
def lock(): sql('SELECT pg_advisory_xact_lock(22093,2)')
def integer(v, maximum):
    if not re.fullmatch(r'[0-9]{1,4}',str(v)): raise ValueError('Số lượng không hợp lệ.')
    n=int(v)
    if n>maximum: raise ValueError('Số lượng vượt giới hạn.')
    return n
def context(oid, o, staff_view=False):
    selected = sql('SELECT r.*,i."productName",i."variantLabel",i."shippingSpec" FROM billing."shopReturnItems" r JOIN billing."orderItems" i USING ("orderID","productID") WHERE r."orderID"=:id ORDER BY r."productID"', id=oid).mappings().all()
    ret = info(oid)
    data = dict(
        order=o,
        ret=ret,
        eligible=eligible(o),
        reasons=REASONS,
        causes=CAUSES,
        status_labels=RETURN_STATUS_LABELS,
        actual_causes=ACTUAL_CAUSES,
        correct_part_causes=CORRECT_PART_CAUSES,
        dispositions=DISPOSITIONS,
        banks=BANKS,
        items=refund_lines(oid, order_items(oid)),
        selected=refund_lines(oid, selected),
        net_value=net_value, net_shipping=net_shipping,
        evidence=sql('SELECT id FROM billing."shopReturnEvidence" WHERE "orderID"=:id', id=oid).scalars().all(),
        return_refund=return_refund_info(oid),
        return_events=return_events(oid),
        lot_inspections=lot_inspections_for_order(oid),
        money=money,
        shop_image=image_url,
        clinic_return_address=current_app.config.get("VETMATE_CLINIC_ADDRESS") or __import__("os").getenv("VETMATE_CLINIC_ADDRESS", ""),
        clinic_return_phone=current_app.config.get("VETMATE_CLINIC_PHONE") or "",
    )
    if staff_view:
        lots = consumed_lots_for_order(oid)
        data["consumed_lots"] = lots
        need_batches = bool(ret and (ret["status"] == "RECEIVED" or ret.get("reconciliationStatus") == "PENDING_REVIEW"))
        batches = active_products_with_batches() if need_batches else []
        data["all_batches"] = batches
        data["reconciliations"] = reconciliations_for_order(oid)
        batch_ids = sorted({int(l["batchID"]) for l in lots} | {int(b["batchID"]) for b in batches})
        data["prior_adjustments"] = recent_adjustments_for_batches(batch_ids) if need_batches and batch_ids else []
    return data
def _owner_return_quote(oid, owner, f):
    address=next((r for r in rows(owner) if str(r['addressID'])==f.get('address')),None)
    if not address: raise ValueError('Chọn địa chỉ lấy hàng.')
    items=[]
    gross=Decimal(0)
    for i in refund_lines(oid, order_items(oid)):
        q=integer(f.get('qty_'+str(i['productID']),'0'),i['quantity'])
        if q:
            items.append(dict(i,approvedQuantity=q))
            gross+=net_value(i,q)
    if not items: raise ValueError('Chọn ít nhất một sản phẩm.')
    return return_ghn.quote({'address':address},items),gross

@shop_bp.post('/orders/<int:oid>/return/fee')
@permission_if_authenticated("OWNER_SHOP_RETURN_MANAGE")
def owner_return_fee(oid):
    owner=authorized(); o=order_row(oid,owner)
    token=session.get('activation_csrf_token','')
    if not token or not hmac.compare_digest(token,request.form.get('csrf_token','')): abort(400)
    if not eligible(o) or info(oid): abort(409)
    if request.form.get('method')!='SHIP': abort(400)
    import time
    now=time.time()
    if now-session.get('owner_return_fee_at',0)<2:
        return jsonify(error='Vui lòng chờ vài giây rồi thử lại.'),429
    session['owner_return_fee_at']=now
    try:
        fee,gross=_owner_return_quote(oid,owner,request.form)
        return jsonify(fee=int(fee),gross=int(gross))
    except ValueError as e:
        return jsonify(error=str(e)),400

@shop_bp.route('/orders/<int:oid>/return',methods=['GET','POST'])
@permission_if_authenticated("OWNER_SHOP_RETURN_MANAGE")
def return_request(oid):
    owner=authorized(); o=order_row(oid,owner)
    if request.method=='GET':
        res = process_return_deadlines(oid)
        if res['reminded'] or res['expired']:
            db.session.commit()
    if request.method=='POST':
        token=session.get('activation_csrf_token','')
        if not token or not hmac.compare_digest(token,request.form.get('csrf_token','')): abort(400)
        try:
            lock(); o=order_row(oid,owner)
            if not eligible(o) or info(oid): raise ValueError('Đơn không còn đủ điều kiện gửi yêu cầu.')
            f=request.form; reason=f.get('reason'); desc=f.get('description','').strip(); method=f.get('method'); refund=f.get('refundMethod')
            if reason not in REASONS or len(desc)>1000 or (reason=='OTHER' and not desc) or method not in ('CLINIC','SHIP') or refund not in ('CASH','BANK'): raise ValueError('Thông tin yêu cầu không hợp lệ.')
            address=None; bank=account=holder=None
            if method=='SHIP':
                if refund!='BANK': raise ValueError('Gửi hàng qua shipper chỉ hoàn chuyển khoản.')
                address=next((r for r in rows(owner) if str(r['addressID'])==f.get('address')),None)
                if not address: raise ValueError('Chọn địa chỉ lấy hàng.')
            if refund=='BANK':
                bank,account,holder=[f.get(k,'').strip() for k in ('bank','account','holder')]
                if bank not in BANKS or not re.fullmatch(r'[0-9]{6,24}',account) or not 2<=len(holder)<=100: raise ValueError('Thông tin ngân hàng không hợp lệ.')
            chosen=[]
            for i in refund_lines(oid, order_items(oid)):
                q=integer(f.get('qty_'+str(i['productID']),'0'),i['quantity'])
                if q: chosen.append((i,q))
            if not chosen: raise ValueError('Chọn ít nhất một sản phẩm.')
            if method=='SHIP' and reason=='UNUSED':
                fee,gross=_owner_return_quote(oid,owner,f)
                if fee>gross: raise ValueError('Phí trả hàng vượt tiền hàng. Vui lòng chọn tự mang đến phòng khám.')
                if f.get('owner_fee_quote')!=str(int(fee)): raise ValueError('Phí GHN chưa được tra cứu hoặc đã thay đổi. Vui lòng tra cứu lại.')

            images=[x for x in request.files.getlist('evidence') if x.filename]
            if len(images)>3 or (reason in ('DEFECT','EXPIRED','WRONG','DESCRIPTION') and not images): raise ValueError('Cần ảnh minh chứng, tối đa 3 ảnh.')
            from PIL import Image
            blobs=[]
            for img in images:
                raw=img.read(5242881)
                if len(raw)>5242880: raise ValueError('Mỗi ảnh tối đa 5 MB.')
                try:
                    with Image.open(BytesIO(raw)) as im:
                        if im.format not in ('JPEG','PNG','WEBP') or im.width*im.height>20000000: raise ValueError()
                        im.verify(); mime={'JPEG':'image/jpeg','PNG':'image/png','WEBP':'image/webp'}[im.format]
                except Exception: raise ValueError('Ảnh không hợp lệ.')
                blobs.append((mime,raw))
            sql('INSERT INTO billing."shopReturnRequests" ("orderID",reason,description,method,"refundMethod",address,bank,account,holder) VALUES (:id,:reason,:desc,:method,:refund,CAST(:address AS jsonb),:bank,:account,:holder)',id=oid,reason=reason,desc=desc,method=method,refund=refund,address=json.dumps(address,default=str) if address else None,bank=bank,account=account,holder=holder)
            for i,q in chosen: sql('INSERT INTO billing."shopReturnItems" ("orderID","productID",quantity,"unitPrice") VALUES (:id,:pid,:q,:price)',id=oid,pid=i['productID'],q=q,price=i['unitPrice'])
            for mime,raw in blobs: sql('INSERT INTO billing."shopReturnEvidence" ("orderID",mime,content) VALUES (:id,:mime,:raw)',id=oid,mime=mime,raw=raw)
            record_return_event(oid,'PENDING','Chủ nuôi gửi yêu cầu trả hàng.',actor_user_id=current_user.userID)
            notify_order(oid,'SHOP_RETURN_REQUEST','Có yêu cầu trả hàng','Vui lòng xét duyệt yêu cầu trả hàng.',reception=True); db.session.commit(); flash('Đã gửi yêu cầu trả hàng.','success')
        except (ValueError,SQLAlchemyError) as e:
            db.session.rollback(); flash(str(e) if isinstance(e,ValueError) else 'Không lưu được yêu cầu.','danger')
        return redirect(url_for('shop.return_request',oid=oid))
    return render_template('shop/return_request.html',addresses=rows(owner),**context(oid,o))
@receptionist_bp.route('/shop-orders/<int:oid>/return',methods=['GET','POST'])
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_review(oid):
    require_reception(); o=order_row(oid)
    if request.method=='GET':
        res = process_return_deadlines(oid)
        if res['reminded'] or res['expired']:
            db.session.commit()
    if request.method=='POST':
        validate_customer_csrf()
        try:
            lock(); r=info(oid); o=order_row(oid)
            if not r or r['status']!='PENDING' or o['status']!='COMPLETED': raise ValueError('Yêu cầu không còn chờ duyệt.')
            f=request.form; action=f.get('action'); cause=f.get('cause'); response=f.get('response','').strip()
            if action not in ('approve','reject') or cause not in CAUSES or not response or len(response)>1000: raise ValueError('Cần xác minh nguyên nhân và ghi rõ kết quả.')
            gross=Decimal(0); fee=Decimal(0); payer='CLINIC'; method=r['method']; switched=False
            if action=='approve':
                if cause=='INELIGIBLE': raise ValueError('Hàng không đủ điều kiện không thể duyệt.')
                for i in context(oid,o)['selected']:
                    q=integer(f.get('approved_'+str(i['productID']),'0'),i['quantity']); gross+=net_value(i,q); sql('UPDATE billing."shopReturnItems" SET "approvedQuantity"=:q WHERE "orderID"=:id AND "productID"=:pid',q=q,id=oid,pid=i['productID'])
                if not any(i['approvedQuantity'] for i in context(oid,o)['selected']) or gross>o['paidAmount']: raise ValueError('Giá trị duyệt không hợp lệ.')
                if f.get('review_method')=='CLINIC' and method=='SHIP':
                    if f.get('switch_consent')!='yes': raise ValueError('Cần xác nhận khách đồng ý tự mang hàng đến.')
                    method='CLINIC'; switched=True
                if method=='SHIP':
                    fee=return_ghn.quote(r, [dict(i, quantity=i['approvedQuantity']) for i in context(oid,o)['selected'] if i['approvedQuantity']])
                    if not (f.get('fee') or '').isdigit() or fee!=Decimal(f['fee']): raise ValueError('Phí GHN đã thay đổi. Vui lòng tra cứu lại và xác nhận với khách.')
                    if not fee.is_finite() or fee<0 or fee>10000000 or fee!=fee.to_integral_value(): raise ValueError('Phí ship không hợp lệ.')
                    payer='OWNER' if cause=='OWNER' else 'CLINIC'
                    if payer=='OWNER' and (fee>gross or f.get('consent')!='yes' or (fee==gross and f.get('zero_consent')!='yes')): raise ValueError('Phí không được vượt tiền hàng; cần xác nhận khách đồng ý phí và khoản hoàn bằng 0 nếu có.')
            if action=='approve' and method=='SHIP':
                from app.shop.parcel import parcel
                package=parcel(context(oid,o)['selected'])
                sql('UPDATE billing."shopReturnRequests" SET "returnParcel"=CAST(:p AS jsonb) WHERE "orderID"=:id',p=json.dumps(package),id=oid)
            net=gross-(fee if payer=='OWNER' else 0)
            next_st='APPROVED' if action=='approve' else 'REJECTED'
            sql('''UPDATE billing."shopReturnRequests" SET method=:method,status=:status,cause=:cause,response=:response,"resolvedAt"=now(),"resolvedBy"=:uid,"shippingFee"=:fee,"feePayer"=:payer,"feeConsent"=:consent,"estimatedRefund"=:net,"actualRefundMethod"=CASE WHEN :status='APPROVED' THEN "refundMethod" ELSE NULL END,"returnDeadline"=CASE WHEN :status='APPROVED' AND :method='CLINIC' THEN now()+interval '3 days' ELSE NULL END WHERE "orderID"=:id''',method=method,status=next_st,cause=cause,response=response,uid=current_user.userID,fee=fee,payer=payer,consent=(action=='approve' and payer=='OWNER'),net=net,id=oid)
            if switched:
                record_return_event(oid,'APPROVED','Khách đồng ý chuyển sang tự mang hàng đến; giữ hoàn chuyển khoản, hạn 3 ngày.',actor_user_id=current_user.userID)
            record_return_event(oid,next_st,f"{'Chấp nhận' if action=='approve' else 'Từ chối'} yêu cầu trả hàng: {response}",actor_user_id=current_user.userID)
            notify_order(oid,'SHOP_RETURN_REQUEST','Kết quả yêu cầu trả hàng',('Đã duyệt. Vui lòng tự mang hàng đến phòng khám trong 3 ngày.' if switched else 'Đã chấp nhận yêu cầu.') if action=='approve' else 'Yêu cầu bị từ chối.'); db.session.commit(); flash('Đã lưu kết quả.','success')
        except (ValueError,SQLAlchemyError) as e:
            db.session.rollback(); flash(str(e) if isinstance(e,ValueError) else 'Không lưu được kết quả.','danger')
        return redirect(url_for('receptionist.return_review',oid=oid))
    return render_template('receptionist/shop_orders/return_review.html',csrf=get_customer_csrf_token(),**context(oid,o,staff_view=True))
def evidence_file(oid,eid):
    row=sql('SELECT mime,content FROM billing."shopReturnEvidence" WHERE id=:eid AND "orderID"=:id',eid=eid,id=oid).mappings().first()
    if not row: abort(404)
    return send_file(BytesIO(bytes(row['content'])),mimetype=row['mime'],max_age=0)
@shop_bp.get('/orders/<int:oid>/return/evidence/<int:eid>')
@permission_if_authenticated("OWNER_SHOP_RETURN_MANAGE")
def return_evidence(oid,eid):
    order_row(oid,authorized()); return evidence_file(oid,eid)
@receptionist_bp.get('/shop-orders/<int:oid>/return/evidence/<int:eid>')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_evidence_staff(oid,eid):
    require_reception(); return evidence_file(oid,eid)


def _active_reception_staff_id() -> int:
    staff = ClinicStaff.query.filter_by(userID=current_user.userID,  status='ACTIVE').filter(ClinicStaff.has_job_role("RECEPTIONIST")).first()
    if not staff:
        abort(403)
    return staff.staffID


def _validate_ajax_staff_csrf():
    expected = session.get('customer_create_csrf', '')
    submitted = request.headers.get('X-CSRF-Token', '') or request.form.get('csrf_token', '')
    if not expected or not submitted or not hmac.compare_digest(expected, submitted):
        abort(400)


@receptionist_bp.post('/shop-orders/<int:oid>/return/receive')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_receive(oid):
    require_reception(); validate_customer_csrf()
    staff_id = _active_reception_staff_id()
    try:
        lock()
        receive_return(oid, staff_id, current_user.userID, request.form)
        db.session.commit()
        flash('Đã xác nhận tiếp nhận hàng trả.', 'success')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        if not isinstance(e, ValueError):
            current_app.logger.exception('Return receive failed')
        flash(str(e) if isinstance(e, ValueError) else 'Không thể tiếp nhận hàng trả lúc này.', 'warning')
    return redirect(url_for('receptionist.return_review', oid=oid))


@receptionist_bp.post('/shop-orders/<int:oid>/return/verify-shortage')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_verify_shortage(oid):
    require_reception(); validate_customer_csrf()
    staff_id = _active_reception_staff_id()
    try:
        lock()
        verify_clinic_shortage(oid, staff_id, current_user.userID, request.form)
        db.session.commit()
        flash('Đã xác minh phòng khám giao thiếu và cập nhật nghĩa vụ hoàn tiền.', 'success')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        if not isinstance(e, ValueError):
            current_app.logger.exception('Return shortage verification failed')
        flash(str(e) if isinstance(e, ValueError) else 'Không thể xác minh giao thiếu lúc này.', 'warning')
    return redirect(url_for('receptionist.return_review', oid=oid))


@receptionist_bp.post('/shop-orders/<int:oid>/return/inspect')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_inspect(oid):
    require_reception(); validate_customer_csrf()
    staff_id = _active_reception_staff_id()
    try:
        lock()
        inspect_return_request(oid, staff_id, current_user.userID, request.form)
        db.session.commit()
        flash('Đã lưu kết quả kiểm tra hàng trả.', 'success')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        if not isinstance(e, ValueError):
            current_app.logger.exception('Return inspect failed')
        flash(str(e) if isinstance(e, ValueError) else 'Không thể lưu kết quả kiểm tra lúc này.', 'warning')
    return redirect(url_for('receptionist.return_review', oid=oid))


@receptionist_bp.post('/shop-orders/<int:oid>/return/reconcile/<int:rid>')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_reconcile_resolve(oid, rid):
    require_reception(); validate_customer_csrf()
    staff_id = _active_reception_staff_id()
    try:
        lock()
        resolve_pending_reconciliation(oid, rid, staff_id, current_user.userID, request.form)
        db.session.commit()
        flash('Đã hoàn tất đối soát tồn kho.', 'success')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        if not isinstance(e, ValueError):
            current_app.logger.exception('Return reconciliation failed')
        flash(str(e) if isinstance(e, ValueError) else 'Không thể hoàn tất đối soát lúc này.', 'warning')
    return redirect(url_for('receptionist.return_review', oid=oid))


@receptionist_bp.post('/shop-orders/<int:oid>/return/switch-refund')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_switch_refund(oid):
    require_reception(); validate_customer_csrf()
    staff_id = _active_reception_staff_id()
    try:
        lock()
        switch_return_refund_method(oid, staff_id, current_user.userID, request.form)
        db.session.commit()
        flash('Đã cập nhật phương thức hoàn tiền.', 'success')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        if not isinstance(e, ValueError):
            current_app.logger.exception('Return switch refund failed')
        flash(str(e) if isinstance(e, ValueError) else 'Không thể đổi phương thức hoàn tiền lúc này.', 'warning')
    return redirect(url_for('receptionist.return_review', oid=oid))


@receptionist_bp.post('/shop-orders/<int:oid>/return/refund-confirm')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_refund_confirm(oid):
    require_reception(); validate_customer_csrf()
    staff_id = _active_reception_staff_id()
    try:
        lock()
        confirm_return_refund(oid, staff_id, current_user.userID, request.form)
        db.session.commit()
        flash('Đã xác nhận hoàn tiền thành công.', 'success')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        if not isinstance(e, ValueError):
            current_app.logger.exception('Return refund confirm failed')
        flash(str(e) if isinstance(e, ValueError) else 'Không thể xác nhận hoàn tiền lúc này.', 'warning')
    return redirect(url_for('receptionist.return_review', oid=oid))


@receptionist_bp.get('/shop-orders/<int:oid>/return/refund-status')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_refund_status(oid):
    require_reception()
    o = order_row(oid)
    ret = info(oid)
    if not ret:
        abort(404)
    refund = return_refund_info(oid)
    html = render_template(
        'receptionist/shop_orders/_return_refund.html',
        order=o,
        ret=ret,
        return_refund=refund,
        banks=BANKS,
        money=money,
        shop_image=image_url,
        csrf=get_customer_csrf_token(),
    )
    res = jsonify(
        status=ret['status'],
        method=ret.get('actualRefundMethod') or ret['refundMethod'],
        observed=bool(refund and refund['outTxId']),
        reference=(refund['bankReference'] or '') if refund else '',
        html=html,
    )
    res.headers['Cache-Control'] = 'no-store'
    return res


@receptionist_bp.post('/shop-orders/<int:oid>/return/refund-sync')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_refund_sync(oid):
    require_reception(); _validate_ajax_staff_csrf()
    try:
        lock()
        res = sync_return_sepay_outgoing(oid)
        db.session.commit()
        if res.get('matched'):
            return jsonify(ok=True, matched=True, message='Đã ghi nhận giao dịch tiền ra từ SePay.')
        return jsonify(ok=True, matched=False, message='Chưa thấy giao dịch tiền ra khớp mã hoàn tiền.')
    except (ValueError, SQLAlchemyError) as e:
        db.session.rollback()
        return jsonify(ok=False, error=str(e) if isinstance(e, ValueError) else 'Không thể kiểm tra giao dịch lúc này.'), 400


@receptionist_bp.post('/shop-orders/<int:oid>/return/refund-lookup')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_refund_lookup_staff(oid):
    import os, time
    from urllib.request import Request, urlopen
    require_reception(); _validate_ajax_staff_csrf()
    data = request.get_json(silent=True) or {}
    bank, account = str(data.get('bank', '')), str(data.get('account', ''))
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
        req = Request(
            'https://api.vietqr.io/v2/lookup',
            data=json.dumps({'bin': bank, 'accountNumber': account}).encode(),
            headers={'Content-Type': 'application/json', 'x-client-id': client, 'x-api-key': key},
            method='POST',
        )
        with urlopen(req, timeout=6) as response:
            result = json.loads(response.read(65536))
        holder = str((result.get('data') or {}).get('accountName') or '').strip()
        if result.get('code') == '00' and 2 <= len(holder) <= 100:
            return jsonify(holder=holder)
    except Exception:
        current_app.logger.warning('VietQR account lookup unavailable')
    return jsonify(error='Không tra cứu được tên. Vui lòng kiểm tra hoặc nhập thủ công.'), 502


@receptionist_bp.post('/shop-orders/<int:oid>/return/fee')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_fee(oid):
    require_reception(); validate_customer_csrf()
    try:
        r=info(oid); o=order_row(oid)
        if not r or r['status']!='PENDING' or r['method']!='SHIP': raise ValueError('Không chờ duyệt vận chuyển.')
        items=[]
        for i in context(oid,o)['selected']:
            q=integer(request.form.get('approved_'+str(i['productID']),'0'),i['quantity'])
            if q: items.append(dict(i,approvedQuantity=q))
        if not items: raise ValueError('Chọn số lượng duyệt trước.')
        return jsonify(fee=int(return_ghn.quote(r,items)))
    except ValueError as e: return jsonify(error=str(e)),400

@receptionist_bp.post('/shop-orders/<int:oid>/return/shipping')
@role_required('RECEPTIONIST')
@permission_required("REC_SHOP_RETURN_MANAGE")
def return_shipping(oid):
    require_reception(); validate_customer_csrf(); _active_reception_staff_id()
    try:
        lock(); r=info(oid)
        if not r or r['status']!='APPROVED' or r['method']!='SHIP':
            raise ValueError('Yêu cầu không chờ vận chuyển.')
        import secrets
        state=r.get('returnShippingStatus'); code=r.get('returnTrackingCode')
        failures=r['returnPickupFailures']; attempt=r['returnShippingAttempt']
        action=request.form.get('action'); reason=request.form.get('reason','').strip()[:500]
        if action in ('CREATE','CREATE_GHN') and state in (None,'CANCELLED') and failures<2:
            if action=='CREATE' and state=='CANCELLED' and code and not re.fullmatch(r'RT[0-9A-F]{12}',code):
                raise ValueError('Vui lòng tạo lại bằng GHN Sandbox.')
            from app.shop.parcel import parcel
            package=r.get('returnParcel') or parcel(context(oid,order_row(oid))['selected'])
            sql('UPDATE billing."shopReturnRequests" SET "returnParcel"=CAST(:p AS jsonb) WHERE "orderID"=:id',p=json.dumps(package),id=oid)
            r=dict(r,returnParcel=package)
            code=return_ghn.create(r,context(oid,order_row(oid))['selected']) if action=='CREATE_GHN' else 'RT'+secrets.token_hex(6).upper()
            state='WAIT_PICKUP'; label='Đã tạo vận đơn '+('GHN Sandbox' if action=='CREATE_GHN' else 'kiểm thử')
        elif action=='FAIL' and state=='WAIT_PICKUP' and failures<2:
            if not reason: raise ValueError('Nhập lý do lấy hàng thất bại.')
            failures+=1; state='PICKUP_FAILED'; label=f'Lấy hàng thất bại lần {failures}: {reason}'
        elif action=='RETRY' and state=='PICKUP_FAILED' and failures==1:
            if request.form.get('consent')!='yes': raise ValueError('Xác nhận đã liên hệ khách.')
            state='WAIT_PICKUP'; label='Đã hẹn lấy lại hàng (kiểm thử)'
        elif action=='CANCEL' and state in ('WAIT_PICKUP','PICKUP_FAILED'):
            if not code: raise ValueError('Thiếu mã vận đơn.')
            if not re.fullmatch(r'RT[0-9A-F]{12}',code): return_ghn.cancel(code)
            state='CANCELLED'; attempt+=1; label='Đã hủy vận đơn'
        elif action=='SWITCH' and state in ('PICKUP_FAILED','CANCELLED') and failures>=2:
            if request.form.get('consent')!='yes': raise ValueError('Xác nhận khách đồng ý tự mang đến.')
            if state!='CANCELLED' and code and not re.fullmatch(r'RT[0-9A-F]{12}',code): return_ghn.cancel(code)
            state='CANCELLED'; label='Chuyển sang tự mang đến trong 3 ngày'
            sql('''UPDATE billing."shopReturnRequests" SET method='CLINIC',"returnDeadline"=now()+interval '3 days',"shippingFee"=0,"feePayer"='CLINIC',"estimatedRefund"="estimatedRefund"+CASE WHEN "feePayer"='OWNER' THEN "shippingFee" ELSE 0 END,"feeConsent"=false WHERE "orderID"=:id''',id=oid)
        elif action=='PICKUP' and state=='WAIT_PICKUP':
            state='IN_TRANSIT'; label='Đã lấy hàng trả (mô phỏng)'
        elif action=='DELIVER' and state=='IN_TRANSIT':
            state='DELIVERED'; label='Đã giao về phòng khám (mô phỏng)'
        else: raise ValueError('Chuyển trạng thái vận chuyển không hợp lệ.')
        entry=json.dumps([dict(code=code,status=state,note=label)],ensure_ascii=False)
        sql('''UPDATE billing."shopReturnRequests" SET "returnShippingStatus"=:st,"returnTrackingCode"=:code,"returnPickupFailures"=:failures,"returnShippingAttempt"=:attempt,"returnShippingHistory"="returnShippingHistory" || CAST(:entry AS jsonb) WHERE "orderID"=:id''',st=state,code=code,failures=failures,attempt=attempt,entry=entry,id=oid)
        record_return_event(oid,'APPROVED',label+' · '+str(code or ''),actor_user_id=current_user.userID)
        notify_order(oid,'SHOP_RETURN_REQUEST','Vận chuyển hàng trả',label)
        if action=='FAIL': notify_order(oid,'SHOP_RETURN_REQUEST','Lấy hàng trả thất bại',label,reception=True)
        db.session.commit(); flash(label,'success')
    except (ValueError,SQLAlchemyError) as e:
        db.session.rollback(); flash(str(e) if isinstance(e,ValueError) else 'Không lưu được vận đơn.','danger')
    return redirect(url_for('receptionist.return_review',oid=oid))
