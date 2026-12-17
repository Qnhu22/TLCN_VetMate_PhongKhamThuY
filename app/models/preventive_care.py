"""Mappings for database/schema/011_vaccinations_followups.sql."""
from app.extensions import db


class Vaccine(db.Model):
    __tablename__ = "vaccines"
    __table_args__ = (
        db.CheckConstraint('length(trim("name")) > 0'),
        db.CheckConstraint('length(trim("targetDisease")) > 0'),
        db.CheckConstraint('"recommendedIntervalDays" > 0'),
        {"schema": "medical"},
    )
    vaccineID = db.Column(db.BigInteger, primary_key=True)
    stockProductID = db.Column(db.BigInteger, db.ForeignKey("inventory.products.productID", ondelete="RESTRICT"))
    name = db.Column(db.String(200), nullable=False)
    manufacturer = db.Column(db.String(200))
    targetDisease = db.Column(db.Text, nullable=False)
    recommendedIntervalDays = db.Column(db.Integer)
    isActive = db.Column(db.Boolean, nullable=False, server_default=db.true())
    speciesID = db.Column(db.BigInteger, db.ForeignKey("medical.species.speciesID", ondelete="RESTRICT"))
    primaryDoseCount = db.Column(db.Integer, nullable=False, default=1, server_default="1")
    primaryIntervals = db.Column(db.JSON, nullable=False, default=list, server_default="[]")
    boosterIntervalDays = db.Column(db.Integer)


class VaccinationCourse(db.Model):
    __tablename__ = "vaccinationCourses"
    __table_args__ = ({"schema": "medical"},)
    courseID = db.Column(db.BigInteger, db.Identity(), primary_key=True)
    petID = db.Column(db.BigInteger, db.ForeignKey("medical.pets.petID", ondelete="RESTRICT"), nullable=False)
    vaccineID = db.Column(db.BigInteger, db.ForeignKey("medical.vaccines.vaccineID", ondelete="RESTRICT"), nullable=False)
    planSnapshot = db.Column(db.JSON, nullable=False)
    createdByVeterinarianID = db.Column(db.BigInteger, db.ForeignKey("clinic.veterinarians.veterinarianID", ondelete="RESTRICT"), nullable=False)
    createdAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
    note = db.Column(db.String(500))


class VaccinationRecord(db.Model):
    __tablename__ = "vaccinationRecords"
    __table_args__ = (
        db.CheckConstraint('length(trim("dose")) > 0'),
        db.CheckConstraint('"nextDueDate" IS NULL OR "nextDueDate" > "vaccinationDate"', name="ckVaccinationNextDate"),
        db.Index("idxVaccinationRecordsPetDate", "petID", db.desc("vaccinationDate")),
        db.Index("idxVaccinationRecordsVisit", "visitID"),
        db.Index("idxVaccinationRecordsVaccine", "vaccineID"),
        db.Index("idxVaccinationRecordsVet", "veterinarianID"),
        db.UniqueConstraint("courseID", "doseNumber", name="uqVaccinationCourseDose"),
        db.UniqueConstraint("nextAppointmentID", name="uqVaccinationNextAppointment"),
        {"schema": "medical"},
    )
    vaccinationID = db.Column(db.BigInteger, primary_key=True)
    petID = db.Column(db.BigInteger, db.ForeignKey("medical.pets.petID", ondelete="RESTRICT"), nullable=False)
    visitID = db.Column(db.BigInteger, db.ForeignKey("medical.medicalVisits.visitID", ondelete="RESTRICT"))
    vaccineID = db.Column(db.BigInteger, db.ForeignKey("medical.vaccines.vaccineID", ondelete="RESTRICT"), nullable=False)
    veterinarianID = db.Column(db.BigInteger, db.ForeignKey("clinic.veterinarians.veterinarianID", ondelete="RESTRICT"), nullable=False)
    vaccinationDate = db.Column(db.Date, nullable=False)
    dose = db.Column(db.String(150), nullable=False)
    lotNumber = db.Column(db.String(100))
    nextDueDate = db.Column(db.Date)
    reaction = db.Column(db.Text)
    note = db.Column(db.Text)
    stockBatchID = db.Column(db.BigInteger, db.ForeignKey("inventory.productBatches.batchID", ondelete="RESTRICT"))
    stockQuantity = db.Column(db.Numeric(12,3))
    stockUnitPrice = db.Column(db.Numeric(14,2))
    stockName = db.Column(db.String(200))
    courseID = db.Column(db.BigInteger, db.ForeignKey("medical.vaccinationCourses.courseID", ondelete="RESTRICT"))
    doseNumber = db.Column(db.Integer)
    nextDateReason = db.Column(db.String(500))
    nextAppointmentID = db.Column(db.BigInteger, db.ForeignKey("booking.appointments.appointmentID", ondelete="RESTRICT"))
    course = db.relationship("VaccinationCourse", lazy="selectin")
    nextAppointment = db.relationship("Appointment", foreign_keys=[nextAppointmentID], lazy="selectin")
    vaccine = db.relationship("Vaccine", lazy="selectin")


class FollowUp(db.Model):
    __tablename__ = "followUps"
    __table_args__ = (
        db.CheckConstraint('length(trim("reason")) > 0'),
        db.CheckConstraint('"status" IN (\'UPCOMING\', \'COMPLETED\', \'CANCELLED\', \'OVERDUE\')'),
        db.Index("idxFollowUpsPetDate", "petID", "scheduledDate"),
        db.Index("idxFollowUpsVisit", "visitID"),
        db.Index("idxFollowUpsVet", "veterinarianID"),
        db.Index("idxFollowUpsAppointment", "appointmentID"),
        db.Index("idxFollowUpsStatusDate", "status", "scheduledDate"),
        {"schema": "medical"},
    )
    followUpID = db.Column(db.BigInteger, primary_key=True)
    visitID = db.Column(db.BigInteger, db.ForeignKey("medical.medicalVisits.visitID", ondelete="RESTRICT"), nullable=False)
    petID = db.Column(db.BigInteger, db.ForeignKey("medical.pets.petID", ondelete="RESTRICT"), nullable=False)
    veterinarianID = db.Column(db.BigInteger, db.ForeignKey("clinic.veterinarians.veterinarianID", ondelete="RESTRICT"))
    scheduledDate = db.Column(db.Date, nullable=False)
    reason = db.Column(db.Text, nullable=False)
    note = db.Column(db.Text)
    status = db.Column(db.String(20), nullable=False, server_default="UPCOMING")
    appointmentID = db.Column(db.BigInteger, db.ForeignKey("booking.appointments.appointmentID", ondelete="RESTRICT"))
    appointment = db.relationship("Appointment", lazy="selectin")
