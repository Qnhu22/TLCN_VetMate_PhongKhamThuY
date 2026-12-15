"""Catalog mapping matches SQL 21. Suppliers/history use phase-6 DDL."""
from app.extensions import db


class ProductCategory(db.Model):
    __tablename__='productCategories'
    __table_args__=(db.CheckConstraint('length(trim(name)) > 0'),{'schema':'inventory'})
    productCategoryID=db.Column(db.BigInteger,primary_key=True)
    name=db.Column(db.String(150),nullable=False)
    description=db.Column(db.Text)
    isActive=db.Column(db.Boolean,nullable=False,server_default=db.true())


class ProductGroup(db.Model):
    __tablename__ = "productGroups"
    __table_args__ = {"schema": "inventory"}
    productGroupID = db.Column(db.BigInteger, primary_key=True)
    name = db.Column(db.String(200), nullable=False)


class Product(db.Model):
    __tablename__='products'
    __table_args__=(db.CheckConstraint('length(trim("productCode")) > 0'),
        db.CheckConstraint('length(trim(name)) > 0'),db.CheckConstraint('length(trim(unit)) > 0'),
        db.CheckConstraint('"salePrice" >= 0'),db.CheckConstraint('"minimumStock" >= 0'),
        db.CheckConstraint("status IN ('ACTIVE','INACTIVE')"),
        db.CheckConstraint('"onlineSalePolicy" IN (\'NOT_AVAILABLE\',\'DIRECT\',\'CONSULTATION_REQUIRED\',\'PRESCRIPTION_REQUIRED\')',name='ckShopOnlineSalePolicy'),
        db.CheckConstraint('NOT "isShippable" OR "onlineSalePolicy" <> \'NOT_AVAILABLE\'',name='ckShopShippingPolicy'),
        db.Index('idxInventoryProductsCategory','categoryID'),db.Index('idxInventoryProductsStatusName','status','name'),
        {'schema':'inventory'})
    productID=db.Column(db.BigInteger,primary_key=True)
    categoryID=db.Column(db.BigInteger,db.ForeignKey('inventory.productCategories.productCategoryID',ondelete='RESTRICT'),nullable=False)
    productCode=db.Column(db.String(50),nullable=False,unique=True)
    name=db.Column(db.String(200),nullable=False)
    description=db.Column(db.Text)
    unit=db.Column(db.String(50),nullable=False)
    salePrice=db.Column(db.Numeric(14,2),nullable=False)
    minimumStock=db.Column(db.Numeric(12,3),nullable=False,server_default='0')
    isSellable=db.Column(db.Boolean,nullable=False,server_default=db.true())
    status=db.Column(db.String(20),nullable=False,server_default='ACTIVE')
    createdAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())
    updatedAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())
    productGroupID=db.Column(db.BigInteger,db.ForeignKey("inventory.productGroups.productGroupID",ondelete="RESTRICT"))
    variantLabel=db.Column(db.String(200))
    brand=db.Column(db.String(150))
    manufacturer=db.Column(db.String(200))
    countryOfOrigin=db.Column(db.String(100))
    imageUrl=db.Column(db.String(500))
    packageSize=db.Column(db.String(150))
    usageInstructions=db.Column(db.Text)
    storageInstructions=db.Column(db.Text)
    isFeatured=db.Column(db.Boolean,nullable=False,server_default=db.false())
    isPublished=db.Column(db.Boolean,nullable=False,server_default=db.false())
    onlineSalePolicy=db.Column(db.String(30),nullable=False,server_default="NOT_AVAILABLE")
    isShippable=db.Column(db.Boolean,nullable=False,server_default=db.false())


class MedicineProfile(db.Model):
    __tablename__='medicineProfiles'
    __table_args__=(db.CheckConstraint('length(trim("activeIngredient")) > 0'),
        db.CheckConstraint('length(trim(strength)) > 0'),db.CheckConstraint('length(trim("dosageForm")) > 0'),{'schema':'inventory'})
    medicineProfileID=db.Column(db.BigInteger,primary_key=True)
    productID=db.Column(db.BigInteger,db.ForeignKey('inventory.products.productID',ondelete='RESTRICT'),nullable=False,unique=True)
    activeIngredient=db.Column(db.String(255),nullable=False)
    strength=db.Column(db.String(150),nullable=False)
    dosageForm=db.Column(db.String(100),nullable=False)
    requiresPrescription=db.Column(db.Boolean,nullable=False,server_default=db.true())
    indications=db.Column(db.Text)
    contraindications=db.Column(db.Text)
    sideEffects=db.Column(db.Text)
    drugInteractions=db.Column(db.Text)
    precautions=db.Column(db.Text)
    dosageInstructions=db.Column(db.Text)
    administrationRoute=db.Column(db.String(100))
    registrationNumber=db.Column(db.String(100))
    referenceSource=db.Column(db.Text)


class ProductSpecies(db.Model):
    __tablename__='productSpecies'
    __table_args__=(db.Index('idxShopProductSpeciesSpecies','speciesID','productID'),{'schema':'inventory'})
    productID=db.Column(db.BigInteger,db.ForeignKey('inventory.products.productID',ondelete='RESTRICT'),primary_key=True)
    speciesID=db.Column(db.BigInteger,db.ForeignKey('medical.species.speciesID',ondelete='RESTRICT'),primary_key=True)


class Supplier(db.Model):
    __tablename__='suppliers'
    __table_args__=(db.CheckConstraint("status IN ('ACTIVE','INACTIVE')"),
        db.CheckConstraint('length(trim("supplierCode")) > 0 AND length(trim(name)) > 0'),{'schema':'inventory'})
    supplierID=db.Column(db.BigInteger,primary_key=True)
    supplierCode=db.Column(db.String(50),nullable=False,unique=True)
    name=db.Column(db.String(200),nullable=False)
    phone=db.Column(db.String(20))
    email=db.Column(db.String(255))
    address=db.Column(db.String(500))
    taxCode=db.Column(db.String(30))
    contactPerson=db.Column(db.String(150))
    status=db.Column(db.String(20),nullable=False,server_default='ACTIVE')
    note=db.Column(db.Text)
    createdAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())
    updatedAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())


class ProductPriceChange(db.Model):
    __tablename__='productPriceChanges'
    __table_args__=(db.CheckConstraint('"oldPrice" >= 0 AND "newPrice" >= 0'),
        db.CheckConstraint("\"changeType\" IN ('INITIAL','UPDATE','BASELINE')"),
        db.Index('idxProductPriceChangesProductTime','productID','changedAt'),{'schema':'inventory'})
    priceChangeID=db.Column(db.BigInteger,primary_key=True)
    productID=db.Column(db.BigInteger,db.ForeignKey('inventory.products.productID',ondelete='RESTRICT'),nullable=False)
    oldPrice=db.Column(db.Numeric(14,2))
    oldUnit=db.Column(db.String(50))
    newPrice=db.Column(db.Numeric(14,2),nullable=False)
    unit=db.Column(db.String(50),nullable=False)
    changeType=db.Column(db.String(20),nullable=False)
    changedAt=db.Column(db.DateTime(timezone=True),nullable=False,server_default=db.func.now())
    changedByStaffID=db.Column(db.BigInteger,db.ForeignKey('clinic.clinicStaff.staffID',ondelete='RESTRICT'))
    reason=db.Column(db.String(500),nullable=False)
