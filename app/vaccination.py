"""Vaccination plans, immutable course snapshots and appointment links."""
from datetime import timedelta
from flask import abort
from sqlalchemy import inspect
from app.extensions import db
from app.models import MedicalVisit, Pet, VaccinationCourse, VaccinationRecord

MIGRATION = "database/migrations/033_vaccination_courses_reminders.sql"
TERMINAL = ("CANCELLED", "NO_SHOW", "COMPLETED")


def require_schema():
    from app.models import Vaccine, Notification
    inspector = inspect(db.session.connection())
    for table in (Vaccine.__table__, VaccinationCourse.__table__, VaccinationRecord.__table__, Notification.__table__):
        if not inspector.has_table(table.name, schema=table.schema) or not set(table.columns.keys()) <= {
                c['name'] for c in inspector.get_columns(table.name, schema=table.schema)}:
            abort(503, description=f"Cần chạy {MIGRATION} trước khi sử dụng luồng vaccine mới.")


def integer(raw, label, minimum=1, maximum=3650):
    try:
        value = int(str(raw))
        if not minimum <= value <= maximum:
            raise ValueError
        return value
    except (ValueError, TypeError):
        raise ValueError(f"{label} phải là số nguyên từ {minimum} đến {maximum}.")


def plan_values(form):
    count = integer(form.get('primaryDoseCount'), 'Số mũi cơ bản', maximum=10)
    raw = form.get('primaryIntervals', '').strip()
    intervals = [integer(x.strip(), 'Khoảng cách mũi') for x in raw.split(',')] if raw else []
    if len(intervals) != count-1:
        raise ValueError('Số khoảng cách phải bằng số mũi cơ bản trừ một; ngăn cách bằng dấu phẩy.')
    booster = integer(form.get('boosterIntervalDays'), 'Khoảng cách nhắc lại') if form.get('boosterIntervalDays', '').strip() else None
    return dict(primaryDoseCount=count, primaryIntervals=intervals, boosterIntervalDays=booster)


def snapshot(vaccine):
    return dict(name=vaccine.name, speciesID=vaccine.speciesID, primaryDoseCount=vaccine.primaryDoseCount,
        primaryIntervals=list(vaccine.primaryIntervals or []), boosterIntervalDays=vaccine.boosterIntervalDays)


def dose_label(row):
    number = row.doseNumber
    plan = row.course.planSnapshot if row.course else {}
    total = plan.get('primaryDoseCount')
    if number and total:
        if number <= total:
            return f'Mũi {number}/{total} — Lịch tiêm cơ bản'
        return f'Mũi nhắc lại {number-total}'
    return f'Mũi {number}' if number else 'Chưa xác định thứ tự mũi'


def next_interval(plan, dose):
    count = plan['primaryDoseCount']
    return plan['primaryIntervals'][dose-1] if dose < count else plan.get('boosterIntervalDays')


def latest(course_id):
    return db.session.scalar(db.select(VaccinationRecord).where(VaccinationRecord.courseID == course_id)
        .order_by(VaccinationRecord.doseNumber.desc()).limit(1))


def published(row):
    visit = db.session.get(MedicalVisit, row.visitID) if row.visitID else None
    return bool(visit and visit.status == 'COMPLETED' and visit.petID == row.petID)


def is_latest(row):
    if row.courseID:
        last = latest(row.courseID)
        return last is not None and last.vaccinationID == row.vaccinationID
    newer = db.session.scalar(db.select(VaccinationRecord.vaccinationID).join(MedicalVisit,
        MedicalVisit.visitID == VaccinationRecord.visitID).where(VaccinationRecord.petID == row.petID,
        VaccinationRecord.vaccineID == row.vaccineID, MedicalVisit.status == 'COMPLETED',
        db.or_(VaccinationRecord.vaccinationDate > row.vaccinationDate,
            db.and_(VaccinationRecord.vaccinationDate == row.vaccinationDate,
                VaccinationRecord.vaccinationID > row.vaccinationID))).limit(1))
    return newer is None


def can_book(row):
    return bool(row.nextDueDate and published(row) and is_latest(row) and (
        row.nextAppointment is None or row.nextAppointment.status in TERMINAL))


def progress(row):
    from app.veterinarian.validation import today
    if not is_latest(row):
        if row.courseID and not published(latest(row.courseID)):
            return 'Đang ghi nhận mũi tiếp theo'
        return 'Đã có mũi tiếp theo'
    if not row.nextDueDate:
        return 'Đã kết thúc đợt tiêm' if row.courseID else 'Không đặt ngày tiếp theo'
    target = row.nextAppointment
    if target and target.status not in TERMINAL:
        if target.status in ('CHECKED_IN', 'IN_PROGRESS'):
            return 'Đang tiếp nhận / khám'
        if target.status == 'COMPLETED':
            return 'Đã khám, chưa ghi nhận mũi tiếp theo'
        return 'Chờ xác nhận lịch' if target.status == 'PENDING' else (
            'Lịch hẹn đã qua, cần liên hệ' if target.scheduledDate < today() else 'Đã xác nhận lịch')
    return 'Quá hạn, cần bác sĩ đánh giá' if row.nextDueDate < today() else 'Sắp đến hạn'


