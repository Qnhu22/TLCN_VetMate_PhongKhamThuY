"""Read-only Shop oversight. No workflow calls or external synchronization."""
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo
from math import ceil
from flask import abort, render_template, request, Response, url_for
from flask_login import current_user
from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager.report_excel import export
from app.shop.workflow import LABELS

TZ = ZoneInfo('Asia/Ho_Chi_Minh')
PAY = {'COD':'COD','SEPAY':'SePay','AT_CLINIC':'Tại phòng khám'}
DELIVERY = {'PICKUP':'Nhận tại phòng khám','DELIVERY':'Giao hàng'}
STATES = dict(LABELS, RETURNING='Có yêu cầu trả hàng')
BASE = ''' FROM billing.orders o JOIN medical."ownerProfiles" p ON p."ownerID"=o."ownerID"
 JOIN auth.users u ON u."userID"=p."userID" LEFT JOIN billing."shopReturnRequests" r ON r."orderID"=o."orderID"'''
SELECT = '''SELECT o.*,u."fullName" AS customer_name,u.phone AS customer_phone,r.status AS return_status,
 CASE WHEN r.status='REFUNDED' THEN r."finalRefundAmount" ELSE 0 END AS return_refund,
 COALESCE((SELECT sum(i.quantity*i."unitPrice") FROM billing."orderItems" i WHERE i."orderID"=o."orderID"),0) AS subtotal'''

def read(sql, **args):
    return [dict(r) for r in db.session.execute(db.text(sql),args).mappings()]

def money(n):
    return '—' if n is None else f'{n:,.0f}'.replace(',','.')+' đ'

def stamp(n):
    return n.astimezone(TZ).strftime('%d/%m/%Y %H:%M') if n else '—'

def amounts(o):
    o['total']=o['subtotal']+(o['shippingFee'] or 0)-(o.get('productVoucherDiscount') or 0)-(o.get('shippingVoucherDiscount') or 0)
    o['received']=o['paidAmount'] if o['paidAt'] else 0
    order_refund = (o['paidAmount'] or 0) if o['refundStatus']=='REFUNDED' and o['refundedAt'] else 0
    o['refunded']=order_refund+(o['return_refund'] or 0)
    o['net']=None if o['received'] is None else o['received']-o['refunded']
    return o

def filters():
    f={k:request.args.get(k,'').strip() for k in ('q','status','payment','delivery','first','last','paid')}
    f['q']=f['q'][:100]
    for k, choices in [('status',STATES),('payment',PAY),('delivery',DELIVERY),('paid',{'yes','no'})]:
        if f[k] and f[k] not in choices: abort(400)
    try:
        first=date.fromisoformat(f['first']) if f['first'] else None
        last=date.fromisoformat(f['last']) if f['last'] else None
        if first and last and first>last: raise ValueError()
        end=last+timedelta(days=1) if last else None
    except (ValueError,OverflowError): abort(400,description='Khoảng ngày không hợp lệ.')
    clauses=[]; args={}
    if f['q']:
        clauses.append('''(strpos(lower(o."orderCode"),lower(:q))>0 OR strpos(lower(u."fullName"),lower(:q))>0 OR strpos(coalesce(u.phone,''),:q)>0 OR strpos(coalesce(o."addressSnapshot"->>'phone',''),:q)>0 OR CAST(o."orderID" AS text)=:q)''');args['q']=f['q']
    for k,col in [('payment','paymentMethod'),('delivery','deliveryMethod')]:
        if f[k]: clauses.append(f'o."{col}"=:{k}');args[k]=f[k]
    if f['paid']: clauses.append('o."paidAt" IS '+('NOT NULL' if f['paid']=='yes' else 'NULL'))
    for k,d,op in [('first',first,'>='),('end',end,'<')]:
        if d: clauses.append(f'o."createdAt" {op} :{k}');args[k]=datetime.combine(d,datetime.min.time(),TZ)
    scope=' WHERE '+' AND '.join(clauses) if clauses else ''
    if f['status']:
        clauses.append('r.status IS NOT NULL' if f['status']=='RETURNING' else 'o.status=:status')
        if f['status']!='RETURNING': args['status']=f['status']
    where=' WHERE '+' AND '.join(clauses) if clauses else ''
    return f,where,args,scope

@manager_bp.get('/shop-orders')
@manager_required('QLPK_REPORT_VIEW')
def shop_order_list():
    f,where,args,scope=filters()
    counts=read('SELECT o.status,count(*) AS n'+BASE+scope+' GROUP BY o.status',**{k:v for k,v in args.items() if k!='status'})
    counts={r['status']:r['n'] for r in counts}
    returns=read('SELECT count(*) AS n'+BASE+scope+(' AND ' if scope else ' WHERE ')+'r.status IS NOT NULL',**{k:v for k,v in args.items() if k!='status'})[0]['n']
    total=read('SELECT count(*) AS n'+BASE+where,**args)[0]['n']; pages=max(1,ceil(total/20))
    page=min(pages,max(1,request.args.get('page',1,type=int)))
    rows=[amounts(o) for o in read(SELECT+BASE+where+' ORDER BY o."createdAt" DESC,o."orderID" DESC LIMIT 20 OFFSET :offset',**args,offset=(page-1)*20)]
    metrics=[('Tổng đơn',sum(counts.values()),''),('Chờ xác nhận',counts.get('PENDING',0),'PENDING'),('Đang xử lý',sum(counts.get(k,0) for k in ('CONFIRMED','READY_PICKUP','READY_SHIP','SHIPPING','DELIVERY_FAILED')),None),('Hoàn tất',counts.get('COMPLETED',0),'COMPLETED'),('Đã hủy',counts.get('CANCELLED',0),'CANCELLED'),('Có yêu cầu trả hàng',returns,'RETURNING')]
    return render_template('manager/shop_order_list.html',rows=rows,f=f,metrics=metrics,total=total,page=page,pages=pages,states=STATES,pay=PAY,delivery=DELIVERY,money=money,stamp=stamp)

