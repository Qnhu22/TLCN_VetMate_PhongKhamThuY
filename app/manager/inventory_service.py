"""Catalog maintenance only: never creates inventory movements or invoices."""
from datetime import datetime,timezone
from decimal import Decimal,InvalidOperation
import hashlib,json,re
from flask import abort,current_app,g
from itsdangerous import URLSafeTimedSerializer,BadSignature,SignatureExpired
from sqlalchemy import inspect
from app.extensions import db
from app.audit import record_event
from app.pricing import money
from app.manager.queries import table_ready,audit_ready
from app.manager.staff_service import lock_management
from app.manager.schedule_service import positive_id
from app.models.inventory import ProductGroup, ProductSpecies
from app.models import Species
from app.models import ProductCategory,Product,MedicineProfile,Supplier,ProductPriceChange,PrescriptionItem
from app.models import Vaccine


def require_schema(write=False):
    for model in (ProductCategory,Product,MedicineProfile,Supplier,ProductPriceChange):
        if not table_ready(model.__table__,model.__table__.columns.keys()):
            abort(503,description='Thiếu danh mục thuốc/nhà cung cấp/lịch sử giá. Kiểm tra database/schema/013_product_catalog.sql rồi đối chiếu database/migrations/018_inventory_stock.sql.')
    if write and not audit_ready():abort(503,description='Thiếu audit chung. Kiểm tra database/migrations/015_audit_log.sql.')


def get(model,key,lock=False):
    query=db.select(model).where(list(model.__table__.primary_key.columns)[0]==key)
    if lock:query=query.with_for_update()
    row=db.session.scalar(query.execution_options(populate_existing=True))
    if row is None:abort(404)
    return row


def profile(product_id,lock=False):
    query=db.select(MedicineProfile).where(MedicineProfile.productID==product_id)
    if lock:query=query.with_for_update()
    return db.session.scalar(query.execution_options(populate_existing=True))


def vaccine_profiles(product_id, lock=False):
    if not product_id or not table_ready(Vaccine.__table__, Vaccine.__table__.columns.keys()):
        return []
    query = db.select(Vaccine).where(Vaccine.stockProductID == product_id).order_by(Vaccine.vaccineID)
    if lock:
        query = query.with_for_update()
    return db.session.scalars(query.execution_options(populate_existing=True)).all()


def vaccine_values(row):
    return {key:getattr(row,key) for key in ('targetDisease','primaryDoseCount','primaryIntervals','boosterIntervalDays')}


def save_product_vaccine(product, form, linked):
    from app.vaccination import require_schema, plan_values
    require_schema()
    if len(linked)>1:
        raise ValueError('Sản phẩm đang liên kết nhiều hồ sơ vaccine cũ. Cần đối chiếu dữ liệu; không tự gộp.')
    raw = form.get('existingVaccineID','').strip()
    vaccine = linked[0] if linked else None
    if vaccine:
        if raw != str(vaccine.vaccineID):
            raise ValueError('Không đổi/xóa hồ sơ vaccine đã gắn với sản phẩm. Mở lại form để kiểm tra.')
    elif raw:
        vaccine = get(Vaccine,positive_id(raw),True)
        verify(vaccine,form.get('vaccineRevision',''))
        if vaccine.stockProductID is not None:
            raise ValueError('Vaccine đã có sản phẩm kho. Mở đúng sản phẩm để chỉnh sửa.')
    values=plan_values(form)
    ids=set(positive_id(x) for x in form.getlist('speciesIDs'))
    if len(ids)>1:
        raise ValueError('Hồ sơ vaccine hiện hỗ trợ tối đa một loài. Chọn một loài hoặc để trống để không giới hạn.')
    for ident in ids:
        if not get(Species,ident).isActive:
            raise ValueError('Loài áp dụng phải đang hoạt động.')
    values.update(name=product.name,manufacturer=product.manufacturer,targetDisease=text(form,'targetDisease',2000,True),
        speciesID=next(iter(ids),None),stockProductID=product.productID,isActive=product.status=='ACTIVE')
    values['recommendedIntervalDays']=values['primaryIntervals'][0] if values['primaryIntervals'] else values['boosterIntervalDays']
    other = db.select(Vaccine.vaccineID).where(db.func.lower(db.func.trim(Vaccine.name))==product.name.strip().lower())
    if vaccine:other=other.where(Vaccine.vaccineID!=vaccine.vaccineID)
    if db.session.scalar(other.limit(1)):
        raise ValueError('Tên vaccine đã có trong danh mục. Chọn hồ sơ có sẵn thay vì tạo trùng.')
    before=None if vaccine is None else {k:getattr(vaccine,k) for k in values}
    if before:before['primaryIntervals']=','.join(map(str,before['primaryIntervals'] or []))
    if vaccine is None:
        vaccine=Vaccine();db.session.add(vaccine)
    for key,value in values.items():setattr(vaccine,key,value)
    db.session.flush()
    after={**values,'primaryIntervals':','.join(map(str,values['primaryIntervals']))}
    if before!=after:
        record_event('UPDATE' if before else 'CREATE','VACCINE',vaccine.vaccineID,actor_role='CLINIC_MANAGER',
            before=before,after=after,reason='Lưu vaccine cùng sản phẩm kho; giữ nguyên lịch sử và bản lịch đợt tiêm.')
    return vaccine


