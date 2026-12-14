"""Online booking uses the same schedule and day lock as reception booking."""
from datetime import date, datetime, timedelta
import secrets

from app.extensions import db
from app.models import Appointment, Pet, Service
from app.booking.scheduling import LOCAL_TZ, available_doctors, available_slots, lock_booking_day, ONLINE_BOOKING_MIN_LEAD_MINUTES, find_duplicate_service_appointment
from app.service_catalog import duration_minutes
from app import pricing


def online_choices(service_id, day, pet_id, vet_id=None, exclude_id=None):
    now = datetime.now(LOCAL_TZ)
    rows = []
    for vet, _, name in available_doctors(service_id, day):
        slots = available_slots(service_id, day, pet_id, vet.veterinarianID, exclude_id)
        slots = [slot for slot in slots if datetime.combine(day, datetime.strptime(slot, "%H:%M").time(), LOCAL_TZ)
                 >= now + timedelta(minutes=ONLINE_BOOKING_MIN_LEAD_MINUTES)]
        rows.append({"id": vet.veterinarianID, "name": name, "slots": slots})
    filtered = [row for row in rows if vet_id is None or row["id"] == vet_id]
    return rows, sorted({slot for row in filtered for slot in row["slots"]})


def create_online(owner, user_id, form):
    try:
        pet_id, service_id = int(form.get("petID", "")), int(form.get("serviceID", ""))
        raw_vet = form.get("veterinarianID", "").strip()
        vet_id = int(raw_vet) if raw_vet else None
        if any(value is not None and not 0 < value <= 9223372036854775807 for value in (pet_id,service_id,vet_id)):
            raise ValueError
        day = date.fromisoformat(form.get("scheduledDate", ""))
        start = datetime.strptime(form.get("startTime", ""), "%H:%M").time()
    except (ValueError, TypeError):
        raise ValueError("Thú cưng, dịch vụ, bác sĩ, ngày hoặc giờ không hợp lệ.")
    now = datetime.now(LOCAL_TZ)
    if not now.date() <= day <= now.date() + timedelta(days=90):
        raise ValueError("Chọn ngày từ hôm nay đến 90 ngày tới.")
    reason, note = form.get("reason", "").strip(), form.get("ownerNote", "").strip()
    if not reason or len(reason) > 1000 or len(note) > 2000:
        raise ValueError("Lý do bắt buộc, tối đa 1.000 ký tự; ghi chú tối đa 2.000 ký tự.")
    lock_booking_day(day)
    # Re-read eligibility after the shared lock, not from options posted by JS.
    pet = db.session.scalar(db.select(Pet).where(Pet.petID == pet_id, Pet.ownerID == owner.ownerID,
        Pet.status == "ACTIVE").with_for_update(of=Pet).execution_options(populate_existing=True))
    service = db.session.scalar(db.select(Service).where(Service.serviceID == service_id)
        .with_for_update(of=Service).execution_options(populate_existing=True))
    if pet is None:
        raise ValueError("Thú cưng không thuộc tài khoản hoặc không còn hoạt động.")
    if (service is None or service.status != "ACTIVE" or not service.isBookable
            or service.isEmergency or not service.requiresVeterinarian):
        raise ValueError("Dịch vụ không còn cho phép đặt khám.")
    if find_duplicate_service_appointment(pet_id, service_id, day):
        raise ValueError("Thú cưng đã có lịch hoặc giữ chỗ cùng dịch vụ trong ngày.")
    rows, _ = online_choices(service_id, day, pet_id, vet_id)
    chosen = next((row for row in rows if (vet_id is None or row["id"] == vet_id)
                   and start.strftime("%H:%M") in row["slots"]), None)
    if chosen is None:
        raise ValueError("Khung giờ không còn trống hoặc bác sĩ không phù hợp. Vui lòng chọn lại.")
    if pricing.enabled():
        pricing.price_at(service_id, datetime.combine(day, start, LOCAL_TZ))
    end = datetime.combine(day, start, LOCAL_TZ) + timedelta(minutes=duration_minutes(service_id, chosen["id"]))
    row = Appointment(appointmentCode="OL" + secrets.token_hex(10).upper(), petID=pet_id,
        serviceID=service_id, veterinarianID=chosen["id"], preferredVeterinarianID=vet_id, appointmentType="SCHEDULED",
        bookingSource="ONLINE", priority="NORMAL", scheduledDate=day, startTime=start,
        endTime=end.time(), reason=reason, ownerNote=note or None, status="PENDING", createdByUserID=user_id)
    db.session.add(row)
    db.session.flush()
    if form.get("followUpID"):
        from app.booking.follow_ups import attach
        attach(form.get("followUpID"), row, owner_id=owner.ownerID)
    saved = row.appointmentID
    db.session.commit()
    return saved