@manager_bp.get('/shop-orders/<int:oid>')
@manager_required('QLPK_REPORT_VIEW')
def shop_order_detail(oid):
    rows=read(SELECT+BASE+' WHERE o."orderID"=:id',id=oid)
    if not rows: abort(404)
    o=amounts(rows[0]);
    def fetch(sql): return read(sql,id=oid)
    items=fetch('SELECT * FROM billing."orderItems" WHERE "orderID"=:id ORDER BY "productID"')
    reservations=fetch('SELECT r.*,b."lotNumber",b."expiryDate" FROM billing."orderStockReservations" r JOIN inventory."productBatches" b USING ("batchID") WHERE r."orderID"=:id ORDER BY r."productID",r."batchID"')
    stock=fetch('SELECT t.*,b."lotNumber",b."productID" FROM inventory."inventoryTransactions" t JOIN inventory."productBatches" b USING ("batchID") WHERE t."referenceID"=:id AND t."referenceType" IN (\'SHOP_ORDER\',\'SHOP_RETURN\',\'SHOP_RECON\') ORDER BY t."createdAt",t."transactionID"')
    vouchers=fetch('SELECT v.*,s.code FROM billing."shopOrderVouchers" v JOIN billing."shopVouchers" s USING ("voucherID") WHERE v."orderID"=:id')
    returns=fetch('SELECT status,reason,description,"createdAt","resolvedAt","finalRefundAmount","refundedAt","actualRefundMethod","reconciliationStatus" FROM billing."shopReturnRequests" WHERE "orderID"=:id')
    return_items=fetch('SELECT r.*,i."productName" FROM billing."shopReturnItems" r JOIN billing."orderItems" i USING ("orderID","productID") WHERE r."orderID"=:id')
    cancels=fetch('SELECT status,reason,"createdAt","resolvedAt",response FROM billing."orderCancelRequests" WHERE "orderID"=:id ORDER BY "createdAt"')
    events=fetch('SELECT source,status,"createdAt","trackingCode" FROM billing."shippingEvents" WHERE "orderID"=:id ORDER BY "createdAt","eventID"')
    timeline=[(o['createdAt'],'Đặt hàng'),(o.get('paidAt'),'Ghi nhận thanh toán'),(o.get('handedAt'),'Bàn giao'),(o.get('refundedAt'),'Hoàn tiền đơn')]
    for e in events: timeline.append((e['createdAt'],'Vận chuyển: '+e['status']))
    for r in returns: timeline.extend([(r['createdAt'],'Yêu cầu trả hàng'),(r['resolvedAt'],'Xử lý yêu cầu trả hàng'),(r['refundedAt'],'Hoàn tiền trả hàng')])
    for c in cancels: timeline.extend([(c['createdAt'],'Yêu cầu hủy'),(c['resolvedAt'],'Xử lý yêu cầu hủy')])
    timeline=sorted((t,l) for t,l in timeline if t is not None)
    return render_template('manager/shop_order_detail.html',o=o,items=items,reservations=reservations,stock=stock,vouchers=vouchers,returns=returns,return_items=return_items,cancels=cancels,timeline=timeline,states=STATES,pay=PAY,delivery=DELIVERY,money=money,stamp=stamp)

@manager_bp.get('/shop-orders/export')
@manager_required('QLPK_REPORT_VIEW')
def shop_order_export():
    if not current_user.has_permission('QLPK_REPORT_EXPORT'): abort(403)
    f,where,args,_=filters()
    rows=read(SELECT+BASE+where+' ORDER BY o."createdAt" DESC,o."orderID" DESC LIMIT 5001',**args)
    if len(rows)>5000: abort(400,description='Thu hẹp bộ lọc trước khi xuất (tối đa 5.000 đơn).')
    data=[]
    for o in map(amounts,rows): data.append([o['orderCode'],stamp(o['createdAt']),o['customer_name'],STATES.get(o['status'],o['status']),PAY.get(o['paymentMethod'],'—'),DELIVERY.get(o['deliveryMethod'],'—'),o['total'],o['received'],o['refunded'],o['net'],o['return_status'] or '—'])
    report=dict(available=True,generated=datetime.now(TZ),note='Theo ngày đặt đơn; thu/hoàn lũy kế của các đơn được chọn, không phải báo cáo dòng tiền theo kỳ.',summary=[('Số đơn',len(data))],headers=['Mã đơn','Ngày đặt','Chủ nuôi','Trạng thái','Thanh toán','Nhận hàng','Tổng đơn (đ)','Thực thu (đ)','Hoàn tiền (đ)','Thu ròng (đ)','Trả hàng'],rows=data)
    try: content=export(report,'Theo dõi đơn hàng Shop',f"Ngày đặt: {f['first'] or 'Tất cả'} – {f['last'] or 'Tất cả'}",' · '.join(f'{k}: {v}' for k,v in f.items() if v))
    except ValueError as e: abort(400,description=str(e))
    return Response(content,mimetype='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':'attachment; filename="vetmate-shop-orders.xlsx"','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'})