def revision(row):
    values={c.name:str(getattr(row,c.name)) for c in row.__table__.columns}
    if isinstance(row,Product):
        med=profile(row.productID)
        values['shop_spec']=shop_context(row)['spec']
        values['species']=sorted(shop_context(row)['species_ids'])
        values['medicine']=None if med is None else {c.name:str(getattr(med,c.name)) for c in med.__table__.columns}
        values['vaccines']=[{c.name:str(getattr(v,c.name)) for c in v.__table__.columns} for v in vaccine_profiles(row.productID)]
    digest=hashlib.sha256(json.dumps(values,sort_keys=True).encode()).hexdigest()
    return URLSafeTimedSerializer(current_app.secret_key,salt='manager-inventory-v1').dumps([row.__tablename__,digest])


def verify(row,token):
    signer=URLSafeTimedSerializer(current_app.secret_key,salt='manager-inventory-v1')
    try:
        if signer.loads(token,max_age=3600)!=signer.loads(revision(row)):raise ValueError
    except (BadSignature,SignatureExpired,ValueError,TypeError):
        abort(409,description='Danh mục vừa thay đổi hoặc phiên sửa hết hạn. Tải lại trang.')


def text(form,key,limit,required=False):
    value=form.get(key,'').strip()
    label={'name':'Tên','description':'Mô tả','unit':'Đơn vị','productCode':'Mã sản phẩm','supplierCode':'Mã nhà cung cấp',
        'activeIngredient':'Hoạt chất','strength':'Hàm lượng','dosageForm':'Dạng bào chế','priceReason':'Lý do thay đổi giá/đơn vị',
        'phone':'Điện thoại','email':'Email','address':'Địa chỉ','taxCode':'Mã số thuế','contactPerson':'Người liên hệ','note':'Ghi chú'}.get(key,'Thông tin')
    if len(value)>limit or (required and not value):raise ValueError(f'{label}: bắt buộc từ 1–{limit} ký tự.' if required else f'{label}: tối đa {limit} ký tự.')
    return value or None


def code(form,key):
    value=text(form,key,50,True).upper()
    if not value.isascii() or not re.fullmatch(r'[A-Z0-9][A-Z0-9_-]{0,49}',value):
        raise ValueError('Mã gồm 1–50 chữ/số ASCII, dấu _ hoặc -, không bắt buộc dấu gạch.')
    return value


def status(form):
    value=form.get('status','ACTIVE')
    if value not in ('ACTIVE','INACTIVE'):raise ValueError('Trạng thái không hợp lệ.')
    return value


def flag(form,key):return form.get(key) in ('1',True)


def duplicate(model,column,value,key=None):
    pk=list(model.__table__.primary_key.columns)[0]
    if db.session.scalar(db.select(pk).where(db.func.lower(db.func.trim(column))==value.lower(),pk!=(key or 0))):
        raise ValueError('Mã/tên nhóm đã tồn tại, không phân biệt chữ hoa thường.')


