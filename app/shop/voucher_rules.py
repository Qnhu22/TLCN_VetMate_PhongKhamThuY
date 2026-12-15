"""Pure voucher rules. Inputs must come from trusted server-side cart/DB data."""
from decimal import Decimal, ROUND_DOWN

def evaluate(v, items, shipping, payment, fulfillment, now, total_used=0, owner_used=0, first_order=True, collected=True, products=(), categories=()):
    def fail(status): return {'status':status,'discount':0,'allocations':{}}
    if not v['isActive']: return fail('DISABLED')
    if now >= v['validUntil']: return fail('EXPIRED')
    if now < v['validFrom']: return fail('UPCOMING')
    if not collected: return fail('NOT_COLLECTED')
    if owner_used >= v['perOwnerLimit']: return fail('OWNER_LIMIT')
    if total_used >= v['usageLimit']: return fail('SOLD_OUT')
    if v['audience']=='FIRST_ORDER' and not first_order: return fail('AUDIENCE')
    if v['payment'] not in ('ALL',payment): return fail('PAYMENT')
    if v['fulfillment'] not in ('ALL',fulfillment): return fail('FULFILLMENT')
    ship=v['kind'].startswith('SHIPPING_')
    if ship and fulfillment!='DELIVERY': return fail('FULFILLMENT')
    amounts={}
    for item in items:
        pid=item['productID']
        if v['scope']=='PRODUCT' and pid not in products: continue
        if v['scope']=='CATEGORY' and item['categoryID'] not in categories: continue
        amount=Decimal(str(item['unitPrice']))*item['quantity']
        if amount<0: raise ValueError('Negative line amount')
        amounts[pid]=amounts.get(pid,Decimal(0))+amount
    subtotal=sum(amounts.values(),Decimal(0))
    if subtotal<=0: return fail('SCOPE')
    if subtotal<v['minSubtotal']: return fail('MIN_SUBTOTAL')
    base=Decimal(str(shipping)) if ship else subtotal
    if base<=0: return fail('NO_DISCOUNT')
    value=Decimal(str(v['value']))
    raw=base*value/100 if v['kind'].endswith('PERCENT') else value
    discount=int(min(raw,base,Decimal(v['maxDiscount']) if v['maxDiscount'] is not None else base).to_integral_value(rounding=ROUND_DOWN))
    if discount<=0: return fail('NO_DISCOUNT')
    allocations={}
    if not ship:
        exact={p:Decimal(discount)*a/subtotal for p,a in amounts.items()}
        allocations={p:int(a) for p,a in exact.items()}
        for p in sorted(exact,key=lambda p:(-(exact[p]-allocations[p]),p))[:discount-sum(allocations.values())]: allocations[p]+=1
    return {'status':'AVAILABLE','discount':discount,'allocations':allocations}

def collect_status(v, now, collected=False):
    if not v['isActive']: return 'DISABLED'
    if now>=v['validUntil']: return 'EXPIRED'
    if collected: return 'COLLECTED'
    if now<v['collectFrom']: return 'UPCOMING'
    if now>=v['collectUntil']: return 'COLLECTION_CLOSED'
    return 'COLLECTABLE'
