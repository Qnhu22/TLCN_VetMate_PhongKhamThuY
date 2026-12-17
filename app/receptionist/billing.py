from app.auth.decorators import permission_required, permission_if_authenticated
from flask import abort, current_app, flash, redirect, render_template, request, url_for
from flask_login import current_user
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from decimal import Decimal, ROUND_HALF_UP
from app.extensions import db
from app.auth.decorators import role_required
from app.receptionist import receptionist_bp
from app.receptionist.overview import require_reception
from app.receptionist.csrf import get_customer_csrf_token, validate_customer_csrf

BASE = '''SELECT v."visitID", v."visitCode", v."visitDate", p.name AS pet,
 CASE WHEN i."invoiceID" IS NOT NULL THEN i."ownerID" ELSE p."ownerID" END AS "ownerID",
 COALESCE(i."customerName", CASE WHEN i."invoiceID" IS NULL THEN COALESCE(u."fullName", NULLIF(p."temporaryContactName",'')) END, 'Khách cấp cứu chưa xác định') AS customer,
 CASE WHEN i."invoiceID" IS NOT NULL THEN i."customerPhone" ELSE COALESCE(u.phone,p."temporaryContactPhone") END AS "customerPhone",
 u.email AS "customerEmail", o.address AS "customerAddress", i."invoiceID", i.status AS invoice_status, i.total
 FROM medical."medicalVisits" v JOIN medical.pets p ON p."petID"=v."petID"
 LEFT JOIN medical."ownerProfiles" o ON o."ownerID"=p."ownerID"
 LEFT JOIN auth.users u ON u."userID"=o."userID"
 LEFT JOIN billing.invoices i ON i."visitID"=v."visitID" WHERE v.status='COMPLETED' '''

def rows(sql, **params):
    return db.session.execute(text(sql), params).mappings().all()

def items(visit_id):
    services = rows('''SELECT 'SERVICE' AS kind, s."performedServiceID" AS source, c.name,
      s.quantity, s."unitPriceSnapshot" AS price FROM medical."performedServices" s
      JOIN clinic.services c ON c."serviceID"=s."serviceID" WHERE s."visitID"=:v ORDER BY s."performedServiceID"''', v=visit_id)
    meds = rows('''SELECT 'MEDICINE' AS kind, p."prescriptionItemID" AS source, x.name,
      p.quantity AS prescribed, x."salePrice" AS price,
      COALESCE((SELECT -sum(t."quantityChange") FROM inventory."inventoryTransactions" t
      WHERE t."prescriptionItemID"=p."prescriptionItemID" AND t."transactionType"='PRESCRIPTION'),0) AS quantity
      FROM medical.prescriptions r JOIN medical."prescriptionItems" p ON p."prescriptionID"=r."prescriptionID"
      JOIN inventory.products x ON x."productID"=p."productID" WHERE r."visitID"=:v AND r.status='ACTIVE'
      ORDER BY p."prescriptionItemID"''', v=visit_id)
    vaccines = rows('''SELECT 'VACCINATION' AS kind, "vaccinationID" AS source, "stockName" AS name, "stockQuantity" AS quantity, "stockUnitPrice" AS price FROM medical."vaccinationRecords" WHERE "visitID"=:v AND "stockBatchID" IS NOT NULL''', v=visit_id)
    warnings = []
    if not services:
        warnings.append('Ca khám chưa có dịch vụ và giá chốt. Cần đối chiếu trước khi lập hóa đơn.')
    for m in meds:
        if m['quantity'] != m['prescribed']:
            warnings.append(f"{m['name']}: đã cấp {m['quantity']:g}/{m['prescribed']:g}. Cần hoàn tất cấp phát.")
    lines = [dict(r, amount=(Decimal(r['quantity'])*r['price']).quantize(Decimal('.01'), rounding=ROUND_HALF_UP)) for r in [*services,*meds,*vaccines] if r['quantity']>0]
    return lines, warnings

