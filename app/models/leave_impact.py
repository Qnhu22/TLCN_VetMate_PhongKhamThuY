"""Durable work queue for approved leave; not an appointment status."""
from app.extensions import db


class LeaveImpact(db.Model):
    __tablename__ = "leaveImpacts"
    __table_args__ = (
        db.UniqueConstraint("leaveID", "appointmentID", name="uqLeaveAppointmentImpact"),
        db.UniqueConstraint("leaveID", "scheduleID", name="uqLeaveScheduleImpact"),
        db.CheckConstraint("status IN ('OPEN','CONTACTING','RESOLVED')"),
        db.CheckConstraint("(\"impactType\" = 'APPOINTMENT' AND \"appointmentID\" IS NOT NULL AND \"scheduleID\" IS NULL) OR "
                           "(\"impactType\" = 'EMERGENCY_LEAD' AND \"scheduleID\" IS NOT NULL AND \"appointmentID\" IS NULL)"),
        db.CheckConstraint("(status = 'RESOLVED' AND \"resolvedAt\" IS NOT NULL) OR (status <> 'RESOLVED' AND \"resolvedAt\" IS NULL)"),
        db.Index("idxLeaveImpactsStatus", "status", "leaveID"),
        {"schema": "clinic"},
    )
    impactID = db.Column(db.BigInteger, primary_key=True)
    leaveID = db.Column(db.BigInteger, db.ForeignKey("clinic.staffLeaves.leaveID", ondelete="RESTRICT"), nullable=False)
    impactType = db.Column(db.String(30), nullable=False)
    appointmentID = db.Column(db.BigInteger, db.ForeignKey("booking.appointments.appointmentID", ondelete="RESTRICT"))
    scheduleID = db.Column(db.BigInteger, db.ForeignKey("clinic.workingSchedules.scheduleID", ondelete="RESTRICT"))
    status = db.Column(db.String(20), nullable=False, server_default="OPEN")
    handledByStaffID = db.Column(db.BigInteger, db.ForeignKey("clinic.clinicStaff.staffID", ondelete="RESTRICT"))
    resolutionNote = db.Column(db.String(500))
    resolvedAt = db.Column(db.DateTime(timezone=True))
    createdAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
