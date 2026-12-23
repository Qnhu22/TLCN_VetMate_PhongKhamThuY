"""Scheduled care reminders with durable email state; no writes from GET requests."""
from contextlib import contextmanager
from hashlib import sha256
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

import click
from werkzeug.exceptions import HTTPException
from flask import current_app
from flask.cli import with_appcontext
from flask_mail import Message
from sqlalchemy.orm import aliased

from app.extensions import db, mail
from app.models import Appointment, FollowUp, MedicalVisit, Notification, OwnerProfile, Pet, Role, User, VaccinationRecord, Vaccine
from app.notifications.services import require_ready

REMINDER_TYPES = ("VACCINATION_DUE_SOON", "VACCINATION_DUE")
LOCK_ID = 867530920261211


def vaccination_version(record):
    target = record.nextAppointment
    active = target and target.status in ('PENDING','CONFIRMED','CHECKED_IN','IN_PROGRESS')
    due = target.scheduledDate if active and target.status == 'CONFIRMED' else record.nextDueDate
    identity = '|'.join(map(str,(due,target.appointmentID,target.status,target.scheduledDate,target.startTime))) if active else str(due)
    return due, sha256(identity.encode()).hexdigest()[:10]


def booking_url(record_id):
    from urllib.parse import urlsplit
    base = urlsplit(current_app.config.get('PUBLIC_BASE_URL', 'http://127.0.0.1:5000'))
    if base.scheme not in ('http','https') or not base.netloc:
        raise ValueError('PUBLIC_BASE_URL phải là URL http/https của website.')
    adapter = current_app.url_map.bind(base.netloc, script_name=base.path or '/', url_scheme=base.scheme)
    return adapter.build('booking.create_appointment', {'vaccinationID':record_id}, force_external=True)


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
        VaccinationRecord.nextDueDate.is_not(None),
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
    presentation = email_details or dict(intro=content, details=[],
        next_step="Vui lòng đăng nhập VetMate để xem hồ sơ và đặt lịch, hoặc liên hệ phòng khám.", notice=None)
    db.session.add(Notification(userID=owner.userID, type=kind, title=title, content=content,
        referenceType=reference_type, referenceID=reference_id, isRead=False,
        emailDelivery=dict(status='PENDING', attempts=0, presentation=presentation)))
    db.session.commit()
    result["created"] += 1


