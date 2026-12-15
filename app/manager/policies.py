from functools import wraps

from flask import abort, g, request
from flask_login import current_user, login_required

from app.extensions import db
from app.manager.csrf import validate_csrf
from app.manager.queries import table_ready
from app.models import ClinicStaff


def manager_required(permission):
    """Account, role, permission and business identity are separate requirements."""
    def decorate(view):
        @wraps(view)
        @login_required
        def wrapped(*args, **kwargs):
            if (current_user.status != "ACTIVE"
                    or not current_user.has_role("CLINIC_MANAGER")
                    or not current_user.has_permission(permission)):
                abort(403, description="Bạn không có quyền thực hiện thao tác quản lý này.")
            if not table_ready(ClinicStaff.__table__, ClinicStaff.__table__.columns.keys()):
                abort(503, description="Chưa có cấu trúc hồ sơ nhân viên phù hợp. Kiểm tra SQL database/schema/07_clinic.sql.")
            staff = db.session.scalar(db.select(ClinicStaff).where(
                ClinicStaff.userID == current_user.userID,
                ClinicStaff.has_job_role("CLINIC_MANAGER"), ClinicStaff.status == "ACTIVE"))
            if staff is None:
                abort(403, description="Hồ sơ quản lý chưa được thiết lập hoặc không hoạt động. "
                      "Nhờ người phụ trách kiểm tra database/seeds/QLPK_03_bootstrap_manager_staff.sql; "
                      "tài khoản cũ có thể bổ sung bằng QLPK_repair_missing_staff_profiles.sql.")
            g.manager_staff = staff
            if request.method not in ("GET", "HEAD", "OPTIONS"):
                validate_csrf()
            return view(*args, **kwargs)
        return wrapped
    return decorate
