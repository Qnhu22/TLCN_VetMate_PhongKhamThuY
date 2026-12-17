"""Link a requested appointment to the next vaccination, without confirming it."""
from flask import abort
from app.extensions import db
from app.models import MedicalVisit, Pet, VaccinationRecord
from app.vaccination import can_book, integer, require_schema


def booking_context(raw, *, owner_id=None, pet_id=None, lock=False):
    if not raw:
        return None
    require_schema()
    try:
        ident = integer(raw, 'Mũi tiêm nguồn', maximum=9223372036854775807)
    except ValueError:
        abort(404)
    q = db.select(VaccinationRecord).join(Pet, Pet.petID == VaccinationRecord.petID).join(
        MedicalVisit, MedicalVisit.visitID == VaccinationRecord.visitID).where(
        VaccinationRecord.vaccinationID == ident, Pet.status == 'ACTIVE',
        MedicalVisit.status == 'COMPLETED', MedicalVisit.petID == Pet.petID)
    if owner_id is not None:
        q = q.where(Pet.ownerID == owner_id)
    if pet_id is not None:
        q = q.where(Pet.petID == pet_id)
    if lock:
        q = q.with_for_update(of=VaccinationRecord).execution_options(populate_existing=True)
    row = db.session.scalar(q)
    if row is None:
        abort(404)
    return row


def attach(raw, appointment, *, owner_id=None):
    row = booking_context(raw, owner_id=owner_id, pet_id=appointment.petID, lock=True)
    if not can_book(row):
        raise ValueError('Mũi tiêm đã có lịch còn hiệu lực, đã kết thúc hoặc đã có mũi tiếp theo.')
    if appointment.status not in ('PENDING', 'CONFIRMED') or appointment.scheduledDate <= row.vaccinationDate:
        raise ValueError('Lịch tiêm tiếp theo phải sau ngày mũi nguồn và chưa tiếp nhận.')
    row.nextAppointmentID = appointment.appointmentID


def validate_linked_edit(appointment, pet_id, day):
    row = db.session.scalar(db.select(VaccinationRecord).where(
        VaccinationRecord.nextAppointmentID == appointment.appointmentID))
    if row and (row.petID != pet_id or day <= row.vaccinationDate):
        raise ValueError('Lịch tiêm liên kết phải giữ đúng thú cưng và sau ngày mũi nguồn.')


def pet_choices(pet_id):
    rows = db.session.scalars(db.select(VaccinationRecord).where(VaccinationRecord.petID == pet_id,
        VaccinationRecord.nextDueDate.is_not(None)).order_by(VaccinationRecord.nextDueDate)).all()
    return [r for r in rows if can_book(r)]


def suggested_service_id(vaccination, services):
    """Return the best matching vaccination serviceID string for pre-filling."""
    if vaccination is None or not services:
        return ""
    from app.models import Species
    vaccine_name = (vaccination.vaccine.name or "").lower()
    target_disease = (vaccination.vaccine.targetDisease or "").lower()
    pet = db.session.get(Pet, vaccination.petID)
    species = db.session.get(Species, pet.speciesID) if pet and pet.speciesID else None
    pet_species = (species.name or "").lower() if species else ""

    def sid(s):
        return s["serviceID"] if isinstance(s, dict) else s.serviceID

    def sname(s):
        return (s["name"] if isinstance(s, dict) else s.name or "").lower()

    vac_services = [s for s in services if "tiêm" in sname(s)]
    if not vac_services:
        return ""
    if "rabisin" in vaccine_name or "dại" in target_disease or "rabies" in target_disease:
        match = next((s for s in vac_services if "dại" in sname(s)), None)
        if match:
            return str(sid(match))
    if "chó" in pet_species:
        match = next((s for s in vac_services if "chó" in sname(s)), None)
        if match:
            return str(sid(match))
    if "mèo" in pet_species:
        match = next((s for s in vac_services if "mèo" in sname(s)), None)
        if match:
            return str(sid(match))
    return str(sid(vac_services[0]))