def deliver_pending(result, *, retry_uncertain=False, day=None):
    import smtplib
    from datetime import timezone
    from app.vaccination import is_latest
    now = datetime.now(timezone.utc)
    day = day or datetime.now(ZoneInfo('Asia/Ho_Chi_Minh')).date()
    rows = db.session.scalars(db.select(Notification).where(Notification.emailDelivery.is_not(None),
        db.or_(Notification.type.startswith('VACCINATION_', autoescape=True),
               Notification.type.startswith('FOLLOW_UP_', autoescape=True))).order_by(Notification.notificationID)).all()
    for notice in rows:
        state = dict(notice.emailDelivery or {})
        status = state.get('status')
        if status in ('SENT', 'CANCELLED') or state.get('attempts', 0) >= 5:
            continue
        if status in ('SENDING', 'UNKNOWN') and not retry_uncertain:
            if status == 'SENDING':
                notice.emailDelivery = {**state, 'status':'UNKNOWN', 'error':'Tiến trình dừng trong lúc gửi; cần đối chiếu hộp thư trước khi gửi lại.'}
                db.session.commit()
            continue
        if status == 'FAILED' and state.get('nextAttemptAt') and datetime.fromisoformat(state['nextAttemptAt']) > now:
            continue
        owner = db.session.get(User, notice.userID)
        if not owner or owner.status != 'ACTIVE' or not owner.has_role('PET_OWNER'):
            continue
        if notice.referenceType == 'FOLLOW_UP':
            from app.booking.follow_ups import can_book as follow_can_book
            follow = db.session.get(FollowUp, notice.referenceID)
            pet = db.session.get(Pet, follow.petID) if follow else None
            profile = db.session.get(OwnerProfile, pet.ownerID) if pet and pet.ownerID else None
            source = db.session.get(MedicalVisit, follow.visitID) if follow else None
            if not (follow and pet and pet.status == 'ACTIVE' and profile and profile.userID == owner.userID
                    and source and source.status == 'COMPLETED' and follow_can_book(follow)):
                notice.emailDelivery = {**state,'status':'CANCELLED'}
                db.session.commit()
                continue
        elif notice.referenceType == 'APPOINTMENT':
            target = db.session.get(Appointment, notice.referenceID)
            pet = db.session.get(Pet, target.petID) if target else None
            profile = db.session.get(OwnerProfile, pet.ownerID) if pet and pet.ownerID else None
            if not (target and target.status == 'CONFIRMED' and pet and pet.status == 'ACTIVE'
                    and profile and profile.userID == owner.userID
                    and notice.type.endswith(f'{target.scheduledDate:%Y%m%d}{target.startTime:%H%M}')):
                notice.emailDelivery = {**state,'status':'CANCELLED'}
                db.session.commit()
                continue
        if notice.referenceType == 'VACCINATION':
            record = db.session.get(VaccinationRecord, notice.referenceID)
            pet = db.session.get(Pet, record.petID) if record else None
            profile = db.session.get(OwnerProfile, pet.ownerID) if pet and pet.ownerID else None
            target = record.nextAppointment if record else None
            due, version = vaccination_version(record) if record else (None,None)
            if (not record or not pet or pet.status != 'ACTIVE' or not profile or profile.userID != owner.userID
                    or not is_latest(record) or not due or (target and target.status in ('CHECKED_IN','IN_PROGRESS'))
                    or (state.get('presentation',{}).get('dueDate') and state['presentation']['dueDate'] != str(due))):
                notice.emailDelivery = {**state, 'status':'CANCELLED'}
                db.session.commit()
                continue
            if state.get('presentation',{}).get('version') and state['presentation']['version'] != version:
                notice.emailDelivery = {**state,'status':'CANCELLED'}
                db.session.commit()
                continue
            delta = (due-day).days
            stage = 'OVERDUE' if delta < 0 else 'DUE' if delta == 0 else 'SOON'
            if (delta > 7 or (state.get('presentation',{}).get('stage') and state['presentation']['stage'] != stage)):
                notice.emailDelivery = {**state,'status':'CANCELLED'}
                db.session.commit()
                continue
        sending = False
        accepted = False
        send_error = None
        attempts = state.get('attempts', 0)+1
        try:
            presentation = state['presentation']
            greeting = f"Xin chào {owner.fullName or 'Quý khách'},"
            lines = ["VETMATE | PHÒNG KHÁM THÚ Y", notice.title, "", greeting, "", presentation['intro'], ""]
            lines.extend(f"{label}: {value}" for label,value in presentation['details'])
            lines.extend(['',presentation['next_step'],presentation.get('notice') or '', 'Phòng khám thú y VetMate'])
            if presentation.get('action_url'):
                lines.extend(['Đặt lịch / xem lịch tiêm: '+presentation['action_url']])
            body = current_app.jinja_env.get_template('notifications/reminder_email.html').render(
                title=notice.title, recipient_name=owner.fullName or 'Quý khách', **presentation)
            import os
            if os.getenv("BREVO_API_KEY", "").strip() or os.getenv("RESEND_API_KEY", "").strip():
                from app.auth.email_service import _deliver_email
                notice.emailDelivery = {**state,'status':'SENDING','attempts':attempts}
                db.session.commit()
                sending = True
                _deliver_email(f'VetMate · {notice.title}', owner.email, '\n'.join(lines), html_body=body)
                accepted = True
            else:
                message = Message(subject=f'VetMate · {notice.title}', recipients=[owner.email], body='\n'.join(lines), html=body)
                message.msgId = f'<vetmate-reminder-{notice.notificationID}@vetmate.local>'
                with mail.connect() as connection:
                    notice.emailDelivery = {**state,'status':'SENDING','attempts':attempts}
                    db.session.commit()
                    sending = True
                    try:
                        connection.send(message)
                    except Exception as error:
                        send_error = error
                        raise
                    accepted = True
        except Exception as error:
            if accepted:
                # SMTP accepted DATA; a failing QUIT must not trigger another email.
                current_app.logger.warning('SMTP đã nhận email nhưng đóng kết nối lỗi, notificationID=%s',
                    notice.notificationID, exc_info=True)
            else:
                error = send_error or error
                db.session.rollback()
                # Keep the send error even if Flask-Mail's QUIT raises another one.
                uncertain = sending and not isinstance(error,(smtplib.SMTPRecipientsRefused,smtplib.SMTPSenderRefused,
                    smtplib.SMTPAuthenticationError,smtplib.SMTPDataError,smtplib.SMTPConnectError))
                notice.emailDelivery = {**state,'status':'UNKNOWN' if uncertain else 'FAILED','attempts':attempts,
                    'nextAttemptAt':(now+timedelta(minutes=min(30*2**(attempts-1),1440))).isoformat(),
                    'error':type(error).__name__}
                db.session.commit()
                result['email_failed'] += 1
                current_app.logger.error('Gửi nhắc chăm sóc lỗi, notificationID=%s',notice.notificationID,
                    exc_info=(type(error),error,error.__traceback__))
                continue
        notice.emailDelivery = {**state,'status':'SENT','attempts':attempts,'sentAt':datetime.now(timezone.utc).isoformat()}
        db.session.commit()
        result['email_sent'] += 1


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


