"""Approved leave guards shared by reception and clinical admission."""
from datetime import datetime, time, timedelta, timezone
from app.extensions import db
from app.booking.scheduling import LOCAL_TZ
from app.models import StaffLeave, Veterinarian


def aware(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


def appointment_span(appointment):
    day = appointment.scheduledDate
    if appointment.endTime is None or appointment.endTime <= appointment.startTime:
        # Historical missing duration: conservatively protect the entire date.
        return (datetime.combine(day, time.min, LOCAL_TZ),
                datetime.combine(day + timedelta(days=1), time.min, LOCAL_TZ))
    return (datetime.combine(day, appointment.startTime, LOCAL_TZ),
            datetime.combine(day, appointment.endTime, LOCAL_TZ))


def overlaps(leave, start, end):
    from app.leave_rules import overlaps_leave
    return overlaps_leave(leave,start,end)


def staff_on_leave(staff_id, start, end):
    from app.models import StaffLeaveDay
    day_match=db.exists(db.select(1).where(StaffLeaveDay.leaveID==StaffLeave.leaveID,
        StaffLeaveDay.startAt<end,StaffLeaveDay.endAt>start))
    no_days=~db.exists(db.select(1).where(StaffLeaveDay.leaveID==StaffLeave.leaveID))
    return db.session.scalar(db.select(StaffLeave.leaveID).where(StaffLeave.staffID == staff_id,
        StaffLeave.status == "APPROVED", db.or_(day_match,db.and_(db.or_(StaffLeave.policyVersion==0,no_days),
            StaffLeave.startAt<end,StaffLeave.endAt>start))).limit(1)) is not None


def appointment_leave_issue(appointment, at=None):
    vet = db.session.get(Veterinarian, appointment.veterinarianID) if appointment.veterinarianID else None
    if vet is None:
        return "Lịch chưa có bác sĩ hợp lệ; cần điều phối trước."
    start, end = appointment_span(appointment)
    if staff_on_leave(vet.staffID, start.astimezone(timezone.utc), end.astimezone(timezone.utc)):
        return "Bác sĩ có nghỉ đã duyệt trùng lịch hẹn. Cần quản lý điều phối trước khi tiếp nhận."
    if at is not None and staff_on_leave(vet.staffID, at, at + timedelta(microseconds=1)):
        return "Bác sĩ đang nghỉ đã duyệt, chưa được bắt đầu ca mới."
    return None


def worker_leave_issue(staff_id, at):
    return staff_on_leave(staff_id, at, at + timedelta(microseconds=1))
