from datetime import timedelta
from decimal import Decimal
from app.extensions import db
from app.inventory import stock
from app.models import Product, ProductCategory, ProductBatch


def snapshot():
    # One statement keeps ledger and reservations on the same database snapshot.
    rows = db.session.execute(db.text('''
        SELECT b."batchID", b."productID", b.status, b."expiryDate",
          coalesce(t.qty,0) AS book, coalesce(r.qty,0) AS held
        FROM inventory."productBatches" b
        LEFT JOIN (SELECT "batchID",sum("quantityChange") qty FROM inventory."inventoryTransactions" GROUP BY "batchID") t USING ("batchID")
        LEFT JOIN (SELECT "batchID",sum(quantity) qty FROM billing."orderStockReservations" WHERE status='RESERVED' GROUP BY "batchID") r USING ("batchID")
    ''')).mappings().all()
    products = db.session.execute(db.select(Product, ProductCategory.isActive).join(ProductCategory, ProductCategory.productCategoryID == Product.categoryID).order_by(Product.name)).all()
    today = stock.today()
    totals = {p.productID: dict(product=p, book=Decimal(0), held=Decimal(0), usable=Decimal(0), available=Decimal(0), active=p.status=='ACTIVE' and active) for p,active in products}
    batches = {}; expired=[]; soon=[]
    for b in rows:
        t=totals[b['productID']]; book=b['book']; held=b['held']; valid=b['status']=='ACTIVE' and (b['expiryDate'] is None or b['expiryDate']>=today)
        available=max(Decimal(0),book-held) if valid and t['active'] else Decimal(0)
        t['book']+=book; t['held']+=held; t['usable']+=book if valid and t['active'] else 0; t['available']+=available
        batches[b['batchID']]=dict(held=held,available=available)
        if book>0 and b['expiryDate'] is not None:
            if b['expiryDate']<today: expired.append(b['batchID'])
            elif b['expiryDate']<=today+timedelta(days=30): soon.append(b['batchID'])
    for t in totals.values():
        t['state']='inactive' if not t['active'] else 'empty' if t['available']<=0 else 'low' if t['product'].minimumStock>0 and t['available']<=t['product'].minimumStock else 'ok'
    return dict(totals=list(totals.values()), batches=batches, expired=expired, soon=soon, low=sum(t['state']=='low' for t in totals.values()), empty=sum(t['state']=='empty' for t in totals.values()))
