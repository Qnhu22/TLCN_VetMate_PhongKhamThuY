"""Owner vaccination and follow-up reminders using existing notifications, without schema changes.

Run explicitly from Flask CLI / Windows Task Scheduler, never inside a GET request.
The PostgreSQL session advisory lock serializes this command across processes.
Persist each notification BEFORE SMTP: subsequent runs never resend it. Without
delivery columns this intentionally cannot retry or prove email delivery.
"""
from contextlib import contextmanager
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

import click
from flask import current_app, render_template
from flask.cli import with_appcontext
from flask_mail import Message
from sqlalchemy.orm import aliased

from app.extensions import db, mail
from app.models import Appointment, FollowUp, MedicalVisit, Notification, OwnerProfile, Pet, Role, User, VaccinationRecord, Vaccine
from app.notifications.services import require_ready

REMINDER_TYPES = ("VACCINATION_DUE_SOON", "VACCINATION_DUE")
LOCK_ID = 867530920261211


@contextmanager
def reminder_lock():
    if db.engine.dialect.name != "postgresql":
        if not current_app.testing:
            raise RuntimeError("Nhắc chăm sóc cần PostgreSQL để khóa chống chạy đồng thời.")
        yield
        return
    with db.engine.connect() as connection:
        locked = connection.scalar(db.text("SELECT pg_try_advisory_lock(:key)"), {"key": LOCK_ID})
        if not locked:
            raise RuntimeError("Đang có một lượt xử lý nhắc tiêm khác. Thử lại sau.")
        try:
            yield
        finally:
            connection.execute(db.text("SELECT pg_advisory_unlock(:key)"), {"key": LOCK_ID})


def candidates(day):
    newer, newer_visit = aliased(VaccinationRecord), aliased(MedicalVisit)
    superseded = db.exists(db.select(1).select_from(newer).join(newer_visit,
        newer_visit.visitID == newer.visitID).where(newer.petID == VaccinationRecord.petID,
        newer.vaccineID == VaccinationRecord.vaccineID, newer_visit.status == "COMPLETED",
        newer_visit.petID == newer.petID,
        db.or_(newer.vaccinationDate > VaccinationRecord.vaccinationDate,
            db.and_(newer.vaccinationDate == VaccinationRecord.vaccinationDate,
                    newer.vaccinationID > VaccinationRecord.vaccinationID))))
    return db.select(VaccinationRecord, Pet, User, Vaccine).join(
        Pet, Pet.petID == VaccinationRecord.petID).join(
        OwnerProfile, OwnerProfile.ownerID == Pet.ownerID).join(
        User, User.userID == OwnerProfile.userID).join(
        Vaccine, Vaccine.vaccineID == VaccinationRecord.vaccineID).join(
        MedicalVisit, MedicalVisit.visitID == VaccinationRecord.visitID).where(
        MedicalVisit.status == "COMPLETED", MedicalVisit.petID == Pet.petID,
        Pet.status == "ACTIVE", User.status == "ACTIVE",
        User.roles.any(db.and_(Role.roleCode == "PET_OWNER", Role.isActive.is_(True))),
        VaccinationRecord.vaccinationDate <= day,
        VaccinationRecord.nextDueDate.between(day, day + timedelta(days=7)),
        ~superseded).order_by(VaccinationRecord.vaccinationID)


