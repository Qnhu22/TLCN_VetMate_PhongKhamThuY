from datetime import datetime,date,time,timedelta,timezone
from decimal import Decimal
from uuid import uuid4
from hashlib import sha256
import json
from flask import abort,current_app,g
from itsdangerous import URLSafeTimedSerializer,BadSignature,SignatureExpired
from sqlalchemy import inspect
from app.extensions import db
from app.audit import record_event
from app.manager.inventory_service import require_schema as catalog_schema,stock_decimal,get as get_row
from app.manager.staff_service import lock_management
from app.manager.schedule_service import positive_id,parse_day
from app.booking.scheduling import LOCAL_TZ
from app.pricing import money,aware
from app.models import (ProductBatch,InventoryTransaction,
    Product,ProductCategory,MedicineProfile,Supplier,Prescription,PrescriptionItem,MedicalVisit,Appointment,QueueEntry,VisitVeterinarian)

MODELS=(ProductBatch,InventoryTransaction)
TABLE_NAMES={m.__tablename__ for m in MODELS}
LIMIT=Decimal('999999999.999')


def now():return datetime.now(timezone.utc)
def today():return now().astimezone(LOCAL_TZ).date()
def packed(value):
    if isinstance(value,dict):return {str(k):packed(v) for k,v in value.items()}
    if isinstance(value,(list,tuple)):return [packed(v) for v in value]
    if isinstance(value,(Decimal,date,datetime,time)):return str(value)
    return value
def digest(value):return sha256(json.dumps(packed(value),sort_keys=True,separators=(',',':')).encode()).hexdigest()


def ready():
    inspector=inspect(db.session.connection())
    return all(inspector.has_table(m.__tablename__,schema='inventory') and set(m.__table__.columns.keys())<=
        {c['name'] for c in inspector.get_columns(m.__tablename__,schema='inventory')} for m in MODELS)


def require_schema():
    catalog_schema(write=True)
    if not ready():abort(503,description='Chưa có lô/sổ/phiếu/kiểm kê. Chạy database/migrations/QLPK_14_inventory_stock.sql trước khi thao tác kho.')


def prescription_mutation_allowed(rx_id,action):
    if action not in ('update','cancel') or not ready():return False
    rx=db.session.scalar(db.select(Prescription).where(Prescription.prescriptionID==rx_id).with_for_update())
    if rx is None:return False
    return not db.session.scalar(db.select(db.exists(db.select(1).select_from(InventoryTransaction)
        .join(PrescriptionItem,PrescriptionItem.prescriptionItemID==InventoryTransaction.prescriptionItemID)
        .where(PrescriptionItem.prescriptionID==rx_id,InventoryTransaction.transactionType=='PRESCRIPTION'))))


def product_used(product_id):
    return db.session.scalar(db.select(ProductBatch.batchID).where(ProductBatch.productID==product_id).limit(1)) is not None


def balance_query():
    return db.select(InventoryTransaction.batchID.label('batchID'),db.func.sum(InventoryTransaction.quantityChange).label('quantity'),
        db.func.max(InventoryTransaction.transactionID).label('marker')).group_by(InventoryTransaction.batchID)


def balances(ids):
    if not ids:return {}
    q=balance_query().subquery()
    rows=db.session.execute(db.select(q).where(q.c.batchID.in_(ids))).all()
    result={key:(Decimal(0),0) for key in ids}
    result.update({r.batchID:(Decimal(r.quantity),int(r.marker)) for r in rows})
    return result


def reserved_quantities(ids):
    if not ids:return {}
    rows=db.session.execute(db.text('SELECT "batchID", sum(quantity) AS qty FROM billing."orderStockReservations" WHERE status=\'RESERVED\' AND "batchID" = ANY(:ids) GROUP BY "batchID"'), {'ids':list(ids)}).all()
    result={r[0]:Decimal(r[1]) for r in rows}
    if inspect(db.session.connection()).has_table('posTransfers',schema='billing'):
        extra=db.session.execute(db.text("""SELECT a."batchID",sum(a.quantity) FROM billing."invoiceStockAllocations" a JOIN billing."invoiceItems" l USING ("invoiceItemID") JOIN billing.invoices i USING ("invoiceID") JOIN billing."posTransfers" t USING ("invoiceID") WHERE i.status='DRAFT' AND t.status IN ('PENDING','PAID','REVIEW') AND a."batchID"=ANY(:ids) GROUP BY a."batchID" """),{'ids':list(ids)}).all()
        for bid,qty in extra: result[bid]=result.get(bid,Decimal(0))+qty
    return result


