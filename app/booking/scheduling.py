"""Shared scheduling queries for receptionist and future owner booking."""
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo
from sqlalchemy import text
from app.extensions import db

LOCAL_TZ = ZoneInfo('Asia/Ho_Chi_Minh')
# Quy định đặt lịch dùng chung
SLOT_INTERVAL_MINUTES = 15
ONLINE_BOOKING_MIN_LEAD_MINUTES = 60
ONLINE_BOOKING_MAX_DAYS = 90

SERVICES_SQL = text('''SELECT "serviceID", "name", "price", "defaultDurationMinutes"
 FROM clinic."services" WHERE "status"='ACTIVE' AND "isBookable"=true
 AND "isEmergency"=false AND "requiresVeterinarian"=true ORDER BY "name"''')

VETS_SQL = text('''SELECT v."veterinarianID" AS id, u."fullName" AS name,
 w."morningStartTime" AS morning_start, w."morningEndTime" AS morning_end,
 w."afternoonStartTime" AS afternoon_start, w."afternoonEndTime" AS afternoon_end,
 st."staffID" AS staff_id
 FROM clinic."veterinarians" v JOIN clinic."clinicStaff" st ON st."staffID"=v."staffID"
 JOIN auth."users" u ON u."userID"=st."userID"
 JOIN clinic."workingSchedules" w ON w."veterinarianID"=v."veterinarianID"
 WHERE v."status"='ACTIVE' AND st."status"='ACTIVE' AND u."status"='ACTIVE'
 AND w."status"='AVAILABLE' AND w."workDate"=:day
 AND EXISTS (SELECT 1 FROM clinic."serviceSpecialties" ss
 JOIN clinic."veterinarianSpecialties" vs ON vs."specialtyID"=ss."specialtyID"
 JOIN clinic."specialties" sp ON sp."specialtyID"=ss."specialtyID" AND sp."isActive"=true
 WHERE ss."serviceID"=:service_id AND vs."veterinarianID"=v."veterinarianID")
 ORDER BY u."fullName",v."veterinarianID"''')

BUSY_SQL = text("""
    SELECT
        a."startTime",
        a."endTime"
    FROM booking."appointments" a
    WHERE a."scheduledDate" = :day
      AND a."status" IN (
          'PENDING',
          'CONFIRMED',
          'CHECKED_IN',
          'IN_PROGRESS'
      )
      AND (
          a."veterinarianID" = :vet_id
          OR a."petID" = :pet_id
      )
      AND (
          CAST(:exclude_appointment_id AS BIGINT) IS NULL
          OR a."appointmentID" <>
             CAST(:exclude_appointment_id AS BIGINT)
      )

    UNION ALL

    SELECT
        r."proposedStartTime" AS "startTime",
        r."proposedEndTime" AS "endTime"
    FROM booking."appointmentRequests" r
    JOIN booking."appointments" a
      ON a."appointmentID" = r."appointmentID"
    WHERE r."proposedDate" = :day
      AND r."requestType" IN (
          'RESCHEDULE',
          'CHANGE_PROPOSAL'
      )
      AND r."status" = 'PENDING'
      AND r."holdUntil" > clock_timestamp()
      AND r."expiresAt" > clock_timestamp()
      AND a."status" = r."originalStatus"
      AND a."updatedAt" = r."originalUpdatedAt"
      AND (
          r."proposedVeterinarianID" = :vet_id
          OR r."originalPetID" = :pet_id
      )
      AND (
          CAST(:exclude_appointment_id AS BIGINT) IS NULL
          OR r."appointmentID" <>
             CAST(:exclude_appointment_id AS BIGINT)
      )
""")


