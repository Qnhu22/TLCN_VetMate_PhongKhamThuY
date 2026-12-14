from flask import abort

from app.extensions import db
from app.models import ClinicStaff, StaffLeave
from app import leave_rules as rules
from app.audit import record_event
from datetime import timedelta


def create_leave(staff_id, data):
    rules.require_schema()
    from app.manager.staff_service import lock_management
    lock_management()
    rules.lock_dates(data['first'],data['last'])
    db.session.execute(db.select(ClinicStaff).where(ClinicStaff.staffID == staff_id).with_for_update()).scalar_one()
    proposed=rules.build_days(staff_id,data['first'],data['last'])
    submitted=rules.now()
    if proposed[0]['startAt']-submitted<timedelta(hours=24):
        raise ValueError('Phải gửi trước ca làm đầu tiên ít nhất 24 giờ. Nghỉ sát giờ liên hệ quản lý để ghi nhận đột xuất.')
    rules.ensure_no_overlap(staff_id,proposed)
    row=StaffLeave(staffID=staff_id,status='PENDING',leaveType='NORMAL',policyVersion=1,
        recordedByStaffID=staff_id,createdAt=submitted,deadlineAt=proposed[0]['startAt'],
        requestedStartDate=data['first'],requestedEndDate=data['last'],reason=data['reason'],
        startAt=proposed[0]['startAt'],endAt=proposed[-1]['endAt'])
    db.session.add(row)
    rules.add_days(row,proposed)
    record_event('CREATE','STAFF_LEAVE',row.leaveID,actor_role='VETERINARIAN',
                 after={'status':'PENDING','leaveType':'NORMAL','startAt':row.startAt,'endAt':row.endAt})
    from app.notifications.services import leave_submitted
    leave_submitted(row)
    db.session.commit()


def cancel_leave(staff_id, leave_id):
    rules.require_schema()
    leave = db.session.scalar(db.select(StaffLeave).where(
        StaffLeave.leaveID == leave_id, StaffLeave.staffID == staff_id
    ).with_for_update())
    if leave is None:
        abort(404)
    if rules.effective_status(leave)=='EXPIRED':
        if leave.status=='PENDING':
            leave.status='EXPIRED'
            record_event('STATUS_CHANGE','STAFF_LEAVE',leave.leaveID,actor_role='VETERINARIAN',
                         before={'status':'PENDING'},after={'status':'EXPIRED'})
            db.session.commit()
        abort(409,description='Đơn đã hết hạn, không được tự hủy.')
    if leave.status != "PENDING":
        abort(409, description="Chỉ có thể hủy yêu cầu đang chờ duyệt.")
    leave.status = "CANCELLED"
    record_event('CANCEL','STAFF_LEAVE',leave.leaveID,actor_role='VETERINARIAN',before={'status':'PENDING'},after={'status':'CANCELLED'})
    db.session.commit()