def positive_quantity(raw):
    value=stock_decimal(raw)
    if value<=0:raise ValueError('Số lượng phải lớn hơn 0.')
    return value


def active_product(key,lock=False):
    row=get_row(Product,key,lock)
    category=get_row(ProductCategory,row.categoryID)
    if row.status!='ACTIVE' or not category.isActive:raise ValueError('Sản phẩm/nhóm đang ngừng hoạt động.')
    return row


def lock_products(ids):
    if ids:db.session.scalars(db.select(Product).where(Product.productID.in_(ids)).order_by(Product.productID)
        .with_for_update().execution_options(populate_existing=True)).all()


def lock_batches(ids):
    if ids:db.session.scalars(db.select(ProductBatch).where(ProductBatch.batchID.in_(ids)).order_by(ProductBatch.batchID)
        .with_for_update().execution_options(populate_existing=True)).all()


def lock_rx(key):
    rx=get_row(Prescription,key)
    visit=get_row(MedicalVisit,rx.visitID)
    if visit.appointmentID:
        get_row(Appointment,visit.appointmentID,True)
        db.session.scalars(db.select(QueueEntry).where(QueueEntry.appointmentID==visit.appointmentID).with_for_update()).all()
    get_row(MedicalVisit,visit.visitID,True)
    db.session.scalars(db.select(VisitVeterinarian).where(VisitVeterinarian.visitID==visit.visitID)
        .order_by(VisitVeterinarian.veterinarianID).with_for_update()).all()
    rx=get_row(Prescription,key,True)
    if rx.status!='ACTIVE':raise ValueError('Đơn thuốc đã bị hủy, không được cấp phát.')
    db.session.scalars(db.select(PrescriptionItem).where(PrescriptionItem.prescriptionID==key)
        .order_by(PrescriptionItem.prescriptionItemID).with_for_update().execution_options(populate_existing=True)).all()
    return rx


def dispensed(item_ids):
    result={key:Decimal(0) for key in item_ids}
    if item_ids:
        rows=db.session.execute(db.select(InventoryTransaction.prescriptionItemID,-db.func.sum(InventoryTransaction.quantityChange))
            .where(InventoryTransaction.prescriptionItemID.in_(item_ids),InventoryTransaction.transactionType=='PRESCRIPTION')
            .group_by(InventoryTransaction.prescriptionItemID)).all()
        result.update({key:Decimal(qty) for key,qty in rows})
    return result


def normalize(form,kind,rx_id=None):
    reason=form.get('reason','').strip()
    if not 1<=len(reason)<=500:raise ValueError('Bắt buộc lý do/nội dung phiếu 1–500 ký tự.')
    if kind=='IMPORT':
        keys=('productID','supplierID','lotNumber','manufacturedDate','expiryDate','purchasePrice','quantity')
    elif kind=='EXPORT' and form.getlist('productID'):keys=('productID','batchID','quantity')
    elif kind in ('EXPORT','ADJUST'):keys=('batchID','quantity')
    else:keys=('prescriptionItemID','quantity')
    columns=[form.getlist(k) for k in keys]
    if not columns[0] or len(columns[0])>50 or any(len(col)!=len(columns[0]) for col in columns):
        raise ValueError('Phiếu cần 1–50 dòng đầy đủ, không thiếu cột.')
    rows=[]
    for values in zip(*columns):
        row=dict(zip(keys,values))
        if kind=='DISPENSE' and (not row['quantity'].strip() or stock_decimal(row['quantity'])==0):continue
        rows.append(row)
    if not rows:raise ValueError('Chọn ít nhất một dòng có số lượng cấp/xuất/nhập dương.')
    return dict(kind=kind,reason=reason,rows=rows,rx_id=rx_id,revision=form.get('revision') if kind=='ADJUST' else None)


