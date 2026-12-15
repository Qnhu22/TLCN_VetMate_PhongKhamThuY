"""Public catalog queries. No stock reservation, checkout or medicine dispensing."""
from datetime import datetime
from decimal import Decimal, InvalidOperation
from zoneinfo import ZoneInfo
from sqlalchemy import inspect
from flask import abort
from app.extensions import db
from app.models.inventory import Product, ProductCategory, MedicineProfile, ProductSpecies
from app.models import Species, ProductBatch, InventoryTransaction


def require_schema():
    inspector = inspect(db.session.connection())
    for model in (Product, ProductCategory, MedicineProfile, ProductSpecies, Species, ProductBatch, InventoryTransaction):
        table = model.__table__
        if not inspector.has_table(table.name, schema=table.schema) or not set(table.columns.keys()) <= {c['name'] for c in inspector.get_columns(table.name, schema=table.schema)}:
            abort(503, description='Cửa hàng chưa được cập nhật cấu trúc database.')


def positive_id(value):
    raw = str(value)
    if not raw.isascii() or not raw.isdecimal() or len(raw) > 19 or not 0 < int(raw) <= 9223372036854775807:
        raise ValueError('ID không hợp lệ.')
    return int(raw)


def price(value):
    try:
        if len(str(value)) > 30:
            raise ValueError
        number = Decimal(str(value))
        if not number.is_finite() or not 0 <= number <= Decimal('999999999999.99') or number != number.quantize(Decimal('.01')):
            raise ValueError
        return number
    except (InvalidOperation, ValueError):
        raise ValueError('Khoảng giá không hợp lệ.') from None


def base_query():
    today = datetime.now(ZoneInfo('Asia/Ho_Chi_Minh')).date()
    balances = db.select(InventoryTransaction.batchID.label('batch_id'), db.func.sum(InventoryTransaction.quantityChange).label('qty')).group_by(InventoryTransaction.batchID).subquery()
    held = db.text('SELECT "batchID", sum(quantity) AS qty FROM billing."orderStockReservations" WHERE status=\'RESERVED\' GROUP BY "batchID"').columns(db.column('batchID'), db.column('qty')).subquery()
    available = db.func.greatest(0, db.func.floor(balances.c.qty-db.func.coalesce(held.c.qty,0)))
    stock = (db.select(ProductBatch.productID.label('product_id'), db.func.sum(available).label('qty')).select_from(ProductBatch)
        .outerjoin(held, held.c.batchID == ProductBatch.batchID)
        .join(balances, balances.c.batch_id == ProductBatch.batchID)
        .outerjoin(MedicineProfile, MedicineProfile.productID == ProductBatch.productID)
        .where(ProductBatch.status == 'ACTIVE', balances.c.qty > 0,
            db.or_(ProductBatch.expiryDate >= today, db.and_(ProductBatch.expiryDate.is_(None), MedicineProfile.productID.is_(None))))
        .group_by(ProductBatch.productID).subquery())
    sold_count = db.text('SELECT oi."productID", sum(oi.quantity) AS qty FROM billing."orderItems" oi JOIN billing.orders o ON o."orderID"=oi."orderID" WHERE o.status=\'COMPLETED\' GROUP BY oi."productID"').columns(db.column('productID'), db.column('qty')).subquery()
    return (db.select(Product, ProductCategory.name.label('category_name'), MedicineProfile, db.func.coalesce(stock.c.qty, 0).label('available_stock'), db.func.coalesce(sold_count.c.qty,0).label('sold_count'))
        .join(ProductCategory, ProductCategory.productCategoryID == Product.categoryID)
        .outerjoin(MedicineProfile, MedicineProfile.productID == Product.productID)
        .outerjoin(stock, stock.c.product_id == Product.productID)
        .outerjoin(sold_count, sold_count.c.productID == Product.productID)
        .where(Product.status == 'ACTIVE', Product.isPublished.is_(True), ProductCategory.isActive.is_(True)))