# Kiểm tra thú cưng đã có lịch cho cùng dịch vụ
# trong cùng ngày và lịch vẫn đang hoạt động.
DUPLICATE_SERVICE_SQL = text("""
    SELECT *
    FROM (
        SELECT
            a."appointmentID",
            a."appointmentCode",
            a."scheduledDate",
            a."startTime",
            a."endTime",
            a."status"
        FROM booking."appointments" a
        WHERE a."petID" = :pet_id
          AND a."serviceID" = :service_id
          AND a."scheduledDate" = :day
          AND a."status" IN (
              'PENDING',
              'CONFIRMED',
              'CHECKED_IN',
              'IN_PROGRESS'
          )
          AND (
              CAST(:exclude_appointment_id AS BIGINT) IS NULL
              OR a."appointmentID" <>
                 CAST(:exclude_appointment_id AS BIGINT)
          )

        UNION ALL

        SELECT
            a."appointmentID",
            a."appointmentCode",
            r."proposedDate" AS "scheduledDate",
            r."proposedStartTime" AS "startTime",
            r."proposedEndTime" AS "endTime",
            'TEMPORARY_HOLD' AS "status"
        FROM booking."appointmentRequests" r
        JOIN booking."appointments" a
          ON a."appointmentID" = r."appointmentID"
        WHERE r."originalPetID" = :pet_id
          AND r."originalServiceID" = :service_id
          AND r."proposedDate" = :day
          AND r."requestType" IN (
              'RESCHEDULE',
              'CHANGE_PROPOSAL'
          )
          AND r."status" = 'PENDING'
          AND r."holdUntil" > clock_timestamp()
          AND r."expiresAt" > clock_timestamp()
          AND a."status" = r."originalStatus"
          AND a."updatedAt" = r."originalUpdatedAt"
          AND (
              CAST(:exclude_appointment_id AS BIGINT) IS NULL
              OR r."appointmentID" <>
                 CAST(:exclude_appointment_id AS BIGINT)
          )
    ) conflicts
    ORDER BY "startTime", "appointmentID"
    LIMIT 1
""")


LEAVE_SQL = text('''SELECT 1 FROM clinic."staffLeaves" WHERE "staffID"=:staff_id
 AND "status"='APPROVED' AND "startAt" < :end_at AND "endAt" > :start_at LIMIT 1''')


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


def available_slots(service_id, day, pet_id, vet_id, exclude_appointment_id=None,
                    min_lead_minutes=0, *, reserved_minutes=None, internal=False):
    from app.models import Service
    from app.service_catalog import duration_minutes
    from app.booking.leave_policy import staff_on_leave

    now = datetime.now(LOCAL_TZ)
    earliest_start = now + timedelta(minutes=min_lead_minutes)
    service = db.session.get(Service, service_id)
    if (service is None or service.status != "ACTIVE"
            or (not service.isBookable and not internal)
            or service.isEmergency or not service.requiresVeterinarian
            or day < now.date()):
        return []
    candidate = next((row for row in available_doctors(service_id, day)
                      if row[0].veterinarianID == vet_id), None)
    if candidate is None:
        return []
    vet, schedule, _ = candidate
    minutes = duration_minutes(service_id, vet_id)
    if reserved_minutes is not None:
        if not isinstance(reserved_minutes, int) or not 0 < reserved_minutes <= 600:
            return []
        minutes = reserved_minutes
    if not minutes or minutes <= 0:
        return []
    duration = timedelta(minutes=minutes)
    busy = db.session.execute(BUSY_SQL, {
        "day": day, "vet_id": vet_id, "pet_id": pet_id,
        "exclude_appointment_id": exclude_appointment_id,
    }).mappings().all()
    if day == now.date() and db.session.execute(text("""
        SELECT 1 FROM booking."appointments" a
        LEFT JOIN booking."queueEntries" q ON q."appointmentID"=a."appointmentID"
        WHERE (a."veterinarianID"=:vet OR a."petID"=:pet)
          AND a."appointmentID" IS DISTINCT FROM CAST(:excluded AS BIGINT)
          AND (a."status"='IN_PROGRESS' OR q."status"='IN_SERVICE'
               OR (a."status"='CHECKED_IN' AND a."scheduledDate" + a."endTime" <= :local_now))
        LIMIT 1
    """), {'vet':vet_id,'pet':pet_id,'excluded':exclude_appointment_id,
           'local_now':now.replace(tzinfo=None)}).first():
        return []
    slots = []
    for begin, finish in ((schedule.morningStartTime, schedule.morningEndTime),
                          (schedule.afternoonStartTime, schedule.afternoonEndTime)):
        if begin is None or finish is None or begin >= finish:
            continue
        cursor = datetime.combine(day, begin, LOCAL_TZ)
        limit = datetime.combine(day, finish, LOCAL_TZ)
        while cursor + duration <= limit:
            end = cursor + duration
            conflict = any(b["endTime"] is None or
                           (cursor.time() < b["endTime"] and end.time() > b["startTime"])
                           for b in busy)
            if (not conflict and cursor > datetime.now(LOCAL_TZ)
                    and cursor >= earliest_start
                    and not staff_on_leave(vet.staffID, cursor.astimezone(timezone.utc),
                                           end.astimezone(timezone.utc))):
                slots.append(cursor.strftime("%H:%M"))
            cursor += timedelta(minutes=SLOT_INTERVAL_MINUTES)
    return sorted(set(slots))