def emit_reminder(result, *, apply, send_email, owner, kind, title, content, reference_type, reference_id,
                  email_details=None):
    result["eligible"] += 1
    if Notification.query.filter_by(userID=owner.userID, type=kind,
            referenceType=reference_type, referenceID=reference_id).first():
        result["existing"] += 1
        return
    if not apply:
        return
    recipient = owner.email
    db.session.add(Notification(userID=owner.userID, type=kind, title=title, content=content,
        referenceType=reference_type, referenceID=reference_id, isRead=False))
    db.session.commit()  # Reserve the event before SMTP; never retry automatically.
    result["created"] += 1
    if send_email:
        try:
            presentation = email_details or dict(intro=content, details=[],
                next_step="Vui lòng đăng nhập VetMate để xem hồ sơ và thông tin lịch hẹn, hoặc liên hệ phòng khám để được hỗ trợ.",
                notice=None)
            greeting = f"Xin chào {owner.fullName or 'Quý khách'},"
            lines = ["VETMATE | PHÒNG KHÁM THÚ Y", title, "", greeting, "", presentation["intro"], ""]
            lines.extend(f"{label}: {value}" for label, value in presentation["details"])
            lines.extend(["", presentation["next_step"]])
            if presentation.get("notice"):
                lines.extend(["", presentation["notice"]])
            lines.extend(["", "Trân trọng,", "Phòng khám thú y VetMate", "Email được gửi tự động từ hệ thống VetMate."])
            mail.send(Message(subject=f"VetMate · {title}", recipients=[recipient], body="\n".join(lines),
                html=render_template("notifications/reminder_email.html", title=title,
                    recipient_name=owner.fullName or "Quý khách", **presentation)))
            result["email_sent"] += 1
        except Exception:
            result["email_failed"] += 1
            current_app.logger.exception("Không gửi được email nhắc %s #%s", reference_type, reference_id)


def follow_up_candidates():
    return db.select(FollowUp, Pet, User).join(MedicalVisit,
        MedicalVisit.visitID == FollowUp.visitID).join(Pet, Pet.petID == FollowUp.petID).join(
        OwnerProfile, OwnerProfile.ownerID == Pet.ownerID).join(User, User.userID == OwnerProfile.userID).where(
        MedicalVisit.status == "COMPLETED", MedicalVisit.petID == Pet.petID,
        FollowUp.status.in_(("UPCOMING", "OVERDUE")), Pet.status == "ACTIVE", User.status == "ACTIVE",
        User.roles.any(db.and_(Role.roleCode == "PET_OWNER", Role.isActive.is_(True))))


def follow_up_reminders(result, day, apply, send_email):
    from app.booking.follow_ups import ready
    if not ready():
        return
    ids = [row[0].followUpID for row in db.session.execute(follow_up_candidates()).all()]
    for follow_id in ids:
        item = db.session.execute(follow_up_candidates().where(FollowUp.followUpID == follow_id)).first()
        if item is None:
            continue
        row, pet, owner = item
        appointment = row.appointment
        if appointment and appointment.petID != pet.petID:
            continue
        if appointment and appointment.status in ("CHECKED_IN", "IN_PROGRESS", "COMPLETED"):
            continue
        if appointment and appointment.status == "PENDING":
            continue  # Never present an unconfirmed request as a booked visit.
        if appointment and appointment.status == "CONFIRMED":
            delta = (appointment.scheduledDate - day).days
            if delta > 7:
                continue
            stage = "OVERDUE" if delta < 0 else "DUE" if delta == 0 else "SOON"
            # Keep a separate event after rescheduling, without adding columns.
            version = f"{appointment.scheduledDate:%Y%m%d}{appointment.startTime:%H%M}"
            kind = f"FOLLOW_UP_APPT_{stage}_{version}"
            title = "Kiểm tra lịch tái khám đã qua" if delta < 0 else "Nhắc lịch tái khám đã xác nhận"
            content = (f"{pet.name}: lịch {appointment.appointmentCode}, {appointment.scheduledDate:%d/%m/%Y} "
                f"lúc {appointment.startTime:%H:%M}. " + ("Lịch chưa được ghi nhận tiếp nhận. Vui lòng liên hệ phòng khám."
                    if delta < 0 else "Vui lòng đưa thú cưng đến để lễ tân tiếp nhận."))
            ref_type, ref_id = "APPOINTMENT", appointment.appointmentID
        else:
            delta = (row.scheduledDate - day).days
            if delta > 7:
                continue
            stage = "OVERDUE" if delta < 0 else "DUE" if delta == 0 else "SOON"
            kind = f"FOLLOW_UP_BOOKING_{stage}"
            if appointment:
                kind = f"FOLLOW_UP_REBOOK_{stage}_{appointment.appointmentID}"
            title = "Đề nghị tái khám đã quá ngày" if delta < 0 else "Nhắc đặt lịch tái khám"
            content = (f"{pet.name}: ngày bác sĩ đề nghị {row.scheduledDate:%d/%m/%Y}. "
                "Chưa có lịch tái khám còn hiệu lực. Vui lòng đặt lịch hoặc liên hệ lễ tân; đây chưa phải lịch đã xác nhận.")
            ref_type, ref_id = "FOLLOW_UP", row.followUpID
        emit_reminder(result, apply=apply, send_email=send_email, owner=owner,
            kind=kind, title=title, content=content, reference_type=ref_type, reference_id=ref_id)


