"""Guest cart preview and owner cart mutations. No reservation or checkout."""
from app.auth.decorators import permission_required, permission_if_authenticated
import hmac
from decimal import Decimal
from uuid import UUID
from flask import request, jsonify, render_template, abort, url_for, session, redirect
from flask_login import current_user
from sqlalchemy.dialects.postgresql import insert
from app.extensions import db
from app.models.cart import Cart, CartItem
from app.models.owner_profile import OwnerProfile
from app.models.inventory import Product
from app.auth.csrf import get_activation_csrf_token
from app.shop import shop_bp
from app.shop.catalog import base_query, present, positive_id
from app.shop.routes import image_url, money


def owner():
    if not current_user.is_authenticated:
        return None
    if current_user.status != 'ACTIVE' or not current_user.has_role('PET_OWNER'):
        abort(403)
    profile = OwnerProfile.query.filter_by(userID=current_user.userID).first()
    if not profile:
        abort(403)
    return profile.ownerID


def quantities(raw):
    if not isinstance(raw, dict) or len(raw) > 100:
        raise ValueError('Giỏ hàng tối đa 100 loại sản phẩm.')
    result = {}
    for key, qty in raw.items():
        pid = positive_id(key)
        if type(qty) is not int or not 1 <= qty <= 999:
            raise ValueError('Số lượng phải từ 1 đến 999.')
        result[pid] = qty
    return result


def snapshot(items):
    rows = {r[0].productID: present(r) for r in db.session.execute(base_query().where(Product.productID.in_(items))).all()}
    output = []
    total = Decimal(0)
    for pid, qty in items.items():
        item = rows.get(pid)
        if item is None:
            output.append(dict(id=str(pid), quantity=qty, name='Sản phẩm không còn bán', issue='Vui lòng xóa sản phẩm này.', price='', subtotal='', image=url_for('static',filename='images/shop-placeholder.svg'), url=None))
            continue
        p = item['product']
        issue = ''
        if item['effective_policy'] != 'DIRECT' or item['medicine'] is not None:
            issue = 'Sản phẩm không được mua trực tiếp.'
        elif item['available_stock'] < qty:
            issue = 'Số lượng vượt tồn kho hiện tại.'
        subtotal = p.salePrice * qty
        total += subtotal
        output.append(dict(id=str(pid), quantity=qty, name=p.name, variant=p.variantLabel, stock=min(999, int(item['available_stock'])), shippable=bool(item['shipping_eligible']), price=money(p.salePrice), subtotal=money(subtotal), subtotal_minor=str(int(subtotal * 100)), image=image_url(p), url=url_for('shop.detail',product_id=pid), issue=issue))
    return dict(items=output, count=sum(items.values()), total=money(total), valid=bool(output) and not any(r['issue'] for r in output))


def locked_cart(oid):
    db.session.execute(insert(Cart).values(ownerID=oid).on_conflict_do_nothing(index_elements=[Cart.ownerID]))
    return Cart.query.filter_by(ownerID=oid).with_for_update().one()


def read_items(cart):
    return {r.productID:r.quantity for r in CartItem.query.filter_by(cartID=cart.cartID).all()} if cart else {}


@shop_bp.get('/cart')
def cart_page():
    return render_template('shop/cart.html')


@shop_bp.get('/checkout')
@permission_if_authenticated("OWNER_SHOP_CART_MANAGE")
def checkout():
    if not current_user.is_authenticated:
        return redirect(url_for('auth.login', shop_cart=1))
    owner()
    return render_template('shop/checkout.html')


@shop_bp.post('/cart/api')
@permission_if_authenticated("OWNER_SHOP_CART_MANAGE")
def cart_api():
    oid = owner()
    expected = session.get('activation_csrf_token','')
    if not expected or not hmac.compare_digest(expected, request.headers.get('X-CSRF-Token','')):
        abort(400)
    data = request.get_json(silent=True)
    if not isinstance(data,dict): abort(400)
    try:
        action = data.get('action')
        if action not in ('view','add','set','merge'): raise ValueError('Thao tác không hợp lệ.')
        cart = locked_cart(oid) if oid is not None else None
        items = read_items(cart) if cart else quantities(data.get('items',{}))
        merged = False
        if action == 'merge':
            if not cart: raise ValueError('Cần đăng nhập.')
            token = str(UUID(str(data.get('token'))))
            # Durable receipt in same transaction as cart changes.
            receipt = db.session.execute(db.text('INSERT INTO billing."cartMergeReceipts" ("mergeID", "ownerID") VALUES (:token,:oid) ON CONFLICT DO NOTHING RETURNING "ownerID"'),dict(token=token,oid=oid)).scalar()
            if receipt is not None:
                for pid,qty in quantities(data.get('items',{})).items():
                    items[pid] = items.get(pid,0)+qty
                merged = True
            else:
                previous = db.session.execute(db.text('SELECT "ownerID" FROM billing."cartMergeReceipts" WHERE "mergeID"=:token'),dict(token=token)).scalar()
                if previous != oid: raise ValueError('Giỏ tạm đã được nhập vào tài khoản khác.')
        elif action in ('add','set'):
            pid = positive_id(data.get('id'))
            qty = data.get('quantity')
            if type(qty) is not int or not 0 <= qty <= 999 or (action=='add' and qty==0): raise ValueError('Số lượng không hợp lệ.')
            old = items.get(pid,0)
            new = old+qty if action=='add' else qty
            if new > old:
                check = snapshot({pid:new})['items'][0]
                if check['issue']: raise ValueError(check['issue'])
            if new: items[pid]=new
            else: items.pop(pid,None)
        quantities(items)
        if cart and (action in ('add','set') or merged):
            for pid in items:
                if db.session.get(Product,pid) is None: raise ValueError('Sản phẩm đã bị xóa; vui lòng bỏ khỏi giỏ tạm.')
            existing = {r.productID: r for r in CartItem.query.filter_by(cartID=cart.cartID).all()}
            for pid, row in existing.items():
                if pid not in items:
                    db.session.delete(row)
                elif row.quantity != items[pid]:
                    row.quantity = items[pid]
                    row.updatedAt = db.func.now()
            for pid, qty in items.items():
                if pid not in existing:
                    db.session.add(CartItem(cartID=cart.cartID, productID=pid, quantity=qty))
        result = snapshot(items)
        db.session.commit()
        response = jsonify(result)
        response.headers['Cache-Control']='no-store'
        return response
    except (ValueError, TypeError) as exc:
        db.session.rollback()
        return jsonify(error=str(exc)),400

@shop_bp.app_context_processor
def cart_context():
    return dict(shop_cart_csrf=get_activation_csrf_token)
