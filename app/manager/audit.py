"""Manager adapter; all roles write into the same shared audit stream."""
from flask import abort, g
from flask_login import current_user

from app.audit import record_event


def append_event(action, entity_type, entity_id, *, before=None, after=None, reason=None):
    staff = getattr(g, "manager_staff", None)
    if (staff is None or not current_user.is_authenticated or current_user.status != "ACTIVE"
            or not current_user.has_role("CLINIC_MANAGER") or staff.status != "ACTIVE"
            or staff.staffType != "CLINIC_MANAGER" or staff.userID != current_user.userID):
        abort(403)
    return record_event(action, entity_type, entity_id, actor_role="CLINIC_MANAGER",
                        before=before, after=after, reason=reason)
