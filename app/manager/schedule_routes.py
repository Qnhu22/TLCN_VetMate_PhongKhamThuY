from functools import wraps
from datetime import timedelta

from flask import abort, current_app, flash, redirect, render_template, request, url_for
from flask_login import current_user
from sqlalchemy.exc import SQLAlchemyError, IntegrityError
from itsdangerous import BadSignature, SignatureExpired

from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager import schedule_service as service
from app.manager.staff_routes import pagination
from app.models import ClinicStaff, Role, Specialty, User, Veterinarian, VeterinarianSpecialty, WorkingSchedule
from app.models.schedule_team import ScheduleTeam, ScheduleTeamRule


def schedule_required(permission, teams=False):
    def decorate(view):
        @wraps(view)
        @manager_required(permission)
        def wrapped(*args, **kwargs):
            service.require_schema(write=request.method == "POST", teams=teams)
            return view(*args, **kwargs)
        return wrapped
    return decorate


def failure(error):
    db.session.rollback()
    if isinstance(error, IntegrityError):
        return "Dữ liệu trùng hoặc vừa thay đổi (lịch/người phụ trách/nhóm/quy tắc). Tải lại và kiểm tra."
    if isinstance(error, SQLAlchemyError):
        current_app.logger.exception("Không thể lưu lịch quản lý")
        return "Không thể lưu lịch và nhật ký. Toàn bộ lần ghi đã được hoàn tác."
    return str(error)


@manager_bp.get("/schedules")
@schedule_required("QLPK_SCHEDULE_VIEW")
def schedules():
    try:
        day = service.parse_day(request.args.get("date", service.today().isoformat()))
    except ValueError as error:
        abort(400, description=str(error))
    mode = request.args.get("view", "week")
    keyword = request.args.get('q', '').strip()
    status = request.args.get('status', 'ACTIVE')
    include_past = request.args.get('warning_past', '')
    if mode not in ("day", "week") or status not in ('', 'ACTIVE', 'INACTIVE') or include_past not in ('', '1') or len(keyword) > 100:
        abort(400)
    try:
        page = int(request.args.get('page', '1'))
        specialty_id = service.positive_id(request.args['specialty']) if request.args.get('specialty') else None
    except ValueError:
        abort(400)
    specialty_options = db.session.scalars(db.select(Specialty).where(Specialty.isActive.is_(True)).order_by(Specialty.name)).all()
    if specialty_id and specialty_id not in {row.specialtyID for row in specialty_options}:
        abort(400)
    operational = db.and_(Veterinarian.status == 'ACTIVE', ClinicStaff.status == 'ACTIVE',
        ClinicStaff.has_job_role("VETERINARIAN"), User.status == 'ACTIVE',
        User.roles.any(db.and_(Role.roleCode == 'VETERINARIAN', Role.isActive.is_(True))))
    query = db.select(Veterinarian, User.fullName, ClinicStaff.staffCode, operational.label('operational'))\
        .join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID).join(User, User.userID == ClinicStaff.userID)
    if status:
        query = query.where(operational if status == 'ACTIVE' else ~operational)
    if keyword:
        query = query.where(db.or_(User.fullName.ilike('%'+keyword+'%'), ClinicStaff.staffCode.ilike('%'+keyword+'%')))
    if specialty_id:
        query = query.where(db.exists(db.select(1).where(VeterinarianSpecialty.veterinarianID == Veterinarian.veterinarianID,
            VeterinarianSpecialty.specialtyID == specialty_id)))
    pager = pagination(query.order_by(User.fullName, Veterinarian.veterinarianID), page, per_page=10)
    doctors = pager.items
    visible_ids = {vet.veterinarianID for vet, _, _, _ in doctors}
    start = day if mode == "day" else day - timedelta(days=day.weekday())
    days = [start + timedelta(days=n) for n in range(1 if mode == "day" else 7)]
    today = service.today()
    # This is intentionally all clinic schedules: warning coverage must ignore the doctor filter/page.
    rows = db.session.scalars(db.select(WorkingSchedule).where(WorkingSchedule.workDate.in_(days))).all()
    mapping = {(r.veterinarianID, r.workDate): r for r in rows if r.veterinarianID in visible_ids}
    specialties = {}
    for vet_id, name in db.session.execute(db.select(VeterinarianSpecialty.veterinarianID, Specialty.name)
        .join(Specialty, Specialty.specialtyID == VeterinarianSpecialty.specialtyID).where(
            Specialty.isActive.is_(True), VeterinarianSpecialty.veterinarianID.in_(visible_ids))):
        specialties.setdefault(vet_id, []).append(name)
    leave_windows = service.approved_leave_windows([vet.staffID for vet, _, _, _ in doctors], days[0], days[-1])
    leave_badges = set()
    schedule_states = {}
    for vet, _, _, _ in doctors:
        for d in days:
            row = mapping.get((vet.veterinarianID, d))
            if row is not None:
                schedule_states[(vet.veterinarianID, d)] = service.schedule_display_status(vet.staffID, row, leave_windows)
            values = {k: getattr(mapping[(vet.veterinarianID, d)], k) if (vet.veterinarianID, d) in mapping else service.times(service.DEFAULTS)[k]
                      for k in service.TIME_KEYS}
            if service.leave_overlaps_windows(vet.staffID, d, values, leave_windows):
                leave_badges.add((vet.veterinarianID, d))
    warning_days = days if include_past == '1' else [d for d in days if d >= today]
    grouped_warnings = {}
    for warning_day, text in service.coverage(warning_days, rows):
        grouped_warnings.setdefault(warning_day, []).append(text)
    parameters = dict(date=day.isoformat(), view=mode, q=keyword, status=status,
                      specialty=specialty_id or '', warning_past=include_past)
    def schedule_url(**changes):
        return url_for('manager.schedules', **{**parameters, 'page': pager.page, **changes})
    return render_template("manager/schedules.html", days=days, doctors=doctors, mapping=mapping,
        day=day, mode=mode, previous_url=schedule_url(date=(start-timedelta(days=len(days))).isoformat()),
        next_url=schedule_url(date=(start+timedelta(days=len(days))).isoformat()),
        specialties=specialties, leave_badges=leave_badges, schedule_states=schedule_states, today=today, pagination=pager,
        keyword=keyword, selected_status=status, selected_specialty=specialty_id, specialty_options=specialty_options,
        include_past=include_past == '1', warning_groups=grouped_warnings, warning_days=warning_days,
        warning_count=sum(len(items) for items in grouped_warnings.values()),
        page_links={n: schedule_url(page=n) for n in (pager.page-1, pager.page+1) if 1 <= n <= pager.pages})


