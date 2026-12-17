"""Connect clinical recommendations to normal bookings; caller owns commit."""
from flask import abort
from sqlalchemy import inspect

from app.extensions import db
from app.models import Appointment, FollowUp, MedicalVisit, Pet, VisitVeterinarian
from app.veterinarian.validation import today

TERMINAL_APPOINTMENTS = ("CANCELLED", "NO_SHOW")


def ready():
    return inspect(db.session.connection()).has_table("followUps", schema="medical")


def published_query():
    return FollowUp.query.join(MedicalVisit, MedicalVisit.visitID == FollowUp.visitID).join(
        Pet, Pet.petID == FollowUp.petID).filter(MedicalVisit.status == "COMPLETED",
        MedicalVisit.petID == Pet.petID)


def booking_context(raw_id, *, owner_id=None, pet_id=None, lock=False):
    if not raw_id:
        return None
    if not ready():
        abort(503, description="Chưa có cấu trúc tái khám. Kiểm tra SQL database/schema/011_vaccinations_followups.sql.")
    try:
        follow_id = int(raw_id)
        if not 0 < follow_id <= 9223372036854775807:
            raise ValueError
    except (ValueError, TypeError):
        abort(404)
    query = published_query().filter(FollowUp.followUpID == follow_id, Pet.status == "ACTIVE")
    if owner_id is not None:
        query = query.filter(Pet.ownerID == owner_id)
    if pet_id is not None:
        query = query.filter(Pet.petID == pet_id)
    if lock:
        query = query.populate_existing().with_for_update(of=FollowUp)
    return query.first_or_404()


def linked_recommendation(appointment_id):
    if not ready():
        return None
    return published_query().filter(FollowUp.appointmentID == appointment_id,
        FollowUp.status != "CANCELLED").first()


def validate_linked_edit(appointment, pet_id, day):
    from app.booking.vaccinations import validate_linked_edit as validate_vaccine
    validate_vaccine(appointment, pet_id, day)
    # Caller holds the appointment lock; clinical linking also locks it.
    row = linked_recommendation(appointment.appointmentID)
    if row is None:
        return
    source = db.session.get(MedicalVisit, row.visitID)
    if pet_id != row.petID or source is None or day <= source.visitDate:
        raise ValueError("Lịch tái khám phải giữ đúng thú cưng và sau ngày khám nguồn.")


def can_book(row):
    return row.status in ("UPCOMING", "OVERDUE") and (
        row.appointment is None or row.appointment.status in TERMINAL_APPOINTMENTS)


def attach(raw_id, appointment, *, owner_id=None):
    row = booking_context(raw_id, owner_id=owner_id, pet_id=appointment.petID, lock=True)
    if row is None:
        return
    if not can_book(row):
        raise ValueError("Đề nghị đã kết thúc hoặc đã có lịch còn hiệu lực. Mở lại hồ sơ để xem lịch hiện có.")
    source = db.session.get(MedicalVisit, row.visitID)
    if (appointment.appointmentID == source.appointmentID
            or appointment.scheduledDate <= source.visitDate):
        raise ValueError("Lịch tái khám phải sau ngày khám nguồn.")
    if appointment.status not in ("PENDING", "CONFIRMED"):
        raise ValueError("Lịch mới chưa ở trạng thái có thể liên kết tái khám.")
    duplicate = FollowUp.query.filter(FollowUp.appointmentID == appointment.appointmentID,
        FollowUp.followUpID != row.followUpID, FollowUp.status != "CANCELLED").first()
    if duplicate:
        raise ValueError("Lịch đã liên kết một đề nghị khác.")
    row.appointmentID = appointment.appointmentID
    row.status = "UPCOMING"


def lock_completion_followups(visit_id, vet_id):
    if not ready():
        return []
    # Lock recommendations before the target appointment (same order as the
    # clinical follow-up editor), to avoid an appointment/follow-up lock cycle.
    appointment_id = db.session.scalar(db.select(MedicalVisit.appointmentID).join(VisitVeterinarian,
        VisitVeterinarian.visitID == MedicalVisit.visitID).where(MedicalVisit.visitID == visit_id,
        VisitVeterinarian.veterinarianID == vet_id, VisitVeterinarian.participationRole == "PRIMARY"))
    return db.session.scalars(db.select(FollowUp).where(FollowUp.appointmentID == appointment_id,
        FollowUp.status.in_(("UPCOMING", "OVERDUE"))).order_by(FollowUp.followUpID)
        .with_for_update(of=FollowUp).execution_options(populate_existing=True)).all() if appointment_id else []


def visit_completed(visit, linked):
    if not ready():
        return
    for row in linked:
        source = db.session.get(MedicalVisit, row.visitID)
        if (row.appointmentID == visit.appointmentID and row.petID == visit.petID
                and source and source.status == "COMPLETED" and source.visitID != visit.visitID
                and visit.visitDate > source.visitDate):
            row.status = "COMPLETED"
    from app.notifications.services import follow_up_recommended
    for row in FollowUp.query.filter_by(visitID=visit.visitID, petID=visit.petID).all():
        if row.status in ("UPCOMING", "OVERDUE"):
            follow_up_recommended(row)


def display_status(row):
    if row.status in ("COMPLETED", "CANCELLED"):
        return row.status
    target = row.appointment
    if target and target.status not in TERMINAL_APPOINTMENTS:
        if target.status in ("CHECKED_IN", "IN_PROGRESS"):
            return "UPCOMING"
        day = target.scheduledDate
    else:
        day = row.scheduledDate
    return "OVERDUE" if day < today() else "UPCOMING"


def pet_recommendations(pet_id):
    if not ready():
        return []
    return [row for row in published_query().filter(FollowUp.petID == pet_id,
        FollowUp.status.in_(("UPCOMING", "OVERDUE"))).order_by(FollowUp.scheduledDate,
        FollowUp.followUpID).all() if can_book(row)]


def status_filter(code):
    if code not in ("UPCOMING", "OVERDUE"):
        return FollowUp.status == code
    active = db.exists().where(Appointment.appointmentID == FollowUp.appointmentID,
        Appointment.status.notin_(TERMINAL_APPOINTMENTS))
    overdue = db.or_(db.exists().where(Appointment.appointmentID == FollowUp.appointmentID,
        Appointment.status.notin_((*TERMINAL_APPOINTMENTS, "CHECKED_IN", "IN_PROGRESS")),
        Appointment.scheduledDate < today()), db.and_(~active, FollowUp.scheduledDate < today()))
    return db.and_(FollowUp.status.in_(("UPCOMING", "OVERDUE")),
        overdue if code == "OVERDUE" else ~overdue)
