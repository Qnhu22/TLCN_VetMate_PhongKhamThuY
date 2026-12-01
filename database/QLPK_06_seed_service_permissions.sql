-- đã chạy 06. Role CLINIC_MANAGER phai da co va dang hoat dong.
BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
        RAISE EXCEPTION 'Thieu role CLINIC_MANAGER hoat dong.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_SERVICE_VIEW','Xem dịch vụ và năng lực','Xem danh mục, dịch vụ, bác sĩ thực hiện và tác động.','CLINIC_MANAGER',true),
('QLPK_SERVICE_MANAGE','Quản lý dịch vụ và năng lực','Sửa danh mục, cấu hình, chuyên môn và năng lực; không ghi đè giá.','CLINIC_MANAGER',true),
('QLPK_PRICE_MANAGE','Quản lý lịch giá dịch vụ','Giá ngay/tương lai, sửa-hủy giá tương lai; bảo toàn giá đã thực hiện.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
 AND p."permissionCode" IN ('QLPK_SERVICE_VIEW','QLPK_SERVICE_MANAGE','QLPK_PRICE_MANAGE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT p."permissionCode",p."isActive" FROM auth.permissions p
WHERE p."permissionCode" IN ('QLPK_SERVICE_VIEW','QLPK_SERVICE_MANAGE','QLPK_PRICE_MANAGE');
