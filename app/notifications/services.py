"""Staff notification events. Caller owns the business transaction and commit."""
from flask import abort
from sqlalchemy import inspect

from app.extensions import db
from app.models import ClinicStaff, Notification, Role, User, Veterinarian


def is_ready():
    table = Notification.__table__
    inspector = inspect(db.session.connection())
    return (
        inspector.has_table(table.name, schema=table.schema)
        and set(table.columns.keys()) <= {
            c["name"] for c in inspector.get_columns(table.name, schema=table.schema)}
    )


def require_ready():
    if not is_ready():
        abort(503, description="Chưa có cấu trúc thông báo phù hợp. Kiểm tra database/migrations/014_notifications.sql và 033_vaccination_courses_reminders.sql.")


def active_staff_users(role, permissions, staff_id=None):
    query = db.select(User).join(ClinicStaff, ClinicStaff.userID == User.userID).where(
        User.status == "ACTIVE", ClinicStaff.status == "ACTIVE", ClinicStaff.staffType == role,
        User.roles.any(db.and_(Role.roleCode == role, Role.isActive.is_(True))))
    if staff_id is not None:
        query = query.where(ClinicStaff.staffID == staff_id)
    if role == "VETERINARIAN":
        query = query.join(Veterinarian, Veterinarian.staffID == ClinicStaff.staffID).where(
            Veterinarian.status == "ACTIVE")
    return [user for user in db.session.scalars(query).unique()
            if all(user.has_permission(code) for code in permissions)]


def publish(users, kind, title, content, reference_type, reference_id):
    users = {user.userID: user for user in users}
    if not users:
        return
    require_ready()
    for user_id in users:
        db.session.add(Notification(userID=user_id, type=kind, title=title, content=content,
            referenceType=reference_type, referenceID=reference_id, isRead=False))


def doctor_users(staff_id, *permissions):
    if staff_id is None:
        return []
    return active_staff_users("VETERINARIAN", permissions, staff_id)


def manager_users():
    return active_staff_users("CLINIC_MANAGER", ("QLPK_LEAVE_VIEW", "QLPK_LEAVE_REVIEW"))


def admin_users():
    query = db.select(User).where(
        User.status == "ACTIVE",
        User.roles.any(db.and_(Role.roleCode == "SYSTEM_ADMIN", Role.isActive.is_(True))),
    )
    return list(db.session.scalars(query).unique())


def publish_admin_event(kind, title, content, reference_type=None, reference_id=None):
    """Create an admin notification in the caller's transaction when ready."""
    if not is_ready():
        return
    if (reference_type is None) != (reference_id is None):
        reference_type, reference_id = None, None
    publish(admin_users(), kind, title[:200], content, reference_type, reference_id)


def unfinished_visits(vet, day):
    """One web reminder per primary doctor/visit, serialized on the doctor row.

    Called by the existing notification polling endpoint; caller commits.
    Reading a reminder must not create another one on the next poll.
    """
    from app.models import Appointment, MedicalVisit, VisitVeterinarian
    if not inspect(db.session.connection()).has_table("medicalVisits", schema="medical"):
        return
    users = doctor_users(vet.staffID, "VISIT_VIEW_ASSIGNED")
    if not users:
        return
    db.session.scalar(db.select(Veterinarian.veterinarianID).where(
        Veterinarian.veterinarianID == vet.veterinarianID).with_for_update())
    rows = db.session.execute(db.select(MedicalVisit, Appointment).join(Appointment,
        Appointment.appointmentID == MedicalVisit.appointmentID).join(VisitVeterinarian,
        VisitVeterinarian.visitID == MedicalVisit.visitID).where(
        VisitVeterinarian.veterinarianID == vet.veterinarianID,
        VisitVeterinarian.participationRole == "PRIMARY",
        Appointment.veterinarianID == vet.veterinarianID,
        Appointment.petID == MedicalVisit.petID, Appointment.status == "IN_PROGRESS",
        MedicalVisit.status == "DRAFT", MedicalVisit.visitDate < day)).all()
    for visit, appointment in rows:
        kind = "VET_EMERGENCY_UNFINISHED" if appointment.appointmentType == "EMERGENCY" else "VET_VISIT_UNFINISHED"
        for user in users:
            exists = db.session.scalar(db.select(Notification.notificationID).where(
                Notification.userID == user.userID,
                Notification.type.in_(("VET_EMERGENCY_UNFINISHED", "VET_VISIT_UNFINISHED")),
                Notification.referenceType == "MEDICAL_VISIT", Notification.referenceID == visit.visitID).limit(1))
            if exists is not None:
                continue
            emergency = appointment.appointmentType == "EMERGENCY"
            publish([user], kind, "Ca cấp cứu chưa hoàn tất từ ngày trước" if emergency else "Ca khám chưa hoàn tất từ ngày trước",
                f"Ca {visit.visitCode} bắt đầu ngày {visit.visitDate:%d/%m/%Y} vẫn chưa hoàn tất. "
                "Vui lòng kiểm tra bệnh án và xử lý theo thực tế."
                + (" Ca cấp cứu còn mở có thể chặn tiếp nhận ca mới." if emergency else ""),
                "MEDICAL_VISIT", visit.visitID)


