"""Refund allocation from immutable checkout snapshots; never current voucher rules."""
from decimal import Decimal, ROUND_DOWN
from app.extensions import db

def net_value(item, qty):
    q = int(qty)
    if 'paidLine' not in item or not item.get('lineDiscount'):
        return Decimal(str(item['unitPrice'])) * q
    return (Decimal(str(item['paidLine'])) * q / int(item['purchasedQty'])).quantize(Decimal('1'), rounding=ROUND_DOWN)

def refund_lines(order_id, items):
    rows = db.session.execute(db.text('''SELECT i."productID", i.quantity, i."unitPrice", coalesce(a.discount,0) AS discount FROM billing."orderItems" i LEFT JOIN (SELECT "productID", sum(discount) AS discount FROM billing."shopOrderVoucherAllocations" WHERE "orderID"=:id GROUP BY "productID") a USING ("productID") WHERE i."orderID"=:id'''), {'id':order_id}).mappings().all()
    order = db.session.execute(db.text('SELECT "productVoucherDiscount" FROM billing.orders WHERE "orderID"=:id'), {'id':order_id}).scalar_one()
    if sum((r['discount'] for r in rows), Decimal(0)) != (order or 0):
        raise ValueError('Thiếu dữ liệu phân bổ voucher của đơn. Cần đối soát trước khi hoàn tiền.')
    by_id = {r['productID']:r for r in rows}
    result=[]
    for item in items:
        r=by_id[item['productID']]; gross=r['unitPrice']*r['quantity']; discount=r['discount']
        if not 0 <= discount <= gross: raise ValueError('Phân bổ voucher không hợp lệ.')
        result.append(dict(item, purchasedQty=r['quantity'], paidLine=gross-discount, lineDiscount=discount))
    return result

def net_shipping(order):
    return max(Decimal(0), Decimal(str(order.get('shippingFee') or 0))-Decimal(str(order.get('shippingVoucherDiscount') or 0)))