@receptionist_bp.get('/billing')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_index():
    require_reception()
    from app.receptionist.billing_returns import bill06_schema_ready, RETURN_STATUS_LABELS, REFUND_STATUS_LABELS
    from app.receptionist.billing_reconciliations import RECON_REASON_LABELS, RECON_STATUS_LABELS

    q=request.args.get('q','').strip()[:100]
    mode=request.args.get('mode','waiting')
    mode=mode if mode in ('waiting','drafts','returns','reconciliations') else 'waiting'
    inv_type=request.args.get('inv_type','').strip()
    inv_type=inv_type if inv_type in ('CLINIC','POS','ONLINE') else ''
    status_f=request.args.get('status','').strip()
    page=max(1,request.args.get('page',1,type=int))
    day=request.args.get('day','')
    from datetime import date
    try: day=date.fromisoformat(day).isoformat() if day else ''
    except ValueError: day=''
    schema_ready = bill06_schema_ready()

    if mode in ('returns', 'reconciliations'):
        if not schema_ready:
            return render_template(
                'receptionist/billing/index.html',
                data=[], more=False, q=q, mode=mode, page=page, day=day, count=0,
                inv_type=inv_type, status_f=status_f, bill06_ready=False,
                ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
                recon_reason_labels=RECON_REASON_LABELS, recon_status_labels=RECON_STATUS_LABELS,
            )
        if mode == 'returns':
            rsql = '''SELECT a.*, i."invoiceType", i."visitID",
                             coalesce(i."customerName", u."fullName", 'Khách lẻ') AS customer,
                             i."customerPhone", r.method AS refund_method, r.status AS refund_row_status
                      FROM billing."invoiceAdjustments" a
                      JOIN billing.invoices i ON i."invoiceID" = a."invoiceID"
                      LEFT JOIN medical."ownerProfiles" o ON o."ownerID" = i."ownerID"
                      LEFT JOIN auth.users u ON u."userID" = o."userID"
                      LEFT JOIN billing."invoiceRefunds" r ON r."adjustmentID" = a."adjustmentID"
                      WHERE (coalesce(i."customerName", u."fullName", 'Khách lẻ') ILIKE :q
                             OR coalesce(i."customerPhone", '') ILIKE :q
                             OR ('HD-'||lpad(a."invoiceID"::text,6,'0')) ILIKE :q
                             OR ('DC-'||lpad(a."adjustmentID"::text,6,'0')) ILIKE :q)'''
            if day:
                rsql += ' AND (a."createdAt" AT TIME ZONE \'Asia/Ho_Chi_Minh\')::date = CAST(:day AS date)'
            if status_f in ('REQUESTED', 'COMPLETED', 'REJECTED', 'NEED_REFUND', 'REFUNDED'):
                if status_f in ('NEED_REFUND', 'REFUNDED'):
                    rsql += ' AND a."refundStatus" = :st'
                else:
                    rsql += ' AND a."returnStatus" = :st'
            params = dict(q='%'+q+'%', day=day, st=status_f)
            count = rows('SELECT count(*) AS n FROM (' + rsql + ') z', **params)[0]['n']
            data = [dict(r) for r in rows(rsql + ' ORDER BY a."adjustmentID" DESC LIMIT 21 OFFSET :offset', **params, offset=(page-1)*20)]
        else:
            csql = '''SELECT r.*, i."invoiceType",
                             coalesce(i."customerName", u."fullName", 'Khách lẻ') AS customer,
                             i."customerPhone"
                      FROM billing."invoiceReconciliations" r
                      LEFT JOIN billing.invoices i ON i."invoiceID" = r."invoiceID"
                      LEFT JOIN medical."ownerProfiles" o ON o."ownerID" = i."ownerID"
                      LEFT JOIN auth.users u ON u."userID" = o."userID"
                      WHERE (coalesce(i."customerName", u."fullName", '') ILIKE :q
                             OR coalesce(r."paymentRef", '') ILIKE :q
                             OR CAST(r."sepayTxId" AS text) ILIKE :q
                             OR coalesce('HD-'||lpad(r."invoiceID"::text,6,'0'), '') ILIKE :q)'''
            if day:
                csql += ' AND (r."createdAt" AT TIME ZONE \'Asia/Ho_Chi_Minh\')::date = CAST(:day AS date)'
            if status_f in ('PENDING', 'VERIFIED', 'ALLOCATED', 'REFUND_CREATED', 'IGNORED'):
                csql += ' AND r.status = :st'
            params = dict(q='%'+q+'%', day=day, st=status_f)
            count = rows('SELECT count(*) AS n FROM (' + csql + ') z', **params)[0]['n']
            data = [dict(r) for r in rows(csql + ' ORDER BY r."reconciliationID" DESC LIMIT 21 OFFSET :offset', **params, offset=(page-1)*20)]
        return render_template(
            'receptionist/billing/index.html',
            data=data[:20], more=len(data)>20, q=q, mode=mode, page=page, day=day, count=count,
            inv_type=inv_type, status_f=status_f, bill06_ready=True,
            ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
            recon_reason_labels=RECON_REASON_LABELS, recon_status_labels=RECON_STATUS_LABELS,
        )

    if mode=='waiting':
        sql=BASE+' AND i."invoiceID" IS NULL'
    else:
        sql='''SELECT v."visitID",v."visitCode",coalesce(v."visitDate"::date,(i."createdAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date) AS "visitDate",p.name AS pet,coalesce(i."customerName",u."fullName",'Khách lẻ') AS customer,i."customerPhone",i."invoiceID",i.status AS invoice_status,i.total,i."invoiceType" FROM billing.invoices i LEFT JOIN medical."medicalVisits" v ON v."visitID"=i."visitID" LEFT JOIN medical.pets p ON p."petID"=v."petID" LEFT JOIN medical."ownerProfiles" o ON o."ownerID"=i."ownerID" LEFT JOIN auth.users u ON u."userID"=o."userID" WHERE true'''
        if inv_type:
            sql += ' AND i."invoiceType" = :inv_type'
        if status_f in ('DRAFT', 'ISSUED', 'VOIDED'):
            sql += ' AND i.status = :st'
    phone_clause = ' OR coalesce(x."customerPhone",\'\') ILIKE :q'
    sql='SELECT * FROM ('+sql+''' ) x WHERE (coalesce(x."visitCode",'') ILIKE :q OR coalesce(x.pet,'') ILIKE :q OR x.customer ILIKE :q OR ('HD-'||lpad(x."invoiceID"::text,6,'0')) ILIKE :q''' + phone_clause + ')'
    if day: sql+=' AND x."visitDate"::date=CAST(:day AS date)'
    params=dict(q='%'+q+'%',day=day,inv_type=inv_type,st=status_f)
    count=rows('SELECT count(*) AS n FROM ('+sql+') z',**params)[0]['n']
    data=[dict(r) for r in rows(sql+' ORDER BY x."visitDate" DESC,x."visitID" DESC NULLS FIRST,x."invoiceID" DESC LIMIT 21 OFFSET :offset',**params,offset=(page-1)*20)]
    if mode=='waiting':
        for r in data[:20]:
            ls,ws=items(r['visitID']); r['estimate']=sum((l['amount'] for l in ls),Decimal(0)); r['blocked']=bool(ws)
    return render_template(
        'receptionist/billing/index.html',
        data=data[:20], more=len(data)>20, q=q, mode=mode, page=page, day=day, count=count,
        inv_type=inv_type, status_f=status_f, bill06_ready=schema_ready,
        ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
        recon_reason_labels=RECON_REASON_LABELS, recon_status_labels=RECON_STATUS_LABELS,
    )

def clinic_orders(owner, invoice):
    if owner is None:
        return []
    from app.shop.checkout import order_items, order_total
    from app.shop.sepay import payment_review_required
    candidates = rows('''SELECT o.*, (o."pickupExpiresAt" AT TIME ZONE 'Asia/Ho_Chi_Minh') AS pickup_local
      FROM billing.orders o WHERE o."ownerID"=:o AND o.status='READY_PICKUP' AND o."deliveryMethod"='PICKUP'
      AND o."handedAt" IS NULL AND o."pickupExpiresAt">now() AND o."refundStatus"='NONE'
      AND NOT EXISTS (SELECT 1 FROM billing."orderCancelRequests" c WHERE c."orderID"=o."orderID" AND c.status='PENDING')
      AND NOT EXISTS (SELECT 1 FROM billing."paymentTransactions" t WHERE t."orderID"=o."orderID" AND t.status='PENDING')
      AND NOT EXISTS (SELECT 1 FROM billing."invoiceOrders" l WHERE l."orderID"=o."orderID" AND l."invoiceID"<>:i)
      ORDER BY o."orderID"''',o=owner,i=invoice or 0)
    result=[]
    for o in candidates:
        oid=o['orderID']
        if payment_review_required(oid): continue
        # Same reservation validity rule as Shop fulfillment.
        valid=rows('''SELECT EXISTS(SELECT 1 FROM billing."orderItems" WHERE "orderID"=:id) AND NOT EXISTS(SELECT 1 FROM billing."orderItems" i WHERE i."orderID"=:id AND i.quantity <> (SELECT coalesce(sum(r.quantity),0) FROM billing."orderStockReservations" r JOIN inventory."productBatches" b ON b."batchID"=r."batchID" WHERE r."orderID"=i."orderID" AND r."productID"=i."productID" AND r.status='RESERVED' AND b.status='ACTIVE' AND (b."expiryDate" IS NULL OR b."expiryDate">=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date))) AS valid''',id=oid)[0]['valid']
        if not valid: continue
        amount=order_total(o,order_items(oid)); paid=o['paidAmount'] or Decimal(0)
        if amount<0 or (o['paidAt'] and paid!=amount) or (not o['paidAt'] and paid): continue
        result.append(dict(o,amount=amount))
    return result

