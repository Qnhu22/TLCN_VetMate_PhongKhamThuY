-- Chạy sau: 003_auth_roles_permissions.sql, 029_staff_veterinarian_profiles.sql.

BEGIN;
DO $$ BEGIN
 IF (SELECT count(*) FROM auth.roles WHERE "roleCode" IN ('RECEPTIONIST','PET_OWNER') AND "isActive") <> 2 THEN RAISE EXCEPTION 'Missing active roles'; END IF;
END $$;
INSERT INTO auth.permissions ("permissionCode", name, description, module, "isActive") VALUES
('OWNER_APPOINTMENT_MANAGE', 'Quản lý lịch hẹn của mình', 'Quản lý lịch hẹn của mình', 'PET_OWNER', TRUE),
('OWNER_INVOICE_VIEW', 'Xem hóa đơn của mình', 'Xem hóa đơn của mình', 'PET_OWNER', TRUE),
('OWNER_NOTIFICATION_MANAGE', 'Xem và đánh dấu thông báo cá nhân', 'Xem và đánh dấu thông báo cá nhân', 'PET_OWNER', TRUE),
('OWNER_PET_HEALTH_VIEW', 'Xem hồ sơ sức khỏe thú cưng', 'Xem hồ sơ sức khỏe thú cưng', 'PET_OWNER', TRUE),
('OWNER_PET_MANAGE', 'Quản lý thú cưng của mình', 'Quản lý thú cưng của mình', 'PET_OWNER', TRUE),
('OWNER_SHOP_ADDRESS_MANAGE', 'Quản lý địa chỉ giao hàng', 'Quản lý địa chỉ giao hàng', 'PET_OWNER', TRUE),
('OWNER_SHOP_CART_MANAGE', 'Quản lý giỏ hàng cá nhân', 'Quản lý giỏ hàng cá nhân', 'PET_OWNER', TRUE),
('OWNER_SHOP_ORDER_MANAGE', 'Đặt hàng và quản lý đơn hàng', 'Đặt hàng và quản lý đơn hàng', 'PET_OWNER', TRUE),
('OWNER_SHOP_RETURN_MANAGE', 'Yêu cầu trả hàng và xem minh chứng', 'Yêu cầu trả hàng và xem minh chứng', 'PET_OWNER', TRUE),
('OWNER_SHOP_VOUCHER_MANAGE', 'Lưu và xem voucher cá nhân', 'Lưu và xem voucher cá nhân', 'PET_OWNER', TRUE),
('OWNER_SHOP_WISHLIST_MANAGE', 'Quản lý sản phẩm yêu thích', 'Quản lý sản phẩm yêu thích', 'PET_OWNER', TRUE),
('REC_APPOINTMENT_MANAGE', 'Đặt lịch, tiếp nhận và xử lý lịch hẹn', 'Đặt lịch, tiếp nhận và xử lý lịch hẹn', 'RECEPTIONIST', TRUE),
('REC_APPOINTMENT_VIEW', 'Xem lịch hẹn và hàng đợi', 'Xem lịch hẹn và hàng đợi', 'RECEPTIONIST', TRUE),
('REC_BILLING_MANAGE', 'Lập hóa đơn, thanh toán và bàn giao', 'Lập hóa đơn, thanh toán và bàn giao', 'RECEPTIONIST', TRUE),
('REC_BILLING_RECONCILE', 'Đối soát thanh toán', 'Đối soát thanh toán', 'RECEPTIONIST', TRUE),
('REC_BILLING_RETURN_MANAGE', 'Xử lý trả hàng và hoàn tiền hóa đơn', 'Xử lý trả hàng và hoàn tiền hóa đơn', 'RECEPTIONIST', TRUE),
('REC_CUSTOMER_MANAGE', 'Tạo khách hàng', 'Tạo khách hàng', 'RECEPTIONIST', TRUE),
('REC_CUSTOMER_VIEW', 'Xem khách hàng', 'Xem khách hàng', 'RECEPTIONIST', TRUE),
('REC_DASHBOARD_VIEW', 'Xem tổng quan và danh mục tham chiếu', 'Xem tổng quan và danh mục tham chiếu', 'RECEPTIONIST', TRUE),
('REC_NOTIFICATION_MANAGE', 'Xem và đánh dấu thông báo', 'Xem và đánh dấu thông báo', 'RECEPTIONIST', TRUE),
('REC_PET_MANAGE', 'Tạo và sửa thú cưng', 'Tạo và sửa thú cưng', 'RECEPTIONIST', TRUE),
('REC_PET_VIEW', 'Xem thú cưng', 'Xem thú cưng', 'RECEPTIONIST', TRUE),
('REC_SHOP_ORDER_MANAGE', 'Quản lý đơn hàng cửa hàng', 'Quản lý đơn hàng cửa hàng', 'RECEPTIONIST', TRUE),
('REC_SHOP_RETURN_MANAGE', 'Xử lý trả hàng và hoàn tiền Shop', 'Xử lý trả hàng và hoàn tiền Shop', 'RECEPTIONIST', TRUE)
ON CONFLICT ("permissionCode") DO NOTHING;
INSERT INTO auth."rolePermissions" ("roleID", "permissionID")
SELECT r."roleID", p."permissionID" FROM auth.roles r JOIN auth.permissions p ON p.module = r."roleCode"
WHERE p."permissionCode" IN ('OWNER_APPOINTMENT_MANAGE','OWNER_INVOICE_VIEW','OWNER_NOTIFICATION_MANAGE','OWNER_PET_HEALTH_VIEW','OWNER_PET_MANAGE','OWNER_SHOP_ADDRESS_MANAGE','OWNER_SHOP_CART_MANAGE','OWNER_SHOP_ORDER_MANAGE','OWNER_SHOP_RETURN_MANAGE','OWNER_SHOP_VOUCHER_MANAGE','OWNER_SHOP_WISHLIST_MANAGE','REC_APPOINTMENT_MANAGE','REC_APPOINTMENT_VIEW','REC_BILLING_MANAGE','REC_BILLING_RECONCILE','REC_BILLING_RETURN_MANAGE','REC_CUSTOMER_MANAGE','REC_CUSTOMER_VIEW','REC_DASHBOARD_VIEW','REC_NOTIFICATION_MANAGE','REC_PET_MANAGE','REC_PET_VIEW','REC_SHOP_ORDER_MANAGE','REC_SHOP_RETURN_MANAGE')
ON CONFLICT DO NOTHING;
COMMIT;