def stock_decimal(raw):
    try:
        if len(str(raw))>40:raise ValueError
        value=Decimal(str(raw))
        if not value.is_finite() or not 0<=value<=Decimal('999999999.999') or value!=value.quantize(Decimal('.001')):raise ValueError
        return value
    except (ValueError,InvalidOperation):raise ValueError('Mức tối thiểu phải không âm, tối đa 9 số nguyên và 3 số thập phân.')


def has_prescriptions(product_id):
    if not table_ready(PrescriptionItem.__table__,('prescriptionItemID','productID')):
        raise ValueError('Chưa kiểm tra được lịch sử kê đơn; không được đổi đơn vị/thông tin định danh thuốc.')
    return db.session.scalar(db.select(PrescriptionItem.prescriptionItemID).where(PrescriptionItem.productID==product_id).limit(1)) is not None


def ensure_identity_mutable(product_id):
    if has_prescriptions(product_id):raise ValueError('Sản phẩm đã xuất hiện trong đơn thuốc; không đổi đơn vị/hoạt chất/hàm lượng/dạng bào chế. Ngừng mã cũ và tạo mã mới nếu là thuốc khác.')
    known={'productCategories','products','medicineProfiles','suppliers','productPriceChanges'}
    extra=set(inspect(db.session.connection()).get_table_names(schema='inventory'))-known
    if extra:
        from app.inventory.stock import TABLE_NAMES,ready,product_used
        if extra-TABLE_NAMES or not ready():raise ValueError('Cấu trúc kho chưa xác minh được đầy đủ; tạm khóa đổi đơn vị/định danh thuốc.')
        if product_used(product_id):raise ValueError('Sản phẩm đã có lô/giao dịch kho; không đổi đơn vị hoặc định danh thuốc lịch sử.')


def save_category(form,key=None):
    lock_management()
    if key:
        db.session.scalars(db.select(Product).where(Product.categoryID==key).order_by(Product.productID).with_for_update()).all()
    row=get(ProductCategory,key,True) if key else None
    if row:verify(row,form.get('revision'))
    name=text(form,'name',150,True);description=text(form,'description',2000)
    duplicate(ProductCategory,ProductCategory.name,name,key)
    before=None if row is None else {'name':row.name,'isActive':row.isActive}
    description_changed=(row.description if row else None)!=description
    if row is None:row=ProductCategory();db.session.add(row)
    row.name,row.description,row.isActive=name,description,flag(form,'isActive')
    db.session.flush()
    record_event('UPDATE' if before else 'CREATE','PRODUCT_CATEGORY',row.productCategoryID,actor_role='CLINIC_MANAGER',
        before=before,after={'name':row.name,'isActive':row.isActive,'descriptionChanged':description_changed})
    db.session.commit();return row


SHOP_FIELDS = {'brand':150,'manufacturer':200,'countryOfOrigin':100,'imageUrl':500,'packageSize':150,'usageInstructions':10000,'storageInstructions':10000}
MED_FIELDS = {'indications':10000,'contraindications':10000,'sideEffects':10000,'drugInteractions':10000,'precautions':10000,'dosageInstructions':10000,'administrationRoute':100,'registrationNumber':100,'referenceSource':10000}
SPEC_FIELDS = ('weightGram','lengthCm','widthCm','heightCm')
POLICIES = {'NOT_AVAILABLE':'Không bán online','DIRECT':'Bán trực tiếp','CONSULTATION_REQUIRED':'Cần tư vấn','PRESCRIPTION_REQUIRED':'Cần đơn thuốc'}

