"""Read-only checkout voucher eligibility and discount simulation."""
from decimal import Decimal
from app.extensions import db
from app.shop.vouchers import cards
from app.shop.voucher_rules import evaluate

LABELS = {'FEE_PENDING':'Cần tính phí GHN trước','AVAILABLE':'Có thể sử dụng','DISABLED':'Đã ngừng áp dụng','EXPIRED':'Đã hết hạn','UPCOMING':'Chưa đến ngày sử dụng','OWNER_LIMIT':'Đã hết lượt của bạn','SOLD_OUT':'Đã hết lượt','AUDIENCE':'Chỉ dành cho đơn đầu tiên','PAYMENT':'Không phù hợp phương thức thanh toán','FULFILLMENT':'Không phù hợp hình thức nhận hàng','SCOPE':'Không có sản phẩm phù hợp','MIN_SUBTOTAL':'Chưa đủ giá trị hàng tối thiểu','NO_DISCOUNT':'Không có khoản giảm phù hợp'}

def checkout_vouchers(oid, items, fee, payment, method):
    def query(statement, **params):
        return db.session.execute(db.text(statement), params)
    categories = dict(query('SELECT "productID", "categoryID" FROM inventory.products WHERE "productID" = ANY(:ids)', ids=[int(i['id']) for i in items]).all())
    lines = [dict(productID=int(i['id']), categoryID=categories.get(int(i['id'])), quantity=i['quantity'], unitPrice=Decimal(i['subtotal_minor'])/100/i['quantity']) for i in items]
    first = not query('SELECT 1 FROM billing.orders WHERE "ownerID"=:oid AND status<>\'CANCELLED\' LIMIT 1', oid=oid).first()
    output = []
    for v in cards(oid, True):
        vid = v['voucherID']
        products = query('SELECT "productID" FROM billing."shopVoucherProducts" WHERE "voucherID"=:vid', vid=vid).scalars().all()
        cats = query('SELECT "categoryID" FROM billing."shopVoucherCategories" WHERE "voucherID"=:vid', vid=vid).scalars().all()
        result = evaluate(v, lines, fee if fee is not None else 0, payment, method, v['at'], total_used=v['taken'], owner_used=v['used']+v['held'], first_order=first, products=products, categories=cats)
        if fee is None and v['kind'].startswith('SHIPPING_') and result['status']=='NO_DISCOUNT':
            result['status']='FEE_PENDING'
        output.append(dict(id=str(vid), code=v['code'], name=v['name'], bucket='SHIPPING' if v['kind'].startswith('SHIPPING_') else 'PRODUCT', status=result['status'], reason=LABELS.get(result['status'],result['status']), discount=result['discount'], allocations=result['allocations'], payment=v['payment'], minimum=int(v['minSubtotal']), expiry=v['validUntil'].strftime('%d/%m/%Y')))
    return output
