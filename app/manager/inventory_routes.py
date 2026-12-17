from functools import wraps
from flask import abort,current_app,flash,redirect,render_template,request,url_for
from flask_login import current_user
from sqlalchemy.exc import IntegrityError,SQLAlchemyError
from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager.staff_routes import pagination
from app.manager import inventory_service as service
from app.models.inventory import ProductGroup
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
    if len(q)>100 or status not in ('','ACTIVE','INACTIVE') or kind not in ('','MEDICINE','VACCINE','OTHER'):abort(400)
    from app.models import Vaccine
    vaccine_scope=db.exists().where(Vaccine.stockProductID==Product.productID)
    query=db.select(Product,ProductCategory.name,MedicineProfile,ProductCategory.isActive).join(ProductCategory,
        ProductCategory.productCategoryID==Product.categoryID).outerjoin(MedicineProfile,MedicineProfile.productID==Product.productID)
    if q:query=query.where(db.or_(Product.name.ilike(f'%{q}%'),Product.productCode.ilike(f'%{q}%'),MedicineProfile.activeIngredient.ilike(f'%{q}%')))
    if status:query=query.where(Product.status==status)
    if kind=='MEDICINE':query=query.where(MedicineProfile.productID.is_not(None),~vaccine_scope)
    elif kind=='VACCINE':query=query.where(vaccine_scope)
    elif kind=='OTHER':query=query.where(MedicineProfile.productID.is_(None))
    category=None
    if request.args.get('category'):
        try:category=service.positive_id(request.args['category'])
        except ValueError:abort(400)
        service.get(ProductCategory,category)
        query=query.where(Product.categoryID==category)
    return render_template('manager/inventory_products.html',keyword=q,status=status,kind=kind,selected_category=category,
        categories=db.session.scalars(db.select(ProductCategory).order_by(ProductCategory.name)).all(),
        group_names={g.productGroupID:g.name for g in db.session.scalars(db.select(ProductGroup))},
        vaccine_product_ids=set(db.session.scalars(db.select(Vaccine.stockProductID).where(Vaccine.stockProductID.is_not(None)))),
        pagination=pagination(query.order_by(Product.productGroupID.asc().nullslast(),Product.name,Product.productID),request.args.get('page',1,type=int) or 1))


def product_stock(row):
    if row is None or not current_user.has_permission('QLPK_STOCK_VIEW'):return None
    from app.manager.stock_overview import snapshot
    return next((t for t in snapshot()['totals'] if t['product'].productID==row.productID),None)


