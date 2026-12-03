"""One shared business event stream; schema changes are applied manually."""
from sqlalchemy.dialects.postgresql import JSONB

from app.extensions import db


class AuditEvent(db.Model):
    __tablename__ = "events"
    __table_args__ = (
        db.CheckConstraint("length(trim(action)) > 0", name="ckAuditAction"),
        db.CheckConstraint('length(trim("entityType")) > 0', name="ckAuditEntityType"),
        db.CheckConstraint('"entityID" > 0', name="ckAuditEntityID"),
        db.CheckConstraint('length(trim("actorRoleCode")) > 0', name="ckAuditActorRole"),
        db.CheckConstraint('length(trim(module)) > 0', name="ckAuditModule"),
        db.Index("idxAuditEventsEntity", "entityType", "entityID", "createdAt"),
        db.Index("idxAuditEventsModuleTime", "module", "createdAt", "eventID"),
        db.Index("idxAuditEventsActorTime", "actorUserID", "createdAt", "eventID"),
        {"schema": "audit"},
    )
    eventID = db.Column(db.BigInteger, primary_key=True)
    actorUserID = db.Column(db.BigInteger, db.ForeignKey("auth.users.userID", ondelete="RESTRICT"), nullable=False)
    # Owners/admins need not have an employee profile.
    actorStaffID = db.Column(db.BigInteger, db.ForeignKey("clinic.clinicStaff.staffID", ondelete="RESTRICT"))
    actorRoleCode = db.Column(db.String(50), nullable=False)
    module = db.Column(db.String(30), nullable=False)
    action = db.Column(db.String(50), nullable=False)
    entityType = db.Column(db.String(50), nullable=False)
    entityID = db.Column(db.BigInteger, nullable=False)
    beforeData = db.Column(db.JSON().with_variant(JSONB(), "postgresql"))
    afterData = db.Column(db.JSON().with_variant(JSONB(), "postgresql"))
    reason = db.Column(db.String(500))
    createdAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
