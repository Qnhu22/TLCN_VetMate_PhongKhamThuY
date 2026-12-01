from functools import wraps
from datetime import datetime, time, timedelta, timezone

from flask import abort, flash, redirect, render_template, request, url_for, current_app
from flask_login import current_user
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager.staff_routes import pagination
from app.manager.schedule_service import doctor_choices, positive_id, parse_day
from app.manager import leave_service as service
from app import leave_rules as rules
from app.booking.scheduling import available_slots
from app.models import (Appointment, ClinicStaff, LeaveImpact, OwnerProfile, Pet, Service,
                        StaffLeave, StaffLeaveDay, User, WorkingSchedule, MedicalVisit, VisitVeterinarian, DiagnosticOrder, Veterinarian)


def leave_required(permission):
    def decorate(view):
        @wraps(view)
        @manager_required(permission)
        def wrapped(*args, **kwargs):
            service.require_schema(write=request.method=="POST")
            return view(*args,**kwargs)
        return wrapped
    return decorate


def failure(error):
    db.session.rollback()
    if isinstance(error,IntegrityError):
        return "Dữ liệu vừa thay đổi hoặc bị trùng. Tải lại để đối chiếu."
    if isinstance(error,SQLAlchemyError):
        current_app.logger.exception("Không thể lưu duyệt nghỉ/điều phối")
        return "Không thể lưu. Toàn bộ thay đổi và nhật ký đã được hoàn tác."
    return str(error)


def filter_range(query, column):
    try:
        start=parse_day(request.args['from']) if request.args.get('from') else None
        end=parse_day(request.args['to']) if request.args.get('to') else None
        if start and end and end<start:
            raise ValueError("Khoảng lọc không hợp lệ.")
        if start:query=query.where(column>=start)
        if end:query=query.where(column<=end)
    except ValueError as error:
        abort(400,description=str(error))
    return query


@manager_bp.get('/leaves')
@leave_required('QLPK_LEAVE_VIEW')
def leaves():
    status=request.args.get('status','PENDING')
    if status not in ('','PENDING','APPROVED','REJECTED','CANCELLED','EXPIRED'):
        abort(400)
    query=db.select(StaffLeave,User.fullName).join(ClinicStaff,ClinicStaff.staffID==StaffLeave.staffID).join(User,User.userID==ClinicStaff.userID)
    if status:query=query.where(rules.status_expression()==status)
    if request.args.get('staff'):
        try:staff_id=positive_id(request.args['staff'])
        except ValueError as error:abort(400,description=str(error))
        query=query.where(StaffLeave.staffID==staff_id)
    # Filter overlap with the selected local dates, not UTC date casts.
    from app.booking.scheduling import LOCAL_TZ
    try:
        start=parse_day(request.args['from']) if request.args.get('from') else None
        end=parse_day(request.args['to']) if request.args.get('to') else None
        if start and end and end<start:raise ValueError('Khoảng lọc không hợp lệ.')
        if start or end:
            actual=[StaffLeaveDay.leaveID==StaffLeave.leaveID]
            legacy=[StaffLeave.policyVersion==0]
            if start:
                boundary=datetime.combine(start,time.min,LOCAL_TZ).astimezone(timezone.utc)
                actual.append(StaffLeaveDay.endAt>boundary);legacy.append(StaffLeave.endAt>boundary)
            if end:
                boundary=datetime.combine(end+timedelta(days=1),time.min,LOCAL_TZ).astimezone(timezone.utc)
                actual.append(StaffLeaveDay.startAt<boundary);legacy.append(StaffLeave.startAt<boundary)
            query=query.where(db.or_(db.exists(db.select(1).where(*actual)),db.and_(*legacy)))
    except ValueError as error:abort(400,description=str(error))
    return render_template('manager/leaves.html',selected_status=status,
        pagination=pagination(query.order_by(StaffLeave.createdAt.desc(),StaffLeave.leaveID.desc()),request.args.get('page',1,type=int) or 1),
        staff=db.session.execute(db.select(ClinicStaff,User.fullName).join(User,User.userID==ClinicStaff.userID).order_by(User.fullName)).all())