@receptionist_bp.route('/billing/visit/<int:visit_id>', methods=['GET','POST'])
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_visit(visit_id):
    require_reception()
    if request.method=='POST':
        validate_customer_csrf(); lock_management()
        db.session.execute(text('SELECT "visitID" FROM medical."medicalVisits" WHERE "visitID"=:v FOR UPDATE'),{'v':visit_id})
        # Serialize invoice creation with completion of a temporary pet identity.
        db.session.execute(text('''SELECT p."petID" FROM medical.pets p
            JOIN medical."medicalVisits" v ON v."petID"=p."petID"
            WHERE v."visitID"=:v FOR UPDATE OF p'''), {'v':visit_id})
    found=rows(BASE+' AND v."visitID"=:v',v=visit_id)
    if not found: abort(404)
    visit=found[0]; iid=visit['invoiceID']; editable=not iid or visit['invoice_status']=='DRAFT'
    saved=rows('''SELECT "sourceType" AS kind,"sourceID" AS source,name,quantity,"unitPrice" AS price,amount FROM billing."invoiceItems" WHERE "invoiceID"=:i ORDER BY "invoiceItemID"''',i=iid) if iid else []
    linked=rows('SELECT l.*,o."orderCode" FROM billing."invoiceOrders" l JOIN billing.orders o USING ("orderID") WHERE l."invoiceID"=:i',i=iid) if iid else []
    lines,warnings=items(visit_id) if editable else (saved,[])
    products=[dict(p) for p in rows(POS_PRODUCTS+' ORDER BY p.name,p."productID"') if p['eligible']] if editable else []
    stock=pos_stock([p['productID'] for p in products]) if products else {}
    for p in products: p['available']=sum(b['qty'] for b in stock[p['productID']])
    orders=clinic_orders(visit['ownerID'],iid) if editable else []
    if request.method=='POST':
        try:
            if not editable or (iid and rows("SELECT 1 FROM billing.\"posTransfers\" WHERE \"invoiceID\"=:i AND status IN ('PENDING','PAID','REVIEW')",i=iid)): raise ValueError('Hóa đơn đã khóa thanh toán.')
            if warnings or not lines: raise ValueError('Cần đối chiếu chi phí khám trước khi lưu.')
            wanted={}
            for k in request.form:
                if k.startswith('qty_') and request.form[k] not in ('','0'):
                    raw=request.form[k]
                    if not k[4:].isdecimal() or not raw.isascii() or not raw.isdecimal() or len(raw)>3 or not 1<=int(raw)<=999: raise ValueError('Số lượng không hợp lệ.')
                    wanted[int(k[4:])]=int(raw)
            if len(wanted)>100: raise ValueError('Tối đa 100 sản phẩm.')
            stock=pos_stock(sorted(wanted),True) if wanted else {}
            catalog={p['productID']:p for p in rows(POS_PRODUCTS+' AND p."productID"=ANY(:ids)',ids=list(wanted))} if wanted else {}
            for pid,qty in wanted.items():
                p=catalog.get(pid)
                if not p or not p['eligible'] or sum(b['qty'] for b in stock[pid])<qty: raise ValueError('Sản phẩm không hợp lệ hoặc không đủ tồn.')
                lines.append(dict(kind='PRODUCT',source=pid,name=p['name']+(' · '+p['variantLabel'] if p['variantLabel'] else ''),quantity=qty,price=p['salePrice'],amount=p['salePrice']*qty))
            raw=request.form.getlist('orders')
            if any(not x.isascii() or not x.isdecimal() or len(x)>18 for x in raw): raise ValueError('Đơn hàng không hợp lệ.')
            selected=set(map(int,raw))
            if selected: db.session.execute(text('SELECT "orderID" FROM billing.orders WHERE "orderID"=ANY(:ids) ORDER BY "orderID" FOR UPDATE'),{'ids':sorted(selected)})
            eligible={o['orderID']:o for o in clinic_orders(visit['ownerID'],iid)}
            if not selected.issubset(eligible): raise ValueError('Đơn hàng đã thay đổi hoặc không đủ điều kiện.')
            chosen=[]
            for oid in sorted(selected):
                o=eligible[oid]; paid=o['paidAmount'] or Decimal(0)
                if (o['paidAt'] and paid!=o['amount']) or (not o['paidAt'] and paid): raise ValueError('Đơn hàng cần đối soát riêng.')
                chosen.append((oid,o['amount'],paid))
            total=sum((l['amount'] for l in lines),Decimal(0))+sum((amount-paid for _,amount,paid in chosen),Decimal(0))
            if not iid:
                staff=rows('''SELECT "staffID" FROM clinic."clinicStaff" WHERE "userID"=:u AND status='ACTIVE' ''',u=current_user.userID)[0]['staffID']
                iid=db.session.execute(text('''INSERT INTO billing.invoices ("visitID","ownerID","createdByStaffID",total,"customerName","customerPhone","customerEmail","customerAddress") VALUES (:v,:o,:s,:t,:name,:phone,:email,:address) RETURNING "invoiceID"'''),dict(v=visit_id,o=visit['ownerID'],s=staff,t=total,name=visit['customer'],phone=visit['customerPhone'],email=visit['customerEmail'] if visit['ownerID'] else None,address=visit['customerAddress'] if visit['ownerID'] else None)).scalar_one()
            else:
                locked=rows('SELECT status FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE',i=iid)
                if locked[0]['status']!='DRAFT': raise ValueError('Hóa đơn đã khóa.')
                db.session.execute(text('DELETE FROM billing."invoiceItems" WHERE "invoiceID"=:i'),{'i':iid})
                db.session.execute(text('DELETE FROM billing."invoiceOrders" WHERE "invoiceID"=:i'),{'i':iid})
                db.session.execute(text('UPDATE billing.invoices SET total=:t WHERE "invoiceID"=:i'),dict(t=total,i=iid))
            for l in lines:
                db.session.execute(text('''INSERT INTO billing."invoiceItems" ("invoiceID","sourceType","sourceID",name,quantity,"unitPrice",amount) VALUES (:i,:kind,:source,:name,:quantity,:price,:amount)'''),dict(l,i=iid))
            for oid,amount,paid in chosen:
                db.session.execute(text('INSERT INTO billing."invoiceOrders" VALUES (:i,:o,:a,:p)'),dict(i=iid,o=oid,a=amount,p=paid))
            db.session.commit(); flash('Đã lưu hóa đơn nháp tổng hợp.','success')
        except (ValueError,SQLAlchemyError) as exc:
            db.session.rollback(); flash(str(exc) if isinstance(exc,ValueError) else 'Không thể lưu hóa đơn. Dữ liệu chưa thay đổi.','warning')
        return redirect(url_for('receptionist.billing_visit',visit_id=visit_id))
    quantities={l['source']:int(l['quantity']) for l in saved if l['kind']=='PRODUCT'}
    total=sum((l['amount'] for l in lines if l['kind']!='PRODUCT'),Decimal(0))+sum((l['amount'] for l in saved if l['kind']=='PRODUCT'),Decimal(0))+sum((l['expectedAmount']-l['alreadyPaid'] for l in linked),Decimal(0))
    stale_orders=[o for o in linked if o['orderID'] not in {x['orderID'] for x in orders}] if editable else []
    stale_products=[l for l in saved if l['kind']=='PRODUCT' and l['source'] not in {p['productID'] for p in products}] if editable else []
    transfer=rows('SELECT * FROM billing."posTransfers" WHERE "invoiceID"=:i',i=iid) if iid else []
    transfer=transfer[0] if transfer else None
    qr=None
    if transfer and transfer['status']=='PENDING':
        from app.shop.sepay import sepay_config,build_qr_url
        cfg=sepay_config(); qr=build_qr_url(cfg['bank_code'],cfg['bank_account'],transfer['expectedAmount'],transfer['paymentRef'])
    from app.receptionist.billing_returns import (
        bill06_schema_ready, eligible_return_lines, invoice_adjustment_summary,
        within_pos_return_window, RETURN_STATUS_LABELS, REFUND_STATUS_LABELS,
    )
    adj_summary = invoice_adjustment_summary(iid) if iid else None
    inv_row = rows('SELECT * FROM billing.invoices WHERE "invoiceID"=:i', i=iid) if iid else []
    within_window, return_deadline = within_pos_return_window(inv_row[0]) if inv_row else (False, None)
    has_returnable = (
        bool(inv_row and inv_row[0]['status'] == 'ISSUED')
        and any(l['remainingQty'] > 0 for l in eligible_return_lines(iid))
    )
    return render_template(
        'receptionist/billing/detail.html',
        visit=visit, lines=lines, warnings=warnings, total=total, csrf=get_customer_csrf_token(),
        editable=editable, products=products, quantities=quantities, orders=orders, linked=linked,
        saved=saved, stale_orders=stale_orders, stale_products=stale_products, transfer=transfer, qr=qr,
        adj_summary=adj_summary, within_window=within_window, return_deadline=return_deadline,
        has_returnable=has_returnable, bill06_ready=bill06_schema_ready(),
        ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
    )

