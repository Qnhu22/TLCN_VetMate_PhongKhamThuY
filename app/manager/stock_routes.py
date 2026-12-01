from datetime import datetime,time,timedelta,timezone
from functools import wraps
from flask import abort,flash,redirect,render_template,request,url_for,current_app
from flask_login import current_user
from itsdangerous import BadSignature,SignatureExpired
from sqlalchemy.exc import SQLAlchemyError,IntegrityError
from werkzeug.exceptions import HTTPException
from app.extensions import db
from app.audit import record_event
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager.staff_routes import pagination
from app.manager.schedule_service import positive_id,parse_day
from app.inventory import stock
from app.models import (ProductBatch,InventoryTransaction,
    Product,ProductCategory,MedicineProfile,Supplier,Prescription,PrescriptionItem,ClinicStaff,User)


def stock_required(permission='QLPK_STOCK_VIEW'):
    def decorate(view):
        @wraps(view)
        @manager_required('QLPK_STOCK_VIEW')
        def wrapped(*args,**kwargs):
            if not current_user.has_permission(permission):abort(403)
            stock.require_schema()
            try:return view(*args,**kwargs)
            except HTTPException:
                db.session.rollback();raise
        return wrapped
    return decorate


def fail(error):
    db.session.rollback()
    if isinstance(error,IntegrityError):return 'Dữ liệu vừa thay đổi hoặc khóa/ràng buộc kho không còn hợp lệ. Chưa ghi phiếu; hãy đối chiếu lại.'
    if isinstance(error,SQLAlchemyError):
        current_app.logger.exception('Không thể ghi nghiệp vụ kho')
        return 'Không thể ghi sổ. Toàn bộ phiếu, lượng kho và audit đã được hoàn tác.'
    return str(error)


def choices():
    return dict(products=db.session.scalars(db.select(Product).join(ProductCategory,ProductCategory.productCategoryID==Product.categoryID)
        .where(Product.status=='ACTIVE',ProductCategory.isActive.is_(True)).order_by(Product.name)).all(),
        suppliers=db.session.scalars(db.select(Supplier).where(Supplier.status=='ACTIVE').order_by(Supplier.name)).all())


def batch_query():
    q=stock.balance_query().subquery()
    return db.select(ProductBatch,Product, Supplier.name,db.func.coalesce(q.c.quantity,0).label('balance')).join(Product,
        Product.productID==ProductBatch.productID).join(Supplier,Supplier.supplierID==ProductBatch.supplierID).outerjoin(q,q.c.batchID==ProductBatch.batchID)


@manager_bp.get('/stock')
@stock_required()
def stock_index():
    query=batch_query();status=request.args.get('status','');warning=request.args.get('warningDays','')
    if status not in ('','ACTIVE','INACTIVE','DELETED','EXPIRED'):abort(400)
    if status=='EXPIRED':query=query.where(ProductBatch.expiryDate<stock.today())
    elif status:query=query.where(ProductBatch.status==status)
    days=None
    if warning:
        try:
            days=int(warning)
            if not 0<=days<=365:raise ValueError
        except ValueError:abort(400,description='Ngưỡng cảnh báo phải từ 0–365 ngày.')
        query=query.where(ProductBatch.expiryDate.between(stock.today(),stock.today()+timedelta(days=days)))
    for field,column in (('product',ProductBatch.productID),('supplier',ProductBatch.supplierID)):
        if request.args.get(field):
            try:key=positive_id(request.args[field])
            except ValueError:abort(400)
            query=query.where(column==key)
    q=request.args.get('q','').strip()
    if len(q)>100:abort(400)
    if q:query=query.where(db.or_(ProductBatch.lotNumber.ilike(f'%{q}%'),Product.name.ilike(f'%{q}%'),Product.productCode.ilike(f'%{q}%')))
    active_ids={p.productID for p in choices()['products']}
    all_rows=db.session.execute(batch_query()).all();usable={};book={}
    for batch,product,supplier,quantity in all_rows:
        book[product.productID]=book.get(product.productID,0)+quantity
        if product.productID in active_ids and batch.status=='ACTIVE' and (batch.expiryDate is None or batch.expiryDate>=stock.today()):usable[product.productID]=usable.get(product.productID,0)+quantity
    low=[]
    for product in choices()['products']:
        if usable.get(product.productID,0)<product.minimumStock:low.append((product,book.get(product.productID,0),usable.get(product.productID,0)))
    return render_template('manager/stock_index.html',**choices(),keyword=q,selected_status=status,warning_days=warning,
        low=low,totals=[(p,book.get(p.productID,0),usable.get(p.productID,0)) for p in db.session.scalars(db.select(Product).order_by(Product.name)).all()],
        today=stock.today(),pagination=pagination(query.order_by(ProductBatch.expiryDate.asc().nullslast(),ProductBatch.batchID),request.args.get('page',1,type=int) or 1))


