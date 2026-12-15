-- da chay 16 Giai đoạn 8: chỉ seed quyền trên bảng auth đã có. Không tạo bảng/cột báo cáo.
-- Không tạo user, đổi role user hoặc bật lại permission đã bị tắt.
BEGIN;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
  RAISE EXCEPTION 'Thiếu role CLINIC_MANAGER hoạt động.';
 END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_VOUCHER_VIEW','Xem voucher','Tra cứu voucher và lượt sử dụng.','CLINIC_MANAGER',true),
('QLPK_VOUCHER_MANAGE','Quản lý voucher','Tạo, sửa và bật tắt voucher; cần quyền VIEW.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('QLPK_VOUCHER_VIEW','QLPK_VOUCHER_MANAGE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT "permissionCode","isActive" FROM auth.permissions WHERE "permissionCode" IN ('QLPK_VOUCHER_VIEW','QLPK_VOUCHER_MANAGE');