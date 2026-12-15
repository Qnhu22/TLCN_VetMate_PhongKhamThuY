from datetime import datetime
from zoneinfo import ZoneInfo

from flask import abort, redirect, render_template, request, session, url_for
from flask_login import current_user, login_required, logout_user

from app.manager import manager_bp
from app.manager.csrf import csrf_token, validate_csrf
from app.manager.policies import manager_required
from app.manager.queries import audit_ready, dashboard_summary


@manager_bp.context_processor
def template_context():
    def local_time(value):
        if value is None:
            return "Không giới hạn"
        from app.pricing import aware
        return aware(value).astimezone(ZoneInfo("Asia/Ho_Chi_Minh")).strftime("%d/%m/%Y %H:%M:%S")
    from app import leave_rules
    return {"manager_csrf_token": csrf_token, "manager_local": local_time,
            "leave_effective_status":leave_rules.effective_status,"leave_actual_days":leave_rules.days}


@manager_bp.get("/")
@manager_bp.get("/dashboard")
@manager_required("QLPK_DASHBOARD_VIEW")
def dashboard():
    day = datetime.now(ZoneInfo("Asia/Ho_Chi_Minh")).date()
    overview=[];filters=None
    if current_user.has_permission('QLPK_REPORT_VIEW'):
        from app.manager import reporting
        try:filters=reporting.filters({k:v for k,v in request.args.items() if k in ('from','to')})
        except ValueError as exc:abort(400,description=str(exc))
        for kind,title in reporting.KINDS.items():
            try:data=reporting.run(kind,filters)
            except ValueError as exc:data={'available':False,'error':str(exc),'summary':[]}
            overview.append(dict(kind=kind,title=title,**data))
    stock_overview=None
    if current_user.has_permission('QLPK_STOCK_VIEW'):
        from app.inventory import stock
        from app.manager.stock_overview import snapshot
        from app.extensions import db
        from sqlalchemy import inspect
        if stock.ready() and inspect(db.session.connection()).has_table('orderStockReservations',schema='billing'):
            stock_overview=snapshot()
    return render_template("manager/dashboard.html",stock_overview=stock_overview,day=day,metrics=dashboard_summary(day),audit_available=audit_ready(),
        overview=overview,filters=filters)


@manager_bp.post("/logout")
@login_required
def logout():
    # Allow logout even when a profile has been disabled or not bootstrapped.
    validate_csrf()
    logout_user()
    session.pop("working_role", None)
    session.pop("manager_csrf", None)
    return redirect(url_for("main.home"), code=303)


@manager_bp.errorhandler(400)
@manager_bp.errorhandler(403)
@manager_bp.errorhandler(404)
@manager_bp.errorhandler(409)
@manager_bp.errorhandler(503)
def manager_error(error):
    return render_template("manager/access_error.html", error=error), error.code
