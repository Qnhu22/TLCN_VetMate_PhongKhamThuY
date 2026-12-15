from app.extensions import db
from app.shop.workflow import notify_order


def return_rows(order_id):
    return db.session.execute(db.text('''SELECT r.*, b."lotNumber", b."expiryDate", p.name,
      (b.status='ACTIVE' AND p.status='ACTIVE' AND c."isActive" AND (b."expiryDate" IS NULL OR b."expiryDate">=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)) AS eligible,
      i.good,i.damaged,i.missing,i.note,i."createdAt" AS inspected_at
      FROM billing."orderStockReservations" r JOIN inventory."productBatches" b ON b."batchID"=r."batchID"
      JOIN inventory.products p ON p."productID"=r."productID" JOIN inventory."productCategories" c ON c."productCategoryID"=p."categoryID"
      LEFT JOIN billing."orderReturnInspections" i ON i."reservationID"=r."reservationID"
      WHERE r."orderID"=:id AND r.status='CONSUMED' ORDER BY r."reservationID"'''), {'id':order_id}).mappings().all()


def inspect_return(order, form, staff_id):
    oid=order['orderID']
    if order['status']!='DELIVERY_FAILED' or order['deliveryMethod']!='DELIVERY' or not order['handedAt']:
        raise ValueError('Đơn chưa đủ điều kiện xử lý hàng hoàn.')
    if order.get('ghnOrderCode') and order.get('ghnStatus') not in ('returned','lost','damage','cancel'):
        raise ValueError('Vận đơn chưa kết thúc.')
    if form.get('verified')!='yes': raise ValueError('Cần xác nhận đã kiểm tra thực tế hoặc xác minh hàng mất.')
    rows=return_rows(oid)
    if not rows or any(r['inspected_at'] for r in rows): raise ValueError('Không có hàng cần xử lý hoặc đã xử lý trước đó.')
    for r in rows:
        rid=r['reservationID']
        try: good,damaged,missing=[int(form.get(f'{k}_{rid}','')) for k in ('good','damaged','missing')]
        except ValueError: raise ValueError('Số lượng phải là số nguyên.')
        note=form.get(f'note_{rid}','').strip()
        if min(good,damaged,missing)<0 or good+damaged+missing!=r['quantity'] or not 1<=len(note)<=500: raise ValueError('Tổng số lượng phải bằng lượng xuất; cần ghi chú từng lô.')
        if good and not r['eligible']: raise ValueError('Lô không đủ điều kiện nhập lại kho bán.')
        if good and order.get('ghnOrderCode') and order.get('ghnStatus')!='returned': raise ValueError('Chỉ nhập lại kho khi GHN xác nhận hoàn hàng.')
        args=dict(rid=rid,good=good,damaged=damaged,missing=missing,note=note,staff=staff_id,id=oid,batch=r['batchID'],key=f'SHOP-RETURN-{oid}')
        db.session.execute(db.text('''INSERT INTO billing."orderReturnInspections" ("reservationID",good,damaged,missing,note,"staffID") VALUES (:rid,:good,:damaged,:missing,:note,:staff)'''),args)
        if good:
            db.session.execute(db.text('''INSERT INTO inventory."inventoryTransactions" ("batchID","transactionType","quantityChange","referenceType","referenceID",reason,"performedByStaffID","operationKey") VALUES (:batch,'RETURN',:good,'SHOP_ORDER',:id,:note,:staff,:key)'''),args)
    notify_order(oid,'SHOP_DELIVERY_FAILED','Đã xử lý hàng hoàn','Phòng khám đã ghi nhận kết quả kiểm tra hàng hoàn.')
    from app.shop.refunds import refund_info, refund_ready
    if refund_ready(order,refund_info(oid)):
        notify_order(oid,'SHOP_DELIVERY_FAILED','Đủ điều kiện hoàn tiền','Vui lòng thực hiện hoàn tiền chuyển khoản.',reception=True)