# POS uses the existing inventory ledger; no synthetic online order.
from uuid import uuid4
from flask import session
from app.manager.staff_service import lock_management
from app.inventory.stock import lock_products, lock_batches, balances, reserved_quantities, today
from app.models import ProductBatch

POS_PRODUCTS = '''SELECT p."productID", p."productCode", p.name, p.unit, p."salePrice", p."variantLabel",
 c."productCategoryID" AS "categoryID", c.name AS "categoryName",
 (m."productID" IS NULL AND p."onlineSalePolicy"='DIRECT' AND p."isSellable" AND p."salePrice">0) AS eligible
 FROM inventory.products p JOIN inventory."productCategories" c ON c."productCategoryID"=p."categoryID"
 LEFT JOIN inventory."medicineProfiles" m ON m."productID"=p."productID"
 WHERE p.status='ACTIVE' AND c."isActive"'''
OWNERS = '''SELECT o."ownerID",u."fullName",u.email,u.phone,u.status,o.address FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID"'''

def pos_stock(ids, lock=False):
    if lock: lock_products(ids)
    batches=db.session.scalars(db.select(ProductBatch).where(ProductBatch.productID.in_(ids),ProductBatch.status=='ACTIVE',db.or_(ProductBatch.expiryDate.is_(None),ProductBatch.expiryDate>=today())).order_by(ProductBatch.batchID)).all()
    if lock: lock_batches([b.batchID for b in batches])
    state=balances([b.batchID for b in batches]); held=reserved_quantities(state)
    from datetime import date
    result={i:[] for i in ids}
    for b in sorted(batches,key=lambda b:(b.expiryDate or date.max,b.receivedAt,b.batchID)):
        qty=max(0,int(state[b.batchID][0]-held.get(b.batchID,0)))
        if qty: result[b.productID].append(dict(id=b.batchID,lot=b.lotNumber,qty=qty))
    return result

@receptionist_bp.route('/billing/pos',methods=['GET','POST'])
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos():
    require_reception()
    if request.method=='POST':
        validate_customer_csrf()
        key=request.form.get('request_key','')
        if not key or key!=session.get('bill_pos_key'): abort(400)
        try:
            lock_management()
            old=rows('SELECT "invoiceID" FROM billing.invoices WHERE "requestKey"=:k',k=key)
            if old:
                db.session.rollback(); return redirect(url_for('receptionist.billing_pos_detail',invoice_id=old[0]['invoiceID']))
            owner=request.form.get('owner','')
            if owner=='guest':
                owner=None
                customer={k:request.form.get('guest_'+k,'').strip() for k in ('fullName','phone','email','address')}
                if not 2<=len(customer['fullName'])<=150: raise ValueError('Nhập họ tên khách lẻ (2–150 ký tự).')
                if any(len(customer[k])>n for k,n in [('phone',20),('email',255),('address',500)]): raise ValueError('Thông tin khách vượt giới hạn.')
            elif not owner.isdecimal() or not rows(OWNERS+' WHERE o."ownerID"=:o',o=int(owner)): raise ValueError('Chọn khách hàng hợp lệ.')
            else:
                owner=int(owner)
                customer=rows(OWNERS+' WHERE o."ownerID"=:o',o=owner)[0]
            wanted={}
            for k in request.form:
                if k.startswith('qty_'):
                    raw=request.form[k].strip()
                    if raw in ('','0'): continue
                    if not k[4:].isdecimal() or not raw.isdecimal() or len(raw)>3 or not 1<=int(raw)<=999: raise ValueError('Số lượng phải từ 1 đến 999.')
                    wanted[int(k[4:])]=int(raw)
            if not wanted or len(wanted)>100: raise ValueError('Chọn từ 1 đến 100 sản phẩm.')
            stock=pos_stock(sorted(wanted),True)
            products={p['productID']:p for p in rows(POS_PRODUCTS+' AND p."productID"=ANY(:ids)',ids=list(wanted))}
            total=Decimal(0); plans=[]
            for pid,qty in wanted.items():
                p=products.get(pid)
                if not p or not p['eligible']: raise ValueError('Sản phẩm không được phép bán trực tiếp.')
                if sum(b['qty'] for b in stock[pid])<qty: raise ValueError(f"{p['name']}: không đủ tồn khả dụng.")
                total+=p['salePrice']*qty; plans.append((p,qty))
            method=request.form.get('method','CASH')
            if method not in ('CASH','BANK_TRANSFER'): raise ValueError('Phương thức không hợp lệ.')
            if method=='BANK_TRANSFER':
                from app.shop.sepay import sepay_config
                cfg=sepay_config()
                if not all(cfg[k] for k in ('bank_code','bank_account','webhook_api_key')) or total!=total.to_integral_value(): raise ValueError('Chưa cấu hình SePay hoặc số tiền không hợp lệ.')
            if method=='CASH' and (not request.form.get('cash','').isascii() or not request.form.get('cash','').isdecimal() or len(request.form.get('cash',''))>16 or Decimal(request.form['cash'])<total): raise ValueError('Tiền khách đưa chưa đủ hoặc không hợp lệ.')
            if method=='CASH' and request.form.get('confirm')!='yes': raise ValueError('Cần xác nhận đã nhận đủ tiền mặt và bàn giao hàng.')
            staff=rows('SELECT "staffID" FROM clinic."clinicStaff" WHERE "userID"=:u AND status=\'ACTIVE\'',u=current_user.userID)[0]['staffID']
            iid=db.session.execute(text('''INSERT INTO billing.invoices ("ownerID","createdByStaffID",total,status,"issuedAt","invoiceType","requestKey","customerName","customerPhone","customerEmail","customerAddress") VALUES (:o,:s,:t,:status,CASE WHEN CAST(:status AS varchar)='ISSUED' THEN now() ELSE NULL END,'POS',:k,:name,:phone,:email,:address) RETURNING "invoiceID"'''),dict(o=owner,s=staff,t=total,k=key,status='ISSUED' if method=='CASH' else 'DRAFT',name=customer['fullName'],phone=customer['phone'],email=customer['email'],address=customer['address'])).scalar_one()
            for p,qty in plans:
                pid=p['productID']; name=p['name']+(' · '+p['variantLabel'] if p['variantLabel'] else '')
                line=db.session.execute(text('''INSERT INTO billing."invoiceItems" ("invoiceID","sourceType","sourceID",name,quantity,"unitPrice",amount) VALUES (:i,'PRODUCT',:p,:n,:q,:price,:a) RETURNING "invoiceItemID"'''),dict(i=iid,p=pid,n=name,q=qty,price=p['salePrice'],a=p['salePrice']*qty)).scalar_one()
                remaining=qty
                for b in stock[pid]:
                    take=min(remaining,b['qty'])
                    if not take: break
                    db.session.execute(text('INSERT INTO billing."invoiceStockAllocations" VALUES (:l,:b,:q)'),dict(l=line,b=b['id'],q=take))
                    if method=='CASH': db.session.execute(text('''INSERT INTO inventory."inventoryTransactions" ("batchID","transactionType","quantityChange","referenceType","referenceID",reason,"performedByStaffID","operationKey") VALUES (:b,'SALE',:q,'POS_INVOICE',:i,'Bán tại quầy',:s,:k)'''),dict(b=b['id'],q=-take,i=iid,s=staff,k=f'POS-SALE-{iid}'))
                    remaining-=take
            if method=='CASH': db.session.execute(text('''INSERT INTO billing.payments ("invoiceID",amount,status,"paymentMethod","paidAt","receivedByStaffID") VALUES (:i,:t,'SUCCESS','CASH',now(),:s)'''),dict(i=iid,t=total,s=staff))
            if method=='BANK_TRANSFER':
                db.session.execute(text('INSERT INTO billing."posTransfers" ("invoiceID","paymentRef","expectedAmount") VALUES (:i,:r,:t)'),dict(i=iid,r=f'VP{iid}',t=total))
            db.session.commit(); flash('Đã lưu giao dịch.','success')
            return redirect(url_for('receptionist.billing_pos_detail',invoice_id=iid))
        except (ValueError,SQLAlchemyError) as exc:
            db.session.rollback()
            if isinstance(exc, SQLAlchemyError):
                orig = getattr(exc, 'orig', None)
                diag = getattr(orig, 'diag', None)
                current_app.logger.error(
                    'POS save failed: %s SQLSTATE=%s constraint=%s column=%s',
                    type(orig or exc).__name__,
                    getattr(orig, 'sqlstate', None) or getattr(orig, 'pgcode', None),
                    getattr(diag, 'constraint_name', None),
                    getattr(diag, 'column_name', None),
                )
            flash(str(exc) if isinstance(exc,ValueError) else 'Không thể lưu giao dịch. Chưa ghi nhận thu tiền hoặc xuất kho.','warning')
    else: session['bill_pos_key']=uuid4().hex
    products=[dict(p) for p in rows(POS_PRODUCTS+' ORDER BY p.name,p."productID"')]
    stock=pos_stock([p['productID'] for p in products])
    for p in products: p['lots']=stock[p['productID']]; p['available']=sum(b['qty'] for b in p['lots'])
    categories=sorted({(p['categoryID'], p['categoryName']) for p in products}, key=lambda x: x[1])
    return render_template('receptionist/billing/pos.html',products=products,categories=categories,owners=rows(OWNERS+' ORDER BY u."fullName",o."ownerID"'),csrf=get_customer_csrf_token(),key=session['bill_pos_key'],form=request.form if request.method=='POST' else (session.pop('bill_pos_resume',{}) if request.args.get('switch')=='1' else {'owner':request.args.get('owner','')}))