def document_form(kind,rx_id=None):
    error=None
    if request.method=='POST':
        try:
            if request.form.get('action')=='CONFIRM':
                document=stock.confirm(request.form.get('preview_token'),kind,rx_id)
                flash('Đã ghi giao dịch kho.' if document else 'Không có chênh lệch cần điều chỉnh.','success')
                return redirect(url_for('manager.stock_document_detail',document_id=document.transactionID) if document else url_for('manager.stock_index'),code=303)
            operation=stock.normalize(request.form,kind,rx_id)
            rows,token=stock.preview(operation)
            return render_template('manager/stock_preview.html',rows=rows,preview_token=token,kind=kind,rx_id=rx_id,
                names={p.productID:p.name for p in db.session.scalars(db.select(Product)).all()},
                lots={b.batchID:b.lotNumber for b in db.session.scalars(db.select(ProductBatch)).all()})
        except (ValueError,SQLAlchemyError) as exc:error=fail(exc)
    context=choices()
    context['batches']=db.session.execute(batch_query().where(ProductBatch.status=='ACTIVE',db.or_(ProductBatch.expiryDate.is_(None),ProductBatch.expiryDate>=stock.today()))).all()
    rx=stock.get_row(Prescription,rx_id) if rx_id else None
    items=db.session.execute(db.select(PrescriptionItem,Product.name,Product.unit).join(Product,Product.productID==PrescriptionItem.productID)
        .where(PrescriptionItem.prescriptionID==rx_id).order_by(PrescriptionItem.prescriptionItemID)).all() if rx else []
    used=stock.dispensed([i.prescriptionItemID for i,name,unit in items])
    return render_template('manager/stock_form.html',kind=kind,rx=rx,items=items,used=used,error=error,values=request.form,**context)


@manager_bp.route('/stock/receipts/create',methods=['GET','POST'])
@stock_required('QLPK_STOCK_IMPORT')
def stock_receipt_create():return document_form('IMPORT')


@manager_bp.route('/stock/issues/create',methods=['GET','POST'])
@stock_required('QLPK_STOCK_EXPORT')
def stock_issue_create():return document_form('EXPORT')


@manager_bp.get('/stock/prescriptions')
@stock_required('QLPK_STOCK_EXPORT')
def stock_prescriptions():
    query=db.select(Prescription).where(Prescription.status=='ACTIVE').order_by(Prescription.prescribedAt.desc(),Prescription.prescriptionID.desc())
    return render_template('manager/stock_prescriptions.html',pagination=pagination(query,request.args.get('page',1,type=int) or 1))


@manager_bp.route('/stock/prescriptions/<int:rx_id>/dispense',methods=['GET','POST'])
@stock_required('QLPK_STOCK_EXPORT')
def stock_dispense(rx_id):return document_form('DISPENSE',rx_id)


def filter_choices():
    return dict(filter_products=db.session.scalars(db.select(Product).order_by(Product.name)).all(),
        filter_suppliers=db.session.scalars(db.select(Supplier).order_by(Supplier.name)).all(),
        filter_staff=db.session.execute(db.select(ClinicStaff.staffID,ClinicStaff.staffCode,User.fullName).join(User,User.userID==ClinicStaff.userID).order_by(User.fullName)).all())


def document_filter(query,column):
    try:
        first=parse_day(request.args['from']) if request.args.get('from') else None
        last=parse_day(request.args['to']) if request.args.get('to') else None
        if first and last and first>last:raise ValueError
        if first:query=query.where(column>=datetime.combine(first,time.min,stock.LOCAL_TZ).astimezone(timezone.utc))
        if last:query=query.where(column<datetime.combine(last+timedelta(days=1),time.min,stock.LOCAL_TZ).astimezone(timezone.utc))
        for field,column in (('staff',InventoryTransaction.performedByStaffID),('product',ProductBatch.productID),('supplier',ProductBatch.supplierID)):
            if request.args.get(field):query=query.where(column==positive_id(request.args[field]))
    except (ValueError,OverflowError):abort(400,description='Bộ lọc ngày/sản phẩm/nhà cung cấp/người lập không hợp lệ.')
    kind=request.args.get('kind','')
    if kind not in ('','IMPORT','EXPORT','PRESCRIPTION','ADJUSTMENT','SALE','EXPIRED','RETURN'):abort(400)
    if kind:query=query.where(InventoryTransaction.transactionType==kind)
    return query


@manager_bp.get('/stock/documents')
@stock_required()
def stock_documents():
    query=db.select(InventoryTransaction.operationKey,db.func.min(InventoryTransaction.transactionID).label('documentID'),
        db.func.min(InventoryTransaction.createdAt).label('createdAt'),InventoryTransaction.transactionType,InventoryTransaction.performedByStaffID)
    query=document_filter(query.join(ProductBatch,ProductBatch.batchID==InventoryTransaction.batchID),InventoryTransaction.createdAt)
    query=query.group_by(InventoryTransaction.operationKey,InventoryTransaction.transactionType,InventoryTransaction.performedByStaffID)
    return render_template('manager/stock_documents.html',selected_kind=request.args.get('kind',''),**filter_choices(),
        pagination=pagination(query.order_by(db.func.min(InventoryTransaction.transactionID).desc()),request.args.get('page',1,type=int) or 1))