@manager_bp.route("/schedules/edit", methods=["GET", "POST"])
@schedule_required("QLPK_SCHEDULE_MANAGE")
def schedule_edit():
    error = None
    if request.method == "POST":
        try:
            row = service.save_schedule(request.form)
        except (ValueError, SQLAlchemyError) as exc:
            error = failure(exc)
        else:
            flash("Đã lưu lịch và người phụ trách cấp cứu.", "success")
            return redirect(url_for("manager.schedules", date=row.workDate.isoformat()) if current_user.has_permission("QLPK_SCHEDULE_VIEW")
                            else url_for("manager.schedule_edit", veterinarianID=row.veterinarianID, workDate=row.workDate.isoformat()), code=303)
    values = request.form if request.method == "POST" else {**service.DEFAULTS, "status": "AVAILABLE", "workDate": request.args.get("workDate", service.today().isoformat()), "veterinarianID": request.args.get("veterinarianID", "")}
    row = None
    try:
        if values.get("veterinarianID"):
            row = service.get_schedule(service.positive_id(values["veterinarianID"]), service.parse_day(values["workDate"]))
    except ValueError as exc:
        if request.method == "GET":
            abort(400, description=str(exc))
    if row and request.method == "GET":
        values = {k: getattr(row, k) for k in (*service.TIME_KEYS, "veterinarianID", "workDate", "status", "isEmergencyLead", "note")}
    return render_template("manager/schedule_form.html", values=values, revision=service.revision(row), error=error, doctors=service.doctor_choices())


@manager_bp.route("/schedules/copy", methods=["GET", "POST"])
@schedule_required("QLPK_SCHEDULE_MANAGE")
def schedule_copy():
    error = None
    if request.method == "POST":
        try:
            payload, token = service.make_preview({**request.form, "mode": "COPY"})
            return render_template("manager/schedule_preview.html", payload=payload, preview_token=token,
                names={v.veterinarianID: name for v, name in service.doctor_choices()}, can_apply=all(r["state"] != "BLOCKED" for r in payload["rows"]) and any(r["state"] == "WRITE" for r in payload["rows"]))
        except (ValueError, SQLAlchemyError) as exc:
            error = failure(exc)
    return render_template("manager/schedule_copy.html", error=error, values=request.form)


