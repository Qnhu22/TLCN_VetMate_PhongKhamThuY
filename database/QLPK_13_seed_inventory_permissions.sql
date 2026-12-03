-- da chay 13 Giai đoạn 6: không tạo user, không đổi role user, không bật lại quyền đã bị tắt.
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
