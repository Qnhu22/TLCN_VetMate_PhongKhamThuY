-- Chạy sau: 002_auth.sql, 003_auth_roles_permissions.sql, 007_clinic.sql, 009_medical_visits.sql, 010_diagnostics.sql, 011_vaccinations_followups.sql, 012_prescriptions.sql, 018_inventory_stock.sql.

BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode" = 'VETERINARIAN' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role VETERINARIAN hoạt động. Kiểm tra seed 03 trước.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", "name", "description", "module", "isActive") VALUES
 ('VET_DASHBOARD_VIEW', 'Xem tổng quan bác sĩ', 'Thống kê lịch khám được giao cho bản thân.', 'VETERINARIAN', true),
 ('VET_SCHEDULE_VIEW_SELF', 'Xem lịch làm việc cá nhân', 'Chỉ lịch phân công của bác sĩ hiện tại.', 'VETERINARIAN', true),
 ('VET_LEAVE_VIEW_SELF', 'Xem yêu cầu nghỉ cá nhân', 'Chỉ yêu cầu nghỉ của bản thân.', 'VETERINARIAN', true),
 ('VET_LEAVE_CREATE_SELF', 'Gửi yêu cầu nghỉ cá nhân', 'Gửi yêu cầu chờ quản lý duyệt.', 'VETERINARIAN', true),
 ('VET_LEAVE_CANCEL_SELF', 'Hủy yêu cầu nghỉ cá nhân', 'Chỉ hủy yêu cầu của mình còn PENDING.', 'VETERINARIAN', true)
ON CONFLICT ("permissionCode") DO UPDATE SET
 "name" = EXCLUDED."name", "description" = EXCLUDED."description", "module" = EXCLUDED."module";

INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode" = 'VETERINARIAN' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('VET_DASHBOARD_VIEW', 'VET_SCHEDULE_VIEW_SELF',
 'VET_LEAVE_VIEW_SELF', 'VET_LEAVE_CREATE_SELF', 'VET_LEAVE_CANCEL_SELF')
ON CONFLICT ("roleID", "permissionID") DO NOTHING;
COMMIT;

BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode" = 'VETERINARIAN' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role VETERINARIAN hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", "name", "description", "module", "isActive") VALUES
 ('APPOINTMENT_VIEW_ASSIGNED', 'Xem lịch khám được giao', 'Chỉ lịch được phân công hoặc ca được tham gia.', 'VETERINARIAN', true),
 ('QUEUE_VIEW_ASSIGNED', 'Xem danh sách chờ được giao', 'Chỉ lượt đã check-in trong phạm vi bác sĩ.', 'VETERINARIAN', true),
 ('VISIT_START', 'Bắt đầu ca khám được giao', 'Chỉ bác sĩ được phân công chính nhận lượt CHECKED_IN.', 'VETERINARIAN', true),
 ('VISIT_VIEW_ASSIGNED', 'Xem ca khám tham gia', 'Chỉ ca có bác sĩ trong VisitVeterinarian.', 'VETERINARIAN', true)
ON CONFLICT ("permissionCode") DO UPDATE SET
 "name"=EXCLUDED."name", "description"=EXCLUDED."description", "module"=EXCLUDED."module";
INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='VETERINARIAN' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('APPOINTMENT_VIEW_ASSIGNED','QUEUE_VIEW_ASSIGNED','VISIT_START','VISIT_VIEW_ASSIGNED')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;

BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='VETERINARIAN' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role VETERINARIAN hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", "name", "description", "module", "isActive") VALUES
 ('VISIT_UPDATE_ASSIGNED', 'Cập nhật bệnh án được giao', 'Chỉ bác sĩ PRIMARY sửa ca DRAFT đang IN_PROGRESS.', 'VETERINARIAN', true),
 ('VISIT_COMPLETE', 'Hoàn tất ca khám được giao', 'Chỉ PRIMARY chốt ca; phải có cả quyền cập nhật bệnh án.', 'VETERINARIAN', true),
 ('PET_HISTORY_VIEW_FOR_CARE', 'Xem lịch sử thú cưng để khám', 'Chỉ qua ca đang tham gia; ca cũ hoàn tất hoặc ca mình tham gia.', 'VETERINARIAN', true)
ON CONFLICT ("permissionCode") DO UPDATE SET
 "name"=EXCLUDED."name", "description"=EXCLUDED."description", "module"=EXCLUDED."module";
INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='VETERINARIAN' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('VISIT_UPDATE_ASSIGNED','VISIT_COMPLETE','PET_HISTORY_VIEW_FOR_CARE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;

BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='VETERINARIAN' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role VETERINARIAN hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", "name", "description", "module", "isActive") VALUES
 ('DIAGNOSTIC_ORDER_VIEW','Xem chỉ định trong phạm vi chăm sóc','Tham gia ca hoặc lịch sử pet được phép.','VETERINARIAN',true),
 ('DIAGNOSTIC_ORDER_CREATE','Tạo chỉ định dịch vụ','Chỉ bác sĩ chính của ca đang khám.','VETERINARIAN',true),
 ('DIAGNOSTIC_ORDER_CANCEL','Hủy chỉ định chưa hoàn tất','Chỉ bác sĩ chính, có lý do hủy.','VETERINARIAN',true),
 ('DIAGNOSTIC_RESULT_UPDATE','Nhập kết quả được giao','Chỉ người thực hiện được phân công trên ca tham gia.','VETERINARIAN',true)
ON CONFLICT ("permissionCode") DO UPDATE SET
 "name"=EXCLUDED."name", "description"=EXCLUDED."description", "module"=EXCLUDED."module";
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='VETERINARIAN' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('DIAGNOSTIC_ORDER_VIEW','DIAGNOSTIC_ORDER_CREATE','DIAGNOSTIC_ORDER_CANCEL','DIAGNOSTIC_RESULT_UPDATE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;

BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='VETERINARIAN' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role VETERINARIAN hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", "name", "description", "module", "isActive") VALUES
 ('PRESCRIPTION_VIEW','Xem đơn thuốc trong phạm vi chăm sóc','Ca tham gia hoặc bệnh án lịch sử được phép.','VETERINARIAN',true),
 ('PRESCRIPTION_CREATE','Kê đơn thuốc','Bác sĩ chính của ca đang khám, thuốc có hồ sơ hợp lệ.','VETERINARIAN',true),
 ('PRESCRIPTION_UPDATE','Sửa đơn thuốc chưa cấp phát','Bác sĩ kê đơn, đang là bác sĩ chính, ca chưa chốt; kiểm tra cấp phát.','VETERINARIAN',true),
 ('PRESCRIPTION_CANCEL','Hủy đơn thuốc chưa cấp phát','Bác sĩ kê đơn, ca chưa chốt, có lý do; kiểm tra cấp phát.','VETERINARIAN',true)
ON CONFLICT ("permissionCode") DO UPDATE SET
 "name"=EXCLUDED."name", "description"=EXCLUDED."description", "module"=EXCLUDED."module";
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='VETERINARIAN' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('PRESCRIPTION_VIEW','PRESCRIPTION_CREATE','PRESCRIPTION_UPDATE','PRESCRIPTION_CANCEL')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;

BEGIN;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='VETERINARIAN' AND "isActive") THEN
        RAISE EXCEPTION 'Thiếu role VETERINARIAN hoạt động.';
    END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", "name", "description", "module", "isActive") VALUES
 ('VACCINATION_RECORD_VIEW','Xem tiêm phòng trong phạm vi chăm sóc','Ca tham gia; lịch sử cần thêm quyền lịch sử chăm sóc.','VETERINARIAN',true),
 ('VACCINATION_RECORD_CREATE','Ghi nhận tiêm phòng','Bác sĩ PRIMARY hoặc được phân công PROCEDURE trong ca đang khám.','VETERINARIAN',true),
 ('FOLLOW_UP_VIEW','Xem đề nghị tái khám','Ca tham gia hoặc lịch sử được phép.','VETERINARIAN',true),
 ('FOLLOW_UP_CREATE','Tạo đề nghị tái khám','Bác sĩ chính, ca chưa chốt; không tự đặt lịch.','VETERINARIAN',true),
 ('FOLLOW_UP_UPDATE','Cập nhật đề nghị tái khám','Bác sĩ chính; ca đã chốt chỉ cập nhật liên kết/trạng thái, không sửa nội dung chuyên môn.','VETERINARIAN',true)
ON CONFLICT ("permissionCode") DO UPDATE SET
 "name"=EXCLUDED."name", "description"=EXCLUDED."description", "module"=EXCLUDED."module";
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='VETERINARIAN' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('VACCINATION_RECORD_VIEW','VACCINATION_RECORD_CREATE','FOLLOW_UP_VIEW','FOLLOW_UP_CREATE','FOLLOW_UP_UPDATE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