def plan(request,lock=False):
    kind=request['kind'];rows=[];seen=set()
    if kind=='DISPENSE':
        rx=lock_rx(positive_id(request['rx_id'])) if lock else get_row(Prescription,positive_id(request['rx_id']))
        if rx.status!='ACTIVE':raise ValueError('Đơn không ACTIVE.')
        items=db.session.scalars(db.select(PrescriptionItem).where(PrescriptionItem.prescriptionID==rx.prescriptionID)).all()
        by_id={i.prescriptionItemID:i for i in items};used=dispensed(list(by_id))
        wanted=[]
        for raw in request['rows']:
            key=positive_id(raw['prescriptionItemID']);qty=positive_quantity(raw['quantity'])
            if key in seen or key not in by_id:raise ValueError('Dòng đơn bị trùng hoặc không thuộc đơn đang cấp.')
            seen.add(key);item=by_id[key]
            if qty>item.quantity-used[key]:raise ValueError('Số lượng vượt phần còn lại được cấp của dòng đơn.')
            wanted.append((item,qty))
        product_ids=sorted({i.productID for i,q in wanted})
        if lock:lock_products(product_ids)
        products={key:active_product(key) for key in product_ids}
        batches=db.session.scalars(db.select(ProductBatch).where(ProductBatch.productID.in_(product_ids),ProductBatch.status=='ACTIVE',
            db.or_(ProductBatch.expiryDate.is_(None),ProductBatch.expiryDate>=today())).order_by(ProductBatch.batchID)).all()
        if lock:
            lock_batches([b.batchID for b in batches])
            batches=[get_row(ProductBatch,b.batchID) for b in batches]
        state=balances([b.batchID for b in batches]);held=reserved_quantities(state);remaining={key:max(Decimal(0),qty-held.get(key,0)) for key,(qty,mark) in state.items()}
        batches=sorted(batches,key=lambda b:(b.expiryDate or date.max,aware(b.receivedAt),b.batchID))
        for item,qty in wanted:
            if not db.session.scalar(db.select(MedicineProfile.productID).where(MedicineProfile.productID==item.productID)):
                raise ValueError('Dòng đơn không còn hồ sơ thuốc hợp lệ.')
            for batch in batches:
                if batch.productID!=item.productID or batch.status!='ACTIVE' or (batch.expiryDate and batch.expiryDate<today()):continue
                take=min(qty,remaining[batch.batchID])
                if take<=0:continue
                rows.append(dict(batchID=batch.batchID,productID=item.productID,quantity=str(take),
                    prescriptionItemID=item.prescriptionItemID,remaining=str(item.quantity-used[item.prescriptionItemID]),unit=products[item.productID].unit,
                    price=str(products[item.productID].salePrice),marker=state[batch.batchID][1],balance=str(state[batch.batchID][0]),held=str(held.get(batch.batchID,0))))
                remaining[batch.batchID]-=take;qty-=take
                if qty==0:break
            if qty>0:raise ValueError('Không đủ tồn khả dụng theo FEFO. Có thể chọn cấp một phần nhỏ hơn; không dùng lô hết hạn/khóa.')
    elif kind=='EXPORT':
        wanted=[]
        for raw in request['rows']:
            manual=positive_id(raw['batchID']) if raw['batchID'] not in ('AUTO','') else None
            pid=positive_id(raw['productID']) if 'productID' in raw else get_row(ProductBatch,manual).productID
            wanted.append((pid,manual,positive_quantity(raw['quantity'])))
        product_ids=sorted({pid for pid,_,_ in wanted})
        if lock:lock_products(product_ids)
        products={pid:active_product(pid) for pid in product_ids}
        for pid in product_ids:
            med=db.session.scalar(db.select(MedicineProfile).where(MedicineProfile.productID==pid))
            if med and med.requiresPrescription:raise ValueError('Thuốc yêu cầu đơn phải cấp theo đơn thuốc.')
        batches=db.session.scalars(db.select(ProductBatch).where(ProductBatch.productID.in_(product_ids),ProductBatch.status=='ACTIVE',db.or_(ProductBatch.expiryDate.is_(None),ProductBatch.expiryDate>=today()))).all()
        if lock:
            lock_batches(sorted(b.batchID for b in batches))
            batches=[get_row(ProductBatch,b.batchID) for b in batches]
        batches=sorted((b for b in batches if b.status=='ACTIVE' and (not b.expiryDate or b.expiryDate>=today())),key=lambda b:(b.expiryDate or date.max,aware(b.receivedAt),b.batchID))
        state=balances([b.batchID for b in batches]);held=reserved_quantities(state)
        remaining={k:max(Decimal(0),v[0]-held.get(k,0)) for k,v in state.items()}
        allocated={}
        # Reserve explicitly selected lots first, then allocate automatic lines.
        for pid,manual,qty in sorted(wanted,key=lambda x:x[1] is None):
            for batch in batches:
                key=batch.batchID
                if batch.productID!=pid or (manual is not None and key!=manual):continue
                take=min(qty,remaining[key]);remaining[key]-=take;qty-=take
                if take:allocated[key]=allocated.get(key,Decimal(0))+take
                if not qty:break
            if qty:raise ValueError('Không đủ tồn khả dụng hoặc lô đã khóa/hết hạn. Kiểm tra lại số lượng xuất.')
        for batch in batches:
            key=batch.batchID
            if key not in allocated:continue
            product=products[batch.productID]
            rows.append(dict(batchID=key,productID=batch.productID,quantity=str(allocated[key]),prescriptionItemID=None,
                unit=product.unit,price=str(batch.purchasePrice),expiryDate=str(batch.expiryDate) if batch.expiryDate else None,
                marker=state[key][1],balance=str(state[key][0]),held=str(held.get(key,0))))
    elif kind=='ADJUST':
        if len(request['rows'])!=1:raise ValueError('Chọn một lô để điều chỉnh theo UC54.')
        raw=request['rows'][0];key=positive_id(raw['batchID']);batch=get_row(ProductBatch,key)
        if lock:lock_products([batch.productID]);lock_batches([key]);batch=get_row(ProductBatch,key)
        if batch.status=='DELETED':raise ValueError('Lô đã ngừng sử dụng, không điều chỉnh được.')
        product=get_row(Product,batch.productID);state=balances([key])[key];qty=stock_decimal(raw['quantity'])
        held=reserved_quantities([key]).get(key,0)
        if qty<held:raise ValueError('Tồn kiểm kê thấp hơn lượng đang giữ; cần xử lý đơn liên quan trước.')
        try:
            expected=signer().loads(request.get('revision'),max_age=3600)
            if expected!=['ADJUST',key,str(state[0]),state[1],batch.status]:raise ValueError
        except (BadSignature,SignatureExpired,TypeError,ValueError):
            abort(409,description='Tồn/trạng thái lô đã thay đổi hoặc form hết hạn. Tải lại số tồn trước khi điều chỉnh.')
        rows.append(dict(batchID=key,productID=batch.productID,quantity=str(qty-state[0]),counted=str(qty),
            prescriptionItemID=None,unit=product.unit,price=None,marker=state[1],balance=str(state[0]),held=str(held)))
    elif kind=='IMPORT':
        ids=sorted({positive_id(r['productID']) for r in request['rows']})
        if lock:
            lock_products(ids)
            lock_batches(db.session.scalars(db.select(ProductBatch.batchID).where(ProductBatch.productID.in_(ids))).all())
        for raw in request['rows']:
            product=active_product(positive_id(raw['productID']));supplier=get_row(Supplier,positive_id(raw['supplierID']))
            if supplier.status!='ACTIVE':raise ValueError('Nhà cung cấp đã ngừng hoạt động.')
            lot=raw['lotNumber'].strip().upper()
            if not 1<=len(lot)<=100:raise ValueError('Số lô phải có 1–100 ký tự.')
            manufactured=parse_day(raw['manufacturedDate']);expiry=parse_day(raw['expiryDate']) if raw['expiryDate'] else None
            if manufactured>today() or (expiry and (expiry<manufactured or expiry<today())):raise ValueError('Ngày sản xuất/hạn dùng không hợp lệ hoặc lô đã hết hạn.')
            if not expiry and db.session.scalar(db.select(MedicineProfile.productID).where(MedicineProfile.productID==product.productID)):
                raise ValueError('Lô thuốc phải có hạn dùng; sản phẩm thường có thể bỏ trống.')
            price=money(raw['purchasePrice']);qty=positive_quantity(raw['quantity'])
            identity=digest([product.productID,supplier.supplierID,lot,str(manufactured),str(expiry) if expiry else None,f'{price:.2f}'])
            if identity in seen:raise ValueError('Lô cùng danh tính bị lặp trong phiếu; gộp lượng nhập thành một dòng.')
            seen.add(identity)
            batch=db.session.scalar(db.select(ProductBatch).where(ProductBatch.productID==product.productID,
                ProductBatch.supplierID==supplier.supplierID,ProductBatch.lotNumber==lot,
                ProductBatch.manufacturedDate==manufactured,ProductBatch.expiryDate==expiry,ProductBatch.purchasePrice==price))
            if batch and lock:batch=get_row(ProductBatch,batch.batchID)
            state=balances([batch.batchID])[batch.batchID] if batch else (Decimal(0),0)
            if batch and batch.status!='ACTIVE':raise ValueError('Không nhập thêm vào lô bị khóa.')
            if state[0]+qty>LIMIT:raise ValueError('Tổng lượng lô vượt giới hạn hỗ trợ.')
            rows.append(dict(batchID=batch.batchID if batch else None,productID=product.productID,
                supplierID=supplier.supplierID,lotNumber=lot,manufacturedDate=str(manufactured),expiryDate=str(expiry) if expiry else None,
                purchasePrice=str(price),quantity=str(qty),prescriptionItemID=None,unit=product.unit,price=str(price),
                marker=state[1],balance=str(state[0])))
    else:raise ValueError('Loại phiếu không hợp lệ.')
    return rows