@receptionist_bp.get('/billing/pos/<int:invoice_id>')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_detail(invoice_id):
    require_reception()
    found=rows('''SELECT i.*,coalesce(i."customerName",u."fullName",'Khách lẻ') AS customer FROM billing.invoices i LEFT JOIN medical."ownerProfiles" o ON o."ownerID"=i."ownerID" LEFT JOIN auth.users u ON u."userID"=o."userID" WHERE i."invoiceID"=:i AND i."invoiceType"='POS' ''',i=invoice_id)
    if not found: abort(404)
    lines=rows('''SELECT l.*, (SELECT string_agg(b."lotNumber"||' × '||trim_scale(a.quantity)::text, ', ' ORDER BY b."batchID") FROM billing."invoiceStockAllocations" a JOIN inventory."productBatches" b ON b."batchID"=a."batchID" WHERE a."invoiceItemID"=l."invoiceItemID") AS lots FROM billing."invoiceItems" l WHERE l."invoiceID"=:i ORDER BY l."invoiceItemID"''',i=invoice_id)
    transfer=rows('SELECT * FROM billing."posTransfers" WHERE "invoiceID"=:i',i=invoice_id)
    transfer=transfer[0] if transfer else None
    qr=None
    if transfer and transfer['status']=='PENDING':
        from app.shop.sepay import sepay_config,build_qr_url
        cfg=sepay_config(); qr=build_qr_url(cfg['bank_code'],cfg['bank_account'],transfer['expectedAmount'],transfer['paymentRef'])
    from app.receptionist.billing_returns import (
        bill06_schema_ready, eligible_return_lines, invoice_adjustment_summary,
        within_pos_return_window, RETURN_STATUS_LABELS, REFUND_STATUS_LABELS,
    )
    adj_summary = invoice_adjustment_summary(invoice_id)
    within_window, return_deadline = within_pos_return_window(found[0])
    has_returnable = (
        found[0]['status'] == 'ISSUED'
        and any(l['remainingQty'] > 0 for l in eligible_return_lines(invoice_id))
    )
    return render_template(
        'receptionist/billing/pos_detail.html',
        invoice=found[0], lines=lines, transfer=transfer, qr=qr, csrf=get_customer_csrf_token(),
        late_events=rows('SELECT amount, "sepayTxId" FROM billing."posTransferEvents" WHERE "invoiceID"=:i', i=invoice_id) if transfer and transfer['status'] in ('CANCELLED','REVIEW') else [],
        adj_summary=adj_summary, within_window=within_window, return_deadline=return_deadline,
        has_returnable=has_returnable, bill06_ready=bill06_schema_ready(),
        ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
    )

@receptionist_bp.post('/billing/pos/<int:invoice_id>/handover')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_handover(invoice_id):
    require_reception(); validate_customer_csrf(); lock_management()
    found=rows('SELECT i.status,t.status AS transfer_status FROM billing.invoices i JOIN billing."posTransfers" t USING ("invoiceID") WHERE i."invoiceID"=:i AND i."invoiceType"=\'POS\' FOR UPDATE OF i,t',i=invoice_id)
    if not found: abort(404)
    if found[0]['status']=='DRAFT' and found[0]['transfer_status']=='PAID':
        staff=rows("SELECT \"staffID\" FROM clinic.\"clinicStaff\" WHERE \"userID\"=:u AND status='ACTIVE'",u=current_user.userID)[0]['staffID']
        alloc=rows('SELECT a.* FROM billing."invoiceStockAllocations" a JOIN billing."invoiceItems" l USING ("invoiceItemID") WHERE l."invoiceID"=:i',i=invoice_id)
        lock_batches([x['batchID'] for x in alloc]); state=balances([x['batchID'] for x in alloc])
        if any(state[x['batchID']][0]<x['quantity'] for x in alloc):
            db.session.rollback(); flash('Tồn kho không đủ, cần đối soát.','warning')
        else:
            for x in alloc:
                db.session.execute(text("INSERT INTO inventory.\"inventoryTransactions\" (\"batchID\",\"transactionType\",\"quantityChange\",\"referenceType\",\"referenceID\",reason,\"performedByStaffID\",\"operationKey\") VALUES (:b,'SALE',:q,'POS_INVOICE',:i,'Bán tại quầy',:s,:k)"),dict(b=x['batchID'],q=-x['quantity'],i=invoice_id,s=staff,k=f'POS-SALE-{invoice_id}'))
            db.session.execute(text("UPDATE billing.invoices SET status='ISSUED', \"issuedAt\"=COALESCE(\"issuedAt\", now()) WHERE \"invoiceID\"=:i"),dict(i=invoice_id)); db.session.commit()
    return redirect(url_for('receptionist.billing_pos_detail',invoice_id=invoice_id))

