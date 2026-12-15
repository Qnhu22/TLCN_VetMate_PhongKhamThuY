"""Shared single-parcel estimate. All dimensions in cm, mass in grams."""
from app.extensions import db
import json
from itertools import permutations
KEYS = ('weightGram','lengthCm','widthCm','heightCm')

def product_spec(pid):
    row=db.session.execute(db.text('SELECT "weightGram","lengthCm","widthCm","heightCm" FROM inventory.products WHERE "productID"=:id'),dict(id=int(pid))).mappings().first()
    return dict(row) if row and all(row[k] is not None for k in KEYS) else None

def spec(item):
    s=item.get('shippingSpec')
    if s is None:
        s=product_spec(item.get('productID',item.get('id')))
    if not s or any(type(s.get(k)) is not int or s[k]<=0 for k in KEYS):
        raise ValueError('Sản phẩm chưa có thông số vận chuyển: '+str(item.get('productName',item.get('name',''))))
    return s

def validate(p):
    if any(type(p.get(k)) is not int or p[k]<=0 for k in ('weight','length','width','height')) or p['weight']>20000 or max(p[k] for k in ('length','width','height'))>100 or p['length']*p['width']*p['height']>100000:
        raise ValueError('Kiện vượt giới hạn kiểm thử một kiện (20 kg, cạnh 100 cm, quy đổi 20 kg).')
    return p

def quantity(i):
    return int(i['approvedQuantity'] if i.get('approvedQuantity') is not None else i['quantity'])

def parcel(items):
    # Pack each SKU into a rectangular grid, then combine SKU blocks.
    # All candidates describe a feasible axis-aligned arrangement.
    blocks=[]; w=0
    for i in items:
        q=quantity(i)
        if q<=0: continue
        s=spec(i); w+=q*s['weightGram']
        if w>20000 or q>20000: raise ValueError('Kiện vượt giới hạn kiểm thử một kiện.')
        dims=(s['lengthCm'],s['widthCm'],s['heightCm'])
        candidates=set()
        for a,b,c in set(permutations(dims)):
            for x in range(1,min(q,100//a)+1):
                for y in range(1,min((q+x-1)//x,100//b)+1):
                    z=(q+x*y-1)//(x*y)
                    if z*c<=100: candidates.add(tuple(sorted((x*a,y*b,z*c),reverse=True)))
        if not candidates: raise ValueError('Kiện vượt giới hạn kích thước.')
        blocks.append(sorted(candidates,key=lambda d:(d[0]*d[1]*d[2],max(d),d))[:24])
    if not blocks: raise ValueError('Không có hàng vận chuyển.')
    def rank(d):
        a,b,c=(max(10,x+2) for x in d)
        return (a*b*c,max(a,b,c),a+b+c,d)
    states=[(0,0,0)]
    for block in blocks:
        merged=set()
        for old in states:
            for new in block:
                for a,b,c in set(permutations(new)):
                    d=tuple(sorted((max(old[0],a),max(old[1],b),old[2]+c),reverse=True))
                    if max(d)<=98: merged.add(d)
        if not merged: raise ValueError('Kiện vượt giới hạn kích thước.')
        states=sorted(merged,key=rank)[:32]
    for d in states:
        l,b,h=(max(10,x+2) for x in d)
        l=max(15,l)
        volume=l*b*h
        tare=50 if volume<=3000 else 100 if volume<=15000 else 200
        try: return validate(dict(weight=w+tare,length=l,width=b,height=h))
        except ValueError: continue
    raise ValueError('Kiện vượt giới hạn kiểm thử một kiện.')

def order_parcel(order,items):
    return validate(order.get('shippingParcel') or parcel(items))

def override(form,p):
    if form.get('parcel_confirm')!='yes': raise ValueError('Cần xác nhận thông số kiện hàng.')
    try: return validate({k:int(form.get('parcel_'+k,p[k])) for k in ('weight','length','width','height')})
    except (TypeError,ValueError) as e: raise ValueError('Thông số kiện hàng không hợp lệ.') from e

def display_parcel(order,items):
    try: return order_parcel(order,items)
    except ValueError: return None