def signer():return URLSafeTimedSerializer(current_app.secret_key,salt='stock-preview-v3')


def preview(request):
    rows=plan(request)
    token=signer().dumps(dict(actor=g.manager_staff.staffID,key=f'KHO-{today():%Y%m%d}-{uuid4().hex}',request=request,hash=digest(rows)))
    return rows,token


def adjustment_revision(batch):
    qty,marker=balances([batch.batchID])[batch.batchID]
    return signer().dumps(['ADJUST',batch.batchID,str(qty),marker,batch.status])


def insert_transactions(kind,key,reason,rows,rx_id=None):
    first=None;running={};stamp=now()
    for row in rows:
        qty=Decimal(row['quantity'])
        if qty==0:continue
        batch_id=row.get('batchID')
        if not batch_id:
            batch=ProductBatch(productID=row['productID'],supplierID=row['supplierID'],lotNumber=row['lotNumber'],
                manufacturedDate=date.fromisoformat(row['manufacturedDate']),
                expiryDate=date.fromisoformat(row['expiryDate']) if row['expiryDate'] else None,
                purchasePrice=Decimal(row['purchasePrice']),initialQuantity=qty,receivedAt=now(),status='ACTIVE')
            db.session.add(batch);db.session.flush();batch_id=batch.batchID
        change=qty if kind in ('IMPORT','ADJUST') else -qty
        entry=InventoryTransaction(batchID=batch_id,operationKey=key,
            transactionType={'DISPENSE':'PRESCRIPTION','ADJUST':'ADJUSTMENT'}.get(kind,kind),quantityChange=change,
            referenceType='PRESCRIPTION' if kind=='DISPENSE' else 'STOCKTAKE' if kind=='ADJUST' else 'MANUAL',
            referenceID=rx_id if kind=='DISPENSE' else None,prescriptionItemID=row.get('prescriptionItemID'),
            reason=reason,performedByStaffID=g.manager_staff.staffID,createdAt=stamp)
        db.session.add(entry);db.session.flush()
        before_quantity=running.get(batch_id,Decimal(row['balance']));running[batch_id]=before_quantity+change
        record_event('IMPORT' if kind=='IMPORT' else 'ADJUST' if kind=='ADJUST' else 'EXPORT','INVENTORY_TRANSACTION',entry.transactionID,
            actor_role='CLINIC_MANAGER',before={'quantity':before_quantity},
            after={'batchID':batch_id,'transactionType':entry.transactionType,'quantityChange':change,
                'quantity':running[batch_id],'operationKey':key},reason=reason)
        if first is None:first=entry
    return first


