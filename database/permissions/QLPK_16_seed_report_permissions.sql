-- da chay 16 Giai đoạn 8: chỉ seed quyền trên bảng auth đã có. Không tạo bảng/cột báo cáo.
-- Không tạo user, đổi role user hoặc bật lại permission đã bị tắt.
BEGIN;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
  RAISE EXCEPTION 'Thiếu role CLINIC_MANAGER hoạt động.';
 END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_REPORT_VIEW','Xem báo cáo vận hành','Dashboard theo kỳ; lịch hẹn, ca, dịch vụ, tồn và thực thu khi có nguồn thanh toán.','CLINIC_MANAGER',true),
('QLPK_REPORT_EXPORT','Xuất báo cáo Excel','Xuất .xlsx theo bộ lọc, tối đa 5.000 dòng, không gồm bệnh án/thông tin liên hệ chủ nuôi; cần quyền VIEW.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('QLPK_REPORT_VIEW','QLPK_REPORT_EXPORT')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT "permissionCode","isActive" FROM auth.permissions WHERE "permissionCode" IN ('QLPK_REPORT_VIEW','QLPK_REPORT_EXPORT');