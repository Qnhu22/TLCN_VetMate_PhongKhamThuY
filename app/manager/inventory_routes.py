from functools import wraps
from flask import abort,current_app,flash,redirect,render_template,request,url_for
from flask_login import current_user
from sqlalchemy.exc import IntegrityError,SQLAlchemyError
from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager.staff_routes import pagination
from app.manager import inventory_service as service
from app.models import ProductCategory,Product,MedicineProfile,Supplier,ProductPriceChange


def inventory_required(permission):
    def decorate(view):
        @wraps(view)
        @manager_required(permission)
        def wrapped(*args,**kwargs):
            service.require_schema(write=request.method=='POST')
            return view(*args,**kwargs)
        return wrapped
    return decorate


def failure(error):
    db.session.rollback()
    if isinstance(error,IntegrityError):return 'Mã/tên bị trùng hoặc dữ liệu vừa thay đổi. Tải lại để kiểm tra.'
    if isinstance(error,SQLAlchemyError):
        current_app.logger.exception('Không thể lưu danh mục kho')
        return 'Không thể lưu. Danh mục, lịch sử giá và audit đã được hoàn tác.'
    return str(error)


@manager_bp.get('/inventory/categories')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_categories():
    q=request.args.get('q','').strip()
    if len(q)>100:abort(400)
    query=db.select(ProductCategory).where(ProductCategory.name.ilike(f'%{q}%')).order_by(ProductCategory.name)
    return render_template('manager/inventory_categories.html',keyword=q,
        pagination=pagination(query,request.args.get('page',1,type=int) or 1))


@manager_bp.get('/inventory/products')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_products():
    q=request.args.get('q','').strip();status=request.args.get('status','');kind=request.args.get('kind','')
    if len(q)>100 or status not in ('','ACTIVE','INACTIVE') or kind not in ('','MEDICINE','OTHER'):abort(400)
    query=db.select(Product,ProductCategory.name,MedicineProfile,ProductCategory.isActive).join(ProductCategory,
        ProductCategory.productCategoryID==Product.categoryID).outerjoin(MedicineProfile,MedicineProfile.productID==Product.productID)
    if q:query=query.where(db.or_(Product.name.ilike(f'%{q}%'),Product.productCode.ilike(f'%{q}%'),MedicineProfile.activeIngredient.ilike(f'%{q}%')))
    if status:query=query.where(Product.status==status)
    if kind=='MEDICINE':query=query.where(MedicineProfile.productID.is_not(None))
    elif kind=='OTHER':query=query.where(MedicineProfile.productID.is_(None))
    category=None
    if request.args.get('category'):
        try:category=service.positive_id(request.args['category'])
        except ValueError:abort(400)
        service.get(ProductCategory,category)
        query=query.where(Product.categoryID==category)
    return render_template('manager/inventory_products.html',keyword=q,status=status,kind=kind,selected_category=category,
        categories=db.session.scalars(db.select(ProductCategory).order_by(ProductCategory.name)).all(),
        pagination=pagination(query.order_by(Product.name,Product.productID),request.args.get('page',1,type=int) or 1))


@manager_bp.get('/inventory/products/<int:product_id>')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_product_detail(product_id):
    row=service.get(Product,product_id)
    return render_template('manager/inventory_product_detail.html',row=row,medicine=service.profile(product_id),
        category=service.get(ProductCategory,row.categoryID))


@manager_bp.get('/inventory/products/<int:product_id>/prices')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_product_prices(product_id):
    row=service.get(Product,product_id)
    query=db.select(ProductPriceChange).where(ProductPriceChange.productID==product_id).order_by(
        ProductPriceChange.changedAt.desc(),ProductPriceChange.priceChangeID.desc())
    return render_template('manager/inventory_prices.html',row=row,
        pagination=pagination(query,request.args.get('page',1,type=int) or 1))


