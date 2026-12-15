"""Shared eligibility, duration and public catalog used by every booking role."""
from app.extensions import db
from app.models import (ClinicStaff, Role, Service, ServiceCategory, ServiceSpecialty, Specialty,
                        User, Veterinarian, VeterinarianService, VeterinarianSpecialty)
from app import pricing


def eligible_doctor_ids(service_id, ignore_override=False, ignore_service_status=False):
    specialty = db.exists(db.select(1).select_from(ServiceSpecialty)
        .join(VeterinarianSpecialty, VeterinarianSpecialty.specialtyID == ServiceSpecialty.specialtyID)
        .join(Specialty, Specialty.specialtyID == ServiceSpecialty.specialtyID)
        .where(ServiceSpecialty.serviceID == service_id, Specialty.isActive.is_(True),
               VeterinarianSpecialty.veterinarianID == Veterinarian.veterinarianID))
    disabled = db.exists(db.select(1).where(VeterinarianService.veterinarianID == Veterinarian.veterinarianID,
        VeterinarianService.serviceID == service_id, VeterinarianService.isActive.is_(False)))
    return (db.select(Veterinarian.veterinarianID).join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID)
        .join(User, User.userID == ClinicStaff.userID).join(Service, Service.serviceID == service_id)
        .join(ServiceCategory, ServiceCategory.categoryID == Service.categoryID).where(
            Veterinarian.status == "ACTIVE", ClinicStaff.status == "ACTIVE", ClinicStaff.has_job_role("VETERINARIAN"),
            User.status == "ACTIVE", User.roles.any(db.and_(Role.roleCode == "VETERINARIAN", Role.isActive.is_(True))),
            True if ignore_service_status else Service.status == "ACTIVE", ServiceCategory.isActive.is_(True),
            db.or_(Service.requiresVeterinarian.is_(False), specialty), True if ignore_override else ~disabled))


def can_perform(service_id, vet_id):
    return db.session.scalar(eligible_doctor_ids(service_id).where(Veterinarian.veterinarianID == vet_id)) is not None


def duration_minutes(service_id, vet_id):
    service = db.session.get(Service, service_id)
    if service is None:
        raise ValueError("Không tìm thấy dịch vụ.")
    override = db.session.get(VeterinarianService, (vet_id, service_id))
    return override.customDurationMinutes if override and override.isActive and override.customDurationMinutes else service.defaultDurationMinutes


def service_option(service, at=None):
    try:
        price = pricing.quoted_price(service, at)
    except ValueError:
        price = None
    return {"serviceID": service.serviceID, "name": service.name, "price": price,
            "defaultDurationMinutes": service.defaultDurationMinutes}


def bookable_services(at=None):
    if pricing.enabled():
        pricing.require_prices()
    services = db.session.scalars(db.select(Service).join(ServiceCategory).where(
        Service.status == "ACTIVE", ServiceCategory.isActive.is_(True), Service.isBookable.is_(True),
        Service.isEmergency.is_(False), Service.requiresVeterinarian.is_(True)).order_by(Service.name)).all()
    return [service_option(row, at) for row in services]


def doctor_options(service_id, day):
    from app.booking.scheduling import available_doctors
    return [{"id": vet.veterinarianID, "name": name} for vet, schedule, name in available_doctors(service_id, day)]