@manager_bp.get('/leaves/<int:leave_id>')
@leave_required('QLPK_LEAVE_VIEW')
def leave_detail(leave_id):
    row=service.get_leave(leave_id)
    staff=db.session.get(ClinicStaff,row.staffID)
    appointments,schedules=service.affected(row)
    vet=service.vet_for_leave(row)
    # Administrative identifiers only; no chief complaint, diagnosis or results.
    cases=[] if vet is None else db.session.execute(db.select(MedicalVisit.visitID,MedicalVisit.visitCode,MedicalVisit.visitDate)
        .join(VisitVeterinarian,VisitVeterinarian.visitID==MedicalVisit.visitID).where(
            VisitVeterinarian.veterinarianID==vet.veterinarianID,MedicalVisit.status=='DRAFT')).all()
    processing=db.session.scalars(db.select(DiagnosticOrder.diagnosticOrderID).where(
        DiagnosticOrder.performedByStaffID==row.staffID,DiagnosticOrder.status=='PROCESSING')).all()
    from app.manager.leave_coverage import requirements
    from app.models import LeaveCoverage,StaffLeaveDay
    coverage=requirements(row,appointments,schedules) if rules.effective_status(row)=='PENDING' and row.policyVersion==1 else []
    saved=db.session.execute(db.select(LeaveCoverage,User.fullName,StaffLeaveDay.workDate).join(StaffLeaveDay,StaffLeaveDay.leaveDayID==LeaveCoverage.leaveDayID)
        .join(Veterinarian,Veterinarian.veterinarianID==LeaveCoverage.veterinarianID)
        .join(ClinicStaff,ClinicStaff.staffID==Veterinarian.staffID).join(User,User.userID==ClinicStaff.userID)
        .where(LeaveCoverage.leaveDayID.in_([d.leaveDayID for d in rules.days(row)]))).all()
    # Open work is relevant to review only during the leave window or when an affected
    # appointment has already arrived/started; today's draft is not a future conflict.
    show_open_work = bool(cases or processing) and (
        rules.aware(row.startAt) <= service.now() < rules.aware(row.endAt)
        or any(a.status in ('CHECKED_IN', 'IN_PROGRESS') for a in appointments))
    reviewer_name = db.session.scalar(db.select(User.fullName).join(ClinicStaff, ClinicStaff.userID == User.userID)
        .where(ClinicStaff.staffID == row.reviewedByStaffID)) if row.reviewedByStaffID else None
    saved_service_names = dict(db.session.execute(db.select(Service.serviceID, Service.name)
        .where(Service.serviceID.in_({p.serviceID for p, _, _ in saved if p.serviceID}))).all()) if saved else {}
    return render_template('manager/leave_detail.html',row=row,staff=staff,user=db.session.get(User,staff.userID),
        show_open_work=show_open_work, reviewer_name=reviewer_name, saved_service_names=saved_service_names,
        coverage=coverage,saved_coverage=saved,doctor_names={v.veterinarianID:name for v,name in doctor_choices()},
        appointments=appointments,schedules=schedules,cases=cases,processing=processing,revision=service.token(row),
        impacts=db.session.scalars(db.select(LeaveImpact).where(LeaveImpact.leaveID==leave_id).order_by(LeaveImpact.impactID)).all())


@manager_bp.route('/leaves/emergency',methods=['GET','POST'])
@leave_required('QLPK_LEAVE_EMERGENCY')
def emergency_leave_create():
    if not current_user.has_permission('QLPK_LEAVE_VIEW'):abort(403)
    error=None;coverage=[];proposed=[]
    if request.method=='POST':
        try:
            if request.form.get('action')=='SAVE':
                row=service.emergency_leave(request.form,save=True)
                flash('Đã ghi nhận nghỉ đột xuất và lưu phương án/tác động. Chưa tự chuyển hẹn.','success')
                return redirect(url_for('manager.leave_detail',leave_id=row.leaveID),code=303)
            row,proposed,coverage=service.emergency_leave(request.form)
        except (ValueError,SQLAlchemyError) as exc:error=failure(exc)
    return render_template('manager/leave_emergency.html',error=error,coverage=coverage,proposed=proposed,
        values=request.form,doctors=doctor_choices(),doctor_names={v.veterinarianID:name for v,name in doctor_choices()})


@manager_bp.post('/leaves/<int:leave_id>/review')
@leave_required('QLPK_LEAVE_REVIEW')
def leave_review(leave_id):
    if not current_user.has_permission('QLPK_LEAVE_VIEW'):abort(403)
    try:service.review_leave(leave_id,request.form)
    except (ValueError,SQLAlchemyError) as error:flash(failure(error),'error')
    else:flash('Đã xét duyệt. Nếu duyệt nghỉ, các tác động chưa điều phối được lưu riêng, không tự chuyển hẹn.','success')
    return redirect(url_for('manager.leave_detail',leave_id=leave_id),code=303)