@manager_bp.get('/inventory/products/<int:product_id>')
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_product_detail(product_id):
    row=service.get(Product,product_id)
    return render_template('manager/inventory_product_detail.html',row=row,stock_info=product_stock(row),medicine=service.profile(product_id),
        vaccine_profiles=service.vaccine_profiles(product_id),
        category=service.get(ProductCategory,row.categoryID),**service.shop_context(row))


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
    source_id=request.args.get('source',type=int) if product_id is None else None
    source=service.get(Product,source_id) if source_id else None
    if source and not source.productGroupID:abort(400)
    if request.method=='POST':
        try:
            form=request.form.copy()
            if source and (form.get('productGroupID') != str(source.productGroupID) or form.get('newGroup')):
                raise ValueError('Nhóm biến thể đã thay đổi. Vui lòng mở lại từ trang chi tiết.')
            from app.manager.product_images import prepare_image
            form['imageUrl'], uploaded=prepare_image(request.files.get('productImage'), form.get('removeImage')=='1', service.get(Product,product_id).imageUrl if product_id else None)
            try:
                row=service.save_product(form,product_id)
            except Exception:
                if uploaded:uploaded.unlink(missing_ok=True)
                raise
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
    ctx=service.shop_context(row)
    if request.method=='GET':
        values.update(ctx['spec'])
        if source:
            for k in ('name','categoryID','description','brand','manufacturer','countryOfOrigin','usageInstructions','storageInstructions','onlineSalePolicy','isSellable','isShippable'):
                values[k]=getattr(source,k)
            values.update(productGroupID=source.productGroupID,isPublished=False,isFeatured=False)
            ctx['species_ids']=service.shop_context(source)['species_ids']
            source_med=service.profile(source.productID)
            if source_med:
                values['isMedicine']=True
                for k in ('activeIngredient','dosageForm','requiresPrescription','indications','contraindications','sideEffects','drugInteractions','precautions','dosageInstructions','administrationRoute','registrationNumber','referenceSource'):
                    values[k]=getattr(source_med,k)
        elif not row and request.args.get('group',type=int):values['productGroupID']=request.args.get('group',type=int)
    else:ctx['species_ids']=[int(x) for x in request.form.getlist('speciesIDs') if x.isdigit()]
    from app.models import Vaccine
    from app.vaccination import require_schema
    require_schema()
    linked=service.vaccine_profiles(product_id) if row else []
    if len(linked)>1:
        abort(409,description='Sản phẩm đang có nhiều hồ sơ vaccine cũ. Cần đối chiếu trước khi chỉnh sửa, không tự gộp.')
    selected=linked[0] if linked else None
    preset_id=request.args.get('vaccineID',type=int) if not row and not source else None
    if preset_id and request.method=='GET':
        selected=service.get(Vaccine,preset_id)
        if selected.stockProductID:
            return redirect(url_for('manager.inventory_product_edit',product_id=selected.stockProductID))
    if request.method=='GET':
        values['productType']='VACCINE' if selected else 'MEDICINE' if values.get('isMedicine') else request.args.get('productType','OTHER')
        if values['productType'] not in ('OTHER','MEDICINE','VACCINE'):abort(400)
        if selected:
            values.update(service.vaccine_values(selected),existingVaccineID=selected.vaccineID,isMedicine=True)
            if not selected.isActive:
                values['status']='INACTIVE'
            ctx['species_ids']=[selected.speciesID] if selected.speciesID else []
            if not row:
                values.update(name=selected.name,manufacturer=selected.manufacturer,unit='liều',onlineSalePolicy='NOT_AVAILABLE')
    else:
        values=request.form.copy()
        values['productType']=request.form.get('productType') or ('VACCINE' if selected else 'MEDICINE' if request.form.get('isMedicine')=='1' else 'OTHER')
        if request.form.get('existingVaccineID') and not selected:
            try:selected=service.get(Vaccine,service.positive_id(request.form['existingVaccineID']))
            except ValueError:pass
    choices=db.session.scalars(db.select(Vaccine).where(db.or_(Vaccine.stockProductID.is_(None),
        Vaccine.stockProductID==product_id) if product_id else Vaccine.stockProductID.is_(None)).order_by(Vaccine.name)).all()
    vaccine_choices={str(v.vaccineID):dict(id=v.vaccineID,name=v.name,manufacturer=v.manufacturer,
        speciesID=v.speciesID,isActive=v.isActive,**service.vaccine_values(v),revision=service.revision(v)) for v in choices}
    return render_template('manager/inventory_product_form.html',row=row,stock_info=product_stock(row),values=values,medicine=medicine,error=error,
        linked_vaccine=linked[0] if linked else None,vaccine_choices=vaccine_choices,
        vaccine_revision=service.revision(selected) if selected else '',
        revision=service.revision(row) if row else None,source=source,**ctx,categories=db.session.scalars(db.select(ProductCategory).order_by(ProductCategory.name)).all())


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


@manager_bp.route('/inventory/vaccine-links', methods=['GET', 'POST'])
@inventory_required('QLPK_PRODUCT_MANAGE')
def inventory_vaccine_links():
    if request.method == 'POST':
        abort(409,description='Vaccine đã được gộp vào hồ sơ sản phẩm. Mở Thuốc và sản phẩm để cập nhật; không đổi liên kết riêng.')
    return redirect(url_for('manager.inventory_vaccines'))


@manager_bp.route('/inventory/vaccines', methods=['GET'])
@inventory_required('QLPK_INVENTORY_VIEW')
def inventory_vaccines():
    from app.models import Vaccine
    from app.vaccination import require_schema
    require_schema()
    query = db.select(Vaccine).order_by(Vaccine.name, Vaccine.vaccineID)
    page = db.paginate(query, page=max(1, request.args.get('page', 1, type=int) or 1), per_page=10, error_out=False)
    return render_template('manager/vaccines.html', pagination=page)


@manager_bp.route('/inventory/vaccines/create', methods=['GET', 'POST'])
@manager_bp.route('/inventory/vaccines/<int:vaccine_id>/edit', methods=['GET', 'POST'])
@inventory_required('QLPK_PRODUCT_MANAGE')
def inventory_vaccine_edit(vaccine_id=None):
    from app.models import Vaccine
    from app.vaccination import require_schema
    require_schema()
    if request.method == 'POST':
        abort(409,description='Form vaccine đã gộp vào sản phẩm. Mở lại form mới trước khi lưu.')
    vaccine=service.get(Vaccine,vaccine_id) if vaccine_id else None
    if vaccine and vaccine.stockProductID:
        return redirect(url_for('manager.inventory_product_edit',product_id=vaccine.stockProductID))
    return redirect(url_for('manager.inventory_product_edit',productType='VACCINE',
        **({'vaccineID':vaccine.vaccineID} if vaccine else {})))
