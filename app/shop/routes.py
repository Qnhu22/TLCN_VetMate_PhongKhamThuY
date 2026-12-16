from app.auth.decorators import permission_required, permission_if_authenticated
from app.shop.pagination import page_info
from pathlib import Path, PurePosixPath
from flask import current_app, render_template, request, url_for, abort, redirect, session, jsonify, has_request_context
from flask_login import current_user
from app.auth.csrf import get_activation_csrf_token
import hmac
from app.shop import shop_bp
from app.shop.catalog import list_products, get_product, positive_id, base_query, present, group_cards
from app.extensions import db
from app.models.inventory import Product, ProductCategory, ProductSpecies
from app.models import Species

POLICIES = {'DIRECT':'Bán trực tiếp', 'NOT_AVAILABLE':'Không bán trực tuyến', 'CONSULTATION_REQUIRED':'Cần tư vấn bác sĩ', 'PRESCRIPTION_REQUIRED':'Yêu cầu đơn thuốc'}

def image_url(product):
    fallback = url_for('static', filename='images/shop-placeholder.svg')
    raw = product.imageUrl or ''
    if raw.startswith('/static/uploads/products/'):
        raw = raw[len('/static/'):]
    path = PurePosixPath(raw)
    if path.is_absolute() or '..' in path.parts or '\\' in raw or path.parts[:2] != ('uploads','products'):
        return fallback
    root = Path(current_app.static_folder).resolve()
    extensions = ('.webp','.jpg','.jpeg','.png','.avif')
    for candidate in (path, *(path.with_suffix(ext) for ext in extensions)):
        target = (root / candidate).resolve()
        if target.is_relative_to(root / 'uploads' / 'products') and target.suffix.lower() in extensions and target.is_file():
            return url_for('static', filename=candidate.as_posix())
    return fallback

def money(value):
    return format(value, ',.2f').rstrip('0').rstrip('.').replace(',', '_').replace('.', ',').replace('_','.') + ' ₫'

@shop_bp.context_processor
def helpers():
    return dict(shop_image=image_url, shop_money=money, shop_policies=POLICIES)

@shop_bp.get('/')
def index():
    filters = {k: request.args.get(k,'').strip() for k in ('q','category','species','brand','min_price','max_price','stock','sort')}
    filters['sort'] = filters['sort'] or 'name'
    error = None
    try:
        result = list_products(search=filters['q'], category_id=filters['category'] or None, species_id=filters['species'] or None, brand=filters['brand'], min_price=filters['min_price'] or None, max_price=filters['max_price'] or None, in_stock_only=filters['stock']=='1', sort=filters['sort'], page=request.args.get('page','1'))
        if result['page'] > max(1,result['pages']):
            abort(404)
    except ValueError as exc:
        error = str(exc)
        result = dict(items=[],total=0,page=1,pages=0,per_page=12)
    visible = base_query().with_only_columns(Product.productID, Product.categoryID, Product.brand).subquery()
    categories = db.session.execute(db.select(ProductCategory.productCategoryID, ProductCategory.name).join(visible, visible.c.categoryID==ProductCategory.productCategoryID).distinct().order_by(ProductCategory.name)).all()
    species = db.session.execute(db.select(Species.speciesID,Species.name).join(ProductSpecies,ProductSpecies.speciesID==Species.speciesID).join(visible,visible.c.productID==ProductSpecies.productID).where(Species.isActive.is_(True)).distinct().order_by(Species.name)).all()
    brands = db.session.scalars(db.select(visible.c.brand).where(visible.c.brand.is_not(None),visible.c.brand!='').distinct().order_by(visible.c.brand)).all()
    featured = group_cards([present(r) for r in db.session.execute(base_query().where(Product.isFeatured.is_(True)).order_by(Product.productID) )])[:4]
    sold = db.text('SELECT oi."productID", sum(oi.quantity) AS qty FROM billing."orderItems" oi JOIN billing.orders o ON o."orderID"=oi."orderID" WHERE o.status=\'COMPLETED\' GROUP BY oi."productID"')
    from sqlalchemy import BigInteger, column
    sold = sold.columns(column("productID", BigInteger), column("qty", BigInteger)).subquery()
    best = group_cards([present(r) for r in db.session.execute(base_query().join(sold, sold.c.productID==Product.productID).order_by(sold.c.qty.desc(), Product.productID) )])[:4]
    return render_template('shop/index.html', featured=featured, best=best, result=result, filters=filters, categories=categories, species=species, brands=brands, error=error), (400 if error else 200)