@manager_bp.get('/leave-impacts')
@leave_required('QLPK_LEAVE_VIEW')
def leave_impacts():
    status=request.args.get('status','UNRESOLVED')
    if status not in ('','UNRESOLVED','OPEN','CONTACTING','RESOLVED'):abort(400)
    query=db.select(LeaveImpact,User.fullName,Appointment,WorkingSchedule).join(StaffLeave,StaffLeave.leaveID==LeaveImpact.leaveID)
    query=query.join(ClinicStaff,ClinicStaff.staffID==StaffLeave.staffID).join(User,User.userID==ClinicStaff.userID)
    query=query.outerjoin(Appointment,Appointment.appointmentID==LeaveImpact.appointmentID).outerjoin(WorkingSchedule,WorkingSchedule.scheduleID==LeaveImpact.scheduleID)
    if status=='UNRESOLVED':query=query.where(LeaveImpact.status!='RESOLVED')
    elif status:query=query.where(LeaveImpact.status==status)
    if request.args.get('leave'):
        try:leave_id=positive_id(request.args['leave'])
        except ValueError as error:abort(400,description=str(error))
        query=query.where(LeaveImpact.leaveID==leave_id)
    return render_template('manager/leave_impacts.html',selected_status=status,token=service.token,
        pagination=pagination(query.order_by(LeaveImpact.impactID.desc()),request.args.get('page',1,type=int) or 1))


@manager_bp.post('/leave-impacts/<int:impact_id>')
@leave_required('QLPK_LEAVE_REVIEW')
def impact_update(impact_id):
    if not current_user.has_permission('QLPK_LEAVE_VIEW'):abort(403)
    try:resolved=service.update_impact(impact_id,request.form)
    except (ValueError,SQLAlchemyError) as error:flash(failure(error),'error')
    else:
        flash('Đã cập nhật theo dõi tác động. Đang liên hệ vẫn là công việc chưa giải quyết.' if resolved
              else 'Vẫn còn xung đột thực tế; tác động được giữ/mở lại để xử lý.','success' if resolved else 'warning')
    return redirect(url_for('manager.leave_impacts'),code=303)


@manager_bp.get('/appointments')
@leave_required('QLPK_APPOINTMENT_VIEW')
def manager_appointments():
    status=request.args.get('status','')
    if status not in ('',*service.LIVE,'COMPLETED','CANCELLED','NO_SHOW'):abort(400)
    query=db.select(Appointment,Pet.name,Service.name).join(Pet,Pet.petID==Appointment.petID).join(Service,Service.serviceID==Appointment.serviceID)
    if status:query=query.where(Appointment.status==status)
    query=filter_range(query,Appointment.scheduledDate)
    return render_template('manager/appointments.html',selected_status=status,
        pagination=pagination(query.order_by(Appointment.scheduledDate.desc(),Appointment.startTime),request.args.get('page',1,type=int) or 1))


@manager_bp.route('/appointments/<int:appointment_id>',methods=['GET','POST'])
@leave_required('QLPK_APPOINTMENT_VIEW')
def manager_appointment_detail(appointment_id):
    error=None
    if request.method=='POST':
        try:service.coordinate(appointment_id,request.form,request.form.get('action'))
        except (ValueError,SQLAlchemyError) as exc:error=failure(exc)
        else:
            flash('Đã điều phối và đối chiếu các tác động liên quan. Không có email tự động được gửi.','success')
            return redirect(url_for('manager.manager_appointment_detail',appointment_id=appointment_id),code=303)
    row=db.session.get(Appointment,appointment_id)
    if row is None:abort(404)
    pet=db.session.get(Pet,row.petID)
    owner=db.session.get(OwnerProfile,pet.ownerID)
    values=request.form if request.method=='POST' else {'scheduledDate':request.args.get('scheduledDate',row.scheduledDate.isoformat()),
        'startTime':request.args.get('startTime',row.startTime.strftime('%H:%M')), 'veterinarianID':request.args.get('veterinarianID',str(row.veterinarianID or ''))}
    slots=[]
    try:
        day=parse_day(values.get('scheduledDate'))
        vet_id=positive_id(values.get('veterinarianID'))
        duration=int((datetime.combine(row.scheduledDate,row.endTime)-datetime.combine(row.scheduledDate,row.startTime)).total_seconds()//60) if row.endTime else 0
        if vet_id!=row.veterinarianID:
            from app.service_catalog import duration_minutes
            duration=duration_minutes(row.serviceID,vet_id)
        slots=available_slots(row.serviceID,day,row.petID,vet_id,exclude_appointment_id=row.appointmentID,reserved_minutes=duration,internal=True)
    except ValueError as exc:error=error or str(exc)
    return render_template('manager/appointment_coordinate.html',row=row,pet=pet,
        owner=db.session.get(User,owner.userID) if owner else None,service=db.session.get(Service,row.serviceID),
        doctors=doctor_choices(),values=values,slots=slots,error=error,revision=service.token(row))