def available_veterinarians(
    service_id,
    day,
    pet_id,
    exclude_appointment_id=None,
    min_lead_minutes=0,
    start_time=None
):
    """
    Lấy danh sách bác sĩ có khung giờ khả dụng.

    Nếu truyền start_time (HH:MM), chỉ trả về
    bác sĩ có thể tiếp nhận đúng khung giờ đó.
    """

    vets = [{"id": vet.veterinarianID, "name": name}
            for vet, _, name in available_doctors(service_id, day)]

    results = []
    seen_ids = set()

    for vet in vets:
        vet_id = vet["id"]

        if vet_id in seen_ids:
            continue

        seen_ids.add(vet_id)

        slots = available_slots(
            service_id=service_id,
            day=day,
            pet_id=pet_id,
            vet_id=vet_id,
            exclude_appointment_id=exclude_appointment_id,
            min_lead_minutes=min_lead_minutes
        )

        if not slots:
            continue

        if start_time is not None and start_time not in slots:
            continue

        results.append({
            "id": vet_id,
            "name": vet["name"],
            "slots": slots
        })

    return results

def available_service_slots(
    service_id,
    day,
    pet_id,
    vet_id=None,
    exclude_appointment_id=None,
    min_lead_minutes=0
):
    """
    Lấy khung giờ khả dụng của dịch vụ.

    - Có vet_id: lấy giờ trống của bác sĩ đã chọn.
    - Không có vet_id: tổng hợp giờ trống của
      tất cả bác sĩ phù hợp.
    """

    if vet_id is not None:
        return available_slots(
            service_id=service_id,
            day=day,
            pet_id=pet_id,
            vet_id=vet_id,
            exclude_appointment_id=exclude_appointment_id,
            min_lead_minutes=min_lead_minutes
        )

    vets = available_veterinarians(
        service_id=service_id,
        day=day,
        pet_id=pet_id,
        exclude_appointment_id=exclude_appointment_id,
        min_lead_minutes=min_lead_minutes
    )

    all_slots = set()

    for vet in vets:
        all_slots.update(vet["slots"])

    return sorted(all_slots)

def lock_booking_day(day):
    """
    Khóa giao dịch theo ngày khám.

    Các thao tác tạo lịch, phân công bác sĩ
    và xác nhận lịch phải sử dụng cùng khóa.

    Khóa tự giải phóng khi commit hoặc rollback.
    """

    if db.session.get_bind().dialect.name == "postgresql":
        db.session.execute(text("SELECT pg_advisory_xact_lock(:key)"),
                           {"key": int(day.strftime("%Y%m%d"))})


def lock_booking_days(*days):
    """
    Khóa các ngày liên quan theo cùng một thứ tự.

    Phải gọi trước khi khóa bản ghi lịch hẹn
    hoặc bản ghi yêu cầu.
    """

    valid_days = sorted({
        day for day in days
        if day is not None
    })

    for day in valid_days:
        lock_booking_day(day)
    
def find_duplicate_service_appointment(
    pet_id,
    service_id,
    day,
    exclude_appointment_id=None
):
    """
    Tìm lịch đang hoạt động của cùng thú cưng,
    cùng dịch vụ và cùng ngày khám.

    exclude_appointment_id:
        Loại trừ lịch hiện tại khi chỉnh sửa lịch.

    Trả về:
        Mapping của lịch bị trùng hoặc None.
    """

    return db.session.execute(
        DUPLICATE_SERVICE_SQL,
        {
            "pet_id": pet_id,
            "service_id": service_id,
            "day": day,
            "exclude_appointment_id": (
                exclude_appointment_id
            )
        }
    ).mappings().first()
