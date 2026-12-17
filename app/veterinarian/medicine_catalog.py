"""Read-only SQL-21 catalog; manager product/category writers share row locks.

Contract: inventory.products(productID, productCode, name, unit, status),
inventory.medicineProfiles(productID). No inventory tables are created here.
"""
from sqlalchemy import inspect
from app.models.inventory import MedicineProfile
from app.inventory import stock

from app.extensions import db

products = db.table("products", db.column("productID"), db.column("productCode"),
                    db.column("name"), db.column("unit"), db.column("status"), db.column("categoryID"), schema="inventory")
profiles = db.table("medicineProfiles", db.column("productID"), schema="inventory")
categories = db.table('productCategories',db.column('productCategoryID'),db.column('isActive'),schema='inventory')


def inventory_catalog_ready():
    inspector = inspect(db.session.connection())
    for name, needed in (("products", {"productID","productCode","name","unit","status","categoryID"}),
                         ("medicineProfiles", {"medicineProfileID","productID","activeIngredient","strength","dosageForm","requiresPrescription"}),
                         ("productCategories",{'productCategoryID','isActive'})):
        if not inspector.has_table(name, schema="inventory"):
            return False
        if not needed <= {column["name"] for column in inspector.get_columns(name, schema="inventory")}:
            return False
    return True


def inventory_fk_ready():
    inspector = inspect(db.session.connection())
    if not inspector.has_table("prescriptionItems", schema="medical"):
        return False
    return any(fk.get("constrained_columns") == ["productID"]
        and fk.get("referred_schema") == "inventory" and fk.get("referred_table") == "products"
        and fk.get("referred_columns") == ["productID"]
        for fk in inspector.get_foreign_keys("prescriptionItems", schema="medical"))


def catalog_query(active=True):
    query = db.select(products).where(db.exists(db.select(1).select_from(profiles)
        .where(profiles.c.productID == products.c.productID)))
    inspector=inspect(db.session.connection())
    if active and inspector.has_table('vaccines',schema='medical') and 'stockProductID' in {
            c['name'] for c in inspector.get_columns('vaccines',schema='medical')}:
        vaccines=db.table('vaccines',db.column('stockProductID'),schema='medical')
        query=query.where(~db.exists(db.select(1).select_from(vaccines).where(
            vaccines.c.stockProductID==products.c.productID)))
    return query.where(products.c.status == "ACTIVE",db.exists(db.select(1).select_from(categories).where(
        categories.c.productCategoryID==products.c.categoryID,categories.c.isActive.is_(True)))) if active else query


def medicine_options(keyword="", selected_ids=(), limit=100):
    query = catalog_query()
    if keyword:
        query = query.where(db.or_(products.c.name.ilike(f"%{keyword}%"), products.c.productCode.ilike(f"%{keyword}%"), db.exists(db.select(1).where(MedicineProfile.productID == products.c.productID, MedicineProfile.activeIngredient.ilike(f"%{keyword}%")))))
    rows = list(db.session.execute(query.order_by(products.c.name,products.c.productID).limit(limit)).mappings())
    if selected_ids:
        rows.extend(db.session.execute(catalog_query().where(products.c.productID.in_(selected_ids))).mappings())
    return list({row["productID"]:row for row in rows}.values())


def product_labels(ids):
    if not ids:
        return {}
    return {row["productID"]:row for row in db.session.execute(db.select(products)
        .where(products.c.productID.in_(ids))).mappings()}


def lock_medicines(ids):
    rows = list(db.session.execute(catalog_query().where(products.c.productID.in_(ids))
        .order_by(products.c.productID).with_for_update(of=products)).mappings())
    # Lock profiles too. The inventory owner must coordinate product/profile writes.
    profile_ids = set(db.session.scalars(db.select(profiles.c.productID)
        .where(profiles.c.productID.in_(ids))
        .order_by(profiles.c.productID).with_for_update()))
    # A profile may have disappeared while the product query waited for a lock.
    # Recheck with a fresh statement after waiting for product/profile locks.
    current=set(db.session.scalars(catalog_query().with_only_columns(products.c.productID).where(products.c.productID.in_(ids))))
    return {row["productID"] for row in rows} & profile_ids & current


def medicine_context(ids, species_id):
    """Read-only snapshot; no reservation or dispensing on prescription entry."""
    if not ids:
        return {}
    inspector = inspect(db.session.connection())
    def columns(table, schema, required):
        return inspector.has_table(table, schema=schema) and set(required) <= {c['name'] for c in inspector.get_columns(table, schema=schema)}
    fields = ('activeIngredient','strength','dosageForm','indications','contraindications','sideEffects','drugInteractions','precautions','dosageInstructions','administrationRoute','referenceSource','requiresPrescription')
    present = {c['name'] for c in inspector.get_columns('medicineProfiles', schema='inventory')}
    selected = [getattr(MedicineProfile, f) for f in fields if f in present]
    result = {str(i): {'available': None, 'on_hand': None, 'reserved': None, 'lots': [], 'species': [], 'species_match': None} for i in ids}
    for row in db.session.execute(db.select(MedicineProfile.productID, *selected).where(MedicineProfile.productID.in_(ids))).mappings():
        result[str(row['productID'])].update({f: row[f] for f in fields if f in row})
    if columns('productSpecies','inventory',('productID','speciesID')):
        from app.models import Species
        from app.models.inventory import ProductSpecies
        for pid, sid, name in db.session.execute(db.select(ProductSpecies.productID, ProductSpecies.speciesID, Species.name).join(Species, Species.speciesID == ProductSpecies.speciesID).where(ProductSpecies.productID.in_(ids))):
            info = result[str(pid)]
            info['species'].append(name)
            if species_id is not None:
                info['species_match'] = bool(info['species_match'] or sid == species_id)
    if stock.ready() and columns('orderStockReservations','billing',('batchID','quantity','status')):
        for info in result.values():
            info.update(available='0', on_hand='0', reserved='0')
        rows = db.session.execute(db.text("""
            SELECT b."productID", b."lotNumber", b."expiryDate", coalesce(t.qty,0), coalesce(r.qty,0), greatest(0,coalesce(t.qty,0)-coalesce(r.qty,0))
            FROM inventory."productBatches" b
            LEFT JOIN (SELECT "batchID",sum("quantityChange") qty FROM inventory."inventoryTransactions" GROUP BY "batchID") t USING ("batchID")
            LEFT JOIN (SELECT "batchID",sum(quantity) qty FROM billing."orderStockReservations" WHERE status='RESERVED' GROUP BY "batchID") r USING ("batchID")
            WHERE b."productID" = ANY(:ids) AND b.status='ACTIVE'
              AND (b."expiryDate" IS NULL OR b."expiryDate" >= :today)
            ORDER BY b."expiryDate" NULLS LAST, b."batchID"
        """), {'ids':list(ids), 'today':stock.today()}).all()
        from decimal import Decimal
        for pid, lot, expiry, on_hand, reserved, qty in rows:
            info = result[str(pid)]
            for key, value in [('available', qty), ('on_hand', on_hand), ('reserved', reserved)]:
                info[key] = format(Decimal(info[key]) + value, 'f')
            info['lots'].append(dict(lot=lot, expiry=expiry.isoformat() if expiry else None, available=format(qty,'f')))
    return result
