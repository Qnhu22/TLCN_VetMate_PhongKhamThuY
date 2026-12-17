"""Shared writer called AFTER authorization, inside the business transaction.

actor_role must be a server-selected workflow role, never a posted form value.
This helper records events; it does not authorize changes to business objects.
No independent commit, automatic GET logs, password/token or medical content.
"""
from datetime import date, datetime, time
from decimal import Decimal

from flask import abort
from flask_login import current_user

from app.extensions import db
from app.models.audit_event import AuditEvent
from app.models.clinic import ClinicStaff


# Entity determines the module and safe fields. Extend deliberately per workflow.
ENTITY_RULES = {
    "VACCINE": ("MEDICAL", {"name", "manufacturer", "targetDisease", "speciesID", "stockProductID", "primaryDoseCount", "primaryIntervals", "boosterIntervalDays", "recommendedIntervalDays", "isActive"}),
    "SHOP_VOUCHER": ("BILLING", {"code","name","value","maxDiscount","minSubtotal","usageLimit","perOwnerLimit","collectFrom","collectUntil","validFrom","validUntil","kind","scope","audience","payment","fulfillment","isPublic","isActive"}),
    "VACCINE_STOCK_LINK": ("INVENTORY", {"stockProductID"}),
    "PRODUCT_GROUP": ("INVENTORY", {"name"}),
    "PRODUCT_SHOP_SPEC": ("INVENTORY", {"weightGram", "lengthCm", "widthCm", "heightCm", "speciesIDs"}),
    "PET": ("MEDICAL", {"ownerID", "speciesID", "isTemporary", "linkedPetID"}),
    "PRODUCT_BATCH": ("INVENTORY", {"status"}),
    "PRODUCT_CATEGORY": ("INVENTORY", {"name", "isActive", "descriptionChanged"}),
    "MEDICINE_PROFILE": ("INVENTORY", {"activeIngredient", "strength", "dosageForm", "requiresPrescription", "indications", "contraindications", "sideEffects", "drugInteractions", "precautions", "dosageInstructions", "administrationRoute", "registrationNumber", "referenceSource"}),
    "SUPPLIER": ("INVENTORY", {"supplierCode", "name", "status", "contactChanged"}),
    "PRODUCT_PRICE_CHANGE": ("INVENTORY", {"productID", "oldPrice", "newPrice", "oldUnit", "unit"}),
    "LEAVE_COVERAGE": ("SCHEDULE", {"leaveID", "workDate", "veterinarianID", "serviceID", "requirementKey"}),
    "LEAVE_IMPACT": ("SCHEDULE", {"leaveID", "impactType", "status"}),
    "SCHEDULE_TEAM": ("SCHEDULE", {"name", "isActive", "anchorMonday", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", "noteChanged"}),
    "SCHEDULE_TEAM_RULE": ("SCHEDULE", {"teamID", "veterinarianID", "weekParity", "weekday", "isEmergencyLead"}),
    "USER": ("AUTH", {"status", "roleCode", "nameChanged", "phoneChanged", "avatarChanged"}),
    "USER_ROLE": ("AUTH", {"roleCode"}),
    "CLINIC_STAFF": ("CLINIC", {"staffCode", "staffType", "hireDate", "status", "noteChanged"}),
    "VETERINARIAN": ("CLINIC", {"licenseNumber", "yearsExperience", "status", "bioChanged", "consultationNoteChanged"}),
    "SPECIALTY": ("CLINIC", {"name", "isActive", "descriptionChanged"}),
    "VETERINARIAN_SPECIALTY": ("CLINIC", {"specialtyID", "isAssigned", "isPrimary"}),
    "SERVICE": ("SERVICE", {"categoryID", "serviceCode", "name", "price", "defaultDurationMinutes", "status", "requiresVeterinarian", "isBookable", "isEmergency"}),
    "SERVICE_CATEGORY": ("SERVICE", {"name", "isActive", "descriptionChanged"}),
    "SERVICE_SPECIALTY": ("SERVICE", {"specialtyID", "isAssigned"}),
    "VETERINARIAN_SERVICE": ("SERVICE", {"veterinarianID", "mode", "customDurationMinutes"}),
    "SERVICE_PRICE": ("SERVICE", {"serviceID", "price", "effectiveFrom", "effectiveTo", "isCancelled"}),
    "STAFF_LEAVE": ("SCHEDULE", {"status", "leaveType", "startAt", "endAt", "reviewedByStaffID", "reviewedAt", "recordedByStaffID"}),
    "WORKING_SCHEDULE": ("SCHEDULE", {"workDate", "veterinarianID", "status", "isEmergencyLead",
                                    "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", "noteChanged"}),
    "APPOINTMENT": ("BOOKING", {"status", "scheduledDate", "startTime", "endTime", "veterinarianID", "serviceID", "appointmentType", "priority"}),
    "MEDICAL_VISIT": ("MEDICAL", {"status", "startedAt", "completedAt"}),
    "PRESCRIPTION": ("MEDICAL", {"status"}),
    "PRODUCT": ("INVENTORY", {"productCode", "name", "categoryID", "status", "salePrice", "minimumStock", "unit", "isSellable", "descriptionChanged", "brand", "manufacturer", "countryOfOrigin", "imageUrl", "packageSize", "usageInstructions", "storageInstructions", "isPublished", "isFeatured", "isShippable", "onlineSalePolicy", "productGroupID", "variantLabel"}),
    "INVENTORY_TRANSACTION": ("INVENTORY", {"batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "quantity", "operationKey"}),
    "INVOICE": ("BILLING", {"status", "ownerID"}),
    "PAYMENT": ("BILLING", {"status", "amount", "paymentMethod", "paidAt"}),
}
STAFF_ROLES = {"CLINIC_MANAGER": "CLINIC_MANAGER", "RECEPTIONIST": "RECEPTIONIST", "VETERINARIAN": "VETERINARIAN"}
ACTIONS = {"PASSWORD_CHANGE", "PASSWORD_RESET", "LOGIN", "LOGIN_FAILED", "LOGOUT", "ROLE_SWITCH", "CREATE", "UPDATE", "STATUS_CHANGE", "ASSIGN", "APPROVE", "REJECT", "CANCEL", "IMPORT", "EXPORT", "ADJUST"}


def _snapshot(data, allowed):
    if data is None:
        return None
    if not isinstance(data, dict) or not set(data) <= allowed:
        raise ValueError("Unsupported audit fields")
    result = {}
    for key, value in data.items():
        if isinstance(value, (date, datetime, time)):
            value = value.isoformat()
        elif isinstance(value, Decimal):
            if not value.is_finite():
                raise ValueError("Invalid audit number")
            value = str(value)
        if value is not None and not isinstance(value, (str, int, bool)):
            raise ValueError("Unsupported audit value")
        result[key] = value
    return result


def record_event(action, entity_type, entity_id, *, actor_role, before=None, after=None, reason=None):
    if (not current_user.is_authenticated or current_user.status != "ACTIVE"
            or not isinstance(actor_role, str) or len(actor_role) > 50
            or not current_user.has_role(actor_role)):
        abort(403)
    if (not isinstance(action, str) or not isinstance(entity_type, str)
            or action not in ACTIONS or entity_type not in ENTITY_RULES or isinstance(entity_id, bool)
            or not isinstance(entity_id, int) or not 0 < entity_id <= 9223372036854775807):
        raise ValueError("Invalid audit event")
    if reason is not None and (not isinstance(reason, str) or len(reason) > 500):
        raise ValueError("Invalid audit reason")
    module, fields = ENTITY_RULES[entity_type]
    before_data, after_data = _snapshot(before, fields), _snapshot(after, fields)
    staff = db.session.scalar(db.select(ClinicStaff).where(
        ClinicStaff.userID == current_user.userID, ClinicStaff.status == "ACTIVE")) if actor_role in STAFF_ROLES else None
    if actor_role in STAFF_ROLES and staff is None:
        abort(403)
    event = AuditEvent(actorUserID=current_user.userID,
        actorStaffID=staff.staffID if staff else None, actorRoleCode=actor_role,
        module=module, action=action, entityType=entity_type, entityID=entity_id,
        beforeData=before_data, afterData=after_data, reason=reason)
    db.session.add(event)
    return event


def record_auth_event(user, action, *, before=None, after=None):
    # Authentication routes only; never record submitted credentials.
    role = user.working_role() if current_user.is_authenticated else None
    db.session.add(AuditEvent(actorUserID=user.userID, actorRoleCode=role or "UNSELECTED", module="AUTH", action=action, entityType="USER", entityID=user.userID, beforeData=before, afterData=after))
