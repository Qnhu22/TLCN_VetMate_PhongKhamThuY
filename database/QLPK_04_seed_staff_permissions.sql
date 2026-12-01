-- đã chay 04. Giai doan 2: ho so nhan su/bac si/chuyen mon.
-- Phu thuoc auth cua 02/03. Bang nghiep vu da co trong 07_clinic.sql.
-- Audit dung chung phai co khi ghi nghiep vu: QLPK_shared_audit.sql.
BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode" = 'CLINIC_MANAGER' AND "isActive") THEN
        RAISE EXCEPTION 'Thieu role CLINIC_MANAGER hoat dong.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", name, description, module, "isActive") VALUES
('QLPK_STAFF_VIEW', 'Xem hồ sơ nhân sự và chuyên môn', 'Xem nhân viên, bác sĩ, chuyên môn và tác động vận hành.', 'CLINIC_MANAGER', true),
('QLPK_STAFF_MANAGE', 'Quản lý hồ sơ nhân sự và chuyên môn', 'Tạo/sửa hồ sơ nghiệp vụ, gán chuyên môn và trạng thái có kiểm tra tác động; không quản trị tài khoản.', 'CLINIC_MANAGER', true)
ON CONFLICT ("permissionCode") DO UPDATE SET
    name=EXCLUDED.name, description=EXCLUDED.description, module=EXCLUDED.module;
-- Khong bat lai quyen da bi admin vo hieu hoa khi chay lai.
INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
  AND p."permissionCode" IN ('QLPK_STAFF_VIEW','QLPK_STAFF_MANAGE')
ON CONFLICT ("roleID", "permissionID") DO NOTHING;
COMMIT;

SELECT r."roleCode", p."permissionCode", p."isActive"
FROM auth."rolePermissions" rp JOIN auth.roles r ON r."roleID"=rp."roleID"
JOIN auth.permissions p ON p."permissionID"=rp."permissionID"
WHERE r."roleCode"='CLINIC_MANAGER' AND p."permissionCode" IN ('QLPK_STAFF_VIEW','QLPK_STAFF_MANAGE');
