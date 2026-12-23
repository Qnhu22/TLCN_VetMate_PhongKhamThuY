import secrets
from flask import abort, g, jsonify, request, session, url_for
from flask_login import current_user, login_required
from app.extensions import db
from app.models import (Notification, Appointment, Pet, OwnerProfile, ClinicStaff,
    Veterinarian, WorkingSchedule, StaffLeave, LeaveImpact, DiagnosticOrder, VisitVeterinarian,
    VaccinationRecord, MedicalVisit, FollowUp)
from app.notifications import notifications_bp
from app.notifications.services import require_ready


def role():
    if current_user.status != "ACTIVE":
        abort(403)
    view = request.args.get("view", "owner")
    if view == "admin":
        if not current_user.has_role("SYSTEM_ADMIN"):
            abort(403)
        return "admin"
    if view in ("manager", "veterinarian"):
        role_code = "CLINIC_MANAGER" if view == "manager" else "VETERINARIAN"
        if not current_user.has_role(role_code):
            abort(403)
        staff = ClinicStaff.query.filter_by(userID=current_user.userID,
            status="ACTIVE").filter(ClinicStaff.has_job_role(role_code)).first()
        if staff is None:
            abort(403)
        g.notification_staff = staff
        if view == "veterinarian":
            vet = Veterinarian.query.filter_by(staffID=staff.staffID, status="ACTIVE").first()
            if vet is None or not any(current_user.has_permission(p) for p in (
                    "VET_DASHBOARD_VIEW", "VET_SCHEDULE_VIEW_SELF", "VET_LEAVE_VIEW_SELF",
                    "APPOINTMENT_VIEW_ASSIGNED", "DIAGNOSTIC_ORDER_VIEW", "VISIT_VIEW_ASSIGNED")):
                abort(403)
            g.notification_veterinarian = vet
        elif not any(current_user.has_permission(p) for p in (
                "QLPK_DASHBOARD_VIEW", "QLPK_LEAVE_VIEW", "QLPK_APPOINTMENT_VIEW")):
            abort(403)
        return view
    if view == "receptionist":
        if current_user.has_role("RECEPTIONIST") and ClinicStaff.query.filter_by(userID=current_user.userID, status="ACTIVE").filter(ClinicStaff.has_job_role("RECEPTIONIST")).first():
            if not current_user.has_permission("REC_NOTIFICATION_MANAGE"):
                abort(403)
            return "receptionist"
    elif view in ("owner", "booking") and current_user.has_role("PET_OWNER"):
        if not current_user.has_permission("OWNER_NOTIFICATION_MANAGE"):
            abort(403)
        return "booking"
    abort(403)


