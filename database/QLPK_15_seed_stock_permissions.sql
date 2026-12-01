-- da chay 15 Giai đoạn 7: không tạo tài khoản, không đổi role/tình trạng user; không bật lại quyền đã tắt.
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