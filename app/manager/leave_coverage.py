"""A coverage plan is checked before approval; it does not reserve/move bookings."""
from datetime import datetime, timedelta
from flask import g
from app.extensions import db
from app.models import LeaveCoverage, Service, Veterinarian, WorkingSchedule
from app import leave_rules as rules
from app.booking.leave_policy import staff_on_leave, appointment_span
from app.booking.scheduling import available_slots
from app.service_catalog import can_perform, duration_minutes
from app.manager.schedule_service import active_doctor, positive_id
from app.audit import record_event


def candidate_ok(vet_id,day,service_id=None):
    try:vet=active_doctor(vet_id)
    except ValueError:return False
    schedule=db.session.scalar(db.select(WorkingSchedule).where(WorkingSchedule.veterinarianID==vet_id,
        WorkingSchedule.workDate==day.workDate,WorkingSchedule.status=='AVAILABLE'))
    if not schedule or (service_id and not can_perform(service_id,vet_id)):return False
    start,end=rules.aware(day.startAt),rules.aware(day.endAt)
    if staff_on_leave(vet.staffID,start,end):return False
    for a,b in (('morningStartTime','morningEndTime'),('afternoonStartTime','afternoonEndTime')):
        begin=max(start,datetime.combine(day.workDate,getattr(day,a),rules.LOCAL_TZ))
        finish=min(end,datetime.combine(day.workDate,getattr(day,b),rules.LOCAL_TZ))
        if begin<finish and not (getattr(schedule,a)<=begin.astimezone(rules.LOCAL_TZ).time().replace(tzinfo=None)
                                and getattr(schedule,b)>=finish.astimezone(rules.LOCAL_TZ).time().replace(tzinfo=None)):
            return False
    return True


def requirements(leave,appointments,schedules,day_rows=None):
    source=db.session.scalar(db.select(Veterinarian).where(Veterinarian.staffID==leave.staffID))
    if not source:return []
    source_id=source.veterinarianID
    result=[]
    all_vets=db.session.scalars(db.select(Veterinarian.veterinarianID).where(Veterinarian.veterinarianID!=source_id)).all()
    for day in (day_rows if day_rows is not None else rules.days(leave)):
        # Only actual affected bookings on this day need a replacement. Being able
        # to perform a service alone does not create an assignment to hand over.
        ids={a.serviceID for a in appointments if a.scheduledDate==day.workDate}
        for service_id in sorted(ids):
            related=[a for a in appointments if a.scheduledDate==day.workDate and a.serviceID==service_id]
            item=db.session.get(Service,service_id)
            options=[]
            for candidate in all_vets:
                if not candidate_ok(candidate,day,service_id):continue
                possible=True
                for appointment in related:
                    if not appointment.endTime or appointment.endTime<=appointment.startTime or item.isEmergency:
                        possible=False;break
                    span=appointment_span(appointment)
                    minutes=max(int((span[1]-span[0]).total_seconds()//60),duration_minutes(service_id,candidate))
                    slots=available_slots(service_id,day.workDate,appointment.petID,candidate,
                        exclude_appointment_id=appointment.appointmentID,reserved_minutes=minutes,internal=True)
                    if appointment.startTime.strftime('%H:%M') not in slots:possible=False;break
                if possible:options.append(candidate)
            result.append(dict(day=day,key=f'SERVICE_{service_id}',field=f'cover_{day.workDate:%Y%m%d}_SERVICE_{service_id}',
                serviceID=service_id,label=item.name if item else f'Dịch vụ #{service_id}',options=options))
        if any(s.workDate==day.workDate for s in schedules):
            options=[candidate for candidate in all_vets if candidate_ok(candidate,day)]
            result.append(dict(day=day,key='EMERGENCY_LEAD',field=f'cover_{day.workDate:%Y%m%d}_EMERGENCY_LEAD',
                               serviceID=None,label='Phụ trách cấp cứu',options=options))
    return result


def validate_and_save(leave,appointments,schedules,form):
    chosen=[]
    proposed_slots=[]
    for requirement in requirements(leave,appointments,schedules):
        try:vet_id=positive_id(form.get(requirement['field']))
        except ValueError:raise ValueError(f"Chọn người thay thế cho {requirement['day'].workDate}: {requirement['label']}.")
        if vet_id not in requirement['options']:
            raise ValueError(f"Người thay thế không còn đủ năng lực/lịch trống: {requirement['label']}. Tải lại phương án.")
        for appointment in appointments:
            if appointment.scheduledDate!=requirement['day'].workDate or appointment.serviceID!=requirement['serviceID']:continue
            start,end=appointment_span(appointment)
            end=max(end,start+timedelta(minutes=duration_minutes(appointment.serviceID,vet_id)))
            if any(v==vet_id and old_start<end and old_end>start for v,old_start,old_end in proposed_slots):
                raise ValueError('Phương án thay thế làm chồng các lượt khám với nhau; cần điều phối trước khi duyệt.')
            proposed_slots.append((vet_id,start,end))
        chosen.append((requirement,vet_id))
    for requirement,vet_id in chosen:
        plan=LeaveCoverage(leaveDayID=requirement['day'].leaveDayID,requirementKey=requirement['key'],
            serviceID=requirement['serviceID'],veterinarianID=vet_id,recordedByStaffID=g.manager_staff.staffID)
        db.session.add(plan);db.session.flush()
        record_event('ASSIGN','LEAVE_COVERAGE',plan.coverageID,actor_role='CLINIC_MANAGER',after={
            'leaveID':leave.leaveID,'workDate':requirement['day'].workDate,'veterinarianID':vet_id,
            'serviceID':requirement['serviceID'],'requirementKey':requirement['key']})
