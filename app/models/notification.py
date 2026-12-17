from app.extensions import db


class Notification(db.Model):
    __tablename__ = 'notifications'
    __table_args__ = (
        db.CheckConstraint('("isRead" AND "readAt" IS NOT NULL AND "readAt" >= "createdAt") OR (NOT "isRead" AND "readAt" IS NULL)', name='ckNotificationsRead'),
        db.CheckConstraint('("referenceType" IS NULL) = ("referenceID" IS NULL)', name='ckNotificationsReference'),
        db.Index('idxNotificationsUserRead', 'userID', 'isRead', 'createdAt'),
        db.Index('idxNotificationsReference', 'referenceType', 'referenceID'),
        {"schema": 'notification'},
    )

    notificationID = db.Column(db.BigInteger, db.Identity(), primary_key=True)
    userID = db.Column(db.BigInteger, db.ForeignKey('auth.users.userID', ondelete="RESTRICT"), nullable=False)
    type = db.Column(db.String(50), nullable=False)
    title = db.Column(db.String(200), nullable=False)
    content = db.Column(db.Text, nullable=False)
    emailDelivery = db.Column(db.JSON)
    referenceType = db.Column(db.String(50), nullable=True)
    referenceID = db.Column(db.BigInteger, nullable=True)
    isRead = db.Column(db.Boolean, nullable=False, server_default=db.false())
    readAt = db.Column(db.DateTime(timezone=True), nullable=True)
    createdAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
