"""Read-only aggregates. Missing sources are unavailable, never fake zeroes."""
from flask import current_app
from sqlalchemy import inspect
from sqlalchemy.exc import SQLAlchemyError

from app.extensions import db
from app.models import Appointment, ClinicStaff, LeaveImpact, Service, StaffLeave, WorkingSchedule
from app.models.audit_event import AuditEvent


def table_ready(table, columns):
    try:
        inspector = inspect(db.session.connection())
        return (inspector.has_table(table.name, schema=table.schema)
                and set(columns) <= {c["name"] for c in inspector.get_columns(
                    table.name, schema=table.schema)})
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("Không thể kiểm tra cấu trúc dữ liệu quản lý")
        return False


def dashboard_summary(day):
    from app.leave_rules import status_expression
    definitions = (
        ("appointments", "Lịch hẹn hôm nay", Appointment,
         ("appointmentID", "scheduledDate", "status"),
         (Appointment.scheduledDate == day, Appointment.status.notin_(("CANCELLED", "NO_SHOW"))),
         "Không gồm lịch đã hủy hoặc không đến", "database/schema/006_booking.sql / database/migrations/008_booking_workflow.sql"),
        ("pending", "Yêu cầu chờ xác nhận", Appointment,
         ("appointmentID", "scheduledDate", "status"),
         (Appointment.scheduledDate == day, Appointment.status == "PENDING"),
         "Yêu cầu đặt hẹn hôm nay đang PENDING", "database/schema/006_booking.sql / database/migrations/008_booking_workflow.sql"),
        ("staff", "Nhân sự hoạt động", ClinicStaff, ("staffID", "status"),
         (ClinicStaff.status == "ACTIVE",), "Hồ sơ nghiệp vụ đang ACTIVE, không phải số tài khoản", "database/schema/007_clinic.sql"),
        ("services", "Dịch vụ hoạt động", Service, ("serviceID", "status"),
         (Service.status == "ACTIVE",), "Danh mục ACTIVE, không phải số dịch vụ đã thực hiện", "database/schema/007_clinic.sql"),
        ("schedules", "Bác sĩ được xếp lịch", WorkingSchedule,
         ("scheduleID", "workDate", "status"),
         (WorkingSchedule.workDate == day, WorkingSchedule.status == "AVAILABLE"),
         "Số lịch AVAILABLE hôm nay; chưa trừ ảnh hưởng nghỉ phép", "database/schema/007_clinic.sql"),
        ("leaves", "Đơn nghỉ chờ duyệt", StaffLeave, ("leaveID", "status", "deadlineAt"),
         (status_expression() == "PENDING",), "PENDING còn hiệu lực; không tính đơn đã hết hạn", "database/migrations/017_schedules_leaves.sql"),
        ("leave_impacts", "Tác động nghỉ chưa giải quyết", LeaveImpact, ("impactID", "status"),
         (LeaveImpact.status != "RESOLVED",), "OPEN và CONTACTING; cần đối chiếu dữ liệu thực tế để đóng", "database/migrations/017_schedules_leaves.sql"),
    )
    metrics = []
    for key, label, model, columns, conditions, note, script in definitions:
        value = None
        if table_ready(model.__table__, columns):
            try:
                with db.session.begin_nested():
                    value = db.session.scalar(db.select(db.func.count()).select_from(model).where(*conditions))
            except SQLAlchemyError:
                current_app.logger.exception("Không thể đọc chỉ số quản lý %s", key)
        metrics.append(dict(key=key, label=label, value=value, note=note, script=script))
    return metrics


def audit_ready():
    return table_ready(AuditEvent.__table__, AuditEvent.__table__.columns.keys())