@manager_bp.post("/schedules/apply")
@schedule_required("QLPK_SCHEDULE_MANAGE")
def schedule_apply():
    # Team application is also a schedule write; requires BOTH rights.
    token = request.form.get("preview_token", "")
    try:
        payload = service.serializer().loads(token, max_age=900)
    except (BadSignature, SignatureExpired, TypeError):
        abort(409, description="Preview không hợp lệ hoặc hết hạn. Xem trước lại.")
    if payload["meta"]["mode"] == "TEAM":
        if not current_user.has_permission("QLPK_TEAM_MANAGE"):
            abort(403)
        service.require_schema(write=True, teams=True)
    try:
        count = service.apply_preview(token)
    except (ValueError, SQLAlchemyError) as exc:
        flash(failure(exc), "error")
    else:
        flash(f"Đã lưu {count} ô lịch. Các ô chọn bỏ qua được giữ nguyên.", "success")
    return redirect(url_for("manager.schedules") if current_user.has_permission("QLPK_SCHEDULE_VIEW") else url_for("manager.schedule_copy"), code=303)


@manager_bp.get("/schedule-teams")
@schedule_required("QLPK_TEAM_MANAGE", teams=True)
def schedule_teams():
    return render_template("manager/schedule_teams.html", teams=db.session.scalars(db.select(ScheduleTeam).order_by(ScheduleTeam.name)).all())


@manager_bp.route("/schedule-teams/create", methods=["GET", "POST"])
@manager_bp.route("/schedule-teams/<int:team_id>/edit", methods=["GET", "POST"])
@schedule_required("QLPK_TEAM_MANAGE", teams=True)
def schedule_team_edit(team_id=None):
    error = None
    if request.method == "POST":
        try:
            team = service.save_team(request.form, team_id)
        except (ValueError, SQLAlchemyError) as exc:
            error = failure(exc)
        else:
            flash("Đã lưu mẫu nhóm; lịch đã tạo được giữ nguyên.", "success")
            return redirect(url_for("manager.schedule_team_edit", team_id=team.teamID), code=303)
    team = service.get_team(team_id) if team_id else None
    values = request.form if request.method == "POST" else ({c.name: getattr(team, c.name) for c in team.__table__.columns} if team else {**service.DEFAULTS, "isActive": True})
    rules = db.session.scalars(db.select(ScheduleTeamRule).where(ScheduleTeamRule.teamID == team_id)
                              .order_by(ScheduleTeamRule.weekParity, ScheduleTeamRule.weekday)).all() if team else []
    return render_template("manager/schedule_team_form.html", team=team, values=values, error=error,
        revision=service.team_token(team) if team else "", rules=rules, doctors=service.doctor_choices(),
        names={v.veterinarianID: name for v, name in service.doctor_choices()})


@manager_bp.post("/schedule-teams/<int:team_id>/rules")
@manager_bp.post("/schedule-teams/<int:team_id>/rules/<int:rule_id>/remove")
@schedule_required("QLPK_TEAM_MANAGE", teams=True)
def schedule_team_rule(team_id, rule_id=None):
    try:
        service.change_rule(team_id, request.form, rule_id)
    except (ValueError, SQLAlchemyError) as exc:
        flash(failure(exc), "error")
    else:
        flash("Đã cập nhật quy tắc nhóm; lịch thực không thay đổi.", "success")
    return redirect(url_for("manager.schedule_team_edit", team_id=team_id), code=303)


@manager_bp.post("/schedule-teams/<int:team_id>/preview")
@schedule_required("QLPK_TEAM_MANAGE", teams=True)
def schedule_team_preview(team_id):
    if not current_user.has_permission("QLPK_SCHEDULE_MANAGE"):
        abort(403)
    try:
        payload, token = service.make_preview({**request.form, "mode": "TEAM", "teamID": str(team_id)})
    except (ValueError, SQLAlchemyError) as exc:
        flash(failure(exc), "error")
        return redirect(url_for("manager.schedule_team_edit", team_id=team_id), code=303)
    return render_template("manager/schedule_preview.html", payload=payload, preview_token=token,
        names={v.veterinarianID: name for v, name in service.doctor_choices()}, can_apply=all(r["state"] != "BLOCKED" for r in payload["rows"]) and any(r["state"] == "WRITE" for r in payload["rows"]))
