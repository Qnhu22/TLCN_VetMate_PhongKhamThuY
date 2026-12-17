-- Chạy sau: 002_auth.sql, 003_auth_roles_permissions.sql, 007_clinic.sql, 016_service_pricing.sql, 017_schedules_leaves.sql, 018_inventory_stock.sql, 025_vouchers.sql.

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

INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode" = 'CLINIC_MANAGER' AND r."isActive"
  AND p."permissionCode" = 'QLPK_DASHBOARD_VIEW' AND p."isActive"
ON CONFLICT ("roleID", "permissionID") DO NOTHING;
COMMIT;

SELECT r."roleCode", p."permissionCode", p."isActive"
FROM auth."rolePermissions" rp
JOIN auth.roles r ON r."roleID" = rp."roleID"
JOIN auth.permissions p ON p."permissionID" = rp."permissionID"
WHERE r."roleCode" = 'CLINIC_MANAGER' AND p."permissionCode" = 'QLPK_DASHBOARD_VIEW';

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

BEGIN;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
  RAISE EXCEPTION 'Thiếu role CLINIC_MANAGER hoạt động.';
 END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_INVENTORY_VIEW','Xem danh mục kho','Nhóm, sản phẩm, hồ sơ thuốc, nhà cung cấp và lịch sử giá bán.','CLINIC_MANAGER',true),
('QLPK_PRODUCT_MANAGE','Quản lý danh mục sản phẩm','Nhóm, sản phẩm/thuốc, giá bán hiện tại và trạng thái; không ghi tồn.','CLINIC_MANAGER',true),
('QLPK_SUPPLIER_MANAGE','Quản lý nhà cung cấp','Danh mục/liên hệ/trạng thái, không quản lý công nợ hoặc đặt mua.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('QLPK_INVENTORY_VIEW','QLPK_PRODUCT_MANAGE','QLPK_SUPPLIER_MANAGE')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT "permissionCode","isActive" FROM auth.permissions
WHERE "permissionCode" IN ('QLPK_INVENTORY_VIEW','QLPK_PRODUCT_MANAGE','QLPK_SUPPLIER_MANAGE');

BEGIN;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM auth.roles WHERE "roleCode"='CLINIC_MANAGER' AND "isActive") THEN
  RAISE EXCEPTION 'Thiếu role CLINIC_MANAGER hoạt động.';
 END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode",name,description,module,"isActive") VALUES
('QLPK_STOCK_VIEW','Xem kho và giao dịch','Lô, tồn sổ/khả dụng, phiếu giao dịch và cảnh báo.','CLINIC_MANAGER',true),
('QLPK_STOCK_IMPORT','Nhập kho','Xem trước và xác nhận phiếu nhập nhiều dòng. Cần QLPK_STOCK_VIEW.','CLINIC_MANAGER',true),
('QLPK_STOCK_EXPORT','Xuất kho và cấp phát','Xuất nội bộ/cấp từng phần theo đơn và FEFO. Cần QLPK_STOCK_VIEW.','CLINIC_MANAGER',true),
('QLPK_STOCK_ADJUST','Điều chỉnh tồn và trạng thái lô','Nhập số thực đếm, ghi chênh lệch có lý do; ngừng/mở lô. Cần QLPK_STOCK_VIEW.','CLINIC_MANAGER',true)
ON CONFLICT ("permissionCode") DO UPDATE SET name=EXCLUDED.name,description=EXCLUDED.description,module=EXCLUDED.module;
INSERT INTO auth."rolePermissions" ("roleID","permissionID")
SELECT r."roleID",p."permissionID" FROM auth.roles r CROSS JOIN auth.permissions p
WHERE r."roleCode"='CLINIC_MANAGER' AND r."isActive" AND p."isActive"
AND p."permissionCode" IN ('QLPK_STOCK_VIEW','QLPK_STOCK_IMPORT','QLPK_STOCK_EXPORT','QLPK_STOCK_ADJUST')
ON CONFLICT ("roleID","permissionID") DO NOTHING;
COMMIT;
SELECT "permissionCode","isActive" FROM auth.permissions WHERE "permissionCode" LIKE 'QLPK_STOCK_%';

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
