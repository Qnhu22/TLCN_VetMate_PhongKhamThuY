from app.extensions import db
from app.models import AppointmentRequest, User
from app.booking.appointment_policy import get_appointment_policy
from sqlalchemy.orm import aliased


def pending_cancel_expression(appointment_id):
    return db.exists().where(db.and_(AppointmentRequest.appointmentID == appointment_id, AppointmentRequest.requestType == "CANCEL", AppointmentRequest.status == "PENDING"))


def pending_proposal_expression(appointment_id, now=None):
    return db.exists().where(db.and_(AppointmentRequest.appointmentID == appointment_id, AppointmentRequest.requestType == "CHANGE_PROPOSAL", AppointmentRequest.status == "PENDING", AppointmentRequest.expiresAt > (now if now is not None else db.func.clock_timestamp())))


def pending_reschedule_expression(appointment_id, now=None):
    return db.exists().where(db.and_(AppointmentRequest.appointmentID == appointment_id, AppointmentRequest.requestType == "RESCHEDULE", AppointmentRequest.status == "PENDING", AppointmentRequest.expiresAt > (now if now is not None else db.func.clock_timestamp())))


def display_policy(a, now, pending=False, proposal=False, reschedule=False):
    policy = get_appointment_policy(a, now)
    if pending and a.status == "CONFIRMED":
        policy.update(group="attention", needs_attention=True, attention_label="Chờ xử lý yêu cầu hủy", attention_reason="Lịch vẫn được giữ cho đến khi lễ tân xử lý yêu cầu hủy.")
    if proposal and a.status in ("PENDING", "CONFIRMED"):
        policy.update(group="attention", needs_attention=True, attention_label="Chờ phản hồi đề xuất", attention_reason="Lịch hiện tại được giữ nguyên trong thời gian chờ phản hồi.")
    if reschedule and a.status == "CONFIRMED":
        policy.update(group="attention", needs_attention=True, attention_label="Chờ xử lý yêu cầu đổi lịch", attention_reason="Lịch hiện tại vẫn được giữ nguyên.")
    return policy


def request_history(appointment_id):
    sender, receiver = aliased(User), aliased(User)
    return (db.session.query(AppointmentRequest, sender.fullName, receiver.fullName)
            .join(sender, sender.userID == AppointmentRequest.requestedByUserID)
            .outerjoin(receiver, receiver.userID == AppointmentRequest.respondedByUserID)
            .filter(AppointmentRequest.appointmentID == appointment_id)
            .order_by(AppointmentRequest.createdAt.desc(), AppointmentRequest.requestID.desc()).all())