@manager_bp.route('/inventory/products/create',methods=['GET','POST'])
@manager_bp.route('/inventory/products/<int:product_id>/edit',methods=['GET','POST'])
@inventory_required('QLPK_PRODUCT_MANAGE')
def inventory_product_edit(product_id=None):
    error=None
    if request.method=='POST':
        try:row=service.save_product(request.form,product_id)
        except (ValueError,SQLAlchemyError) as exc:error=failure(exc)
        else:
            flash('Đã lưu danh mục và lịch sử giá. Chưa phát sinh tồn kho.','success')
            return redirect(url_for('manager.inventory_product_detail' if current_user.has_permission('QLPK_INVENTORY_VIEW') else 'manager.inventory_product_edit',product_id=row.productID),code=303)
    row=service.get(Product,product_id) if product_id else None
    medicine=service.profile(product_id) if row else None
    values=request.form if request.method=='POST' else ({c.name:getattr(row,c.name) for c in row.__table__.columns} if row else
        {'minimumStock':'0','status':'ACTIVE','isSellable':True,'requiresPrescription':True,'categoryID':request.args.get('category','')})
    if request.method=='GET' and medicine:
        values.update({c.name:getattr(medicine,c.name) for c in medicine.__table__.columns});values['isMedicine']=True
    return render_template('manager/inventory_product_form.html',row=row,values=values,medicine=medicine,error=error,
        revision=service.revision(row) if row else None,categories=db.session.scalars(db.select(ProductCategory).order_by(ProductCategory.name)).all())


@manager_bp.route('/inventory/categories/create',methods=['GET','POST'])
@manager_bp.route('/inventory/categories/<int:category_id>/edit',methods=['GET','POST'])
@inventory_required('QLPK_PRODUCT_MANAGE')
def inventory_category_edit(category_id=None):
    error=None
    if request.method=='POST':
        try:row=service.save_category(request.form,category_id)
        except (ValueError,SQLAlchemyError) as exc:error=failure(exc)
        else:
            flash('Đã lưu nhóm sản phẩm. Ngừng nhóm sẽ chặn kê thuốc mới thuộc nhóm.','success')
            return redirect(url_for('manager.inventory_category_edit',category_id=row.productCategoryID),code=303)
    row=service.get(ProductCategory,category_id) if category_id else None
    return render_template('manager/inventory_category_form.html',row=row,error=error,
        values=request.form if request.method=='POST' else ({c.name:getattr(row,c.name) for c in row.__table__.columns} if row else {'isActive':True}),
        revision=service.revision(row) if row else None)


@manager_bp.get('/inventory/suppliers')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_suppliers():
    q=request.args.get('q','').strip();status=request.args.get('status','')
    if len(q)>100 or status not in ('','ACTIVE','INACTIVE'):abort(400)
    query=db.select(Supplier).where(db.or_(Supplier.name.ilike(f'%{q}%'),Supplier.supplierCode.ilike(f'%{q}%'),Supplier.phone.ilike(f'%{q}%')))
    if status:query=query.where(Supplier.status==status)
    return render_template('manager/inventory_suppliers.html',keyword=q,status=status,
        pagination=pagination(query.order_by(Supplier.name),request.args.get('page',1,type=int) or 1))


@manager_bp.get('/inventory/suppliers/<int:supplier_id>')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_supplier_detail(supplier_id):
    return render_template('manager/inventory_supplier_detail.html',row=service.get(Supplier,supplier_id))


@manager_bp.route('/inventory/suppliers/create',methods=['GET','POST'])
@manager_bp.route('/inventory/suppliers/<int:supplier_id>/edit',methods=['GET','POST'])
@inventory_required('QLPK_SUPPLIER_MANAGE')
def inventory_supplier_edit(supplier_id=None):
    error=None
    if request.method=='POST':
        try:row=service.save_supplier(request.form,supplier_id)
        except (ValueError,SQLAlchemyError) as exc:error=failure(exc)
        else:
            flash('Đã lưu nhà cung cấp. Chưa tạo phiếu nhập hoặc lô hàng.','success')
            return redirect(url_for('manager.inventory_supplier_detail' if current_user.has_permission('QLPK_INVENTORY_VIEW') else 'manager.inventory_supplier_edit',supplier_id=row.supplierID),code=303)
    row=service.get(Supplier,supplier_id) if supplier_id else None
    return render_template('manager/inventory_supplier_form.html',row=row,error=error,
        values=request.form if request.method=='POST' else ({c.name:getattr(row,c.name) for c in row.__table__.columns} if row else {'status':'ACTIVE'}),
        revision=service.revision(row) if row else None)
