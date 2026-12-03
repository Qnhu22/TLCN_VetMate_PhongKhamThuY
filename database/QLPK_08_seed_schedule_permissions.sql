--  đã chạy 08 Không tạo tài khoản, không đổi trạng thái/role của tài khoản.
BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role CLINIC_MANAGER hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_SCHEDULE_VIEW','Xem lịch bác sĩ','Lịch ngày/tuần, nghỉ đã duyệt và cảnh báo bố trí.','CLINIC_MANAGER',true),
('QLPK_SCHEDULE_MANAGE','Phân công lịch bác sĩ','Sửa hai buổi, phụ trách cấp cứu, preview và áp dụng lịch.','CLINIC_MANAGER',true),
('QLPK_TEAM_MANAGE','Quản lý nhóm luân phiên','Mẫu luân phiên A/B; áp dụng cần thêm quyền phân công.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('QLPK_SCHEDULE_VIEW','QLPK_SCHEDULE_MANAGE','QLPK_TEAM_MANAGE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT "permissionCode","isActive" FROM auth.permissions
WHERE "permissionCode" IN ('QLPK_SCHEDULE_VIEW','QLPK_SCHEDULE_MANAGE','QLPK_TEAM_MANAGE');