@receptionist_bp.get('/billing/pos/<int:invoice_id>/pdf')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_pdf(invoice_id):
    require_reception()
    found=rows("""SELECT * FROM billing.invoices WHERE \"invoiceID\"=:i AND status='ISSUED'""",i=invoice_id)
    if not found: abort(404)
    from app.receptionist.billing_pdf import make_pdf
    from flask import send_file
    lines=rows('SELECT * FROM billing."invoiceItems" WHERE "invoiceID"=:i ORDER BY "invoiceItemID"',i=invoice_id)
    payments=rows("""SELECT * FROM billing.payments WHERE \"invoiceID\"=:i AND status='SUCCESS'""",i=invoice_id)
    linked=rows('SELECT l.*,o."orderCode" FROM billing."invoiceOrders" l JOIN billing.orders o USING ("orderID") WHERE l."invoiceID"=:i',i=invoice_id)
    if found[0]['invoiceType']=='ONLINE':
        from app.receptionist.online_invoice import online_pdf
        return send_file(online_pdf(found[0]),mimetype='application/pdf',as_attachment=request.args.get('inline')!='1',download_name=f'HD-{invoice_id:06d}.pdf')
    return send_file(make_pdf(found[0],lines,payments,linked),mimetype='application/pdf',as_attachment=request.args.get('inline')!='1',download_name=f'HD-{invoice_id:06d}.pdf')


@receptionist_bp.get('/billing/pos/<int:invoice_id>/excel')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_excel(invoice_id):
    require_reception()
    found=rows("""SELECT * FROM billing.invoices WHERE \"invoiceID\"=:i AND status='ISSUED'""",i=invoice_id)
    if not found: abort(404)
    from app.receptionist.billing_excel import make_excel
    from flask import send_file
    lines=rows('SELECT * FROM billing."invoiceItems" WHERE "invoiceID"=:i ORDER BY "invoiceItemID"',i=invoice_id)
    payments=rows("""SELECT * FROM billing.payments WHERE \"invoiceID\"=:i AND status='SUCCESS'""",i=invoice_id)
    linked=rows('SELECT l.*,o."orderCode" FROM billing."invoiceOrders" l JOIN billing.orders o USING ("orderID") WHERE l."invoiceID"=:i',i=invoice_id)
    online_order=None
    if found[0]['invoiceType']=='ONLINE':
        from app.receptionist.online_invoice import data as online_data
        online_order, lines = online_data(found[0])
    buf=make_excel(found[0],lines,payments,linked,online=online_order)
    return send_file(
        buf,
        mimetype='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        as_attachment=True,
        download_name=f'HD-{invoice_id:06d}.xlsx',
    )


@receptionist_bp.post('/billing/pos/<int:invoice_id>/cancel-transfer')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_cancel_transfer(invoice_id):
    require_reception(); validate_customer_csrf(); lock_management()
    found=rows("""SELECT i.status AS invoice_status,t.status AS transfer_status,i."ownerID",i."customerName",i."customerPhone",i."customerEmail",i."customerAddress" FROM billing.invoices i JOIN billing."posTransfers" t USING ("invoiceID") WHERE i."invoiceID"=:i AND i."invoiceType"='POS' FOR UPDATE OF i,t""",i=invoice_id)
    if not found: abort(404)
    r=found[0]
    if r['invoice_status']!='DRAFT' or r['transfer_status']!='PENDING' or rows('SELECT 1 FROM billing."posTransferEvents" WHERE "invoiceID"=:i',i=invoice_id) or rows("""SELECT 1 FROM billing.payments WHERE "invoiceID"=:i AND status='SUCCESS'""",i=invoice_id):
        db.session.rollback(); flash('Đã có giao dịch hoặc cần đối soát. Không thể hủy.','warning')
        return redirect(url_for('receptionist.billing_pos_detail',invoice_id=invoice_id))
    action=request.form.get('action')
    if action not in ('cash','cancel'): abort(400)
    db.session.execute(text("UPDATE billing.\"posTransfers\" SET status='CANCELLED' WHERE \"invoiceID\"=:i"),dict(i=invoice_id))
    db.session.execute(text('DELETE FROM billing."invoiceStockAllocations" WHERE "invoiceItemID" IN (SELECT "invoiceItemID" FROM billing."invoiceItems" WHERE "invoiceID"=:i)'),dict(i=invoice_id))
    if action=='cancel':
        db.session.execute(text("UPDATE billing.invoices SET status='VOIDED' WHERE \"invoiceID\"=:i"),dict(i=invoice_id))
    db.session.commit(); flash('Đã hủy bản nháp.' if action=='cancel' else 'Đã hủy QR, giữ nguyên bản nháp.','success')
    return redirect(url_for('receptionist.billing_pos_detail',invoice_id=invoice_id))