def confirm(token,expected_kind,rx_id=None):
    try:payload=signer().loads(token,max_age=900)
    except (BadSignature,SignatureExpired,TypeError):abort(409,description='Phiên xem trước hết hạn/không hợp lệ. Xem trước lại.')
    if payload['actor']!=g.manager_staff.staffID or payload['request']['kind']!=expected_kind:abort(403)
    if expected_kind=='DISPENSE' and positive_id(payload['request']['rx_id'])!=rx_id:abort(409,description='Preview thuộc đơn thuốc khác.')
    lock_management()
    existing=db.session.scalar(db.select(InventoryTransaction).where(InventoryTransaction.operationKey==payload['key']).order_by(InventoryTransaction.transactionID))
    if existing:
        if existing.performedByStaffID!=g.manager_staff.staffID or existing.transactionType!={'DISPENSE':'PRESCRIPTION','ADJUST':'ADJUSTMENT'}.get(expected_kind,expected_kind):abort(409)
        db.session.commit();return existing
    rows=plan(payload['request'],lock=True)
    if digest(rows)!=payload['hash']:abort(409,description='Tồn, giá, lô FEFO hoặc lượng còn được cấp đã đổi. Xem trước lại; chưa ghi phiếu.')
    entry=insert_transactions(expected_kind,payload['key'],payload['request']['reason'],rows,
        rx_id=positive_id(payload['request']['rx_id']) if expected_kind=='DISPENSE' else None)
    db.session.commit();return entry
