"""Shared scheduling queries for receptionist and future owner booking."""
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo
from sqlalchemy import text
from app.extensions import db

LOCAL_TZ = ZoneInfo('Asia/Ho_Chi_Minh')

BUSY_SQL = text("""
    SELECT "startTime", "endTime"
    FROM booking."appointments"
    WHERE "scheduledDate" = :day
      AND "status" IN (
          'PENDING',
          'CONFIRMED',
          'CHECKED_IN',
          'IN_PROGRESS'
      )
      AND (
          "veterinarianID" = :vet_id
          OR "petID" = :pet_id
      )
      AND (
          :exclude_appointment_id IS NULL
          OR "appointmentID" <> :exclude_appointment_id
      )
""")


LEAVE_SQL = text('''SELECT 1 FROM clinic."staffLeaves" WHERE "staffID"=:staff_id
 AND "status"='APPROVED' AND "startAt" < :end_at AND "endAt" > :start_at LIMIT 1''')


def lock_booking_day(day):
    """Shared day lock with receptionist booking. SQLite tests do not prove it."""
    if db.session.get_bind().dialect.name == "postgresql":
        db.session.execute(text("SELECT pg_advisory_xact_lock(:key)"),
                           {"key": int(day.strftime("%Y%m%d"))})


def available_doctors(service_id, day):
    from app.models import ClinicStaff, User, Veterinarian, WorkingSchedule
    from app.service_catalog import eligible_doctor_ids
    return db.session.execute(db.select(Veterinarian, WorkingSchedule, User.fullName)
        .join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID)
        .join(User, User.userID == ClinicStaff.userID)
        .join(WorkingSchedule, WorkingSchedule.veterinarianID == Veterinarian.veterinarianID)
        .where(Veterinarian.veterinarianID.in_(eligible_doctor_ids(service_id)),
            WorkingSchedule.workDate == day, WorkingSchedule.status == "AVAILABLE")
        .order_by(User.fullName, Veterinarian.veterinarianID)).all()


def available_slots(service_id, day, pet_id, vet_id, exclude_appointment_id=None, *, reserved_minutes=None, internal=False):
    from app.models import Appointment, Service, StaffLeave
    service = db.session.get(Service, service_id)
    if (service is None or service.status != "ACTIVE" or (not service.isBookable and not internal)
            or service.isEmergency or not service.requiresVeterinarian
            or service.defaultDurationMinutes <= 0 or day < datetime.now(LOCAL_TZ).date()):
        return []
    candidate = next((row for row in available_doctors(service_id, day)
                      if row[0].veterinarianID == vet_id), None)
    if candidate is None:
        return []
    vet, schedule, _ = candidate
    from app.service_catalog import duration_minutes
    duration = timedelta(minutes=duration_minutes(service_id, vet_id))
    if reserved_minutes is not None:
        if not isinstance(reserved_minutes,int) or not 0<reserved_minutes<=600:
            return []
        duration=timedelta(minutes=reserved_minutes)
    if exclude_appointment_id is not None and reserved_minutes is None:
        existing = db.session.get(Appointment, exclude_appointment_id)
        if (existing and existing.serviceID == service_id and existing.veterinarianID == vet_id
                and existing.petID == pet_id and existing.scheduledDate == day and existing.endTime is not None):
            duration = datetime.combine(day, existing.endTime) - datetime.combine(day, existing.startTime)
            if duration <= timedelta(0):
                return []
    query = db.select(Appointment).where(Appointment.scheduledDate == day,
        Appointment.status.in_(("PENDING", "CONFIRMED", "CHECKED_IN", "IN_PROGRESS")),
        db.or_(Appointment.veterinarianID == vet_id, Appointment.petID == pet_id))
    if exclude_appointment_id is not None:
        query = query.where(Appointment.appointmentID != exclude_appointment_id)
    busy = db.session.scalars(query).all()
    slots = []
    for begin, finish in ((schedule.morningStartTime, schedule.morningEndTime),
                          (schedule.afternoonStartTime, schedule.afternoonEndTime)):
        cursor = datetime.combine(day, begin, LOCAL_TZ)
        limit = datetime.combine(day, finish, LOCAL_TZ)
        while cursor + duration <= limit:
            end = cursor + duration
            conflict = any(
                (
                    b.endTime is None
                    or (
                        cursor.time() < b.endTime
                        and end.time() > b.startTime
                    )
                )
                for b in busy
            )
            from app.booking.leave_policy import staff_on_leave
            leave = staff_on_leave(vet.staffID,cursor.astimezone(timezone.utc),end.astimezone(timezone.utc))
            if not conflict and not leave and cursor > datetime.now(LOCAL_TZ):
                slots.append(cursor.strftime('%H:%M'))
            cursor += timedelta(minutes=15)
    return slots