def leave_submitted(leave):
    publish(manager_users(), "MANAGER_LEAVE_SUBMITTED", "Có đơn nghỉ mới cần xét duyệt",
        f"Đơn nghỉ #{leave.leaveID}. Mở chi tiết để kiểm tra thời gian và phương án bố trí.",
        "STAFF_LEAVE", leave.leaveID)


def leave_reviewed(leave):
    approved = leave.status == "APPROVED"
    publish(doctor_users(leave.staffID, "VET_LEAVE_VIEW_SELF"),
        "VET_LEAVE_APPROVED" if approved else "VET_LEAVE_REJECTED",
        "Đơn nghỉ đã được duyệt" if approved else "Đơn nghỉ đã bị từ chối",
        f"Đơn nghỉ #{leave.leaveID}. Mở đơn nghỉ để xem kết quả xét duyệt.",
        "STAFF_LEAVE", leave.leaveID)


def leave_impact_opened(impact):
    publish(manager_users(), "MANAGER_LEAVE_IMPACT", "Có tác động nghỉ phép cần điều phối",
        f"Đơn nghỉ #{impact.leaveID} có tác động #{impact.impactID} chưa được xử lý.",
        "LEAVE_IMPACT", impact.impactID)


def schedule_changed(schedule, created):
    vet = db.session.get(Veterinarian, schedule.veterinarianID)
    if vet is None:
        return
    publish(doctor_users(vet.staffID, "VET_SCHEDULE_VIEW_SELF"),
        "VET_SCHEDULE_CREATED" if created else "VET_SCHEDULE_UPDATED",
        "Bạn được phân công lịch làm việc" if created else "Lịch làm việc của bạn đã thay đổi",
        f"Lịch ngày {schedule.workDate:%d/%m/%Y}. Mở lịch làm việc để xem phân công hiện tại.",
        "WORKING_SCHEDULE", schedule.scheduleID)


def appointment_coordinated(appointment, previous_vet_id, *, confirmed=False):
    for vet_id in {previous_vet_id, appointment.veterinarianID} - {None}:
        vet = db.session.get(Veterinarian, vet_id)
        if vet is None:
            continue
        if appointment.status == "CANCELLED":
            title = "Lịch khám được phân công đã bị hủy"
        elif vet_id != appointment.veterinarianID:
            title = "Lịch khám đã được chuyển sang bác sĩ khác"
        elif confirmed:
            title = "Bạn được phân công lịch khám đã xác nhận"
        elif vet_id != previous_vet_id:
            title = "Bạn được điều phối tiếp nhận lịch khám"
        else:
            title = "Thời gian lịch khám của bạn đã thay đổi"
        publish(doctor_users(vet.staffID, "APPOINTMENT_VIEW_ASSIGNED"),
            "VET_APPOINTMENT_CONFIRMED" if confirmed and vet_id == appointment.veterinarianID
            else "VET_APPOINTMENT_COORDINATED", title,
            f"Lịch {appointment.appointmentCode}. Kiểm tra danh sách lịch khám được phân công hiện tại.",
            "APPOINTMENT", appointment.appointmentID)