def owned(view):
    q = Notification.query.filter_by(userID=current_user.userID)
    # Waiting alerts represent current work, not a permanent claim that a case
    # is unassigned. Preserve records while hiding resolved alerts and badges.
    waiting_emergency = db.exists().where(Appointment.appointmentID == Notification.referenceID,
        Appointment.appointmentType == "EMERGENCY", Appointment.status == "CHECKED_IN",
        Appointment.veterinarianID.is_(None))
    q = q.filter(db.or_(Notification.type.notin_(("EMERGENCY_WAITING", "MANAGER_EMERGENCY_WAITING")),
        db.and_(Notification.referenceType == "APPOINTMENT", waiting_emergency)))
    if view == "admin":
        return q.filter(Notification.type.startswith("ADMIN_", autoescape=True))
    if view == "manager":
        allowed=[]
        if all(current_user.has_permission(p) for p in ("QLPK_LEAVE_VIEW", "QLPK_LEAVE_REVIEW")):
            allowed.extend((db.and_(Notification.referenceType == "STAFF_LEAVE", db.exists().where(
                StaffLeave.leaveID == Notification.referenceID)),db.and_(Notification.referenceType == "LEAVE_IMPACT", db.exists().where(
                LeaveImpact.impactID == Notification.referenceID))))
        if current_user.has_permission("QLPK_APPOINTMENT_VIEW"):
            allowed.append(db.and_(Notification.type=="MANAGER_EMERGENCY_WAITING",Notification.referenceType=="APPOINTMENT",
                db.exists().where(Appointment.appointmentID==Notification.referenceID,Appointment.appointmentType=="EMERGENCY")))
        return q.filter(Notification.type.startswith("MANAGER_", autoescape=True),db.or_(*allowed) if allowed else db.false())
    if view == "veterinarian":
        staff_id, vet_id = g.notification_staff.staffID, g.notification_veterinarian.veterinarianID
        # Older coordination events reference the lead's schedule. Match their
        # exact generated case-code prefix without exposing unassigned records.
        coordination_pending = db.exists(db.select(1).select_from(Appointment).join(WorkingSchedule,
            WorkingSchedule.workDate == Appointment.scheduledDate).where(
            WorkingSchedule.scheduleID == Notification.referenceID,
            WorkingSchedule.veterinarianID == vet_id, WorkingSchedule.isEmergencyLead.is_(True),
            WorkingSchedule.status == "AVAILABLE", Appointment.appointmentType == "EMERGENCY",
            Appointment.status == "CHECKED_IN", Appointment.veterinarianID.is_(None),
            db.func.substr(Notification.content, 1, db.func.length(Appointment.appointmentCode) + len("Lượt "))
                == db.literal("Lượt ") + Appointment.appointmentCode))
        q = q.filter(db.or_(Notification.type != "VET_EMERGENCY_COORDINATION",
            db.and_(Notification.referenceType == "WORKING_SCHEDULE", coordination_pending)))
        allowed = []
        if current_user.has_permission("VISIT_VIEW_ASSIGNED"):
            allowed.append(db.and_(Notification.referenceType == "MEDICAL_VISIT", db.exists(
                db.select(1).select_from(MedicalVisit).join(VisitVeterinarian,
                    VisitVeterinarian.visitID == MedicalVisit.visitID).where(
                    MedicalVisit.visitID == Notification.referenceID,
                    MedicalVisit.status == "DRAFT",
                    VisitVeterinarian.veterinarianID == vet_id,
                    VisitVeterinarian.participationRole == "PRIMARY"))))
        if current_user.has_permission("VET_LEAVE_VIEW_SELF"):
            allowed.append(db.and_(Notification.referenceType == "STAFF_LEAVE", db.exists().where(
                StaffLeave.leaveID == Notification.referenceID, StaffLeave.staffID == staff_id)))
        if current_user.has_permission("VET_SCHEDULE_VIEW_SELF"):
            allowed.append(db.and_(Notification.referenceType == "WORKING_SCHEDULE", db.exists().where(
                WorkingSchedule.scheduleID == Notification.referenceID, WorkingSchedule.veterinarianID == vet_id)))
        if current_user.has_permission("APPOINTMENT_VIEW_ASSIGNED"):
            # A removed assignee may read the generic reassignment notice, but its
            # target URL is withheld unless the appointment is still in scope.
            allowed.append(Notification.referenceType == "APPOINTMENT")
        if current_user.has_permission("DIAGNOSTIC_ORDER_VIEW"):
            allowed.append(db.and_(Notification.referenceType == "DIAGNOSTIC_ORDER", db.exists(
                db.select(1).select_from(DiagnosticOrder).join(VisitVeterinarian,
                    VisitVeterinarian.visitID == DiagnosticOrder.visitID).where(
                    DiagnosticOrder.diagnosticOrderID == Notification.referenceID,
                    DiagnosticOrder.performedByStaffID == staff_id,
                    VisitVeterinarian.veterinarianID == vet_id))))
        return q.filter(Notification.type.startswith("VET_", autoescape=True),
            db.or_(*allowed) if allowed else db.false())
    vaccine_notice = Notification.type.startswith("VACCINATION_", autoescape=True)
    follow_notice = Notification.type.startswith("FOLLOW_UP_", autoescape=True)
    if view == "booking":
        q=q.filter(Notification.type!="EMERGENCY_WAITING")
        follow_scope = db.exists(db.select(1).select_from(FollowUp).join(
            MedicalVisit, MedicalVisit.visitID == FollowUp.visitID).join(Pet, Pet.petID == FollowUp.petID).join(
            OwnerProfile, OwnerProfile.ownerID == Pet.ownerID).where(
            FollowUp.followUpID == Notification.referenceID, Notification.referenceType == "FOLLOW_UP",
            MedicalVisit.status == "COMPLETED", MedicalVisit.petID == Pet.petID,
            OwnerProfile.userID == current_user.userID))
        appointment_scope = db.exists(db.select(1).select_from(Appointment).join(Pet,
            Pet.petID == Appointment.petID).join(OwnerProfile, OwnerProfile.ownerID == Pet.ownerID).where(
            Notification.referenceType == "APPOINTMENT", Appointment.appointmentID == Notification.referenceID,
            OwnerProfile.userID == current_user.userID))
        q = q.filter(db.or_(~follow_notice, follow_scope, appointment_scope))
        vaccine_scope = db.exists(db.select(1).select_from(VaccinationRecord).join(
            Pet, Pet.petID == VaccinationRecord.petID).join(
            OwnerProfile, OwnerProfile.ownerID == Pet.ownerID).join(
            MedicalVisit, MedicalVisit.visitID == VaccinationRecord.visitID).where(
            VaccinationRecord.vaccinationID == Notification.referenceID,
            Notification.referenceType == "VACCINATION", OwnerProfile.userID == current_user.userID,
            MedicalVisit.petID == Pet.petID, MedicalVisit.status == "COMPLETED"))
        q = q.filter(db.or_(~vaccine_notice, vaccine_scope))
    else:
        q = q.filter(~vaccine_notice, ~follow_notice)
    return q.filter(~Notification.type.startswith("VET_", autoescape=True),
                    ~Notification.type.startswith("MANAGER_", autoescape=True))