@receptionist_bp.post('/billing/pos/<int:invoice_id>/resume')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_resume(invoice_id):
    require_reception(); validate_customer_csrf(); lock_management()
    try:
        inv=rows("SELECT * FROM billing.invoices WHERE \"invoiceID\"=:i AND \"invoiceType\"='POS' FOR UPDATE",i=invoice_id)
        if not inv: abort(404)
        inv=inv[0]; action=request.form.get('action')
        tr=rows('SELECT * FROM billing."posTransfers" WHERE "invoiceID"=:i FOR UPDATE',i=invoice_id)
        if rows('SELECT 1 FROM billing."posTransferEvents" WHERE "invoiceID"=:i',i=invoice_id) or rows('SELECT 1 FROM billing.payments WHERE "invoiceID"=:i',i=invoice_id): raise ValueError('Có giao dịch cần đối soát.')
        if inv['status']=='VOIDED' and action=='copy':
            cart=rows('SELECT "sourceID",quantity FROM billing."invoiceItems" WHERE "invoiceID"=:i',i=invoice_id)
            session['bill_pos_resume']={**{'qty_'+str(x['sourceID']):str(int(x['quantity'])) for x in cart},'owner':str(inv['ownerID']) if inv['ownerID'] else 'guest',**{'guest_'+k:inv['customer'+k[0].upper()+k[1:]] or '' for k in ('phone','email','address')},'guest_fullName':inv['customerName'] or ''}
            db.session.rollback(); return redirect(url_for('receptionist.billing_pos',switch=1))
        if inv['status']!='DRAFT' or not tr or tr[0]['status']!='CANCELLED': raise ValueError('Bản nháp không thể thao tác.')
        if action=='cancel':
            db.session.execute(text("UPDATE billing.invoices SET status='VOIDED' WHERE \"invoiceID\"=:i"),dict(i=invoice_id))
        else:
            if action not in ('cash','bank'): abort(400)
            lines=rows('SELECT * FROM billing."invoiceItems" WHERE "invoiceID"=:i',i=invoice_id)
            ids=[l['sourceID'] for l in lines]; stock=pos_stock(sorted(ids),True)
            catalog={p['productID']:p for p in rows(POS_PRODUCTS+' AND p."productID"=ANY(:ids)',ids=ids)}
            total=inv['total']; raw=request.form.get('cash','')
            if action=='cash' and (not raw.isascii() or not raw.isdecimal() or len(raw)>16 or Decimal(raw)<total or request.form.get('confirm')!='yes'): raise ValueError('Nhập đủ tiền và xác nhận bàn giao.')
            if action=='bank':
                from app.shop.sepay import is_sepay_configured
                if not is_sepay_configured(): raise ValueError('Chưa cấu hình SePay.')
            staff=rows("SELECT \"staffID\" FROM clinic.\"clinicStaff\" WHERE \"userID\"=:u AND status='ACTIVE'",u=current_user.userID)[0]['staffID']
            for l in lines:
                pid=l['sourceID']; product=catalog.get(pid); remaining=l['quantity']
                if not product or not product['eligible'] or product['salePrice']!=l['unitPrice'] or sum(b['qty'] for b in stock[pid])<remaining: raise ValueError('Giá hoặc tồn kho đã thay đổi. Hủy bản nháp và tạo lại giao dịch.')
                for b in stock[pid]:
                    take=min(remaining,b['qty'])
                    if not take: break
                    db.session.execute(text('INSERT INTO billing."invoiceStockAllocations" VALUES (:l,:b,:q)'),dict(l=l['invoiceItemID'],b=b['id'],q=take))
                    if action=='cash': db.session.execute(text("INSERT INTO inventory.\"inventoryTransactions\" (\"batchID\",\"transactionType\",\"quantityChange\",\"referenceType\",\"referenceID\",reason,\"performedByStaffID\",\"operationKey\") VALUES (:b,'SALE',:q,'POS_INVOICE',:i,'Bán tại quầy',:s,:k)"),dict(b=b['id'],q=-take,i=invoice_id,s=staff,k=f'POS-SALE-{invoice_id}'))
                    remaining-=take
            if action=='cash':
                db.session.execute(text("INSERT INTO billing.payments (\"invoiceID\",amount,status,\"paymentMethod\",\"paidAt\",\"receivedByStaffID\") VALUES (:i,:t,'SUCCESS','CASH',now(),:s)"),dict(i=invoice_id,t=total,s=staff))
                db.session.execute(text("UPDATE billing.invoices SET status='ISSUED', \"issuedAt\"=COALESCE(\"issuedAt\", now()) WHERE \"invoiceID\"=:i"),dict(i=invoice_id))
            else:
                db.session.execute(text('INSERT INTO billing."cancelledInvoiceRefs" ("paymentRef","invoiceID") VALUES (:r,:i) ON CONFLICT DO NOTHING'),dict(r=tr[0]['paymentRef'],i=invoice_id))
                db.session.execute(text("UPDATE billing.\"posTransfers\" SET status='PENDING',\"paymentRef\"=:r WHERE \"invoiceID\"=:i"),dict(i=invoice_id,r='VP'+str(invoice_id)+str(uuid4().int%10**12).zfill(12)))
        db.session.commit()
    except (ValueError,SQLAlchemyError) as exc:
        db.session.rollback(); flash(str(exc) if isinstance(exc,ValueError) else 'Không thể lưu giao dịch.','warning')
    return redirect(url_for('receptionist.billing_pos_detail',invoice_id=invoice_id))

@receptionist_bp.get('/billing/pos/<int:invoice_id>/transfer-status')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_pos_transfer_status(invoice_id):
    require_reception()
    found=rows("SELECT t.status FROM billing.\"posTransfers\" t JOIN billing.invoices i USING (\"invoiceID\") WHERE t.\"invoiceID\"=:i AND i.\"invoiceType\"='POS'",i=invoice_id)
    if not found: abort(404)
    return {'status':found[0]['status']},200,{'Cache-Control':'no-store'}

