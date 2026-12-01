from app.extensions import db


class StaffLeaveDay(db.Model):
    __tablename__ = "staffLeaveDays"
    __table_args__ = (
        db.UniqueConstraint("leaveID", "workDate", name="uqStaffLeaveDay"),
        db.CheckConstraint('"endAt" > "startAt"'),
        db.Index("idxStaffLeaveDaysRange", "startAt", "endAt"),
        {"schema": "clinic"},
    )
    leaveDayID = db.Column(db.BigInteger, primary_key=True)
    leaveID = db.Column(db.BigInteger, db.ForeignKey("clinic.staffLeaves.leaveID", ondelete="RESTRICT"), nullable=False)
    scheduleID = db.Column(db.BigInteger, db.ForeignKey("clinic.workingSchedules.scheduleID", ondelete="RESTRICT"))
    workDate = db.Column(db.Date, nullable=False)
    startAt = db.Column(db.DateTime(timezone=True), nullable=False)
    endAt = db.Column(db.DateTime(timezone=True), nullable=False)
    morningStartTime = db.Column(db.Time)
    morningEndTime = db.Column(db.Time)
    afternoonStartTime = db.Column(db.Time)
    afternoonEndTime = db.Column(db.Time)


class LeaveCoverage(db.Model):
    __tablename__ = "leaveCoveragePlans"
    __table_args__ = (
        db.UniqueConstraint("leaveDayID", "requirementKey", name="uqLeaveCoverageRequirement"),
        {"schema": "clinic"},
    )
    coverageID = db.Column(db.BigInteger, primary_key=True)
    leaveDayID = db.Column(db.BigInteger, db.ForeignKey("clinic.staffLeaveDays.leaveDayID", ondelete="RESTRICT"), nullable=False)
    requirementKey = db.Column(db.String(50), nullable=False)
    serviceID = db.Column(db.BigInteger, db.ForeignKey("clinic.services.serviceID", ondelete="RESTRICT"))
    veterinarianID = db.Column(db.BigInteger, db.ForeignKey("clinic.veterinarians.veterinarianID", ondelete="RESTRICT"), nullable=False)
    recordedByStaffID = db.Column(db.BigInteger, db.ForeignKey("clinic.clinicStaff.staffID", ondelete="RESTRICT"), nullable=False)
    recordedAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
