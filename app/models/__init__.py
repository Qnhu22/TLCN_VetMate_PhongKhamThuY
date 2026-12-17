from app.models.permission import Permission
from app.models.role import Role
from app.models.role_permission import RolePermission
from app.models.user import User
from app.models.user_role import UserRole
from app.models.verification_token import VerificationToken
from app.models.customer_activation_link import CustomerActivationLink
from app.models.owner_profile import OwnerProfile
from app.models.species import Species
from app.models.breed import Breed
from app.models.pet import Pet
from app.models.appointment import Appointment
from app.models.queue_entry import QueueEntry
from app.models.appointment_request import AppointmentRequest
from app.models.notification import Notification
from app.models.medical_visit import MedicalVisit, VisitVeterinarian, PetWeightHistory
from app.models.diagnostic import DiagnosticOrder, DiagnosticResultItem
from app.models.prescription import Prescription, PrescriptionItem
from app.models.preventive_care import Vaccine, VaccinationRecord, VaccinationCourse, FollowUp
from app.models.audit_event import AuditEvent
ManagerAuditEvent = AuditEvent  # Backward-compatible export; one shared table only.
from app.models.pricing import ServicePrice, PerformedService
from app.models.schedule_team import ScheduleTeam, ScheduleTeamRule
from app.models.leave_impact import LeaveImpact
from app.models.leave_day import StaffLeaveDay, LeaveCoverage
from app.models.inventory import ProductCategory,Product,MedicineProfile,Supplier,ProductPriceChange
from app.models.stock import ProductBatch,InventoryTransaction
from app.models.clinic import (
    ClinicStaff, Veterinarian, Specialty, VeterinarianSpecialty,
    ServiceCategory, Service, ServiceSpecialty, VeterinarianService,
    WorkingSchedule, StaffLeave,
)

__all__ = [
    "User", "Role", "Permission", "UserRole", "RolePermission",
    "VerificationToken", "CustomerActivationLink",
    "OwnerProfile",
    "Species", "Breed", "Pet", "Appointment", "QueueEntry",
    "ClinicStaff", "Veterinarian", "Specialty", "VeterinarianSpecialty",
    "ServiceCategory", "Service", "ServiceSpecialty", "VeterinarianService",
    "WorkingSchedule", "StaffLeave",
    "MedicalVisit", "VisitVeterinarian", "PetWeightHistory",
    "DiagnosticOrder", "DiagnosticResultItem",
    "Prescription", "PrescriptionItem",
    "Vaccine", "VaccinationRecord", "VaccinationCourse", "FollowUp",
    "ManagerAuditEvent",
    "AuditEvent",
    "ServicePrice", "PerformedService",
    "ScheduleTeam", "ScheduleTeamRule",
    "LeaveImpact",
    "StaffLeaveDay", "LeaveCoverage",
    "ProductCategory", "Product", "MedicineProfile", "Supplier", "ProductPriceChange",
    "ProductBatch", "InventoryTransaction",
    "AppointmentRequest", "Notification",
]