def run_reminders(*, apply=False, send_email=False, day=None):
    if send_email and not apply:
        raise ValueError("Gửi email cần --apply.")
    if send_email and not current_app.testing:
        if not current_app.config.get("MAIL_SERVER") or not current_app.config.get("MAIL_DEFAULT_SENDER"):
            raise RuntimeError("Cần cấu hình MAIL_SERVER và MAIL_DEFAULT_SENDER trước khi gửi nhắc chăm sóc.")
        if current_app.config.get("MAIL_SUPPRESS_SEND"):
            raise RuntimeError("MAIL_SUPPRESS_SEND đang bật; chưa thực hiện gửi nhắc chăm sóc.")
    day = day or datetime.now(ZoneInfo("Asia/Ho_Chi_Minh")).date()
    result = {"eligible": 0, "created": 0, "existing": 0, "email_sent": 0, "email_failed": 0}
    with reminder_lock():
        require_ready()
        # Materialize IDs, then recheck eligibility before each committed event.
        ids = [row[0].vaccinationID for row in db.session.execute(candidates(day)).all()]
        for record_id in ids:
            item = db.session.execute(candidates(day).where(
                VaccinationRecord.vaccinationID == record_id)).first()
            if item is None:
                continue
            record, pet, owner, vaccine = item
            kind = REMINDER_TYPES[1] if record.nextDueDate == day else REMINDER_TYPES[0]
            title = "Hôm nay đến hạn tiêm phòng" if record.nextDueDate == day else "Sắp đến hạn tiêm phòng"
            content = (f"{pet.name} · {vaccine.name}: ngày tiêm tiếp theo {record.nextDueDate:%d/%m/%Y}. "
                "Vui lòng liên hệ phòng khám hoặc đặt lịch. Đây là lời nhắc, chưa phải lịch hẹn đã xác nhận.")
            emit_reminder(result, apply=apply, send_email=send_email, owner=owner, kind=kind,
                title=title, content=content, reference_type="VACCINATION", reference_id=record_id,
                email_details=dict(
                    intro=f"VetMate xin nhắc bạn về ngày tiêm phòng tiếp theo của {pet.name}, theo thông tin đã được bác sĩ ghi nhận trong hồ sơ.",
                    details=[("Thú cưng", pet.name), ("Vaccine", vaccine.name),
                        ("Ngày tiêm gần nhất", record.vaccinationDate.strftime("%d/%m/%Y")),
                        ("Ngày tiêm tiếp theo", record.nextDueDate.strftime("%d/%m/%Y"))],
                    next_step="Vui lòng đăng nhập VetMate để đặt lịch phù hợp, hoặc liên hệ phòng khám để được hỗ trợ sắp xếp lịch tiêm.",
                    notice="Đây là lời nhắc theo hồ sơ tiêm phòng, chưa phải lịch hẹn đã được xác nhận. Vui lòng kiểm tra trạng thái lịch sau khi đặt."))
        follow_up_reminders(result, day, apply, send_email)
        db.session.rollback()  # Release read transaction; all intended writes committed above.
    return result


@click.command("vaccination-reminders")
@click.option("--apply", is_flag=True, help="Lưu thông báo. Bỏ tùy chọn này để chỉ kiểm tra số lượng.")
@click.option("--send-email", is_flag=True, help="Gửi email cho thông báo mới; cần --apply, không tự gửi lại.")
@with_appcontext
def vaccination_reminders(apply, send_email):
    """Nhắc tiêm và tái khám: trước 7 ngày/ngày đến hạn theo ngày Việt Nam."""
    try:
        result = run_reminders(apply=apply, send_email=send_email)
    except (RuntimeError, ValueError) as error:
        raise click.ClickException(str(error)) from error
    click.echo(("Đã xử lý" if apply else "Chỉ kiểm tra, chưa ghi/gửi") + f": {result}")
    if result["email_failed"]:
        raise click.ClickException("Có email gửi lỗi. Thông báo web đã lưu; không tự gửi lại email.")
