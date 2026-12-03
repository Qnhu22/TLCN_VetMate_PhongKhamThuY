-- đã chạy 11 Không tạo user, không thay role của user, không tự bật lại quyền bị vô hiệu hóa.
BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role CLINIC_MANAGER hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_LEAVE_VIEW','Xem đơn nghỉ và tác động','Danh sách, chi tiết, tồn đọng nghỉ phép.','CLINIC_MANAGER',true),
('QLPK_LEAVE_REVIEW','Xét duyệt nghỉ và theo dõi','Cần thêm quyền xem đơn nghỉ; không tự rút duyệt.','CLINIC_MANAGER',true),
('QLPK_LEAVE_EMERGENCY','Ghi nhận nghỉ đột xuất','Cần thêm VIEW; kiểm tra bàn giao và phương án thay thế.','CLINIC_MANAGER',true),
('QLPK_APPOINTMENT_VIEW','Giám sát lịch hẹn','Thông tin hành chính phục vụ điều phối.','CLINIC_MANAGER',true),
('QLPK_APPOINTMENT_RESCHEDULE','Đổi thời gian hẹn','Chỉ PENDING/CONFIRMED, xác nhận đã thống nhất với khách.','CLINIC_MANAGER',true),
('QLPK_APPOINTMENT_REASSIGN','Chuyển bác sĩ hẹn','Bác sĩ đủ năng lực và giờ khả dụng; không đổi PRIMARY ca đã bắt đầu.','CLINIC_MANAGER',true),
('QLPK_APPOINTMENT_CANCEL','Hủy lịch hẹn','Hủy PENDING/CONFIRMED có lý do, không xóa lịch.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('QLPK_LEAVE_VIEW','QLPK_LEAVE_REVIEW','QLPK_LEAVE_EMERGENCY','QLPK_APPOINTMENT_VIEW',
    'QLPK_APPOINTMENT_RESCHEDULE','QLPK_APPOINTMENT_REASSIGN','QLPK_APPOINTMENT_CANCEL')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT "permissionCode","isActive" FROM auth.permissions WHERE "permissionCode" IN
('QLPK_LEAVE_VIEW','QLPK_LEAVE_REVIEW','QLPK_LEAVE_EMERGENCY','QLPK_APPOINTMENT_VIEW','QLPK_APPOINTMENT_RESCHEDULE','QLPK_APPOINTMENT_REASSIGN','QLPK_APPOINTMENT_CANCEL');
