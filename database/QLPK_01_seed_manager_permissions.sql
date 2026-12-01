-- đã chạy 01 -- Giai doan 1. NGUOI DUNG TU CHAY tren PostgreSQL.
-- Phu thuoc: 02_auth.sql, role CLINIC_MANAGER trong 03_seed_auth.sql.
-- Khong tao tai khoan, khong gan role cho user, khong cap quyen cho role khac.
BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode" = 'CLINIC_MANAGER' AND "isActive") THEN
        RAISE EXCEPTION 'Thieu role CLINIC_MANAGER dang hoat dong. Nho admin kiem tra role truoc.';
    END IF;
END $$;

INSERT INTO auth.permissions ("permissionCode", name, description, module, "isActive")
VALUES ('QLPK_DASHBOARD_VIEW', 'Xem tổng quan quản lý phòng khám',
        'Xem số liệu vận hành tổng hợp; chưa cấp quyền sửa nghiệp vụ.', 'CLINIC_MANAGER', true)
ON CONFLICT ("permissionCode") DO UPDATE SET
    name = EXCLUDED.name, description = EXCLUDED.description, module = EXCLUDED.module;
-- Khong bat lai permission da bi admin vo hieu hoa khi chay lai.
INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode" = 'CLINIC_MANAGER' AND r."isActive"
  AND p."permissionCode" = 'QLPK_DASHBOARD_VIEW' AND p."isActive"
ON CONFLICT ("roleID", "permissionID") DO NOTHING;
COMMIT;

-- Kiem tra chi doc sau khi chay:
SELECT r."roleCode", p."permissionCode", p."isActive"
FROM auth."rolePermissions" rp
JOIN auth.roles r ON r."roleID" = rp."roleID"
JOIN auth.permissions p ON p."permissionID" = rp."permissionID"
WHERE r."roleCode" = 'CLINIC_MANAGER' AND p."permissionCode" = 'QLPK_DASHBOARD_VIEW';