def diagnostic_assigned(order):
    publish(doctor_users(order.performedByStaffID, "DIAGNOSTIC_ORDER_VIEW", "DIAGNOSTIC_RESULT_UPDATE"),
        "VET_DIAGNOSTIC_ASSIGNED", "Bạn được giao thực hiện chỉ định",
        f"Chỉ định #{order.diagnosticOrderID}. Mở chi tiết để xem nội dung được phân công.",
        "DIAGNOSTIC_ORDER", order.diagnosticOrderID)


def follow_up_recommended(row):
    from app.models import OwnerProfile, Pet
    owner = db.session.scalar(db.select(User).join(OwnerProfile,
        OwnerProfile.userID == User.userID).join(Pet, Pet.ownerID == OwnerProfile.ownerID).where(
        Pet.petID == row.petID, Pet.status == "ACTIVE", User.status == "ACTIVE",
        User.roles.any(db.and_(Role.roleCode == "PET_OWNER", Role.isActive.is_(True)))))
    if owner is None or Notification.query.filter_by(userID=owner.userID,
            type="FOLLOW_UP_RECOMMENDED", referenceType="FOLLOW_UP", referenceID=row.followUpID).first():
        return
    pet = db.session.get(Pet, row.petID)
    publish([owner], "FOLLOW_UP_RECOMMENDED", "Có đề nghị tái khám",
        f"{pet.name}: bác sĩ đề nghị tái khám ngày {row.scheduledDate:%d/%m/%Y}. "
        "Mở hồ sơ để xem và đặt lịch. Đây chưa phải lịch hẹn đã xác nhận.", "FOLLOW_UP", row.followUpID)


def emergency_assigned(row, previous_vet_id):
    for vet_id in {previous_vet_id, row.veterinarianID} - {None}:
        vet = db.session.get(Veterinarian, vet_id)
        if vet:
            assigned = vet_id == row.veterinarianID
            publish(doctor_users(vet.staffID,"APPOINTMENT_VIEW_ASSIGNED"),"VET_EMERGENCY_ASSIGNED",
                "Có ca cấp cứu cần tiếp nhận" if assigned else "Ca cấp cứu đã được điều phối lại",
                f"Lượt {row.appointmentCode}. " + ("Kiểm tra danh sách chờ và tiếp nhận theo phân công." if assigned else "Liên hệ lễ tân khi cần đối chiếu."),
                "APPOINTMENT",row.appointmentID)


def emergency_waiting(row):
    publish(active_staff_users("RECEPTIONIST",()),"EMERGENCY_WAITING","Cấp cứu chưa có bác sĩ phụ trách",
        f"Lượt {row.appointmentCode} đã đến, cần điều phối ngay. Không tự bỏ ca đang thực hiện.","APPOINTMENT",row.appointmentID)
    publish(active_staff_users("CLINIC_MANAGER",("QLPK_APPOINTMENT_VIEW",)),"MANAGER_EMERGENCY_WAITING",
        "Cấp cứu cần hỗ trợ điều phối",f"Lượt {row.appointmentCode} đang chờ phân công bác sĩ phù hợp.","APPOINTMENT",row.appointmentID)
    from app.models import WorkingSchedule
    for schedule in WorkingSchedule.query.filter_by(workDate=row.scheduledDate,isEmergencyLead=True,status="AVAILABLE").all():
        vet=db.session.get(Veterinarian,schedule.veterinarianID)
        if vet:
            publish(doctor_users(vet.staffID,"VET_SCHEDULE_VIEW_SELF"),"VET_EMERGENCY_COORDINATION",
                "Có cấp cứu cần phối hợp điều phối",f"Lượt {row.appointmentCode} chưa được phân công. Liên hệ lễ tân để phối hợp; không tự bỏ ca đang thực hiện.",
                "WORKING_SCHEDULE",schedule.scheduleID)


def emergency_cancelled(row):
    vet=db.session.get(Veterinarian,row.veterinarianID) if row.veterinarianID else None
    if vet:
        publish(doctor_users(vet.staffID,"APPOINTMENT_VIEW_ASSIGNED"),"VET_EMERGENCY_CANCELLED",
            "Đã ngừng lượt tiếp nhận cấp cứu",f"Lượt {row.appointmentCode} đã ngừng tiếp nhận trước khi bắt đầu khám. Liên hệ lễ tân để đối chiếu.","APPOINTMENT",row.appointmentID)