def course_options(pet_id, *, visible_visit_id=None):
    result = []
    for course in db.session.scalars(db.select(VaccinationCourse).where(VaccinationCourse.petID == pet_id)
            .order_by(VaccinationCourse.courseID.desc())):
        row = latest(course.courseID)
        if row and visible_visit_id is not None and row.visitID != visible_visit_id and not published(row):
            continue
        if row and (row.nextDueDate or not published(row)):
            result.append(dict(id=course.courseID, vaccineID=course.vaccineID, number=row.doseNumber+1,
                lastDate=str(row.vaccinationDate), plan=course.planSnapshot, due=str(row.nextDueDate or ''),
                label=f"Đợt #{course.courseID} · {course.planSnapshot['name']} · Mũi tiếp theo {row.doseNumber+1}"))
    return result


def prepare_record(visit, vaccine, form, day, mode, manual_day, vet_id):
    pet = db.session.get(Pet, visit.petID)
    raw = form.get('courseID', '')
    course = None
    previous = None
    if raw:
        course_id = integer(raw, 'Đợt tiêm', maximum=9223372036854775807)
        course = db.session.scalar(db.select(VaccinationCourse).where(VaccinationCourse.courseID == course_id,
            VaccinationCourse.petID == pet.petID, VaccinationCourse.vaccineID == vaccine.vaccineID).with_for_update())
        if course is None:
            raise ValueError('Đợt tiêm không thuộc thú cưng/vaccine đang chọn.')
        previous = latest(course.courseID)
        if previous is not None:
            previous = db.session.scalar(db.select(VaccinationRecord).where(
                VaccinationRecord.vaccinationID == previous.vaccinationID).with_for_update().execution_options(populate_existing=True))
        if previous is None or not published(previous) or not previous.nextDueDate:
            raise ValueError('Đợt tiêm đã kết thúc hoặc mũi trước chưa hoàn tất ca khám.')
        if day <= previous.vaccinationDate:
            raise ValueError('Ngày tiêm tiếp theo phải sau ngày mũi trước.')
        target = previous.nextAppointment
        if target and target.status not in TERMINAL and target.appointmentID != visit.appointmentID:
            raise ValueError('Mũi này đã có lịch hẹn khác còn hiệu lực. Cần điều phối trước khi ghi tiêm.')
        number = previous.doseNumber+1
        plan = course.planSnapshot
    else:
        for option in course_options(pet.petID):
            if option['vaccineID'] == vaccine.vaccineID:
                raise ValueError('Vaccine này đang có đợt chưa kết thúc. Chọn tiếp tục đợt hiện có.')
        plan = snapshot(vaccine)
        number = integer(form.get('doseNumber', '1'), 'Số thứ tự mũi', maximum=plan['primaryDoseCount']+1)
        if number != 1 and not form.get('courseNote', '').strip():
            raise ValueError('Bắt đầu từ mũi khác 1 phải ghi thông tin đối chiếu lịch sử tiêm.')
    if plan.get('speciesID') and plan['speciesID'] != pet.speciesID:
        raise ValueError('Vaccine/đợt tiêm không phù hợp loài thú cưng.')
    interval = next_interval(plan, number)
    expected = day + timedelta(days=interval) if interval else None
    next_day = expected if mode == 'AUTO' else manual_day if mode == 'MANUAL' else None
    reason = form.get('nextDateReason', '').strip()
    if len(reason) > 500 or len(form.get('courseNote', '').strip()) > 500:
        raise ValueError('Lý do điều chỉnh / đối chiếu tối đa 500 ký tự.')
    if mode == 'MANUAL' and next_day is None:
        raise ValueError('Chọn ngày tiêm tiếp theo hoặc chọn không đặt ngày.')
    if (next_day != expected or (previous and day != previous.nextDueDate)) and not reason:
        raise ValueError('Cần ghi lý do khi đổi/bỏ ngày tiếp theo hoặc tiêm khác ngày dự kiến trước đó.')
    if next_day and (next_day <= day or next_day.year > 9998):
        raise ValueError('Ngày tiêm tiếp theo phải sau ngày tiêm và trong giới hạn hợp lệ.')
    if course is None:
        course = VaccinationCourse(petID=pet.petID, vaccineID=vaccine.vaccineID, planSnapshot=plan,
            createdByVeterinarianID=vet_id, note=form.get('courseNote', '').strip() or None)
        db.session.add(course)
        db.session.flush()
    return dict(courseID=course.courseID, doseNumber=number, nextDateReason=reason or None, nextDueDate=next_day)