def shop_context(row=None):
    pid=row.productID if row else None
    spec=dict(db.session.execute(db.text('SELECT "weightGram","lengthCm","widthCm","heightCm" FROM inventory.products WHERE "productID"=:id'),{'id':pid}).mappings().first() or {}) if pid else {}
    species_ids=list(db.session.scalars(db.select(ProductSpecies.speciesID).where(ProductSpecies.productID==pid))) if pid else []
    variants=list(db.session.scalars(db.select(Product).where(Product.productGroupID==row.productGroupID).order_by(Product.variantLabel))) if row and row.productGroupID else []
    return dict(spec=spec,species_ids=species_ids, species=list(db.session.scalars(db.select(Species).order_by(Species.name))),groups=list(db.session.scalars(db.select(ProductGroup).order_by(ProductGroup.name))),variants=variants,policies=POLICIES)

def shop_values(form, values, medical, key=None):
    extra={k:text(form,k,n) for k,n in SHOP_FIELDS.items()}
    url=extra['imageUrl']
    if url and not (url.startswith('/static/') or url.startswith('https://')):raise ValueError('Ảnh phải là đường dẫn /static/ hoặc HTTPS.')
    policy=form.get('onlineSalePolicy','NOT_AVAILABLE')
    if policy not in POLICIES:raise ValueError('Chính sách bán không hợp lệ.')
    if medical and policy=='DIRECT':raise ValueError('Thuốc không được bán trực tiếp online.')
    if medical and medical['requiresPrescription'] and policy not in ('NOT_AVAILABLE','PRESCRIPTION_REQUIRED'):raise ValueError('Thuốc cần đơn phải giữ chính sách yêu cầu đơn.')
    shipping=flag(form,'isShippable')
    spec={}
    for k in SPEC_FIELDS:
        raw=form.get(k,'').strip()
        if not raw:spec[k]=None;continue
        try:
            v=Decimal(raw)*(1000 if k=='weightGram' and form.get('weightUnit')=='kg' else 1)
            if not v.is_finite() or v!=v.to_integral_value() or not 0<v<=2147483647:raise ValueError()
            spec[k]=int(v)
        except (InvalidOperation,ValueError):raise ValueError('Thông số vận chuyển phải là số nguyên dương sau quy đổi sang g/cm.')
    if any(v is not None for v in spec.values()) and not all(spec.values()):raise ValueError('Nhập đủ bốn thông số vận chuyển hoặc để trống tất cả.')
    if shipping and (medical or policy!='DIRECT' or not all(spec.values())):raise ValueError('Giao tận nơi cần chính sách bán và đủ thông số kiện.')
    if shipping and (spec['weightGram']>20000 or max(spec[k] for k in SPEC_FIELDS[1:])>100 or spec['lengthCm']*spec['widthCm']*spec['heightCm']>100000):raise ValueError('Sản phẩm vượt giới hạn một kiện hiện tại của Shop.')
    group=form.get('productGroupID',''); new=text(form,'newGroup',200); label=text(form,'variantLabel',200)
    if new and group:raise ValueError('Chọn nhóm hiện có hoặc tạo nhóm mới, không chọn cả hai.')
    if bool(new or group)!=bool(label):raise ValueError('Nhóm biến thể và tên biến thể phải đi cùng nhau.')
    if new:
        if db.session.scalar(db.select(ProductGroup.productGroupID).where(db.func.lower(ProductGroup.name)==new.lower())) is not None:raise ValueError('Tên nhóm đã tồn tại. Hãy chọn nhóm có sẵn.')
        obj=ProductGroup(name=new);db.session.add(obj);db.session.flush();group=obj.productGroupID
        record_event('CREATE','PRODUCT_GROUP',group,actor_role='CLINIC_MANAGER',after={'name':new})
    elif group:group=get(ProductGroup,positive_id(group)).productGroupID
    else:group=None
    if group:
        query=db.select(Product.productID).where(Product.productGroupID==group,db.func.lower(Product.variantLabel)==label.lower())
        if key:query=query.where(Product.productID!=key)
        if db.session.scalar(query.limit(1)) is not None:raise ValueError('Tên biến thể đã tồn tại trong nhóm.')
    ids=set(positive_id(x) for x in form.getlist('speciesIDs'))
    for i in ids:get(Species,i)
    extra.update(isPublished=flag(form,'isPublished'),isFeatured=flag(form,'isFeatured'),isShippable=shipping,onlineSalePolicy=policy,productGroupID=group,variantLabel=label)
    return extra,spec,ids


