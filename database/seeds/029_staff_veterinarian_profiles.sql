-- Chạy sau: 003_auth_roles_permissions.sql, 007_clinic.sql.

BEGIN;
WITH eligible AS (
 SELECT u."userID", u.status, CASE WHEN bool_or(r."roleCode"='VETERINARIAN') THEN 'VETERINARIAN' WHEN bool_or(r."roleCode"='CLINIC_MANAGER') THEN 'CLINIC_MANAGER' ELSE 'RECEPTIONIST' END AS job
 FROM auth.users u JOIN auth."userRoles" ur ON ur."userID"=u."userID" JOIN auth.roles r ON r."roleID"=ur."roleID"
 WHERE r."isActive" AND r."roleCode" IN ('VETERINARIAN','CLINIC_MANAGER','RECEPTIONIST') GROUP BY u."userID",u.status
)
INSERT INTO clinic."clinicStaff" ("userID","staffCode","staffType",status)
SELECT e."userID", 'ADM-' || e."userID", e.job, CASE WHEN e.status='ACTIVE' THEN 'ACTIVE' ELSE 'INACTIVE' END FROM eligible e
WHERE NOT EXISTS (SELECT 1 FROM clinic."clinicStaff" s WHERE s."userID"=e."userID");
INSERT INTO clinic.veterinarians ("staffID",status)
SELECT s."staffID",s.status FROM clinic."clinicStaff" s JOIN auth."userRoles" ur ON ur."userID"=s."userID" JOIN auth.roles r ON r."roleID"=ur."roleID"
WHERE r."roleCode"='VETERINARIAN' AND r."isActive" ON CONFLICT ("staffID") DO NOTHING;
COMMIT;