def run_reminders(*, apply=False, send_email=False, day=None, retry_uncertain=False):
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
        from app.vaccination import require_schema, is_latest
        require_schema()
        require_ready()
        # Materialize IDs, then recheck eligibility before each committed event.
        ids = [row[0].vaccinationID for row in db.session.execute(candidates(day)).all()]
        for record_id in ids:
            item = db.session.execute(candidates(day).where(
                VaccinationRecord.vaccinationID == record_id)).first()
            if item is None:
                continue
            record, pet, owner, vaccine = item
            if not is_latest(record):
                continue
            appointment = record.nextAppointment
            if appointment and appointment.status in ('CHECKED_IN','IN_PROGRESS'):
                continue
            due, version = vaccination_version(record)
            delta = (due-day).days
            if delta > 7:
                continue
            stage = 'OVERDUE' if delta < 0 else 'DUE' if delta == 0 else 'SOON'
            kind = f'VACCINATION_{stage}_{due:%Y%m%d}_{version}'
            title = 'Mũi tiêm đã quá ngày dự kiến' if delta < 0 else 'Hôm nay đến hạn tiêm phòng' if delta == 0 else 'Sắp đến hạn tiêm phòng'
            status_text = (f'Lịch {appointment.appointmentCode} đã xác nhận, lúc {appointment.startTime:%H:%M}.'
                if appointment and appointment.status == 'CONFIRMED' else 'Yêu cầu đặt lịch đang chờ xác nhận.'
                if appointment and appointment.status == 'PENDING' else 'Chưa có lịch hẹn còn hiệu lực. Vui lòng đặt lịch hoặc liên hệ phòng khám.')
            content = f'{pet.name} · {vaccine.name}: ngày dự kiến {due:%d/%m/%Y}. {status_text}'
            legacy = REMINDER_TYPES[1] if delta == 0 else REMINDER_TYPES[0]
            if delta >= 0 and Notification.query.filter_by(userID=owner.userID,type=legacy,
                    referenceType='VACCINATION',referenceID=record_id).filter(Notification.content.contains(f'{due:%d/%m/%Y}')).first():
                result['existing'] += 1
                continue
            emit_reminder(result, apply=apply, send_email=send_email, owner=owner, kind=kind,
                title=title, content=content, reference_type="VACCINATION", reference_id=record_id,
                email_details=dict(
                    intro=f"VetMate xin nhắc bạn về ngày tiêm phòng tiếp theo của {pet.name}, theo thông tin đã được bác sĩ ghi nhận trong hồ sơ.",
                    dueDate=str(due), version=version, stage=stage,
                    action_url=booking_url(record_id),
                    details=[("Thú cưng", pet.name), ("Vaccine", vaccine.name),
                        ('Mũi gần nhất',str(record.doseNumber) if record.doseNumber else 'Hồ sơ trước khi quản lý đợt tiêm'),
                        ("Ngày tiêm gần nhất", record.vaccinationDate.strftime("%d/%m/%Y")),
                        ("Ngày tiêm tiếp theo", due.strftime("%d/%m/%Y"))],
                    next_step="Vui lòng đăng nhập VetMate để đặt lịch phù hợp, hoặc liên hệ phòng khám để được hỗ trợ sắp xếp lịch tiêm.",
                    notice=status_text))
        follow_up_reminders(result, day, apply, send_email)
        if apply and send_email:
            deliver_pending(result, retry_uncertain=retry_uncertain, day=day)
        deliveries = db.session.scalars(db.select(Notification.emailDelivery).where(Notification.emailDelivery.is_not(None)))
        result['email_pending'] = 0
        result['email_needs_review'] = 0
        for state in deliveries:
            if state.get('status') in ('PENDING','FAILED') and state.get('attempts',0) < 5:
                result['email_pending'] += 1
            if state.get('status') in ('SENDING','UNKNOWN') or (state.get('status') == 'FAILED' and state.get('attempts',0) >= 5):
                result['email_needs_review'] += 1
        db.session.rollback()  # Release read transaction; all intended writes committed above.
    return result


@click.command("vaccination-reminders")
@click.option("--apply", is_flag=True, help="Lưu thông báo. Bỏ tùy chọn này để chỉ kiểm tra số lượng.")
@click.option("--send-email", is_flag=True, help="Gửi email và thử lại lỗi xác định chưa gửi, tối đa 5 lượt; cần --apply.")
@click.option("--retry-uncertain", is_flag=True, help="Chỉ dùng sau khi đối chiếu hộp thư: thử lại email chưa rõ kết quả gửi.")
@with_appcontext
def vaccination_reminders(apply, send_email, retry_uncertain):
    """Nhắc tiêm và tái khám: trước 7 ngày/ngày đến hạn theo ngày Việt Nam."""
    if retry_uncertain and not (apply and send_email):
        raise click.ClickException('--retry-uncertain cần --apply --send-email và phải đối chiếu hộp thư trước.')
    try:
        result = run_reminders(apply=apply, send_email=send_email, retry_uncertain=retry_uncertain)
    except (RuntimeError, ValueError, HTTPException) as error:
        raise click.ClickException(str(error)) from error
    click.echo(("Đã xử lý" if apply else "Chỉ kiểm tra, chưa ghi/gửi") + f": {result}")
    if result["email_failed"]:
        raise click.ClickException("Có email lỗi. FAILED sẽ thử lại có giãn cách; UNKNOWN cần đối chiếu hộp thư, không tự gửi lại.")
