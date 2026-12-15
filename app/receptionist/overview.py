"""Read-only reception overview; no clinical or booking mutations."""
from datetime import datetime, time, timedelta
from flask import abort, request
from flask_login import current_user
from app.extensions import db
from app.models import (Appointment, OwnerProfile, Pet, User, Role, QueueEntry,
    ClinicStaff, Veterinarian, WorkingSchedule, Service, MedicalVisit)
from app.booking.appointment_policy import local_now, has_appointment_started
from app.booking.request_display import (pending_cancel_expression, pending_proposal_expression,
    pending_reschedule_expression, display_policy)
from app.booking.leave_policy import staff_on_leave
from app.booking.scheduling import LOCAL_TZ
from app import pricing

LABELS = {"PENDING":"Chờ xác nhận", "CONFIRMED":"Đã xác nhận", "CHECKED_IN":"Đã đến", "IN_PROGRESS":"Đang khám", "COMPLETED":"Hoàn tất", "CANCELLED":"Đã hủy", "NO_SHOW":"Không đến"}
COLORS = dict(zip(LABELS, ["#c58b35", "#7185d4", "#9674c7", "#388eae", "#339b78", "#c96379", "#87909f"]))


def require_reception():
    if current_user.status != "ACTIVE" or not ClinicStaff.query.filter_by(userID=current_user.userID,  status="ACTIVE").filter(ClinicStaff.has_job_role("RECEPTIONIST")).first():
        abort(403)


def vet_rows(day):
    rows = db.session.query(Veterinarian, ClinicStaff, User.fullName, WorkingSchedule).join(ClinicStaff, ClinicStaff.staffID==Veterinarian.staffID).join(User, User.userID==ClinicStaff.userID).outerjoin(WorkingSchedule, db.and_(WorkingSchedule.veterinarianID==Veterinarian.veterinarianID, WorkingSchedule.workDate==day)).filter(Veterinarian.status=="ACTIVE", ClinicStaff.status=="ACTIVE", User.status=="ACTIVE", User.roles.any(db.and_(Role.roleCode=="VETERINARIAN", Role.isActive.is_(True)))).order_by(User.fullName).all()
    result=[]
    for vet, staff, name, schedule in rows:
        shifts=[]
        if schedule and schedule.status=="AVAILABLE":
            for start,end in [(schedule.morningStartTime,schedule.morningEndTime),(schedule.afternoonStartTime,schedule.afternoonEndTime)]:
                leave=staff_on_leave(staff.staffID,datetime.combine(day,start,LOCAL_TZ),datetime.combine(day,end,LOCAL_TZ))
                shifts.append(dict(label=f"{start:%H:%M}–{end:%H:%M}", leave=leave))
        result.append(dict(name=name, shifts=shifts, status="Có lịch làm việc" if shifts and not all(s['leave'] for s in shifts) else "Không có ca khả dụng theo lịch"))
    return result


def service_rows():
    result=[]
    now=local_now()
    for service in Service.query.filter_by(status="ACTIVE").order_by(Service.name).all():
        try:
            price=pricing.quoted_price(service, now)
        except ValueError:
            price=None
        result.append(dict(name=service.name, code=service.serviceCode, price=price, duration=service.defaultDurationMinutes, bookable=service.isBookable and not service.isEmergency, emergency=service.isEmergency))
    return result


def overview_data():
    now=local_now(); today=now.date(); start=datetime.combine(today,time.min,LOCAL_TZ); end=start+timedelta(days=1)
    days=30 if request.args.get("days")=="30" else 7
    base=Appointment.query
    daily=base.filter(Appointment.scheduledDate==today)
    counts=dict(db.session.query(Appointment.status,db.func.count()).filter(Appointment.scheduledDate==today).group_by(Appointment.status).all())
    active=base.filter(Appointment.status.in_(["PENDING","CONFIRMED"]))
    flags=db.session.query(Appointment,pending_cancel_expression(Appointment.appointmentID),pending_proposal_expression(Appointment.appointmentID,now),pending_reschedule_expression(Appointment.appointmentID,now)).filter(Appointment.status.in_(["PENDING","CONFIRMED"])).all()
    attention=[]; pending=0; reasons=dict(cancel=0,reschedule=0,proposal=0,overdue=0)
    for a,c,p,r in flags:
        policy=display_policy(a,now,c,p,r)
        if policy['needs_attention']:
            attention.append(a)
            key='cancel' if c and a.status=='CONFIRMED' else 'reschedule' if r and a.status=='CONFIRMED' else 'proposal' if p else 'overdue'
            reasons[key]+=1
        elif a.status=='PENDING' and not has_appointment_started(a,now): pending+=1
    qcounts=dict(db.session.query(QueueEntry.status,db.func.count()).filter(QueueEntry.queueDate==today).group_by(QueueEntry.status).all())
    stats=dict(today=sum(counts.values()),pending=pending,waiting=qcounts.get('WAITING',0)+qcounts.get('CALLED',0),exam=base.filter_by(status='IN_PROGRESS').count(),done=MedicalVisit.query.filter(MedicalVisit.status=='COMPLETED',MedicalVisit.completedAt>=start,MedicalVisit.completedAt<end).count(),customers=OwnerProfile.query.join(User,User.userID==OwnerProfile.userID).filter(User.roles.any(Role.roleCode=='PET_OWNER')).count(),pets=Pet.query.filter_by(status='ACTIVE').count())
    first=today-timedelta(days=days-1)
    trend=dict(db.session.query(Appointment.scheduledDate,db.func.count()).filter(Appointment.scheduledDate.between(first,today)).group_by(Appointment.scheduledDate).all())
    bars=[dict(day=(first+timedelta(days=i)).strftime('%d/%m'),n=trend.get(first+timedelta(days=i),0)) for i in range(days)]
    peak=max([1]+[b['n'] for b in bars]); offset=0; segments=[]
    for key,label in LABELS.items():
        n=counts.get(key,0); portion=100*n/max(1,stats['today']); segments.append(dict(label=label,n=n,color=COLORS[key],start=offset,end=offset+portion)); offset+=portion
    rows=db.session.query(Appointment,Pet.name,db.func.coalesce(User.fullName,Pet.temporaryContactName,"Hồ sơ tạm"),Service.name).join(
        Pet,Pet.petID==Appointment.petID).outerjoin(OwnerProfile,OwnerProfile.ownerID==Pet.ownerID).outerjoin(
        User,User.userID==OwnerProfile.userID).join(Service,Service.serviceID==Appointment.serviceID).filter(
        Appointment.scheduledDate==today).order_by(db.and_(Appointment.appointmentType=="EMERGENCY",
        Appointment.status.in_(("CHECKED_IN","IN_PROGRESS"))).desc(),Appointment.startTime,Appointment.appointmentID).limit(8).all()
    return dict(today=today,now=now,days=days,stats=stats,reasons=reasons,attention=len(attention),bars=bars,peak=peak,segments=segments,rows=rows,labels=LABELS,vets=vet_rows(today),qcounts=qcounts)