def target(n, view):
    if view == "admin":
        if n.referenceType == "USER" and n.referenceID:
            from app.models import User
            if db.session.get(User, n.referenceID) is not None:
                return url_for("admin.user_detail", user_id=n.referenceID)
        return url_for("admin.system_audit")
    if view == "manager":
        if n.type == "MANAGER_EMERGENCY_WAITING" and n.referenceType == "APPOINTMENT":
            return url_for("receptionist.emergency_detail",appointment_id=n.referenceID)
        if n.referenceType == "STAFF_LEAVE":
            return url_for("manager.leave_detail", leave_id=n.referenceID)
        if n.referenceType == "LEAVE_IMPACT":
            impact = db.session.get(LeaveImpact, n.referenceID)
            if impact:
                return url_for("manager.leave_impacts", leave=impact.leaveID, status="UNRESOLVED")
        return None
    if view == "veterinarian":
        if n.referenceType == "MEDICAL_VISIT":
            return url_for("veterinarian.visit_detail", visit_id=n.referenceID)
        if n.referenceType == "STAFF_LEAVE":
            return url_for("veterinarian.leaves")
        if n.referenceType == "WORKING_SCHEDULE":
            row = db.session.get(WorkingSchedule, n.referenceID)
            if row:
                return url_for("veterinarian.working_schedules", date=row.workDate.isoformat())
        if n.referenceType == "DIAGNOSTIC_ORDER":
            return url_for("veterinarian.diagnostic_detail", order_id=n.referenceID)
        if n.referenceType == "APPOINTMENT":
            from app.veterinarian.visits import appointment_query
            row = appointment_query(g.notification_veterinarian.veterinarianID).filter_by(
                appointmentID=n.referenceID).first()
            if row:
                return url_for("veterinarian.appointment_detail", appointment_id=n.referenceID)
        return None
    if view == "booking" and n.referenceType == "FOLLOW_UP":
        row = db.session.get(FollowUp, n.referenceID)
        if row and Pet.query.join(OwnerProfile).filter(Pet.petID == row.petID,
                OwnerProfile.userID == current_user.userID).first():
            return url_for("pets.health", pet_id=row.petID) + f"#follow-up-{row.followUpID}"
        return None
    if view == "booking" and n.referenceType == "VACCINATION":
        record = db.session.get(VaccinationRecord, n.referenceID)
        if record:
            pet = Pet.query.join(OwnerProfile).filter(Pet.petID == record.petID,
                OwnerProfile.userID == current_user.userID).first()
            if pet:
                return url_for("pets.health", pet_id=pet.petID) + f"#vaccination-{record.vaccinationID}"
        return None
    if view == "receptionist" and n.type == "EMERGENCY_WAITING" and n.referenceType == "APPOINTMENT":
        return url_for("receptionist.emergency_detail",appointment_id=n.referenceID)
    if n.referenceType == "SHOP_ORDER" and n.referenceID:
        sql='SELECT 1 FROM billing.orders o JOIN medical."ownerProfiles" p ON p."ownerID"=o."ownerID" WHERE o."orderID"=:id'
        if view == 'booking': sql+=' AND p."userID"=:uid'
        if not db.session.execute(db.text(sql),dict(id=n.referenceID,uid=current_user.userID)).scalar(): return None
        if n.type == 'SHOP_RETURN_REQUEST':
            return url_for('shop.return_request' if view=='booking' else 'receptionist.return_review',oid=n.referenceID)
        return url_for('shop.order_detail' if view=='booking' else 'receptionist.shop_order_detail',order_id=n.referenceID)
    if n.referenceType != "APPOINTMENT" or not n.referenceID:
        return None
    q = Appointment.query.filter_by(appointmentID=n.referenceID)
    if view == "booking":
        q = q.join(Pet, Appointment.petID == Pet.petID).join(OwnerProfile, Pet.ownerID == OwnerProfile.ownerID).filter(OwnerProfile.userID == current_user.userID)
    if q.first() is None:
        return None
    return url_for(view + ".appointment_detail", appointment_id=n.referenceID)


