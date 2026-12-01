from app.extensions import db


class ServicePrice(db.Model):
    __tablename__ = "servicePrices"
    __table_args__ = (
        db.CheckConstraint("price >= 0"),
        db.CheckConstraint('"effectiveTo" IS NULL OR "effectiveTo" > "effectiveFrom"'),
        db.Index("uqServicePriceStart", "serviceID", "effectiveFrom", unique=True,
                 postgresql_where=db.text('NOT "isCancelled"'), sqlite_where=db.text('"isCancelled" = 0')),
        {"schema": "clinic"},
    )
    servicePriceID = db.Column(db.BigInteger, primary_key=True)
    serviceID = db.Column(db.BigInteger, db.ForeignKey("clinic.services.serviceID", ondelete="RESTRICT"), nullable=False)
    price = db.Column(db.Numeric(14, 2), nullable=False)
    effectiveFrom = db.Column(db.DateTime(timezone=True), nullable=False)
    effectiveTo = db.Column(db.DateTime(timezone=True))
    isCancelled = db.Column(db.Boolean, nullable=False, server_default=db.false())
    createdByStaffID = db.Column(db.BigInteger, db.ForeignKey("clinic.clinicStaff.staffID", ondelete="RESTRICT"))
    createdAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
    reason = db.Column(db.String(500), nullable=False)


class PerformedService(db.Model):
    __tablename__ = "performedServices"
    __table_args__ = (
        db.UniqueConstraint("sourceType", "sourceID", name="uqPerformedSource"),
        db.Index("idxPerformedServicesVisit", "visitID"),
        db.Index("idxPerformedServicesPrice", "servicePriceID"),
        db.CheckConstraint('"sourceType" IN (\'PRIMARY\', \'DIAGNOSTIC\')'),
        db.CheckConstraint('"unitPriceSnapshot" >= 0 AND quantity > 0'),
        db.CheckConstraint('("sourceType" = \'PRIMARY\' AND "diagnosticOrderID" IS NULL AND "sourceID" = "visitID") OR '
                           '("sourceType" = \'DIAGNOSTIC\' AND "diagnosticOrderID" IS NOT NULL AND "sourceID" = "diagnosticOrderID")'),
        {"schema": "medical"},
    )
    performedServiceID = db.Column(db.BigInteger, primary_key=True)
    visitID = db.Column(db.BigInteger, db.ForeignKey("medical.medicalVisits.visitID", ondelete="RESTRICT"), nullable=False)
    serviceID = db.Column(db.BigInteger, db.ForeignKey("clinic.services.serviceID", ondelete="RESTRICT"), nullable=False)
    diagnosticOrderID = db.Column(db.BigInteger, db.ForeignKey("medical.diagnosticOrders.diagnosticOrderID", ondelete="RESTRICT"), unique=True)
    sourceType = db.Column(db.String(20), nullable=False)
    sourceID = db.Column(db.BigInteger, nullable=False)
    performedAt = db.Column(db.DateTime(timezone=True), nullable=False)
    servicePriceID = db.Column(db.BigInteger, db.ForeignKey("clinic.servicePrices.servicePriceID", ondelete="RESTRICT"), nullable=False)
    unitPriceSnapshot = db.Column(db.Numeric(14, 2), nullable=False)
    quantity = db.Column(db.Integer, nullable=False, server_default="1")
    performedByStaffID = db.Column(db.BigInteger, db.ForeignKey("clinic.clinicStaff.staffID", ondelete="RESTRICT"), nullable=False)
