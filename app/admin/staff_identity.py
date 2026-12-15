"""Create minimal business identity in the same transaction as a new staff account.

Does not assign permissions, clinical capabilities or schedules. Detailed personnel
information remains managed by the clinic manager.
"""
from uuid import uuid4

from app.extensions import db
from app.models import ClinicStaff, Veterinarian


STAFF_PREFIXES = {
    "VETERINARIAN": "BS",
    "CLINIC_MANAGER": "QLPK",
    "RECEPTIONIST": "LT",
}


def create_staff_identity(user, role_code):
    if role_code not in STAFF_PREFIXES or user.status not in ("ACTIVE", "INACTIVE", "LOCKED"):
        raise ValueError("Unsupported staff account.")
    db.session.flush()
    if db.session.scalar(db.select(ClinicStaff.staffID).where(ClinicStaff.userID == user.userID)):
        raise ValueError("Account already has a staff profile.")
    code = STAFF_PREFIXES[role_code] + str(user.userID)
    if db.session.scalar(db.select(ClinicStaff.staffID).where(ClinicStaff.staffCode == code)):
        # Legacy/custom codes can occupy the natural code of a newly allocated user ID.
        code = STAFF_PREFIXES[role_code] + uuid4().hex[:20].upper()
    staff = ClinicStaff(userID=user.userID, staffCode=code,
                        staffType=role_code, status="ACTIVE" if user.status == "ACTIVE" else "INACTIVE")
    db.session.add(staff)
    db.session.flush()
    if role_code == "VETERINARIAN":
        db.session.add(Veterinarian(staffID=staff.staffID, status=staff.status))
    db.session.flush()
    return staff


def sync_staff_identity(user, codes):
    codes = set(codes) & STAFF_PREFIXES.keys()
    if not codes:
        return
    staff = db.session.scalar(db.select(ClinicStaff).where(ClinicStaff.userID == user.userID))
    primary = next(code for code in STAFF_PREFIXES if code in codes)
    if staff is None:
        staff = create_staff_identity(user, primary)
    elif staff.staffType not in codes:
        staff.staffType = primary
    if "VETERINARIAN" in codes:
        vet = db.session.scalar(db.select(Veterinarian).where(Veterinarian.staffID == staff.staffID))
        if vet is None:
            db.session.add(Veterinarian(staffID=staff.staffID, status=staff.status))
    db.session.flush()