@receptionist_bp.post('/billing/visit/<int:visit_id>/cash-finish')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_clinic_cash_finish(visit_id):
    require_reception(); validate_customer_csrf()
    try:
        lock_management()
        found=rows('SELECT * FROM billing.invoices WHERE "visitID"=:v FOR UPDATE',v=visit_id)
        if not found: abort(404)
        inv=found[0]; iid=inv['invoiceID']
        if inv['status']!='DRAFT': raise ValueError('Hóa đơn đã khóa.')
        mode=request.form.get('mode','cash')
        tr=rows('SELECT * FROM billing."posTransfers" WHERE "invoiceID"=:i FOR UPDATE',i=iid)
        tr=tr[0] if tr else None
        if mode=='cancel':
            if not tr or tr['status']!='PENDING': raise ValueError('Không thể hủy yêu cầu đã nhận tiền hoặc cần đối soát.')
            db.session.execute(text("UPDATE billing.\"posTransfers\" SET status='CANCELLED' WHERE \"invoiceID\"=:i"),dict(i=iid))
            db.session.execute(text('DELETE FROM billing."invoiceStockAllocations" WHERE "invoiceItemID" IN (SELECT "invoiceItemID" FROM billing."invoiceItems" WHERE "invoiceID"=:i)'),dict(i=iid))
            db.session.commit(); flash('Đã hủy QR, giữ nguyên hóa đơn nháp.','success')
            return redirect(url_for('receptionist.billing_visit',visit_id=visit_id))
        if mode=='bank_finish':
            if not tr or tr['status']!='PAID': raise ValueError('Chưa xác nhận chuyển khoản.')
            db.session.execute(text('DELETE FROM billing."invoiceStockAllocations" WHERE "invoiceItemID" IN (SELECT "invoiceItemID" FROM billing."invoiceItems" WHERE "invoiceID"=:i)'),dict(i=iid))
        elif mode not in ('cash','bank_start') or (tr and tr['status']!='CANCELLED') or rows('SELECT 1 FROM billing.payments WHERE "invoiceID"=:i',i=iid): raise ValueError('Đã có giao dịch, cần đối soát.')
        if mode!='bank_finish' and rows('SELECT 1 FROM billing."posTransferEvents" WHERE "invoiceID"=:i',i=iid): raise ValueError('Có giao dịch cũ cần đối soát.')
        db.session.execute(text('SELECT "visitID" FROM medical."medicalVisits" WHERE "visitID"=:v AND status=\'COMPLETED\' FOR UPDATE'),dict(v=visit_id)).scalar_one()
        current,warnings=items(visit_id)
        saved=rows('SELECT * FROM billing."invoiceItems" WHERE "invoiceID"=:i',i=iid)
        def signature(ls): return sorted((l['kind'],l['source'],l['name'],l['quantity'],l['price'],l['amount']) for l in ls)
        if warnings or not current or signature(current)!=signature([dict(kind=l['sourceType'],source=l['sourceID'],name=l['name'],quantity=l['quantity'],price=l['unitPrice'],amount=l['amount']) for l in saved if l['sourceType']!='PRODUCT']): raise ValueError('Chi phí khám thay đổi. Cập nhật nháp trước.')
        linked=rows('SELECT * FROM billing."invoiceOrders" WHERE "invoiceID"=:i ORDER BY "orderID"',i=iid)
        ids=[l['orderID'] for l in linked]
        if ids: db.session.execute(text('SELECT "orderID" FROM billing.orders WHERE "orderID"=ANY(:ids) ORDER BY "orderID" FOR UPDATE'),dict(ids=ids))
        eligible={o['orderID']:o for o in clinic_orders(inv['ownerID'],iid)}
        for l in linked:
            o=eligible.get(l['orderID'])
            if not o or o['amount']!=l['expectedAmount'] or (o['paidAmount'] or 0)!=l['alreadyPaid']: raise ValueError('Đơn online thay đổi. Cập nhật nháp trước.')
        products=[l for l in saved if l['sourceType']=='PRODUCT']; pids=[l['sourceID'] for l in products]
        stock=pos_stock(sorted(pids),True) if pids else {}
        catalog={p['productID']:p for p in rows(POS_PRODUCTS+' AND p."productID"=ANY(:ids)',ids=pids)} if pids else {}
        for l in products:
            p=catalog.get(l['sourceID'])
            if not p or not p['eligible'] or p['salePrice']!=l['unitPrice'] or sum(b['qty'] for b in stock[l['sourceID']])<l['quantity']: raise ValueError('Giá hoặc tồn sản phẩm thay đổi. Cập nhật nháp trước.')
        total=sum((l['amount'] for l in saved),Decimal(0))+sum((l['expectedAmount']-l['alreadyPaid'] for l in linked),Decimal(0))
        raw=request.form.get('cash','')
        if total<=0: raise ValueError('Hóa đơn không có khoản phải thu. Cần đối chiếu riêng.')
        if total!=inv['total']: raise ValueError('Cập nhật nháp trước khi thanh toán.')
        if mode=='bank_start':
            from app.shop.sepay import is_sepay_configured
            if not is_sepay_configured(): raise ValueError('Chưa cấu hình SePay.')
            if tr:
                db.session.execute(text('INSERT INTO billing."cancelledInvoiceRefs" ("paymentRef","invoiceID") VALUES (:r,:i) ON CONFLICT DO NOTHING'),dict(r=tr['paymentRef'],i=iid))
            ref='VP'+str(iid)+str(uuid4().int % 10**12).zfill(12)
            db.session.execute(text("""INSERT INTO billing."posTransfers" ("invoiceID","paymentRef","expectedAmount",status) VALUES (:i,:r,:a,'PENDING') ON CONFLICT ("invoiceID") DO UPDATE SET "paymentRef"=excluded."paymentRef","expectedAmount"=excluded."expectedAmount",status='PENDING'"""),dict(i=iid,r=ref,a=total))
            for l in products:
                remaining=l['quantity']
                for b in stock[l['sourceID']]:
                    take=min(remaining,b['qty'])
                    if take: db.session.execute(text('INSERT INTO billing."invoiceStockAllocations" VALUES (:l,:b,:q)'),dict(l=l['invoiceItemID'],b=b['id'],q=take))
                    remaining-=take
                    if not remaining: break
            db.session.commit(); return redirect(url_for('receptionist.billing_visit',visit_id=visit_id))
        if mode=='cash' and (not raw.isascii() or not raw.isdecimal() or len(raw)>14 or Decimal(raw)<total or request.form.get('received')!='yes'): raise ValueError('Kiểm tra số tiền khách đưa.')
        if mode=='bank_finish' and tr['expectedAmount']!=total: raise ValueError('Số tiền chuyển khoản không khớp.')
        if (products or linked) and request.form.get('handed')!='yes': raise ValueError('Xác nhận bàn giao đủ hàng.')
        staff=rows('SELECT "staffID" FROM clinic."clinicStaff" WHERE "userID"=:u AND status=\'ACTIVE\'',u=current_user.userID)[0]['staffID']
        from app.shop.fulfillment import fulfill
        for l in linked:
            o=eligible[l['orderID']]
            if mode=='bank_finish' and not o['paidAt']:
                db.session.execute(text("""UPDATE billing.orders SET "paidAt"=now(),"paidBy"=:s,"paidAmount"=:a,"paidVia"='TRANSFER' WHERE "orderID"=:o"""),dict(s=staff,a=l['expectedAmount'],o=l['orderID']))
                o=dict(o,paidAt=True)
            fulfill(o,'pickup',{'received':'yes','handed':'yes','paid_via':'CASH'},staff)
        for l in products:
            remaining=l['quantity']
            for b in stock[l['sourceID']]:
                take=min(remaining,b['qty'])
                if not take: break
                db.session.execute(text('INSERT INTO billing."invoiceStockAllocations" VALUES (:l,:b,:q)'),dict(l=l['invoiceItemID'],b=b['id'],q=take))
                db.session.execute(text('INSERT INTO inventory."inventoryTransactions" ("batchID","transactionType","quantityChange","referenceType","referenceID",reason,"performedByStaffID","operationKey") VALUES (:b,\'SALE\',:q,\'POS_INVOICE\',:i,\'Bán tại quầy\',:s,:k)'),dict(b=b['id'],q=-take,i=iid,s=staff,k=f'POS-SALE-{iid}'))
                remaining-=take
        # Shop receipts remain in Shop reporting; clinic payment excludes online receipts.
        local=sum((l['amount'] for l in saved),Decimal(0))
        if local>0 and mode=='cash': db.session.execute(text('INSERT INTO billing.payments ("invoiceID",amount,status,"paymentMethod","paidAt","receivedByStaffID") VALUES (:i,:a,\'SUCCESS\',\'CASH\',now(),:s)'),dict(i=iid,a=local,s=staff))
        db.session.execute(text('UPDATE billing.invoices SET status=\'ISSUED\', "issuedAt"=COALESCE("issuedAt", now()) WHERE "invoiceID"=:i'),dict(i=iid)); db.session.commit(); flash('Đã thanh toán và bàn giao.','success')
    except (ValueError,SQLAlchemyError) as exc:
        db.session.rollback(); flash(str(exc) if isinstance(exc,ValueError) else 'Không thể hoàn tất. Kiểm tra dữ liệu trước khi thử lại.','warning')
    return redirect(url_for('receptionist.billing_visit',visit_id=visit_id))

@receptionist_bp.get('/billing/visit/<int:visit_id>/transfer-status')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_clinic_transfer_status(visit_id):
    require_reception()
    r=rows('SELECT t.status FROM billing."posTransfers" t JOIN billing.invoices i USING ("invoiceID") WHERE i."visitID"=:v',v=visit_id)
    return {'status':r[0]['status'] if r else 'NONE'},200,{'Cache-Control':'no-store'}

# Register online invoice, returns, and reconciliation endpoints on the same blueprint.
from app.receptionist import online_invoice, billing_returns, billing_reconciliations