@shop_bp.get('/<int:product_id>')
def detail(product_id):
    try:
        item = get_product(product_id)
    except ValueError:
        abort(404)
    from app.shop.parcel import product_spec
    item['shipping_spec'] = product_spec(product_id)
    variants = []
    if item['product'].productGroupID is not None:
        variants = [present(row) for row in db.session.execute(base_query().where(Product.productGroupID == item['product'].productGroupID).order_by(Product.variantLabel)).all()]
    related = [present(r) for r in db.session.execute(base_query().where(Product.categoryID==item['product'].categoryID, Product.productID!=product_id).order_by(Product.productID).limit(4))]
    return render_template('shop/detail.html', item=item, variants=variants, related=related, back_args={k:request.args[k] for k in ('q','category','species','brand','min_price','max_price','stock','sort','page') if k in request.args})

from app.shop import cart

def wishlist_owner():
    if not current_user.is_authenticated:
        return None
    return cart.owner()

@shop_bp.app_context_processor
def wishlist_helpers():
    ids = set()

    if (
        has_request_context()
        and request.blueprint == 'shop'
        and current_user.is_authenticated
        and current_user.status == 'ACTIVE'
        and current_user.has_role('PET_OWNER')
        and current_user.has_permission('OWNER_SHOP_WISHLIST_MANAGE')
    ):
        oid = wishlist_owner()
        ids = set(db.session.scalars(
            db.text(
                'SELECT "productID" FROM billing."wishlistItems" '
                'WHERE "ownerID"=:oid'
            ),
            {'oid': oid}
        ))

    return dict(
        wishlist_ids=ids,
        wishlist_csrf=get_activation_csrf_token
    )

@shop_bp.get('/wishlist')
@permission_if_authenticated("OWNER_SHOP_WISHLIST_MANAGE")
def wishlist():
    oid = wishlist_owner()
    if oid is None:
        return redirect(url_for('auth.login'))
    query=base_query().where(Product.productID.in_(db.select(db.literal_column('"productID"')).select_from(db.text('billing."wishlistItems"')).where(db.literal_column('"ownerID"')==oid)))
    pager=page_info(db.session.scalar(db.select(db.func.count()).select_from(query.subquery())),12)
    items=[present(r) for r in db.session.execute(query.order_by(Product.name,Product.productID).limit(pager['limit']).offset(pager['offset']))]
    return render_template('shop/wishlist.html',items=items,pager=pager)

@shop_bp.post('/wishlist/<int:product_id>')
@permission_if_authenticated("OWNER_SHOP_WISHLIST_MANAGE")
def wishlist_toggle(product_id):
    ajax = request.headers.get("X-Requested-With") == "XMLHttpRequest"
    oid = wishlist_owner()
    if oid is None:
        if ajax:
            return jsonify(login_url=url_for("auth.login")), 401
        return redirect(url_for('auth.login'),303)
    expected = session.get('activation_csrf_token','')
    if not expected or not hmac.compare_digest(expected,request.form.get('csrf','')):
        abort(400)
    args = dict(oid=oid,pid=product_id)
    if request.form.get('action') == 'remove':
        db.session.execute(db.text('DELETE FROM billing."wishlistItems" WHERE "ownerID"=:oid AND "productID"=:pid'),args)
    elif request.form.get('action') == 'add':
        get_product(product_id)
        db.session.execute(db.text('INSERT INTO billing."wishlistItems" ("ownerID","productID") VALUES (:oid,:pid) ON CONFLICT DO NOTHING'),args)
    else:
        abort(400)
    db.session.commit()
    if ajax:
        return jsonify(saved=request.form.get("action") == "add", product_id=str(product_id))
    return redirect(url_for('shop.wishlist') if request.form.get('source')=='wishlist' else url_for('shop.detail',product_id=product_id) if request.form.get('source')=='detail' else url_for('shop.index'),303)
