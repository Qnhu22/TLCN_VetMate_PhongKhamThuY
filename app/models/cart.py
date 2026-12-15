from app.extensions import db

class Cart(db.Model):
    __tablename__ = 'carts'
    __table_args__ = {'schema': 'billing'}
    cartID = db.Column(db.BigInteger, primary_key=True)
    ownerID = db.Column(db.BigInteger, db.ForeignKey('medical.ownerProfiles.ownerID'), unique=True, nullable=False)
    createdAt = db.Column(db.DateTime(timezone=True), server_default=db.func.now(), nullable=False)

class CartItem(db.Model):
    __tablename__ = 'cartItems'
    __table_args__ = {'schema': 'billing'}
    cartID = db.Column(db.BigInteger, db.ForeignKey('billing.carts.cartID'), primary_key=True)
    productID = db.Column(db.BigInteger, db.ForeignKey('inventory.products.productID'), primary_key=True)
    quantity = db.Column(db.Integer, nullable=False)
    createdAt = db.Column(db.DateTime(timezone=True), server_default=db.func.now(), nullable=False)
    updatedAt = db.Column(db.DateTime(timezone=True), server_default=db.func.now(), nullable=False)