def save_product(form,key=None):
    lock_management()
    # Products → medicineProfiles is also the prescription writer's lock order.
    row=get(Product,key,True) if key else None
    med=profile(key,True) if row else None
    if row:verify(row,form.get('revision'))
    values=dict(productCode=code(form,'productCode'),name=text(form,'name',200,True),description=text(form,'description',2000),
        categoryID=positive_id(form.get('categoryID')),unit=text(form,'unit',50,True),salePrice=money(form.get('salePrice')),
        minimumStock=stock_decimal(form.get('minimumStock','0')),isSellable=flag(form,'isSellable'),status=status(form))
    duplicate(Product,Product.productCode,values['productCode'],key)
    category=get(ProductCategory,values['categoryID'])
    if values['status']=='ACTIVE' and not category.isActive:raise ValueError('Sản phẩm ACTIVE phải thuộc nhóm đang hoạt động.')
    linked=vaccine_profiles(key,True) if row else []
    product_type=form.get('productType') or ('VACCINE' if linked else 'MEDICINE' if flag(form,'isMedicine') else 'OTHER')
    if product_type not in ('OTHER','MEDICINE','VACCINE'):
        raise ValueError('Loại sản phẩm không hợp lệ.')
    if linked and product_type!='VACCINE':
        raise ValueError('Không chuyển vaccine đã có hồ sơ thành thuốc/sản phẩm khác. Có thể ngừng hoạt động.')
    if row and not linked and product_type=='VACCINE' and has_prescriptions(row.productID):
        raise ValueError('Sản phẩm đã có trong đơn thuốc; không chuyển thành vaccine. Hãy tạo sản phẩm vaccine mới.')
    is_medicine=product_type in ('MEDICINE','VACCINE')
    if med and not is_medicine:raise ValueError('Không xóa/chuyển bỏ hồ sơ thuốc đã có. Có thể ngừng sử dụng sản phẩm.')
    medical=None
    if is_medicine:
        medical=dict(activeIngredient=text(form,'activeIngredient',255,True),strength=text(form,'strength',150,True),
                     dosageForm=text(form,'dosageForm',100,True),requiresPrescription=flag(form,'requiresPrescription'))
    if row:
        if row.productCode!=values['productCode']:raise ValueError('Mã sản phẩm đã tạo được giữ cố định; không đổi mã lịch sử.')
        identity_change=(row.unit!=values['unit'] or (is_medicine and not med)
            or (med and any(getattr(med,k)!=medical[k] for k in ('activeIngredient','strength','dosageForm'))))
        if identity_change:ensure_identity_mutable(row.productID)
    shop_form=form
    if product_type=='VACCINE':
        shop_form=form.copy()
        for field in ('isPublished','isFeatured','isShippable'):
            shop_form.poplist(field) if hasattr(shop_form,'poplist') else shop_form.pop(field,None)
    extra,spec,ids=shop_values(shop_form,values,medical,key)
    if product_type=='VACCINE':
        extra['onlineSalePolicy']='NOT_AVAILABLE'
    if medical:medical.update({k:text(form,k,n) for k,n in MED_FIELDS.items()})
    values.update(extra)
    old_shop=shop_context(row) if row else None
    old_price=row.salePrice if row else None
    old_unit=row.unit if row else None
    description_changed=(row.description if row else None)!=values['description']
    price_changed=old_price is None or old_price!=values['salePrice'] or old_unit!=values['unit']
    price_reason=text(form,'priceReason',500)
    if row and price_changed and not price_reason:raise ValueError('Đổi giá bán hoặc đơn vị chưa sử dụng phải có lý do để lưu lịch sử.')
    safe=('productCode','name','categoryID','unit','salePrice','minimumStock','isSellable','status',*extra.keys())
    before={k:getattr(row,k) for k in safe} if row else None
    if row is None:row=Product();db.session.add(row)
    for k,v in values.items():setattr(row,k,v)
    row.updatedAt=datetime.now(timezone.utc)
    db.session.flush()
    db.session.execute(db.text('UPDATE inventory.products SET "weightGram"=:weightGram,"lengthCm"=:lengthCm,"widthCm"=:widthCm,"heightCm"=:heightCm WHERE "productID"=:pid'),dict(spec,pid=row.productID))
    db.session.execute(db.delete(ProductSpecies).where(ProductSpecies.productID==row.productID))
    for sid in ids:db.session.add(ProductSpecies(productID=row.productID,speciesID=sid))
    record_event('UPDATE' if old_shop else 'CREATE','PRODUCT_SHOP_SPEC',row.productID,actor_role='CLINIC_MANAGER',before={**old_shop['spec'], 'speciesIDs':','.join(map(str,sorted(old_shop['species_ids'])))} if old_shop else None,after={**spec, 'speciesIDs':','.join(map(str,sorted(ids)))})
    if medical:
        before_med=None if med is None else {k:getattr(med,k) for k in medical}
        if med is None:med=MedicineProfile(productID=row.productID);db.session.add(med)
        for k,v in medical.items():setattr(med,k,v)
        db.session.flush()
        if before_med!=medical:
            record_event('UPDATE' if before_med else 'CREATE','MEDICINE_PROFILE',med.medicineProfileID,actor_role='CLINIC_MANAGER',
                         before=before_med,after=medical)
    if price_changed:
        change=ProductPriceChange(productID=row.productID,oldPrice=old_price,newPrice=row.salePrice,
            oldUnit=old_unit,unit=row.unit,
            changeType='INITIAL' if old_price is None else 'UPDATE',changedByStaffID=g.manager_staff.staffID,
            reason=price_reason or 'Giá đầu tiên khi tạo danh mục')
        db.session.add(change);db.session.flush()
        record_event('CREATE','PRODUCT_PRICE_CHANGE',change.priceChangeID,actor_role='CLINIC_MANAGER',
            after={'productID':row.productID,'oldPrice':old_price,'newPrice':row.salePrice,'oldUnit':old_unit,'unit':row.unit},reason=change.reason)
    record_event('UPDATE' if before else 'CREATE','PRODUCT',row.productID,actor_role='CLINIC_MANAGER',before=before,
                 after={**{k:getattr(row,k) for k in safe},'descriptionChanged':description_changed})
    if product_type=='VACCINE':
        save_product_vaccine(row,form,linked)
    db.session.commit();return row