def notification_item(n, view):
    url = target(n, view)
    item = dict(id=str(n.notificationID), title=n.title, kind=n.referenceType, type=n.type,
                content=n.content, read=n.isRead, created=n.createdAt.isoformat(), url=url)
    item['actionLabel'] = ('Xem đơn hàng' if n.referenceType == 'SHOP_ORDER' else 'Xem hồ sơ tái khám' if n.referenceType == 'FOLLOW_UP' else 'Xem hồ sơ tiêm' if n.referenceType == 'VACCINATION' else 'Xem chi tiết' if view in ('manager', 'veterinarian', 'admin') else 'Xem lịch hẹn')
    if n.referenceType == 'SHOP_ORDER' and url:
        order = db.session.execute(db.text('SELECT "orderCode", "deliveryMethod", "createdAt" FROM billing.orders WHERE "orderID"=:id'), {'id': n.referenceID}).mappings().first()
        if order:
            lines = db.session.execute(db.text('SELECT "productName", "variantLabel", quantity FROM billing."orderItems" WHERE "orderID"=:id ORDER BY "productID"'), {'id': n.referenceID}).mappings().all()
            item['order'] = dict(id=str(n.referenceID), code=order['orderCode'], method=order['deliveryMethod'], created=order['createdAt'].isoformat(), lines=[dict(name=r['productName'], variant=r['variantLabel'], quantity=int(r['quantity'])) for r in lines[:2]], extra=max(0,len(lines)-2))
            prefix = f"Đơn {order['orderCode']}: "
            if item['content'].startswith(prefix):
                item['content'] = item['content'][len(prefix):]
    return item


def response(data):
    r = jsonify(data)
    r.headers["Cache-Control"] = "no-store"
    return r


@notifications_bp.get("")
@login_required
def index():
    view = role()
    require_ready()
    if view == "veterinarian":
        from app.notifications.services import unfinished_visits
        from app.veterinarian.validation import today
        unfinished_visits(g.notification_veterinarian, today())
        db.session.commit()
    token = session.get("notification_csrf")
    if not token:
        token = secrets.token_urlsafe(32)
        session["notification_csrf"] = token
    page = min(max(request.args.get("page", 1, type=int) or 1, 1), 100000)
    per_page = 10 if view == "admin" else 20
    q = owned(view)
    unread = q.filter_by(isRead=False).count()
    rows = q.order_by(Notification.createdAt.desc(), Notification.notificationID.desc()).offset((page-1)*per_page).limit(per_page+1).all()
    return response(dict(csrf=token, unread=unread, more=len(rows)>per_page, items=[notification_item(n, view) for n in rows[:per_page]]))


@notifications_bp.post("/read")
@login_required
def mark_read():
    view = role()
    require_ready()
    expected = session.get("notification_csrf", "")
    supplied = request.headers.get("X-CSRF-Token", "")
    if not expected or not supplied.isascii() or not secrets.compare_digest(expected, supplied):
        abort(403)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        abort(400)
    q = owned(view)
    if data.get("all") is not True:
        raw = data.get("id")
        if not isinstance(raw, str) or not raw.isascii() or not raw.isdecimal() or len(raw)>19 or not 0<int(raw)<=9223372036854775807:
            abort(400)
        q = q.filter_by(notificationID=int(raw))
        if q.first() is None:
            abort(404)
    q.filter_by(isRead=False).update({Notification.isRead: True,
        Notification.readAt: db.case((Notification.createdAt > db.func.now(), Notification.createdAt),
                                    else_=db.func.now())}, synchronize_session=False)
    db.session.commit()
    return response(dict(ok=True))
