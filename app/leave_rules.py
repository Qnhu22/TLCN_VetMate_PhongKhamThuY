"""BR-L01–17: immutable working-day snapshots and effective expiration."""
from datetime import datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo
from flask import abort
from sqlalchemy import case, exists
from app.extensions import db
from app.models import StaffLeave, StaffLeaveDay, LeaveCoverage, Veterinarian, WorkingSchedule

LOCAL_TZ=ZoneInfo('Asia/Ho_Chi_Minh')
TIME_KEYS=('morningStartTime','morningEndTime','afternoonStartTime','afternoonEndTime')


def now():
    return datetime.now(timezone.utc)


def aware(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


def require_schema():
    from app.manager.queries import table_ready
    for model in (StaffLeave,StaffLeaveDay,LeaveCoverage):
        if not table_ready(model.__table__,model.__table__.columns.keys()):
            abort(503,description='Chưa có chính sách nghỉ 24 giờ. Chạy database/migrations/QLPK_09_leave_policy.sql trước các SQL giai đoạn 5.')


def deadline(row):
    return aware(row.deadlineAt or row.startAt)


def effective_status(row,at=None):
    return 'EXPIRED' if row.status=='PENDING' and deadline(row)<=(at or now()) else row.status


def status_expression(at=None):
    return case((db.and_(StaffLeave.status=='PENDING',db.func.coalesce(StaffLeave.deadlineAt,StaffLeave.startAt)<=(at or now())),'EXPIRED'),else_=StaffLeave.status)


def days(row):
    return db.session.scalars(db.select(StaffLeaveDay).where(StaffLeaveDay.leaveID==row.leaveID).order_by(StaffLeaveDay.workDate)).all() if row.leaveID else []


def ranges(row):
    if hasattr(row,'_proposed_days'):
        return [(p['startAt'],p['endAt']) for p in row._proposed_days]
    saved=days(row)
    if saved:return [(aware(d.startAt),aware(d.endAt)) for d in saved]
    if row.policyVersion==1:
        abort(503,description='Đơn chính sách mới thiếu ngày nghỉ thực tế; cần kiểm tra dữ liệu, không suy đoán khoảng nghỉ.')
    return [(aware(row.startAt),aware(row.endAt))]  # Explicit legacy compatibility only.


def overlaps_leave(row,start,end):
    return any(a<end and b>start for a,b in ranges(row))


def build_days(staff_id,first,last,effective_from=None):
    if last<first or (last-first).days>=366:
        raise ValueError('Chọn khoảng ngày hợp lệ, tối đa 366 ngày mỗi đơn.')
    vet=db.session.scalar(db.select(Veterinarian).where(Veterinarian.staffID==staff_id))
    if vet is None:raise ValueError('Chưa có hồ sơ bác sĩ phù hợp.')
    schedules=db.session.scalars(db.select(WorkingSchedule).where(WorkingSchedule.veterinarianID==vet.veterinarianID,
        WorkingSchedule.workDate.between(first,last),WorkingSchedule.status=='AVAILABLE').order_by(WorkingSchedule.workDate)).all()
    result=[]
    for schedule in schedules:
        start=datetime.combine(schedule.workDate,schedule.morningStartTime,LOCAL_TZ).astimezone(timezone.utc)
        end=datetime.combine(schedule.workDate,schedule.afternoonEndTime,LOCAL_TZ).astimezone(timezone.utc)
        if effective_from:
            start=max(start,effective_from)
            if start>=end:continue
            # A request during lunch starts at the next real working session.
            lunch_begin=datetime.combine(schedule.workDate,schedule.morningEndTime,LOCAL_TZ).astimezone(timezone.utc)
            lunch_end=datetime.combine(schedule.workDate,schedule.afternoonStartTime,LOCAL_TZ).astimezone(timezone.utc)
            if lunch_begin<=start<lunch_end:start=lunch_end
        result.append(dict(scheduleID=schedule.scheduleID,workDate=schedule.workDate,startAt=start,endAt=end,
                           **{key:getattr(schedule,key) for key in TIME_KEYS}))
    if not result:raise ValueError('Không có ngày làm AVAILABLE phù hợp trong khoảng chọn.')
    return result


def validate_snapshots(row):
    saved=days(row)
    if row.policyVersion!=1 or not saved:
        raise ValueError('Đơn cũ chưa có snapshot theo BR-L01–17. Không duyệt suy đoán; hủy/từ chối và gửi lại, hoặc quản lý ghi nhận đột xuất hợp lệ.')
    for day in saved:
        current=db.session.get(WorkingSchedule,day.scheduleID)
        owner=db.session.get(Veterinarian,current.veterinarianID) if current else None
        if (not current or current.status!='AVAILABLE' or current.workDate!=day.workDate
            or not owner or owner.staffID!=row.staffID
            or any(getattr(current,key)!=getattr(day,key) for key in TIME_KEYS)):
            raise ValueError('Lịch phân công đã thay đổi so với lúc gửi. Không tự đổi ý nghĩa đơn; cần gửi lại.')


def ensure_no_overlap(staff_id,proposed,exclude_id=None):
    rows=db.session.scalars(db.select(StaffLeave).where(StaffLeave.staffID==staff_id,
        StaffLeave.leaveID!=(exclude_id or 0),status_expression().in_(('PENDING','APPROVED')))).all()
    for row in rows:
        if any(overlaps_leave(row,p['startAt'],p['endAt']) for p in proposed):
            raise ValueError('Ngày nghỉ thực tế trùng đơn đang chờ còn hiệu lực hoặc đã duyệt.')


def add_days(row,proposed):
    db.session.flush()
    for values in proposed:db.session.add(StaffLeaveDay(leaveID=row.leaveID,**values))
    db.session.flush()


def lock_dates(first,last):
    from app.booking.scheduling import lock_booking_day
    if last<first or (last-first).days>=366:raise ValueError('Khoảng nghỉ quá dài; chia thành đơn tối đa 366 ngày.')
    for n in range((last-first).days+1):lock_booking_day(first+timedelta(days=n))


def guard_schedule_change(row,values):
    if row is None:return
    changed_hours=any(getattr(row,key)!=values[key] for key in TIME_KEYS)
    changed_status=row.status!=values['status']
    if not changed_hours and not changed_status:return
    require_schema()
    query=db.select(StaffLeave,StaffLeaveDay).join(StaffLeaveDay,StaffLeaveDay.leaveID==StaffLeave.leaveID).where(
        StaffLeaveDay.scheduleID==row.scheduleID,status_expression().in_(('PENDING','APPROVED')))
    for leave,day in db.session.execute(query):
        if effective_status(leave)=='PENDING' or changed_hours:
            raise ValueError(f'Lịch là nguồn của đơn nghỉ #{leave.leaveID}. Không đổi giờ/trạng thái âm thầm; xử lý đơn trước.')
    plans=db.session.execute(db.select(StaffLeave).join(StaffLeaveDay,StaffLeaveDay.leaveID==StaffLeave.leaveID)
        .join(LeaveCoverage,LeaveCoverage.leaveDayID==StaffLeaveDay.leaveDayID).where(
            LeaveCoverage.veterinarianID==row.veterinarianID,StaffLeaveDay.workDate==row.workDate,
            StaffLeave.status=='APPROVED',StaffLeaveDay.endAt>now())).all()
    if plans:raise ValueError('Bác sĩ đang nằm trong phương án thay thế đã duyệt; không thay đổi lịch làm mất khả dụng.')


def approved_leave_windows(staff_ids, first, last):
    """Bulk equivalent of staff_on_leave, including its conservative legacy fallback."""
    from app.booking.leave_policy import aware
    if not staff_ids:
        return {}
    start = datetime.combine(first, time.min, LOCAL_TZ).astimezone(timezone.utc)
    end = datetime.combine(last + timedelta(days=1), time.min, LOCAL_TZ).astimezone(timezone.utc)
    query = db.select(StaffLeave.staffID, StaffLeave.startAt, StaffLeave.endAt, StaffLeave.policyVersion,
        StaffLeaveDay.startAt, StaffLeaveDay.endAt).outerjoin(StaffLeaveDay, StaffLeaveDay.leaveID == StaffLeave.leaveID)
    query = query.where(StaffLeave.staffID.in_(set(staff_ids)), StaffLeave.status == 'APPROVED',
        db.or_(db.and_(StaffLeave.startAt < end, StaffLeave.endAt > start),
               db.and_(StaffLeaveDay.startAt < end, StaffLeaveDay.endAt > start)))
    windows = {}
    for staff_id, parent_start, parent_end, policy, saved_start, saved_end in db.session.execute(query):
        spans = windows.setdefault(staff_id, set())
        if saved_start is not None:
            spans.add((aware(saved_start), aware(saved_end)))
        if policy == 0 or saved_start is None:
            spans.add((aware(parent_start), aware(parent_end)))
    return windows


def leave_overlaps_windows(staff_id, day, values, windows):
    for start_key, end_key in ((TIME_KEYS[0], TIME_KEYS[1]), (TIME_KEYS[2], TIME_KEYS[3])):
        start = datetime.combine(day, values[start_key], LOCAL_TZ).astimezone(timezone.utc)
        end = datetime.combine(day, values[end_key], LOCAL_TZ).astimezone(timezone.utc)
        if any(a < end and b > start for a, b in windows.get(staff_id, ())):
            return True
    return False


def schedule_display_status(staff_id, row, windows):
    """Derive calendar availability without changing the assigned schedule.

    Approved snapshots can cover separate sessions or only part of a session.
    Lunch-only leave does not make working time unavailable.
    """
    spans = sorted(windows.get(staff_id, ()))
    sessions = [
        (datetime.combine(row.workDate, getattr(row, start_key), LOCAL_TZ).astimezone(timezone.utc),
         datetime.combine(row.workDate, getattr(row, end_key), LOCAL_TZ).astimezone(timezone.utc))
        for start_key, end_key in ((TIME_KEYS[0], TIME_KEYS[1]), (TIME_KEYS[2], TIME_KEYS[3]))
    ]
    on_leave = any(a < end and b > start for start, end in sessions for a, b in spans)

    def covered(start, end):
        cursor = start
        for a, b in spans:
            if a > cursor:
                break
            if b > cursor:
                cursor = b
            if cursor >= end:
                return True
        return False

    if row.status != 'AVAILABLE':
        code, label = 'UNAVAILABLE', 'Không khả dụng'
    elif not on_leave:
        code, label = 'AVAILABLE', 'Được phân công'
    elif all(covered(start, end) for start, end in sessions):
        code, label = 'ON_LEAVE', 'Nghỉ phép'
    else:
        code, label = 'PARTIAL_LEAVE', 'Nghỉ phép một phần'
    return {'code': code, 'label': label, 'on_leave': on_leave}
