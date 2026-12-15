"""Inventory tables from the report, with the two approved transaction fields."""
from app.extensions import db


class ProductBatch(db.Model):
    __tablename__='productBatches'
    __table_args__=(
        db.CheckConstraint("status IN ('ACTIVE','DELETED','EXPIRED','INACTIVE')"),
        db.CheckConstraint('"purchasePrice">=0 AND "initialQuantity">0'),
        db.CheckConstraint('"expiryDate" IS NULL OR "expiryDate">="manufacturedDate"'),
        {'schema':'inventory'})
    batchID=db.Column(db.BigInteger,primary_key=True)
    productID=db.Column(db.BigInteger,db.ForeignKey('inventory.products.productID',ondelete='RESTRICT'),nullable=False,index=True)
    supplierID=db.Column(db.BigInteger,db.ForeignKey('inventory.suppliers.supplierID',ondelete='RESTRICT'),nullable=False)
    lotNumber=db.Column(db.String(100),nullable=False)
    manufacturedDate=db.Column(db.Date,nullable=False)
    expiryDate=db.Column(db.Date)
    purchasePrice=db.Column(db.Numeric(14,2),nullable=False)
    initialQuantity=db.Column(db.Numeric(12,3),nullable=False)
    receivedAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())
    status=db.Column(db.String(20),nullable=False,server_default='ACTIVE')


# NULL expiry dates need a separate uniqueness rule, including on SQLite tests.
for suffix,condition,columns in (
    ('Dated',ProductBatch.expiryDate.is_not(None),(ProductBatch.expiryDate,)),
    ('Undated',ProductBatch.expiryDate.is_(None),()),
):
    db.Index('uqProductBatch'+suffix,ProductBatch.productID,ProductBatch.supplierID,ProductBatch.lotNumber,
        ProductBatch.manufacturedDate,ProductBatch.purchasePrice,*columns,unique=True,
        postgresql_where=condition,sqlite_where=condition)


class InventoryTransaction(db.Model):
    __tablename__='inventoryTransactions'
    __table_args__=(
        db.CheckConstraint('"quantityChange"<>0'),
        db.CheckConstraint("\"transactionType\" IN ('IMPORT','SALE','PRESCRIPTION','ADJUSTMENT','EXPIRED','RETURN','EXPORT','VACCINATION')"),
        db.CheckConstraint("(\"transactionType\"='PRESCRIPTION') = (\"prescriptionItemID\" IS NOT NULL)"),
        db.CheckConstraint('length(trim("operationKey"))>0 AND length(trim("referenceType"))>0'),
        {'schema':'inventory'})
    transactionID=db.Column(db.BigInteger,primary_key=True)
    batchID=db.Column(db.BigInteger,db.ForeignKey('inventory.productBatches.batchID',ondelete='RESTRICT'),nullable=False,index=True)
    transactionType=db.Column(db.String(30),nullable=False)
    quantityChange=db.Column(db.Numeric(12,3),nullable=False)
    referenceType=db.Column(db.String(50),nullable=False)
    referenceID=db.Column(db.BigInteger)
    reason=db.Column(db.Text)
    performedByStaffID=db.Column(db.BigInteger,db.ForeignKey('clinic.clinicStaff.staffID',ondelete='RESTRICT'),nullable=False)
    createdAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())
    operationKey=db.Column(db.String(64),nullable=False,index=True)
    prescriptionItemID=db.Column(db.BigInteger,db.ForeignKey('medical.prescriptionItems.prescriptionItemID',ondelete='RESTRICT'),index=True)


for suffix,condition,columns in (
    ('Manual',InventoryTransaction.prescriptionItemID.is_(None),()),
    ('Prescription',InventoryTransaction.prescriptionItemID.is_not(None),(InventoryTransaction.prescriptionItemID,)),
):
    db.Index('uqInventoryOperation'+suffix,InventoryTransaction.operationKey,InventoryTransaction.batchID,*columns,
        unique=True,postgresql_where=condition,sqlite_where=condition)