def present(row):
    product, category, medicine, stock, sold = row
    policy = product.onlineSalePolicy
    if not product.isSellable:
        policy = 'NOT_AVAILABLE'
    elif medicine is not None and policy != 'NOT_AVAILABLE':
        if medicine.requiresPrescription or policy == 'PRESCRIPTION_REQUIRED':
            policy = 'PRESCRIPTION_REQUIRED'
        else:
            policy = 'CONSULTATION_REQUIRED'
    return dict(product=product, category_name=category, medicine=medicine,
        sold_count=int(sold), available_stock=stock, in_stock=stock > 0, effective_policy=policy,
        direct_purchase_eligible=medicine is None and policy == 'DIRECT' and stock > 0,
        shipping_eligible=medicine is None and policy == 'DIRECT' and stock > 0 and product.isShippable)


def list_products(*, search='', category_id=None, species_id=None, min_price=None, max_price=None, brand='', in_stock_only=False, sort='name', page=1, per_page=12):
    require_schema()
    page, per_page = positive_id(page), positive_id(per_page)
    if page > 10000 or per_page > 48 or len(search) > 200 or len(brand) > 150:
        raise ValueError('Bộ lọc hoặc phân trang không hợp lệ.')
    q = base_query()
    if search.strip():
        term = search.strip()
        q = q.where(db.or_(*(c.icontains(term, autoescape=True) for c in (Product.name, Product.productCode, Product.brand, Product.description))))
    if category_id is not None:
        q = q.where(Product.categoryID == positive_id(category_id))
    if species_id is not None:
        q = q.where(db.exists(db.select(1).select_from(ProductSpecies).join(Species, Species.speciesID == ProductSpecies.speciesID).where(ProductSpecies.productID == Product.productID, Species.speciesID == positive_id(species_id), Species.isActive.is_(True))))
    if brand.strip():
        q = q.where(db.func.lower(Product.brand) == brand.strip().lower())
    low = price(min_price) if min_price is not None else None
    high = price(max_price) if max_price is not None else None
    if low is not None and high is not None and low > high:
        raise ValueError('Giá tối thiểu vượt giá tối đa.')
    if low is not None: q = q.where(Product.salePrice >= low)
    if high is not None: q = q.where(Product.salePrice <= high)
    if in_stock_only: q = q.where(q.selected_columns.available_stock > 0)
    orders = {'name': Product.name.asc(), 'price_asc': Product.salePrice.asc(), 'price_desc': Product.salePrice.desc(), 'newest': Product.createdAt.desc()}
    if sort not in orders: raise ValueError('Sắp xếp không hợp lệ.')
    rows = db.session.execute(q.order_by(orders[sort], Product.productID)).all()
    items = group_cards([present(row) for row in rows])
    total = len(items)
    return dict(items=items[(page-1)*per_page:page*per_page], total=total, page=page, per_page=per_page, pages=(total+per_page-1)//per_page)


def get_product(product_id):
    require_schema()
    row = db.session.execute(base_query().where(Product.productID == positive_id(product_id))).one_or_none()
    if row is None: abort(404)
    result = present(row)
    result['species'] = db.session.scalars(db.select(Species.name).join(ProductSpecies, ProductSpecies.speciesID == Species.speciesID).where(ProductSpecies.productID == positive_id(product_id), Species.isActive.is_(True)).order_by(Species.name)).all()
    return result


def group_cards(items):
    groups = {i['product'].productGroupID for i in items if i['product'].productGroupID is not None}
    members = {}
    if groups:
        for row in db.session.execute(base_query().where(Product.productGroupID.in_(groups)).order_by(Product.productID)):
            v = present(row)
            members.setdefault(v['product'].productGroupID, []).append(v)
    seen = set()
    result = []
    for item in items:
        p = item['product']
        gid = p.productGroupID
        if gid is None:
            result.append(item)
            continue
        if gid in seen:
            continue
        seen.add(gid)
        variants = members.get(gid, [item])
        card = dict(item)
        card.update(sold_count=sum(v['sold_count'] for v in variants), variant_count=len(variants), stock_count=sum(v['in_stock'] for v in variants), price_min=min(v['product'].salePrice for v in variants), price_max=max(v['product'].salePrice for v in variants))
        result.append(card)
    return result
