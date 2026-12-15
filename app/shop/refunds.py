import re
from urllib.parse import urlencode
from app.extensions import db

BANKS = {'970422':'MB Bank','970436':'Vietcombank','970418':'BIDV','970415':'VietinBank','970407':'Techcombank','970423':'TPBank','970432':'VPBank','970416':'ACB','970405':'Agribank','970403':'Sacombank','970437':'HDBank','970448':'OCB','970441':'VIB','970454':'VietCapitalBank','970443':'SHB','970426':'MSB'}

def failed_refund(order):
    return (order['status']=='DELIVERY_FAILED' and order['paymentMethod']=='SEPAY'
            and order['deliveryMethod']=='DELIVERY' and order['paidAt'] is not None
            and order['handedAt'] is not None and order['refundStatus']=='NEED_REFUND'
            and (not order.get('ghnOrderCode') or order.get('ghnStatus') in ('returned','lost','damage','cancel')))


def return_checked(order_id):
    from app.shop.returns import return_rows
    rows = return_rows(order_id)
    return bool(rows) and all(r['inspected_at'] is not None for r in rows)


def refund_ready(order, refund):
    if not refund or order['refundStatus']!='NEED_REFUND':
        return False
    if order['status']=='DELIVERY_FAILED':
        return failed_refund(order) and return_checked(order['orderID']) and refund['amount']==order['paidAmount']
    return order['status']=='CANCELLED' and refund['amount']==order['paidAmount']


def refund_info(order_id):
    row = db.session.execute(db.text('SELECT * FROM billing."orderRefunds" WHERE "orderID"=:id'), {'id':order_id}).mappings().first()
    if not row: return None
    result = dict(row)
    result['bank_name'] = BANKS.get(row['bank'], row['bank'])
    result['qr'] = 'https://img.vietqr.io/image/'+row['bank']+'-'+row['account']+'-compact2.png?'+urlencode({'amount':int(row['amount']), 'addInfo':row['ref'], 'accountName':row['holder']})
    return result

def save_refund(order_id, data, amount):
    bank, account, holder = (str(data.get(k,'')).strip() for k in ('bank','account','holder'))
    if bank not in BANKS or not re.fullmatch(r'[0-9]{6,24}',account) or not 2<=len(holder)<=100 or amount is None or amount<=0:
        raise ValueError('Vui lòng kiểm tra ngân hàng, số tài khoản và tên người nhận hoàn tiền.')
    db.session.execute(db.text('''INSERT INTO billing."orderRefunds" ("orderID",bank,account,holder,amount,ref) VALUES (:id,:bank,:account,:holder,:amount,:ref) ON CONFLICT ("orderID") DO UPDATE SET bank=EXCLUDED.bank,account=EXCLUDED.account,holder=EXCLUDED.holder,amount=EXCLUDED.amount WHERE billing."orderRefunds"."outTxId" IS NULL'''),dict(id=order_id,bank=bank,account=account,holder=holder,amount=amount,ref=f'HOAN VM{order_id}'))

def observe_outgoing(raw, source_account):
    # An outgoing notification alone does not prove the beneficiary account.
    from decimal import Decimal, InvalidOperation
    if not source_account or str(raw.get('accountNumber','')).strip()!=source_account: return {'matched':False}
    refs=re.findall(r'(?<![A-Z0-9])HOAN VM[0-9]+(?![A-Z0-9])',str(raw.get('content','')).upper())
    if len(refs)!=1: return {'matched':False}
    try:
        amount=Decimal(str(raw.get('transferAmount'))); tx=int(raw['id'])
        if not amount.is_finite() or amount<=0: return {'matched':False}
    except (InvalidOperation,ValueError,TypeError,KeyError): return {'matched':False}
    candidate=db.session.execute(db.text('SELECT o.* FROM billing.orders o JOIN billing."orderRefunds" r ON r."orderID"=o."orderID" WHERE r.ref=:ref'), {'ref':refs[0]}).mappings().first()
    if not candidate or not refund_ready(candidate, refund_info(candidate['orderID'])): return {'matched':False}
    row=db.session.execute(db.text('''UPDATE billing."orderRefunds" r SET "outTxId"=:tx,"observedAt"=now(),"bankReference"=NULLIF(:reference,'') FROM billing.orders o WHERE o."orderID"=r."orderID" AND o."refundStatus"='NEED_REFUND' AND r.ref=:ref AND r.amount=:amount AND r."outTxId" IS NULL AND NOT EXISTS (SELECT 1 FROM billing."orderRefunds" x WHERE x."outTxId"=:tx OR (x."bankReference"=:reference AND :reference<>'')) RETURNING r."orderID"'''),dict(tx=tx,reference=str(raw.get('referenceCode') or ''),ref=refs[0],amount=amount)).first()
    if row:
        from app.shop.workflow import notify_order
        notify_order(row[0], 'SHOP_REFUNDED', 'Đã ghi nhận tiền hoàn', 'Vui lòng đối soát giao dịch hoàn tiền.', reception=True)
    return {'matched':bool(row),'review_required':bool(row)}