def save_supplier(form,key=None):
    lock_management()
    row=get(Supplier,key,True) if key else None
    if row:verify(row,form.get('revision'))
    values=dict(supplierCode=code(form,'supplierCode'),name=text(form,'name',200,True),status=status(form))
    for key_name,limit in (('phone',20),('email',255),('address',500),('taxCode',30),('contactPerson',150),('note',2000)):
        values[key_name]=text(form,key_name,limit)
    if values['phone'] and not re.fullmatch(r'\+?[0-9][0-9 ().-]{5,19}',values['phone']):raise ValueError('Số điện thoại nhà cung cấp không hợp lệ.')
    if values['email'] and not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+',values['email']):raise ValueError('Email nhà cung cấp không hợp lệ.')
    duplicate(Supplier,Supplier.supplierCode,values['supplierCode'],key)
    if row and row.supplierCode!=values['supplierCode']:raise ValueError('Mã nhà cung cấp đã tạo được giữ cố định.')
    before=None if row is None else {'supplierCode':row.supplierCode,'name':row.name,'status':row.status}
    contact_changed=row is None or any(getattr(row,k)!=values[k] for k in ('phone','email','address','taxCode','contactPerson','note'))
    if row is None:row=Supplier();db.session.add(row)
    for k,v in values.items():setattr(row,k,v)
    row.updatedAt=datetime.now(timezone.utc);db.session.flush()
    record_event('UPDATE' if before else 'CREATE','SUPPLIER',row.supplierID,actor_role='CLINIC_MANAGER',before=before,
        after={'supplierCode':row.supplierCode,'name':row.name,'status':row.status,'contactChanged':contact_changed})
    db.session.commit();return row