@manager_bp.get('/stock/documents/<int:document_id>')
@stock_required()
def stock_document_detail(document_id):
    entry=stock.get_row(InventoryTransaction,document_id)
    items=db.session.execute(db.select(InventoryTransaction,Product.name,Product.unit,ProductBatch.lotNumber).join(ProductBatch,
        ProductBatch.batchID==InventoryTransaction.batchID).join(Product,Product.productID==ProductBatch.productID)
        .where(InventoryTransaction.operationKey==entry.operationKey).order_by(InventoryTransaction.transactionID)).all()
    return render_template('manager/stock_document_detail.html',row=entry,items=items)


@manager_bp.get('/stock/transactions')
@stock_required()
def stock_transactions():
    query=db.select(InventoryTransaction,Product.name,Product.unit,ProductBatch.lotNumber).join(ProductBatch,
        ProductBatch.batchID==InventoryTransaction.batchID).join(Product,Product.productID==ProductBatch.productID)
    return render_template('manager/stock_transactions.html',selected_kind=request.args.get('kind',''),**filter_choices(),
        pagination=pagination(document_filter(query,InventoryTransaction.createdAt).order_by(InventoryTransaction.transactionID.desc()),request.args.get('page',1,type=int) or 1))


@manager_bp.route('/stock/counts/create',methods=['GET','POST'])
@stock_required('QLPK_STOCK_ADJUST')
def stock_count_create():
    error=None
    if request.method=='POST':
        try:
            if request.form.get('action')=='CONFIRM':
                entry=stock.confirm(request.form.get('preview_token'),'ADJUST')
                flash('Đã điều chỉnh tồn kho.' if entry else 'Không có chênh lệch cần điều chỉnh.','success')
                return redirect(url_for('manager.stock_document_detail',document_id=entry.transactionID) if entry else url_for('manager.stock_index'),code=303)
            rows,token=stock.preview(stock.normalize(request.form,'ADJUST'))
            return render_template('manager/stock_preview.html',rows=rows,preview_token=token,kind='ADJUST',rx_id=None,
                names={p.productID:p.name for p in db.session.scalars(db.select(Product)).all()},
                lots={b.batchID:b.lotNumber for b in db.session.scalars(db.select(ProductBatch)).all()})
        except (ValueError,SQLAlchemyError) as exc:error=fail(exc)
    batch_id=request.form.get('batchID') if request.method=='POST' else request.args.get('batch')
    try:batch=stock.get_row(ProductBatch,positive_id(batch_id)) if batch_id else None
    except ValueError:abort(400)
    return render_template('manager/stock_count_create.html',error=error,selected=batch,
        revision=stock.adjustment_revision(batch) if batch else None,
        balance=stock.balances([batch.batchID])[batch.batchID][0] if batch else None,
        batches=db.session.execute(batch_query().where(ProductBatch.status!='DELETED').order_by(ProductBatch.batchID)).all())


@manager_bp.get('/stock/counts')
@stock_required()
def stock_counts():return redirect(url_for('manager.stock_transactions',kind='ADJUSTMENT'))


@manager_bp.post('/stock/batches/<int:batch_id>/status')
@stock_required('QLPK_STOCK_ADJUST')
def stock_batch_status(batch_id):
    try:
        stock.lock_management();row=stock.get_row(ProductBatch,batch_id,True)
        expected=stock.digest([str(getattr(row,c.name)) for c in row.__table__.columns])
        if stock.signer().loads(request.form.get('revision'),max_age=3600)!=['BATCH',expected]:abort(409)
        status=request.form.get('status');reason=request.form.get('reason','').strip()
        if status not in ('ACTIVE','INACTIVE') or not 1<=len(reason)<=500:raise ValueError('Chọn trạng thái lô và lý do 1–500 ký tự.')
        before=row.status;row.status=status
        record_event('STATUS_CHANGE','PRODUCT_BATCH',row.batchID,actor_role='CLINIC_MANAGER',before={'status':before},after={'status':status},reason=reason)
        db.session.commit();flash('Đã cập nhật trạng thái lô; lượng tồn không thay đổi.','success')
    except (BadSignature,SignatureExpired,TypeError):db.session.rollback();abort(409,description='Phiên sửa lô không hợp lệ/hết hạn.')
    except (ValueError,SQLAlchemyError) as exc:flash(fail(exc),'error')
    return redirect(url_for('manager.stock_index'),code=303)


@manager_bp.app_template_global('stock_batch_revision')
def stock_batch_revision(row):return stock.signer().dumps(['BATCH',stock.digest([str(getattr(row,c.name)) for c in row.__table__.columns])])
