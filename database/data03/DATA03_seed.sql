-- ============================================================================
-- DATA03_seed.sql — DU LIEU NEN & TON KHO THUC TE VETMATE (ROLLBACK DEFAULT)
-- Database muc tieu: vetmate_integration (sau khi da nghiem thu DATA02)
-- KHONG tu COMMIT. Chi doi ROLLBACK; thanh COMMIT; sau khi duyet & chay thu.
-- ============================================================================

BEGIN;

-- 0. Kiem tra dung database, trang thai DATA02 sach & chong chay lap
DO $$
BEGIN
    IF current_database() <> 'vetmate_integration' THEN
        RAISE EXCEPTION 'ABORT: Sai database (%), phai la vetmate_integration!', current_database();
    END IF;
    IF NOT EXISTS (SELECT 1 FROM inventory.products WHERE "productCode" = 'FOOD-DOG-001' AND status = 'ACTIVE') THEN
        RAISE EXCEPTION 'ABORT: Database chua co danh muc DATA02!';
    END IF;
    IF (SELECT COUNT(*) FROM billing.orders) > 0 OR (SELECT COUNT(*) FROM booking.appointments) > 0 OR (SELECT COUNT(*) FROM medical."medicalVisits") > 0 THEN
        RAISE EXCEPTION 'ABORT: Da phat sinh du lieu nghiep vu (orders/appointments/medicalVisits)!';
    END IF;
    IF EXISTS (SELECT 1 FROM auth.users WHERE email = 'minhanh.nguyen@example.com') OR EXISTS (SELECT 1 FROM inventory."productBatches" WHERE "lotNumber" = 'LOT-FOOD-DOG-001-L2') THEN
        RAISE EXCEPTION 'ABORT: DATA03 da duoc ap dung truoc do!';
    END IF;
END $$;

-- 1. Snapshot toan bo bang can bao toan & metadata truoc khi ghi
CREATE TEMP TABLE _d3_snap_meta ON COMMIT DROP AS
SELECT
    (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS tbl_cnt,
    (SELECT COUNT(*) FROM pg_constraint WHERE contype='p' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS pk_cnt,
    (SELECT COUNT(*) FROM pg_constraint WHERE contype='f' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS fk_cnt,
    (SELECT COUNT(*) FROM pg_constraint WHERE contype='c' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS chk_cnt,
    (SELECT COUNT(*) FROM pg_constraint WHERE contype='u' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS uq_cnt,
    (SELECT COUNT(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog','information_schema')) AS trig_cnt;

CREATE TEMP TABLE _d3_snap_0 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "auth"."roles" t ORDER BY "roleID";
CREATE TEMP TABLE _d3_snap_1 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "auth"."permissions" t ORDER BY "permissionID";
CREATE TEMP TABLE _d3_snap_2 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "auth"."rolePermissions" t ORDER BY "roleID","permissionID";
CREATE TEMP TABLE _d3_snap_3 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."clinicStaff" t ORDER BY "staffID";
CREATE TEMP TABLE _d3_snap_4 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."veterinarians" t ORDER BY "veterinarianID";
CREATE TEMP TABLE _d3_snap_5 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."specialties" t ORDER BY "specialtyID";
CREATE TEMP TABLE _d3_snap_6 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."services" t ORDER BY "serviceID";
CREATE TEMP TABLE _d3_snap_7 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."servicePrices" t ORDER BY "servicePriceID";
CREATE TEMP TABLE _d3_snap_8 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."veterinarianServices" t ORDER BY "veterinarianID","serviceID";
CREATE TEMP TABLE _d3_snap_9 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."veterinarianSpecialties" t ORDER BY "veterinarianID","specialtyID";
CREATE TEMP TABLE _d3_snap_10 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "inventory"."products" t ORDER BY "productID";
CREATE TEMP TABLE _d3_snap_11 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "inventory"."medicineProfiles" t ORDER BY "medicineProfileID";
CREATE TEMP TABLE _d3_snap_12 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "inventory"."suppliers" t ORDER BY "supplierID";
CREATE TEMP TABLE _d3_snap_13 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "medical"."vaccines" t ORDER BY "vaccineID";
CREATE TEMP TABLE _d3_snap_14 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "medical"."species" t ORDER BY "speciesID";
CREATE TEMP TABLE _d3_snap_15 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "medical"."breeds" t ORDER BY "breedID";
CREATE TEMP TABLE _d3_snap_16 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "billing"."shopVouchers" t ORDER BY "voucherID";
CREATE TEMP TABLE _d3_snap_17 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "audit"."events" t ORDER BY "eventID";
CREATE TEMP TABLE _d3_snap_old_users ON COMMIT DROP AS SELECT "userID", to_jsonb(u) AS row_j FROM auth.users u ORDER BY "userID";
CREATE TEMP TABLE _d3_snap_old_owners ON COMMIT DROP AS SELECT "ownerID", to_jsonb(o) AS row_j FROM medical."ownerProfiles" o ORDER BY "ownerID";
CREATE TEMP TABLE _d3_snap_old_pets ON COMMIT DROP AS SELECT "petID", to_jsonb(p) AS row_j FROM medical.pets p ORDER BY "petID";
CREATE TEMP TABLE _d3_snap_old_addrs ON COMMIT DROP AS SELECT "addressID", to_jsonb(a) AS row_j FROM billing."ownerAddresses" a ORDER BY "addressID";

-- 2. Them 22 chu nuoi moi (auth.users, auth.userRoles, medical.ownerProfiles, customerActivationLinks)
DO $$
DECLARE
    v_role_id bigint;
    v_uid bigint;
    v_oid bigint;
BEGIN
    SELECT "roleID" INTO v_role_id FROM auth.roles WHERE "roleCode" = 'PET_OWNER';
    IF v_role_id IS NULL THEN RAISE EXCEPTION 'Khong tim thay role PET_OWNER'; END IF;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('minhanh.nguyen@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Nguyễn Minh Anh', '0901234501', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '12 Nguyễn Văn Cừ, Quận 5, TP.HCM', '0901234901', 'Khách hàng thân thiết nuôi chó mèo')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('ngocmai.tran@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Trần Ngọc Mai', '0901234502', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '45 Lê Lợi, Quận 1, TP.HCM', '0901234902', 'Thường đặt lịch khám định kỳ')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('hoangnam.le@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Lê Hoàng Nam', '0901234503', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '88 Võ Văn Ngân, Thủ Đức, TP.HCM', '0901234903', 'Nuôi chó giống lớn')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('thuha.pham@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Phạm Thu Hà', '0901234504', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '210 Phan Xích Long, Phú Nhuận, TP.HCM', '0901234904', 'Khách hàng mua hàng Shop thường xuyên')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('thanhtruc.vo@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Võ Thanh Trúc', '0901234505', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '15 Cách Mạng Tháng 8, Quận 3, TP.HCM', '0901234905', 'Nuôi mèo và thỏ cảnh')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('quochuy.dang@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Đặng Quốc Huy', '0901234506', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '67 Nguyễn Thị Thập, Quận 7, TP.HCM', '0901234906', 'Ưu tiên giao hàng giờ hành chính')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('khanhlinh.bui@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Bùi Khánh Linh', '0901234507', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '104 Cộng Hòa, Tân Bình, TP.HCM', '0901234907', 'Khách hàng mới đăng ký online')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('giahan.ho@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Hồ Gia Hân', '0901234508', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '29 Hai Bà Trưng, Quận 1, TP.HCM', '0901234908', 'Nuôi chó Corgi và mèo Anh')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('quangminh.ngo@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Ngô Quang Minh', '0901234509', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '320 Lý Thường Kiệt, Quận 10, TP.HCM', '0901234909', 'Chú ý lịch tiêm phòng hàng năm')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('thuyduong.do@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Đỗ Thùy Dương', '0901234510', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '56 Điện Biên Phủ, Bình Thạnh, TP.HCM', '0901234910', 'Nuôi thú nhỏ và chim cảnh')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('tuankiet.vu@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Vũ Tuấn Kiệt', '0901234511', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '190 Trường Chinh, Tân Phú, TP.HCM', '0901234911', 'Khách hàng đặt lịch cuối tuần')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('baongoc.ly@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Lý Bảo Ngọc', '0901234512', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '78 Hoàng Văn Thụ, Phú Nhuận, TP.HCM', '0901234912', 'Thường mua cát vệ sinh và pate')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('giabao.truong@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Trương Gia Bảo', '0901234513', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '142 Kinh Dương Vương, Quận 6, TP.HCM', '0901234913', 'Nuôi bò sát và hamster')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('thanhthao.huynh@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Huỳnh Thanh Thảo', '0901234514', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '25 Pasteur, Quận 1, TP.HCM', '0901234914', 'Khách hàng nhận tại phòng khám')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('anhtuan.phan@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Phan Anh Tuấn', '0901234515', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '401 Xa Lộ Hà Nội, Thủ Đức, TP.HCM', '0901234915', 'Tài khoản mới chưa thêm thú cưng')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('phuonglinh.mai@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Mai Phương Linh', '0901234516', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '99 Nguyễn Văn Đậu, Bình Thạnh, TP.HCM', '0901234916', 'Tài khoản mới tạo chưa có thú cưng')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('hoangphuc.duong@example.com', 'scrypt:32768:8:1$SYCFMVNWu3BGRuF0$ef1e0273314b6b10ae03fc6a0a9454f8431b2c67c867d42bb94eb66e00f5dc03db9052ad2ad73978442067e83d7d7398472109b90e702a1ad5a0006dc271d9a9', 'Dương Hoàng Phúc', '0901234517', 'PENDING_VERIFICATION')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '18 Phan Văn Trị, Gò Vấp, TP.HCM', '0901234917', 'Tiếp nhận tại quầy chưa kích hoạt tài khoản')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth."customerActivationLinks" ("userID", "tokenHash", "expiresAt")
    VALUES (v_uid, encode(gen_random_bytes(32), 'hex'), now() + interval '7 days');
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('ngocanh.ta@example.com', 'scrypt:32768:8:1$X1xhAT9KhYysKTc7$2e15f467a48915a0511f887c82792fa35e2a09423a8fae4d3fc118a084ba17289f0c78c34f917e07bb5c74ee04fa45f58b9ea1884f46cb154bf4dded2b0a6144', 'Tạ Ngọc Ánh', '0901234518', 'PENDING_VERIFICATION')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '73 Lạc Long Quân, Quận 11, TP.HCM', '0901234918', 'Khách lẻ tại quầy chờ kích hoạt')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth."customerActivationLinks" ("userID", "tokenHash", "expiresAt")
    VALUES (v_uid, encode(gen_random_bytes(32), 'hex'), now() + interval '7 days');
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('minhtri.chau@example.com', 'scrypt:32768:8:1$gx2Ab4UTs4rTMYvJ$3e31d0966e753d5ca5f9079c15d39faa5cff456305cf254aed25551a03e5d059619f01db4443f25813b379d185c677f6e894d9974e933c8c5fc44d6fca078e66', 'Châu Minh Trí', '0901234519', 'PENDING_VERIFICATION')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '250 Tô Hiến Thành, Quận 10, TP.HCM', '0901234919', 'Khách khám trực tiếp tại quầy')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth."customerActivationLinks" ("userID", "tokenHash", "expiresAt")
    VALUES (v_uid, encode(gen_random_bytes(32), 'hex'), now() + interval '7 days');
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('kieutrinh.lam@example.com', 'scrypt:32768:8:1$UFIB40N89sCpqdgR$ee36aa1b333d16ec8c4d70924554edb501a801b9b126e49affbcabbcf2a2efa797104039dfd41443d28e826b6560b987bc166d72ec41e4d09e84b842e20ff95c', 'Lâm Kiều Trinh', '0901234520', 'PENDING_VERIFICATION')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '60 Trần Hưng Đạo, Quận 5, TP.HCM', '0901234920', 'Khách tiêm phòng tiếp nhận tại quầy')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth."customerActivationLinks" ("userID", "tokenHash", "expiresAt")
    VALUES (v_uid, encode(gen_random_bytes(32), 'hex'), now() + interval '7 days');
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('quockhanh.dinh@example.com', 'scrypt:32768:8:1$BfSb5ViupAKIk9Ag$c392c7f876cc806e2c682d352059962241f39576c6e255713cbe7fb565e5a92c107f007ebf37431df1b8c8f9a3b001977868718fda0348216913ae6704f36900', 'Đinh Quốc Khánh', '0901234521', 'PENDING_VERIFICATION')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '112 Quang Trung, Gò Vấp, TP.HCM', '0901234921', 'Khách tại quầy chờ xác minh email')
    RETURNING "ownerID" INTO v_oid;
    INSERT INTO auth."customerActivationLinks" ("userID", "tokenHash", "expiresAt")
    VALUES (v_uid, encode(gen_random_bytes(32), 'hex'), now() + interval '7 days');
    INSERT INTO auth.users (email, "passwordHash", "fullName", phone, status)
    VALUES ('thaovy.vuong@example.com', 'scrypt:32768:8:1$XcdVg02KJaQPwqfs$bac5702703b5ec14f9a8728e280c645a2eacbd105e25dbe7069ce10e6589f69a96a4a3cbef6a3e5abec591dea9cbe04dd77abf7297a3bdd10b9215fa46f79b85', 'Vương Thảo Vy', '0901234522', 'ACTIVE')
    RETURNING "userID" INTO v_uid;
    INSERT INTO auth."userRoles" ("userID", "roleID") VALUES (v_uid, v_role_id);
    INSERT INTO medical."ownerProfiles" ("userID", address, "emergencyPhone", note)
    VALUES (v_uid, '33 Nguyễn Đình Chiểu, Quận 3, TP.HCM', '0901234922', 'Nuôi mèo cảnh nhiều bé')
    RETURNING "ownerID" INTO v_oid;
END $$;

-- 3. Them 42 thu cung moi & lich su can nang (medical.pets, medical.petWeightHistory)
DO $$
DECLARE
    v_oid bigint;
    v_pid bigint;
BEGIN
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhanh.nguyen@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 10, 'Bông', 'FEMALE', '2023-04-12'::date, 'Trắng kem', TRUE, 'ACTIVE', 'Poodle nhỏ ngoan, hay ăn')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 5.1, now() - interval '120 days', 'Cân nặng kiểm tra định kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 5.3, now() - interval '45 days', 'Tăng cân nhẹ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 5.4, now() - interval '5 days', 'Cân nặng hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhanh.nguyen@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 12, 'Mướp', 'MALE', '2022-08-20'::date, 'Mướp vằn', TRUE, 'ACTIVE', 'Mèo ta hiền lành')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.5, now() - interval '90 days', 'Cân nặng nền');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.6, now() - interval '10 days', 'Ổn định');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhanh.nguyen@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 8, 'Bắp', 'MALE', '2024-02-14'::date, 'Vàng trắng', FALSE, 'ACTIVE', 'Corgi năng động')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 10.2, now() - interval '60 days', 'Cân kiểm tra');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 10.8, now() - interval '7 days', 'Phát triển tốt');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocmai.tran@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 18, 'Mochi', 'FEMALE', '2024-05-10'::date, 'Xám xanh', TRUE, 'ACTIVE', 'Mèo Anh lông ngắn')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.5, now() - interval '80 days', 'Cân đầu kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.8, now() - interval '12 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocmai.tran@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 7, 'Lucky', 'MALE', '2021-11-05'::date, 'Vàng kim', TRUE, 'ACTIVE', 'Golden Retriever trưởng thành')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 28.0, now() - interval '100 days', 'Cân định kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 28.5, now() - interval '15 days', 'Khỏe mạnh');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='hoangnam.le@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 5, 'Gấu', 'MALE', '2022-01-18'::date, 'Đen trắng', TRUE, 'ACTIVE', 'Husky thích vận động')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 23.4, now() - interval '75 days', 'Cân định kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 24.0, now() - interval '8 days', 'Ổn định');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='hoangnam.le@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 6, 'Simba', 'MALE', '2020-06-22'::date, 'Vàng nhạt', TRUE, 'ACTIVE', 'Labrador 6 tuổi')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 30.2, now() - interval '15 days', 'Cân nặng hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuha.pham@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 13, 'Miu', 'FEMALE', '2023-09-01'::date, 'Trắng nâu (Seal Bicolor)', TRUE, 'ACTIVE', 'Ragdoll hiền')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.9, now() - interval '50 days', 'Cân ban đầu');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.1, now() - interval '6 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuha.pham@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 3, 'Cookie', 'FEMALE', '2025-07-15'::date, 'Nâu cam', FALSE, 'ACTIVE', 'Phốc sóc con')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.9, now() - interval '40 days', 'Cân lúc 15 tháng');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 2.3, now() - interval '4 days', 'Tăng trưởng tốt');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhtruc.vo@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 16, 'Sữa', 'FEMALE', '2023-03-11'::date, 'Trắng muốt', TRUE, 'ACTIVE', 'Mèo Ba Tư lông dài')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.6, now() - interval '30 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhtruc.vo@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 3, 22, 'Nấm', 'FEMALE', '2025-03-10'::date, 'Nâu xám', FALSE, 'ACTIVE', 'Thỏ Holland Lop tai cụp')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.4, now() - interval '45 days', 'Cân định kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.6, now() - interval '5 days', 'Ổn định');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhtruc.vo@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 3, 20, 'Bơ', 'MALE', '2024-08-22'::date, 'Trắng đốm đen', TRUE, 'ACTIVE', 'Thỏ Mini Rex lông mịn')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.85, now() - interval '10 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quochuy.dang@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 4, 'Cún', 'MALE', '2023-01-30'::date, 'Vàng trắng', TRUE, 'ACTIVE', 'Shiba Inu')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 9.5, now() - interval '85 days', 'Cân đầu kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 9.8, now() - interval '9 days', 'Ổn định');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quochuy.dang@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 11, 'Oreo', 'MALE', '2024-11-12'::date, 'Đen trắng', FALSE, 'ACTIVE', 'Mèo lai')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.4, now() - interval '12 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='khanhlinh.bui@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 10, 'Pudding', 'FEMALE', '2026-06-10'::date, 'Nâu đỏ', FALSE, 'ACTIVE', 'Poodle con 6 tháng tuổi, chuẩn bị tiêm nhắc')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.2, now() - interval '60 days', 'Cân lúc 4 tháng');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.5, now() - interval '30 days', 'Cân lúc 5 tháng');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.8, now() - interval '3 days', 'Cân lúc 6 tháng');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='khanhlinh.bui@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 12, 'Mun', 'FEMALE', '2022-12-03'::date, 'Đen tuyền', TRUE, 'ACTIVE', 'Mèo ta trưởng thành')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.0, now() - interval '14 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giahan.ho@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 8, 'Đậu', 'FEMALE', '2024-06-18'::date, 'Tricolor', TRUE, 'ACTIVE', 'Corgi cái')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 9.1, now() - interval '55 days', 'Cân trước');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 9.5, now() - interval '5 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giahan.ho@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 17, 'Mây', 'FEMALE', '2023-07-24'::date, 'Trắng xám', TRUE, 'ACTIVE', 'Mèo Anh lông dài')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.3, now() - interval '11 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quangminh.ngo@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 2, 'Mít', 'MALE', '2019-05-14'::date, 'Vàng sẫm', TRUE, 'ACTIVE', 'Chó ta lớn tuổi (7 tuổi)')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 14.8, now() - interval '95 days', 'Hơi thừa cân nhẹ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 14.5, now() - interval '10 days', 'Giảm cân tốt');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quangminh.ngo@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 15, 'Nala', 'FEMALE', '2024-01-09'::date, 'Kem tai nâu', TRUE, 'ACTIVE', 'Mèo Xiêm')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.5, now() - interval '8 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuyduong.do@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 4, 26, 'Chíp', 'MALE', '2025-01-20'::date, 'Xanh lá vàng', FALSE, 'ACTIVE', 'Vẹt yến phụng nhỏ')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 0.042, now() - interval '6 days', 'Cân chính xác gram');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuyduong.do@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 3, 21, 'Kem', 'FEMALE', '2025-05-15'::date, 'Trắng kem', FALSE, 'ACTIVE', 'Thỏ Netherland Dwarf nhỏ')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.15, now() - interval '7 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuyduong.do@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 5, 30, 'Sóc', 'MALE', '2025-09-01'::date, 'Vàng cam', FALSE, 'ACTIVE', 'Hamster Syrian')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 0.145, now() - interval '5 days', 'Cân nặng bình thường');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='tuankiet.vu@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 1, 'Nâu', 'MALE', '2022-03-27'::date, 'Nâu đen', TRUE, 'ACTIVE', 'Chó lai khỏe mạnh')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 12.0, now() - interval '45 days', 'Cân kiểm tra');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 12.2, now() - interval '4 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='baongoc.ly@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 18, 'Tí', 'MALE', '2026-07-05'::date, 'Bicolor xám trắng', FALSE, 'ACTIVE', 'Mèo con 5 tháng tuổi')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.5, now() - interval '35 days', 'Cân lúc 4 tháng');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 1.9, now() - interval '4 days', 'Tăng trưởng tốt');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='baongoc.ly@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 14, 'Bánh Bao', 'MALE', '2022-09-17'::date, 'Nâu tabby', TRUE, 'ACTIVE', 'Maine Coon kích thước lớn')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 6.6, now() - interval '90 days', 'Cân định kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 6.8, now() - interval '9 days', 'Khỏe mạnh');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giabao.truong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 6, 31, 'Rùa Nhỏ', 'UNKNOWN', '2024-04-01'::date, 'Xanh rêu sọc đỏ', FALSE, 'ACTIVE', 'Rùa tai đỏ')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 0.42, now() - interval '10 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giabao.truong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 5, 29, 'Bánh Mì', 'FEMALE', '2026-01-10'::date, 'Trắng xám', FALSE, 'ACTIVE', 'Hamster Winter White')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 0.048, now() - interval '5 days', 'Cân nặng ổn định');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhthao.huynh@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 9, 'Milo', 'MALE', '2023-10-11'::date, 'Vàng nhạt', TRUE, 'ACTIVE', 'Chihuahua nhỏ')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 2.5, now() - interval '30 days', 'Cân trước');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 2.6, now() - interval '3 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='hoangphuc.duong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 10, 'Bơ Sữa', 'MALE', '2024-03-08'::date, 'Vàng mơ', TRUE, 'ACTIVE', 'Poodle')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.9, now() - interval '12 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='hoangphuc.duong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 12, 'Xoài', 'FEMALE', '2023-08-19'::date, 'Tam thể', TRUE, 'ACTIVE', 'Mèo tam thể')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.7, now() - interval '12 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocanh.ta@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 4, 'Cà Phê', 'FEMALE', '2022-11-25'::date, 'Đen nâu (Black & Tan)', TRUE, 'ACTIVE', 'Shiba cái')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 8.6, now() - interval '8 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocanh.ta@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 11, 'Sóc Nâu', 'MALE', '2025-02-14'::date, 'Nâu xám', FALSE, 'ACTIVE', 'Mèo lai trẻ')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.2, now() - interval '8 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhtri.chau@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 6, 'Bobo', 'MALE', '2021-07-07'::date, 'Đen', TRUE, 'ACTIVE', 'Labrador đực')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 29.4, now() - interval '6 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhtri.chau@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 3, 'Kiki', 'FEMALE', '2024-09-29'::date, 'Trắng', FALSE, 'ACTIVE', 'Phốc sóc')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 2.8, now() - interval '6 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='kieutrinh.lam@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 7, 'Bim', 'FEMALE', '2026-05-20'::date, 'Vàng nhạt', FALSE, 'ACTIVE', 'Golden con 7 tháng tuổi')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 9.8, now() - interval '30 days', 'Cân tháng trước');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 11.5, now() - interval '4 days', 'Phát triển nhanh');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='kieutrinh.lam@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 18, 'Mimi Nhỏ', 'FEMALE', '2025-08-08'::date, 'Lilac', FALSE, 'ACTIVE', 'Mèo Anh lông ngắn')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 3.1, now() - interval '4 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quockhanh.dinh@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 5, 'Bự', 'MALE', '2023-06-01'::date, 'Xám trắng', TRUE, 'ACTIVE', 'Husky')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 22.8, now() - interval '7 days', 'Cân tiếp nhận');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 13, 'Lúa', 'FEMALE', '2023-02-11'::date, 'Blue Bicolor', TRUE, 'ACTIVE', 'Ragdoll')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.2, now() - interval '65 days', 'Cân định kỳ');
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.4, now() - interval '5 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 16, 'Gạo', 'MALE', '2024-04-23'::date, 'Bạc', TRUE, 'ACTIVE', 'Mèo Ba Tư')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 4.0, now() - interval '5 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 2, 14, 'Khoai', 'FEMALE', '2021-10-30'::date, 'Đen khói', TRUE, 'ACTIVE', 'Maine Coon cái')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 5.5, now() - interval '5 days', 'Cân hiện tại');
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    INSERT INTO medical.pets ("ownerID", "speciesID", "breedID", name, sex, "dateOfBirth", color, sterilized, status, note)
    VALUES (v_oid, 1, 2, 'Sắn', 'MALE', '2020-02-15'::date, 'Vàng mực', TRUE, 'ACTIVE', 'Chó ta 6 tuổi')
    RETURNING "petID" INTO v_pid;
    INSERT INTO medical."petWeightHistory" ("petID", "weightKg", "measuredAt", note)
    VALUES (v_pid, 13.4, now() - interval '5 days', 'Cân hiện tại');
END $$;

-- 4. Them 22 dia chi giao hang GHN hop le (billing.ownerAddresses)
DO $$
DECLARE v_oid bigint;
BEGIN
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhanh.nguyen@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Nguyễn Minh Anh', '0901234501', 'Hồ Chí Minh', 'Phường Dĩ An', '12 Nguyễn Văn Cừ', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhanh.nguyen@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Nguyễn Minh Anh', '0901234501', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', 'Số 101 Lê Văn Việt', FALSE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocmai.tran@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Trần Ngọc Mai', '0901234502', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '45 Lê Lợi', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocmai.tran@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Trần Ngọc Mai', '0901234502', 'Hồ Chí Minh', 'Phường Dĩ An', 'Số 104 Lê Văn Việt', FALSE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='hoangnam.le@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Lê Hoàng Nam', '0901234503', 'Hồ Chí Minh', 'Phường Dĩ An', '88 Võ Văn Ngân', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuha.pham@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Phạm Thu Hà', '0901234504', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '210 Phan Xích Long', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuha.pham@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Phạm Thu Hà', '0901234504', 'Hồ Chí Minh', 'Phường Dĩ An', 'Số 110 Lê Văn Việt', FALSE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhtruc.vo@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Võ Thanh Trúc', '0901234505', 'Hồ Chí Minh', 'Phường Dĩ An', '15 Cách Mạng Tháng 8', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quochuy.dang@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Đặng Quốc Huy', '0901234506', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '67 Nguyễn Thị Thập', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='khanhlinh.bui@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Bùi Khánh Linh', '0901234507', 'Hồ Chí Minh', 'Phường Dĩ An', '104 Cộng Hòa', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giahan.ho@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Hồ Gia Hân', '0901234508', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '29 Hai Bà Trưng', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quangminh.ngo@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Ngô Quang Minh', '0901234509', 'Hồ Chí Minh', 'Phường Dĩ An', '320 Lý Thường Kiệt', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuyduong.do@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Đỗ Thùy Dương', '0901234510', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '56 Điện Biên Phủ', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='tuankiet.vu@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Vũ Tuấn Kiệt', '0901234511', 'Hồ Chí Minh', 'Phường Dĩ An', '190 Trường Chinh', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='baongoc.ly@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Lý Bảo Ngọc', '0901234512', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '78 Hoàng Văn Thụ', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='baongoc.ly@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Lý Bảo Ngọc', '0901234512', 'Hồ Chí Minh', 'Phường Dĩ An', 'Số 134 Lê Văn Việt', FALSE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giabao.truong@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Trương Gia Bảo', '0901234513', 'Hồ Chí Minh', 'Phường Dĩ An', '142 Kinh Dương Vương', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='anhtuan.phan@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Phan Anh Tuấn', '0901234515', 'Hồ Chí Minh', 'Phường Dĩ An', '401 Xa Lộ Hà Nội', TRUE, 1000001, NULL, '1003594', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Vương Thảo Vy', '0901234522', 'Hồ Chí Minh', 'Phường Tăng Nhơn Phú', '33 Nguyễn Đình Chiểu', TRUE, 1000001, NULL, '1003581', NULL);
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    INSERT INTO billing."ownerAddresses" ("ownerID", "recipientName", phone, province, ward, "addressLine", "isDefault", "ghnProvinceId", "ghnDistrictId", "ghnWardCode", "ghnDistrictName")
    VALUES (v_oid, 'Vương Thảo Vy', '0901234522', 'Hồ Chí Minh', 'Phường Dĩ An', 'Số 164 Lê Văn Việt', FALSE, 1000001, NULL, '1003594', NULL);
END $$;

-- 5. Chuan hoa lich lam viec bac si (2026-09-17 den 2027-01-30) & phan cong cap cuu
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-09-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-09-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-09-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-09-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-09-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-09-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-09-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-09-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-09-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-09-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'UNAVAILABLE', FALSE, 'Nghỉ phép đã duyệt')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'UNAVAILABLE', FALSE, 'Nghỉ phép đã duyệt')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-10-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-10-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-10-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-10-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-10-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-11-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-11-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-11-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-11-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-11-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'UNAVAILABLE', FALSE, 'Nghỉ phép đã duyệt')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'UNAVAILABLE', FALSE, 'Nghỉ phép đã duyệt')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2026-12-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2026-12-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2026-12-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2026-12-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2026-12-31'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-01'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-02'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-03'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-04'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-05'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-06'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-07'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-08'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-09'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-10'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-11'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-12'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-13'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-14'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-15'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-16'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-17'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-18'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-19'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-20'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-21'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-22'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-23'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-24'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-25'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-26'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-27'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-28'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (5, '2027-01-29'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, 'Lịch hỗ trợ Thứ 2/4/6')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (1, '2027-01-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (2, '2027-01-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (3, '2027-01-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', FALSE, NULL)
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);
INSERT INTO clinic."workingSchedules" ("veterinarianID", "workDate", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime", status, "isEmergencyLead", note)
VALUES (4, '2027-01-30'::date, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time, 'AVAILABLE', TRUE, 'Phụ trách trực cấp cứu')
ON CONFLICT ("veterinarianID", "workDate") DO UPDATE SET
    status = EXCLUDED.status,
    "isEmergencyLead" = EXCLUDED."isEmergencyLead",
    note = COALESCE(EXCLUDED.note, clinic."workingSchedules".note);

-- 6. Them 7 don nghi phep & ngay nghi (clinic.staffLeaves, clinic.staffLeaveDays)
DO $$
DECLARE
    v_sid bigint;
    v_rev bigint;
    v_lid bigint;
    v_scid bigint;
BEGIN
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='BS33';
    v_rev := (SELECT "staffID" FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30');
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2026-10-12T07:30:00+07:00'::timestamptz, '2026-10-13T17:00:00+07:00'::timestamptz, 'Nghỉ phép việc gia đình 2 ngày', 'APPROVED', v_rev, '2026-10-08T09:00:00+07:00'::timestamptz, 'Đã sắp xếp BS khác trực thay', 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-10-12'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-10-12'::date, '2026-10-12T07:30:00+07:00'::timestamptz, '2026-10-12T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-10-13'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-10-13'::date, '2026-10-13T07:30:00+07:00'::timestamptz, '2026-10-13T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='LT31';
    v_rev := (SELECT "staffID" FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30');
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2026-11-18T07:30:00+07:00'::timestamptz, '2026-11-18T17:00:00+07:00'::timestamptz, 'Khám sức khỏe cá nhân', 'APPROVED', v_rev, '2026-11-15T10:30:00+07:00'::timestamptz, 'Đã duyệt nghỉ 1 ngày', 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-11-18'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-11-18'::date, '2026-11-18T07:30:00+07:00'::timestamptz, '2026-11-18T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='BS32';
    v_rev := (SELECT "staffID" FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30');
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2026-11-25T07:30:00+07:00'::timestamptz, '2026-11-26T17:00:00+07:00'::timestamptz, 'Xin nghỉ tham dự hội thảo', 'REJECTED', v_rev, '2026-11-20T14:00:00+07:00'::timestamptz, 'Phòng khám đông lịch đặt hẹn trong tuần', 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-11-25'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-11-25'::date, '2026-11-25T07:30:00+07:00'::timestamptz, '2026-11-25T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-11-26'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-11-26'::date, '2026-11-26T07:30:00+07:00'::timestamptz, '2026-11-26T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='BS34';
    v_rev := NULL;
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2026-12-04T07:30:00+07:00'::timestamptz, '2026-12-04T17:00:00+07:00'::timestamptz, 'Xin nghỉ cá nhân nhưng đã tự hủy', 'CANCELLED', v_rev, NULL::timestamptz, NULL, 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-12-04'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-12-04'::date, '2026-12-04T07:30:00+07:00'::timestamptz, '2026-12-04T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='BS32';
    v_rev := (SELECT "staffID" FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30');
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2026-12-22T07:30:00+07:00'::timestamptz, '2026-12-23T17:00:00+07:00'::timestamptz, 'Nghỉ phép gia đình cuối năm', 'APPROVED', v_rev, '2026-12-14T11:00:00+07:00'::timestamptz, 'Đã phân công BS khác phụ trách cấp cứu', 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-12-22'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-12-22'::date, '2026-12-22T07:30:00+07:00'::timestamptz, '2026-12-22T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2026-12-23'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2026-12-23'::date, '2026-12-23T07:30:00+07:00'::timestamptz, '2026-12-23T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='DEMO-VET-001';
    v_rev := NULL;
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2027-01-08T07:30:00+07:00'::timestamptz, '2027-01-08T17:00:00+07:00'::timestamptz, 'Đề xuất nghỉ phép đầu tháng 1', 'PENDING', v_rev, NULL::timestamptz, NULL, 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2027-01-08'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2027-01-08'::date, '2027-01-08T07:30:00+07:00'::timestamptz, '2027-01-08T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT "staffID" INTO v_sid FROM clinic."clinicStaff" WHERE "staffCode"='BS34';
    v_rev := NULL;
    INSERT INTO clinic."staffLeaves" ("staffID", "startAt", "endAt", reason, status, "reviewedByStaffID", "reviewedAt", "reviewNote", "leaveType", "policyVersion")
    VALUES (v_sid, '2027-01-15T07:30:00+07:00'::timestamptz, '2027-01-16T17:00:00+07:00'::timestamptz, 'Xin nghỉ 2 ngày tháng 1', 'PENDING', v_rev, NULL::timestamptz, NULL, 'NORMAL', 0)
    RETURNING "leaveID" INTO v_lid;
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2027-01-15'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2027-01-15'::date, '2027-01-15T07:30:00+07:00'::timestamptz, '2027-01-15T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
    SELECT ws."scheduleID" INTO v_scid FROM clinic."workingSchedules" ws JOIN clinic.veterinarians v ON v."veterinarianID"=ws."veterinarianID" WHERE v."staffID"=v_sid AND ws."workDate"='2027-01-16'::date;
    INSERT INTO clinic."staffLeaveDays" ("leaveID", "scheduleID", "workDate", "startAt", "endAt", "morningStartTime", "morningEndTime", "afternoonStartTime", "afternoonEndTime")
    VALUES (v_lid, v_scid, '2027-01-16'::date, '2027-01-16T07:30:00+07:00'::timestamptz, '2027-01-16T17:00:00+07:00'::timestamptz, '07:30:00'::time, '11:30:00'::time, '13:00:00'::time, '17:00:00'::time);
END $$;

-- 7. Them lo hang va giao dich nhap kho nen (inventory.productBatches, inventory.inventoryTransactions)
DO $$
DECLARE
    v_pid bigint;
    v_sup bigint;
    v_bid bigint;
    v_staff bigint;
BEGIN
    SELECT "staffID" INTO v_staff FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30';
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-001-L1', '2025-12-16'::date, '2026-12-16'::date, 115500, 4, '2026-09-17T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 4, 'MANUAL', NULL, 'Lô cận/hết hạn hôm nay được khóa chờ xử lý', v_staff, '2026-09-17T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-001-L1');
    UPDATE inventory."productBatches" SET status='INACTIVE' WHERE "batchID"=v_bid;
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-001-L2', '2026-06-01'::date, '2027-01-05'::date, 115500, 6, '2026-11-01T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 6, 'MANUAL', NULL, 'Nhập lô thức ăn chó Royal Canin Mini 800g (ưu tiên FEFO)', v_staff, '2026-11-01T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-001-L3', '2026-10-15'::date, '2027-06-20'::date, 115500, 24, '2026-12-01T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 24, 'MANUAL', NULL, 'Nhập bổ sung lô mới Royal Canin Mini 800g', v_staff, '2026-12-01T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-001-L3');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-002-L1', '2026-05-10'::date, '2027-02-15'::date, 269500, 5, '2026-10-27T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 5, 'MANUAL', NULL, 'Nhập lô 1 Royal Canin Mini 2kg', v_staff, '2026-10-27T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-002-L2', '2026-06-15'::date, '2027-02-15'::date, 269500, 8, '2026-11-21T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 2 cùng hạn dùng để kiểm thử tie-breaker receivedAt', v_staff, '2026-11-21T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-002-L3', '2026-09-20'::date, '2027-08-30'::date, 269500, 18, '2026-12-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 3 Royal Canin Mini 2kg', v_staff, '2026-12-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-002-L3');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-003-L1', '2026-06-01'::date, '2027-03-15'::date, 483000, 14, '2026-11-09T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-DOG-003', v_staff, '2026-11-09T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-003-L2', '2026-09-01'::date, '2027-10-30'::date, 483000, 22, '2026-12-06T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-DOG-003', v_staff, '2026-12-06T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-004-L1', '2026-06-01'::date, '2027-04-20'::date, 504000, 2, '2026-11-08T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 2, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-DOG-004', v_staff, '2026-11-08T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-004-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-004-L2', '2026-09-01'::date, '2027-12-15'::date, 504000, 1, '2026-12-05T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 1, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-DOG-004', v_staff, '2026-12-05T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-004-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-005-L1', '2026-06-01'::date, '2027-03-15'::date, 87500, 8, '2026-11-07T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-DOG-005', v_staff, '2026-11-07T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-005-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-005-L2', '2026-09-01'::date, '2027-10-30'::date, 87500, 30, '2026-12-04T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-DOG-005', v_staff, '2026-12-04T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-005-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-006';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-006-L1', '2026-06-01'::date, '2027-04-20'::date, 164500, 11, '2026-11-06T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-DOG-006', v_staff, '2026-11-06T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-006-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-006';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-006-L2', '2026-09-01'::date, '2027-12-15'::date, 164500, 14, '2026-12-03T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-DOG-006', v_staff, '2026-12-03T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-006-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-007';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-007-L1', '2026-06-01'::date, '2027-03-15'::date, 82500, 14, '2026-11-05T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-DOG-007', v_staff, '2026-11-05T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-007-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-007';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-007-L2', '2026-09-01'::date, '2027-10-30'::date, 82500, 18, '2026-12-02T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-DOG-007', v_staff, '2026-12-02T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-007-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-008';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-008-L1', '2026-06-01'::date, '2027-04-20'::date, 89500, 17, '2026-11-04T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-DOG-008', v_staff, '2026-11-04T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-008-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-008';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-008-L2', '2026-09-01'::date, '2027-12-15'::date, 89500, 22, '2026-12-01T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-DOG-008', v_staff, '2026-12-01T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-008-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-DOG-009';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-DOG-009-L1', '2026-07-01'::date, '2027-07-01'::date, 12500, 10, '2026-10-27T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 10, 'MANUAL', NULL, 'Nhập lô FOOD-DOG-009 ban đầu', v_staff, '2026-10-27T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-DOG-009-L1');
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'ADJUSTMENT', -10, 'STOCKTAKE', NULL, 'Kiểm kê xuất mẫu dùng thử/hao hụt hết tồn FOOD-DOG-009', v_staff, '2026-12-11T16:00:00+07:00'::timestamptz, 'DATA03-ADJ-LOT-FOOD-DOG-009-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-001-L1', '2025-12-16'::date, '2026-12-16'::date, 108500, 3, '2026-09-22T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 3, 'MANUAL', NULL, 'Lô hết hạn ngày 16/12 tạm khóa không xuất bán', v_staff, '2026-09-22T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-001-L1');
    UPDATE inventory."productBatches" SET status='INACTIVE' WHERE "batchID"=v_bid;
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-001-L2', '2026-05-20'::date, '2027-01-03'::date, 108500, 5, '2026-11-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 5, 'MANUAL', NULL, 'Nhập lô Royal Canin Indoor 400g sắp hết hạn (FEFO số 1)', v_staff, '2026-11-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-001-L3', '2026-10-01'::date, '2027-07-15'::date, 108500, 28, '2026-12-04T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 28, 'MANUAL', NULL, 'Nhập lô mới Royal Canin Indoor 400g', v_staff, '2026-12-04T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-001-L3');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-002-L1', '2026-06-10'::date, '2027-01-25'::date, 381500, 4, '2026-11-08T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 4, 'MANUAL', NULL, 'Nhập lô Royal Canin Indoor 2kg (FEFO số 1)', v_staff, '2026-11-08T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-002-L2', '2026-10-05'::date, '2027-08-10'::date, 381500, 16, '2026-12-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 16, 'MANUAL', NULL, 'Nhập lô bổ sung Royal Canin Indoor 2kg', v_staff, '2026-12-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-003-L1', '2026-06-01'::date, '2027-04-20'::date, 112000, 17, '2026-10-31T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-003', v_staff, '2026-10-31T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-003-L2', '2026-09-01'::date, '2027-12-15'::date, 112000, 18, '2026-12-07T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-003', v_staff, '2026-12-07T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-004-L1', '2026-06-01'::date, '2027-03-15'::date, 395500, 8, '2026-10-30T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-004', v_staff, '2026-10-30T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-004-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-004-L2', '2026-09-01'::date, '2027-10-30'::date, 395500, 22, '2026-12-06T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-004', v_staff, '2026-12-06T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-004-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-005-L1', '2026-06-01'::date, '2027-04-20'::date, 115500, 11, '2026-10-29T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-005', v_staff, '2026-10-29T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-005-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-005-L2', '2026-09-01'::date, '2027-12-15'::date, 115500, 26, '2026-12-05T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-005', v_staff, '2026-12-05T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-005-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-006';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-006-L1', '2026-06-01'::date, '2027-03-15'::date, 94500, 14, '2026-10-28T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-006', v_staff, '2026-10-28T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-006-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-006';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-006-L2', '2026-09-01'::date, '2027-10-30'::date, 94500, 30, '2026-12-04T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-006', v_staff, '2026-12-04T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-006-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-007';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-007-L1', '2026-06-01'::date, '2027-04-20'::date, 9000, 17, '2026-11-11T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-007', v_staff, '2026-11-11T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-007-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-007';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-007-L2', '2026-09-01'::date, '2027-12-15'::date, 9000, 14, '2026-12-03T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-007', v_staff, '2026-12-03T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-007-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-008';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-008-L1', '2026-06-01'::date, '2027-03-15'::date, 80500, 8, '2026-11-10T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-008', v_staff, '2026-11-10T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-008-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-008';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-008-L2', '2026-09-01'::date, '2027-10-30'::date, 80500, 18, '2026-12-02T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-008', v_staff, '2026-12-02T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-008-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-009';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-009-L1', '2026-06-01'::date, '2027-04-20'::date, 87500, 11, '2026-11-09T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho FOOD-CAT-009', v_staff, '2026-11-09T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-009-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='FOOD-CAT-009';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-FOOD-CAT-009-L2', '2026-09-01'::date, '2027-12-15'::date, 87500, 22, '2026-12-01T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho FOOD-CAT-009', v_staff, '2026-12-01T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-FOOD-CAT-009-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-CAT-001-L1', '2026-06-01'::date, '2027-01-12'::date, 33500, 7, '2026-11-04T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 7, 'MANUAL', NULL, 'Nhập lô CIAO Churu Cá Ngừ sắp hết hạn (FEFO số 1)', v_staff, '2026-11-04T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-CAT-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-CAT-001-L2', '2026-09-10'::date, '2027-06-30'::date, 33500, 30, '2026-12-02T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô CIAO Churu Cá Ngừ hạn dài', v_staff, '2026-12-02T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-CAT-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-CAT-001-L3', '2026-11-01'::date, '2027-10-15'::date, 33500, 25, '2026-12-11T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 25, 'MANUAL', NULL, 'Nhập bổ sung CIAO Churu Cá Ngừ', v_staff, '2026-12-11T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-CAT-001-L3');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-CAT-002-L1', '2026-06-01'::date, '2027-04-20'::date, 33500, 17, '2026-11-07T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho TREAT-CAT-002', v_staff, '2026-11-07T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-CAT-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-CAT-002-L2', '2026-09-01'::date, '2027-12-15'::date, 33500, 30, '2026-11-29T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho TREAT-CAT-002', v_staff, '2026-11-29T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-CAT-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-CAT-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-CAT-003-L1', '2026-07-01'::date, '2027-07-01'::date, 22500, 10, '2026-10-27T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 10, 'MANUAL', NULL, 'Nhập lô TREAT-CAT-003 ban đầu', v_staff, '2026-10-27T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-CAT-003-L1');
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'ADJUSTMENT', -10, 'STOCKTAKE', NULL, 'Kiểm kê xuất mẫu dùng thử/hao hụt hết tồn TREAT-CAT-003', v_staff, '2026-12-11T16:00:00+07:00'::timestamptz, 'DATA03-ADJ-LOT-TREAT-CAT-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-DOG-001-L1', '2026-05-15'::date, '2027-01-20'::date, 26500, 6, '2026-11-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 6, 'MANUAL', NULL, 'Nhập lô Dentastix Chó Nhỏ (FEFO số 1)', v_staff, '2026-11-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-DOG-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-DOG-001-L2', '2026-09-25'::date, '2027-07-25'::date, 26500, 22, '2026-12-04T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô Dentastix Chó Nhỏ hạn dài', v_staff, '2026-12-04T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-DOG-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-DOG-002-L1', '2026-06-01'::date, '2027-03-15'::date, 40500, 14, '2026-11-04T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho TREAT-DOG-002', v_staff, '2026-11-04T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-DOG-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-DOG-002-L2', '2026-09-01'::date, '2027-10-30'::date, 40500, 22, '2026-12-06T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho TREAT-DOG-002', v_staff, '2026-12-06T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-DOG-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-DOG-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-DOG-003-L1', '2026-06-01'::date, '2027-04-20'::date, 24500, 17, '2026-11-03T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho TREAT-DOG-003', v_staff, '2026-11-03T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-DOG-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='TREAT-DOG-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DINHDUONG-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-TREAT-DOG-003-L2', '2026-09-01'::date, '2027-12-15'::date, 24500, 26, '2026-12-05T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho TREAT-DOG-003', v_staff, '2026-12-05T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-TREAT-DOG-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CAT-001-L1', '2026-06-01'::date, '2027-03-15'::date, 101000, 8, '2026-11-02T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho HYG-CAT-001', v_staff, '2026-11-02T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CAT-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CAT-001-L2', '2026-09-01'::date, '2027-10-30'::date, 101000, 30, '2026-12-04T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho HYG-CAT-001', v_staff, '2026-12-04T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CAT-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CAT-002-L1', '2026-06-01'::date, '2027-04-20'::date, 185000, 2, '2026-11-01T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 2, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho HYG-CAT-002', v_staff, '2026-11-01T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CAT-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CAT-002-L2', '2026-09-01'::date, '2027-12-15'::date, 185000, 1, '2026-12-03T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 1, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho HYG-CAT-002', v_staff, '2026-12-03T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CAT-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CAT-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CAT-003-L1', '2026-06-01'::date, '2027-03-15'::date, 114000, 14, '2026-10-31T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho HYG-CAT-003', v_staff, '2026-10-31T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CAT-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CAT-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CAT-003-L2', '2026-09-01'::date, '2027-10-30'::date, 114000, 18, '2026-12-02T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho HYG-CAT-003', v_staff, '2026-12-02T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CAT-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CARE-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CARE-001-L1', '2026-04-01'::date, '2027-01-18'::date, 94000, 4, '2026-10-22T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 4, 'MANUAL', NULL, 'Nhập lô Virbac Epi-Otic 60ml (FEFO số 1)', v_staff, '2026-10-22T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CARE-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CARE-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CARE-001-L2', '2026-09-15'::date, '2028-03-15'::date, 94000, 18, '2026-12-01T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô mới Virbac Epi-Otic 60ml', v_staff, '2026-12-01T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CARE-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CARE-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CARE-002-L1', '2026-06-01'::date, '2027-03-15'::date, 159000, 8, '2026-10-29T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho HYG-CARE-002', v_staff, '2026-10-29T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CARE-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CARE-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CARE-002-L2', '2026-09-01'::date, '2027-10-30'::date, 159000, 26, '2026-11-30T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho HYG-CARE-002', v_staff, '2026-11-30T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CARE-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CARE-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CARE-003-L1', '2026-08-01'::date, NULL, 11500, 28, '2026-11-22T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 28, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho HYG-CARE-003', v_staff, '2026-11-22T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CARE-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='HYG-CARE-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-HYG-CARE-004-L1', '2026-08-01'::date, NULL, 42000, 12, '2026-11-21T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 12, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho HYG-CARE-004', v_staff, '2026-11-21T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-HYG-CARE-004-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='ACC-TOY-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-ACC-TOY-001-L1', '2026-08-01'::date, NULL, 127000, 16, '2026-11-20T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 16, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho ACC-TOY-001', v_staff, '2026-11-20T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-ACC-TOY-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='ACC-TOY-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-ACC-TOY-002-L1', '2026-08-01'::date, NULL, 166000, 20, '2026-11-19T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 20, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho ACC-TOY-002', v_staff, '2026-11-19T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-ACC-TOY-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='ACC-LEASH-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-ACC-LEASH-001-L1', '2026-08-01'::date, NULL, 75000, 24, '2026-11-18T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 24, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho ACC-LEASH-001', v_staff, '2026-11-18T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-ACC-LEASH-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='ACC-LEASH-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-ACC-LEASH-002-L1', '2026-08-01'::date, NULL, 88000, 28, '2026-11-17T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 28, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho ACC-LEASH-002', v_staff, '2026-11-17T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-ACC-LEASH-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='ACC-COL-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-ACC-COL-001-L1', '2026-08-01'::date, NULL, 29000, 12, '2026-11-16T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 12, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho ACC-COL-001', v_staff, '2026-11-16T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-ACC-COL-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='ACC-BOWL-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-PHUKIEN-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-ACC-BOWL-001-L1', '2026-08-01'::date, NULL, 49000, 16, '2026-11-15T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 16, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho ACC-BOWL-001', v_staff, '2026-11-15T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-ACC-BOWL-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SM-FOOD-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-TONGHOP-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SM-FOOD-001-L1', '2026-08-01'::date, '2027-09-30'::date, 66500, 24, '2026-11-13T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 24, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho SM-FOOD-001', v_staff, '2026-11-13T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SM-FOOD-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SM-FOOD-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-TONGHOP-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SM-FOOD-002-L1', '2026-08-01'::date, '2027-09-30'::date, 108500, 28, '2026-11-12T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 28, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho SM-FOOD-002', v_staff, '2026-11-12T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SM-FOOD-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SM-FOOD-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-TONGHOP-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SM-FOOD-003-L1', '2026-08-01'::date, '2027-09-30'::date, 59500, 12, '2026-12-01T10:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 12, 'MANUAL', NULL, 'Nhập kho nền DATA03 cho SM-FOOD-003', v_staff, '2026-12-01T10:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SM-FOOD-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-001-L1', '2026-03-10'::date, '2027-01-14'::date, 115500, 5, '2026-10-17T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 5, 'MANUAL', NULL, 'Nhập lô NexGard 28.3mg sắp hết hạn (FEFO số 1)', v_staff, '2026-10-17T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-001-L2', '2026-08-10'::date, '2027-09-30'::date, 115500, 20, '2026-11-26T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 20, 'MANUAL', NULL, 'Nhập lô NexGard 28.3mg hạn dài', v_staff, '2026-11-26T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-001-L3', '2026-10-20'::date, '2028-02-28'::date, 115500, 25, '2026-12-09T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 25, 'MANUAL', NULL, 'Nhập bổ sung NexGard 28.3mg', v_staff, '2026-12-09T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-001-L3');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-002-L1', '2026-06-01'::date, '2027-04-20'::date, 171500, 17, '2026-10-29T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-PAR-002', v_staff, '2026-10-29T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-002-L2', '2026-09-01'::date, '2027-12-15'::date, 171500, 26, '2026-12-05T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-PAR-002', v_staff, '2026-12-05T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-003-L1', '2026-06-01'::date, '2027-03-15'::date, 364000, 2, '2026-10-28T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 2, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-PAR-003', v_staff, '2026-10-28T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-003-L2', '2026-09-01'::date, '2027-10-30'::date, 364000, 1, '2026-12-04T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 1, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-PAR-003', v_staff, '2026-12-04T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-004-L1', '2026-06-01'::date, '2027-04-20'::date, 157500, 11, '2026-11-11T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-PAR-004', v_staff, '2026-11-11T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-004-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-004-L2', '2026-09-01'::date, '2027-12-15'::date, 157500, 14, '2026-12-03T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-PAR-004', v_staff, '2026-12-03T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-004-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-005-L1', '2026-06-01'::date, '2027-03-15'::date, 129500, 14, '2026-11-10T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-PAR-005', v_staff, '2026-11-10T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-005-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-005-L2', '2026-09-01'::date, '2027-10-30'::date, 129500, 18, '2026-12-02T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-PAR-005', v_staff, '2026-12-02T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-005-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-006';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-006-L1', '2026-06-01'::date, '2027-04-20'::date, 150500, 17, '2026-11-09T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-PAR-006', v_staff, '2026-11-09T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-006-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-PAR-006';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-PAR-006-L2', '2026-09-01'::date, '2027-12-15'::date, 150500, 22, '2026-12-01T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-PAR-006', v_staff, '2026-12-01T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-PAR-006-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DEW-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DEW-001-L1', '2026-06-01'::date, '2027-03-15'::date, 31500, 8, '2026-11-08T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-DEW-001', v_staff, '2026-11-08T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DEW-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DEW-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DEW-001-L2', '2026-09-01'::date, '2027-10-30'::date, 31500, 26, '2026-11-30T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-DEW-001', v_staff, '2026-11-30T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DEW-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DEW-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DEW-002-L1', '2026-06-01'::date, '2027-04-20'::date, 26500, 11, '2026-11-07T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-DEW-002', v_staff, '2026-11-07T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DEW-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DEW-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DEW-002-L2', '2026-09-01'::date, '2027-12-15'::date, 26500, 30, '2026-11-29T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-DEW-002', v_staff, '2026-11-29T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DEW-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-ABX-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-ABX-001-L1', '2026-04-15'::date, '2027-02-10'::date, 8500, 30, '2026-10-27T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô Synulox 50mg (FEFO số 1)', v_staff, '2026-10-27T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-ABX-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-ABX-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-ABX-001-L2', '2026-09-01'::date, '2028-01-31'::date, 8500, 80, '2026-12-02T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 80, 'MANUAL', NULL, 'Nhập bổ sung Synulox 50mg', v_staff, '2026-12-02T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-ABX-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-ABX-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-ABX-002-L1', '2026-06-01'::date, '2027-04-20'::date, 18000, 20, '2026-11-05T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 20, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-ABX-002', v_staff, '2026-11-05T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-ABX-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-ABX-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-ABX-002-L2', '2026-09-01'::date, '2027-12-15'::date, 18000, 65, '2026-12-07T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 65, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-ABX-002', v_staff, '2026-12-07T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-ABX-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-NSAID-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-NSAID-001-L1', '2026-06-01'::date, '2027-03-15'::date, 203000, 8, '2026-11-04T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 8, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-NSAID-001', v_staff, '2026-11-04T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-NSAID-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-NSAID-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-NSAID-001-L2', '2026-09-01'::date, '2027-10-30'::date, 203000, 22, '2026-12-06T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 22, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-NSAID-001', v_staff, '2026-12-06T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-NSAID-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DERM-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DERM-001-L1', '2026-06-01'::date, '2027-04-20'::date, 29500, 11, '2026-11-03T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-DERM-001', v_staff, '2026-11-03T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DERM-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DERM-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DERM-001-L2', '2026-09-01'::date, '2027-12-15'::date, 29500, 26, '2026-12-05T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-DERM-001', v_staff, '2026-12-05T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DERM-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DERM-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DERM-002-L1', '2026-06-01'::date, '2027-03-15'::date, 217000, 14, '2026-11-02T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-DERM-002', v_staff, '2026-11-02T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DERM-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-DERM-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-DERM-002-L2', '2026-09-01'::date, '2027-10-30'::date, 217000, 30, '2026-12-04T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-DERM-002', v_staff, '2026-12-04T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-DERM-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-EAR-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-EAR-001-L1', '2026-06-01'::date, '2027-04-20'::date, 168000, 17, '2026-11-01T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 17, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho MED-EAR-001', v_staff, '2026-11-01T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-EAR-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-EAR-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-EAR-001-L2', '2026-09-01'::date, '2027-12-15'::date, 168000, 14, '2026-12-03T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho MED-EAR-001', v_staff, '2026-12-03T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-EAR-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-GI-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-GI-001-L1', '2026-05-01'::date, '2027-01-22'::date, 12500, 15, '2026-11-01T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 15, 'MANUAL', NULL, 'Nhập lô men vi sinh Bio-Pro (FEFO số 1)', v_staff, '2026-11-01T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-GI-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='MED-GI-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-DUOC-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-MED-GI-001-L2', '2026-10-01'::date, '2027-11-30'::date, 12500, 60, '2026-12-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 60, 'MANUAL', NULL, 'Nhập lô mới men vi sinh Bio-Pro', v_staff, '2026-12-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-MED-GI-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-DOG-001-L1', '2026-06-01'::date, '2027-01-15'::date, 112000, 6, '2026-11-11T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 6, 'MANUAL', NULL, 'Nhập lô vaccine Vanguard Plus 5 (FEFO số 1)', v_staff, '2026-11-11T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-DOG-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-DOG-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-DOG-001-L2', '2026-10-10'::date, '2027-10-10'::date, 112000, 24, '2026-12-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 24, 'MANUAL', NULL, 'Nhập bổ sung vaccine Vanguard Plus 5', v_staff, '2026-12-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-DOG-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-DOG-002-L1', '2026-06-01'::date, '2027-03-15'::date, 147000, 14, '2026-10-29T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 14, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho VAC-DOG-002', v_staff, '2026-10-29T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-DOG-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-DOG-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-DOG-002-L2', '2026-09-01'::date, '2027-10-30'::date, 147000, 26, '2026-11-30T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 26, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho VAC-DOG-002', v_staff, '2026-11-30T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-DOG-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-DOG-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-DOG-003-L1', '2026-06-01'::date, '2027-04-20'::date, 105000, 2, '2026-10-28T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 2, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho VAC-DOG-003', v_staff, '2026-10-28T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-DOG-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-DOG-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-DOG-003-L2', '2026-09-01'::date, '2027-12-15'::date, 105000, 1, '2026-11-29T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 1, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho VAC-DOG-003', v_staff, '2026-11-29T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-DOG-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-CAT-001-L1', '2026-06-15'::date, '2027-01-28'::date, 126000, 5, '2026-11-16T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 5, 'MANUAL', NULL, 'Nhập lô vaccine Felocell 4 (FEFO số 1)', v_staff, '2026-11-16T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-CAT-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-CAT-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-CAT-001-L2', '2026-10-15'::date, '2027-11-15'::date, 126000, 20, '2026-12-08T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 20, 'MANUAL', NULL, 'Nhập bổ sung vaccine Felocell 4', v_staff, '2026-12-08T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-CAT-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-CAT-002-L1', '2026-06-01'::date, '2027-04-20'::date, 161000, 11, '2026-11-10T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 11, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho VAC-CAT-002', v_staff, '2026-11-10T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-CAT-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-CAT-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-CAT-002-L2', '2026-09-01'::date, '2027-12-15'::date, 161000, 18, '2026-12-07T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 18, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho VAC-CAT-002', v_staff, '2026-12-07T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-CAT-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-ALL-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-ALL-001-L1', '2026-05-20'::date, '2027-02-05'::date, 63000, 10, '2026-11-06T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 10, 'MANUAL', NULL, 'Nhập lô vaccine Rabisin phòng Dại (FEFO số 1)', v_staff, '2026-11-06T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-ALL-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='VAC-ALL-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VACCINE-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-VAC-ALL-001-L2', '2026-10-20'::date, '2028-04-20'::date, 63000, 35, '2026-12-07T09:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 35, 'MANUAL', NULL, 'Nhập bổ sung vaccine Rabisin', v_staff, '2026-12-07T09:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-VAC-ALL-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-001-L1', '2026-06-01'::date, '2027-04-20'::date, 2000, 20, '2026-11-08T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 20, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho SUP-MED-001', v_staff, '2026-11-08T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-001-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-001';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-001-L2', '2026-09-01'::date, '2027-12-15'::date, 2000, 65, '2026-12-05T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 65, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho SUP-MED-001', v_staff, '2026-12-05T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-001-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-002-L1', '2026-06-01'::date, '2027-03-15'::date, 10500, 25, '2026-11-07T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 25, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho SUP-MED-002', v_staff, '2026-11-07T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-002-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-002';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-002-L2', '2026-09-01'::date, '2027-10-30'::date, 10500, 35, '2026-12-04T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 35, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho SUP-MED-002', v_staff, '2026-12-04T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-002-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-003-L1', '2026-06-01'::date, '2027-04-20'::date, 19500, 30, '2026-11-06T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 30, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho SUP-MED-003', v_staff, '2026-11-06T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-003-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-003';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-003-L2', '2026-09-01'::date, '2027-12-15'::date, 19500, 45, '2026-12-03T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 45, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho SUP-MED-003', v_staff, '2026-12-03T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-003-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-004-L1', '2026-06-01'::date, '2027-03-15'::date, 17500, 20, '2026-11-05T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 20, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho SUP-MED-004', v_staff, '2026-11-05T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-004-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-004';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-004-L2', '2026-09-01'::date, '2027-10-30'::date, 17500, 55, '2026-12-02T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 55, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho SUP-MED-004', v_staff, '2026-12-02T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-004-L2');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-005-L1', '2026-06-01'::date, '2027-04-20'::date, 24500, 25, '2026-11-04T09:30:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 25, 'MANUAL', NULL, 'Nhập lô 1 DATA03 cho SUP-MED-005', v_staff, '2026-11-04T09:30:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-005-L1');
    SELECT "productID" INTO v_pid FROM inventory.products WHERE "productCode"='SUP-MED-005';
    SELECT "supplierID" INTO v_sup FROM inventory.suppliers WHERE "supplierCode"='NCC-VATTU-01';
    INSERT INTO inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "expiryDate", "purchasePrice", "initialQuantity", "receivedAt", status)
    VALUES (v_pid, v_sup, 'LOT-SUP-MED-005-L2', '2026-09-01'::date, '2027-12-15'::date, 24500, 65, '2026-12-01T14:00:00+07:00'::timestamptz, 'ACTIVE')
    RETURNING "batchID" INTO v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'IMPORT', 65, 'MANUAL', NULL, 'Nhập lô 2 DATA03 cho SUP-MED-005', v_staff, '2026-12-01T14:00:00+07:00'::timestamptz, 'DATA03-IMP-LOT-SUP-MED-005-L2');
END $$;

-- 8. Cap voucher cho chu nuoi (billing.ownerVouchers)
DO $$
DECLARE v_oid bigint; v_vid bigint;
BEGIN
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='minhanh.nguyen@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET30K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETSHIP25';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='ROYAL20K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='ngocmai.tran@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='SHIP50';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='CATCARE15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='hoangnam.le@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET30K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETSHIP25';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='UPCOMING_TET27';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuha.pham@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET501226';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='ROYAL20K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhtruc.vo@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='CATCARE15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='SHIP50';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quochuy.dang@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETWELCOME';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETSHIP25';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='khanhlinh.bui@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETWELCOME';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='ROYAL20K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giahan.ho@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET30K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='CATCARE15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='quangminh.ngo@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='EXPIRED_AUTUMN26';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thuyduong.do@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETSHIP25';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='UPCOMING_TET27';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='tuankiet.vu@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETWELCOME';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='baongoc.ly@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='CATCARE15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET30K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='SHIP50';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='giabao.truong@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thanhthao.huynh@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET501226';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='anhtuan.phan@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETWELCOME';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETSHIP25';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='thaovy.vuong@example.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='CATCARE15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='EXPIRED_AUTUMN26';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='owner@vetmate.vn';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PETDEC15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='ROYAL20K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT o."ownerID" INTO v_oid FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE u.email='duongquynhnhu9a5vt@gmail.com';
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='PET30K';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
    SELECT "voucherID" INTO v_vid FROM billing."shopVouchers" WHERE code='CATCARE15';
    INSERT INTO billing."ownerVouchers" ("ownerID", "voucherID") VALUES (v_oid, v_vid) ON CONFLICT DO NOTHING;
END $$;

-- 9. Assertions kiem tra bao toan & toan ven sau DATA03
DO $$
DECLARE
    m_cur record;
    m_old record;
    diff_cnt bigint;
    bad_cnt bigint;
    c_owners bigint; c_pets bigint; c_addrs bigint; c_scheds bigint; c_leaves bigint; c_batches bigint; c_tx bigint; c_ov bigint;
BEGIN
    SELECT * INTO m_old FROM _d3_snap_meta;
    SELECT
        (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS tbl_cnt,
        (SELECT COUNT(*) FROM pg_constraint WHERE contype='p' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS pk_cnt,
        (SELECT COUNT(*) FROM pg_constraint WHERE contype='f' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS fk_cnt,
        (SELECT COUNT(*) FROM pg_constraint WHERE contype='c' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS chk_cnt,
        (SELECT COUNT(*) FROM pg_constraint WHERE contype='u' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS uq_cnt,
        (SELECT COUNT(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog','information_schema')) AS trig_cnt
    INTO m_cur;
    IF m_cur IS DISTINCT FROM m_old THEN RAISE EXCEPTION 'ASSERT FAIL: Database metadata changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_0 EXCEPT ALL SELECT to_jsonb(t) FROM "auth"."roles" t) UNION ALL (SELECT to_jsonb(t) FROM "auth"."roles" t EXCEPT ALL SELECT row_j FROM _d3_snap_0)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table auth.roles changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_1 EXCEPT ALL SELECT to_jsonb(t) FROM "auth"."permissions" t) UNION ALL (SELECT to_jsonb(t) FROM "auth"."permissions" t EXCEPT ALL SELECT row_j FROM _d3_snap_1)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table auth.permissions changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_2 EXCEPT ALL SELECT to_jsonb(t) FROM "auth"."rolePermissions" t) UNION ALL (SELECT to_jsonb(t) FROM "auth"."rolePermissions" t EXCEPT ALL SELECT row_j FROM _d3_snap_2)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table auth.rolePermissions changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_3 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."clinicStaff" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."clinicStaff" t EXCEPT ALL SELECT row_j FROM _d3_snap_3)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.clinicStaff changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_4 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."veterinarians" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."veterinarians" t EXCEPT ALL SELECT row_j FROM _d3_snap_4)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.veterinarians changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_5 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."specialties" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."specialties" t EXCEPT ALL SELECT row_j FROM _d3_snap_5)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.specialties changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_6 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."services" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."services" t EXCEPT ALL SELECT row_j FROM _d3_snap_6)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.services changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_7 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."servicePrices" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."servicePrices" t EXCEPT ALL SELECT row_j FROM _d3_snap_7)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.servicePrices changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_8 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."veterinarianServices" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."veterinarianServices" t EXCEPT ALL SELECT row_j FROM _d3_snap_8)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.veterinarianServices changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_9 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."veterinarianSpecialties" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."veterinarianSpecialties" t EXCEPT ALL SELECT row_j FROM _d3_snap_9)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table clinic.veterinarianSpecialties changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_10 EXCEPT ALL SELECT to_jsonb(t) FROM "inventory"."products" t) UNION ALL (SELECT to_jsonb(t) FROM "inventory"."products" t EXCEPT ALL SELECT row_j FROM _d3_snap_10)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table inventory.products changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_11 EXCEPT ALL SELECT to_jsonb(t) FROM "inventory"."medicineProfiles" t) UNION ALL (SELECT to_jsonb(t) FROM "inventory"."medicineProfiles" t EXCEPT ALL SELECT row_j FROM _d3_snap_11)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table inventory.medicineProfiles changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_12 EXCEPT ALL SELECT to_jsonb(t) FROM "inventory"."suppliers" t) UNION ALL (SELECT to_jsonb(t) FROM "inventory"."suppliers" t EXCEPT ALL SELECT row_j FROM _d3_snap_12)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table inventory.suppliers changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_13 EXCEPT ALL SELECT to_jsonb(t) FROM "medical"."vaccines" t) UNION ALL (SELECT to_jsonb(t) FROM "medical"."vaccines" t EXCEPT ALL SELECT row_j FROM _d3_snap_13)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table medical.vaccines changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_14 EXCEPT ALL SELECT to_jsonb(t) FROM "medical"."species" t) UNION ALL (SELECT to_jsonb(t) FROM "medical"."species" t EXCEPT ALL SELECT row_j FROM _d3_snap_14)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table medical.species changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_15 EXCEPT ALL SELECT to_jsonb(t) FROM "medical"."breeds" t) UNION ALL (SELECT to_jsonb(t) FROM "medical"."breeds" t EXCEPT ALL SELECT row_j FROM _d3_snap_15)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table medical.breeds changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_16 EXCEPT ALL SELECT to_jsonb(t) FROM "billing"."shopVouchers" t) UNION ALL (SELECT to_jsonb(t) FROM "billing"."shopVouchers" t EXCEPT ALL SELECT row_j FROM _d3_snap_16)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table billing.shopVouchers changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d3_snap_17 EXCEPT ALL SELECT to_jsonb(t) FROM "audit"."events" t) UNION ALL (SELECT to_jsonb(t) FROM "audit"."events" t EXCEPT ALL SELECT row_j FROM _d3_snap_17)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Table audit.events changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM _d3_snap_old_users s JOIN auth.users u USING ("userID") WHERE to_jsonb(u) IS DISTINCT FROM s.row_j;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Existing auth.users modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM _d3_snap_old_owners s JOIN medical."ownerProfiles" o USING ("ownerID") WHERE to_jsonb(o) IS DISTINCT FROM s.row_j;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Existing ownerProfiles modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM _d3_snap_old_pets s JOIN medical.pets p USING ("petID") WHERE to_jsonb(p) IS DISTINCT FROM s.row_j;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Existing medical.pets modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM _d3_snap_old_addrs s JOIN billing."ownerAddresses" a USING ("addressID") WHERE to_jsonb(a) IS DISTINCT FROM s.row_j;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Existing ownerAddresses modified!'; END IF;
    IF (SELECT COUNT(*) FROM billing.orders) > 0 OR (SELECT COUNT(*) FROM booking.appointments) > 0 OR (SELECT COUNT(*) FROM medical."medicalVisits") > 0 OR (SELECT COUNT(*) FROM billing.invoices) > 0 THEN
        RAISE EXCEPTION 'ASSERT FAIL: Phat sinh du lieu DATA04 ngoai pham vi!';
    END IF;
    SELECT COUNT(*) INTO bad_cnt FROM inventory."productBatches" pb JOIN inventory.products p USING ("productID") WHERE p.status <> 'ACTIVE';
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co % lo nhap cho SKU INACTIVE!', bad_cnt; END IF;
    SELECT COUNT(*) INTO bad_cnt FROM (SELECT "batchID", SUM("quantityChange") AS book FROM inventory."inventoryTransactions" GROUP BY "batchID" HAVING SUM("quantityChange") < 0) q;
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co % lo ton kho am!', bad_cnt; END IF;
    SELECT COUNT(*) INTO bad_cnt FROM inventory."productBatches" b WHERE NOT EXISTS (SELECT 1 FROM inventory."inventoryTransactions" t WHERE t."batchID"=b."batchID" AND t."transactionType"='IMPORT');
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co % lo thieu giao dich IMPORT!', bad_cnt; END IF;
    SELECT COUNT(*) INTO bad_cnt FROM clinic."workingSchedules" WHERE "isEmergencyLead"=TRUE AND status<>'AVAILABLE';
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co lich cap cuu khong AVAILABLE!'; END IF;
    SELECT COUNT(*) INTO bad_cnt FROM (SELECT "workDate" FROM clinic."workingSchedules" WHERE "isEmergencyLead"=TRUE GROUP BY "workDate" HAVING COUNT(*) > 1) x;
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co ngay nhieu hon 1 bac si cap cuu!'; END IF;
    SELECT (SELECT COUNT(*) FROM medical."ownerProfiles"),
           (SELECT COUNT(*) FROM medical.pets),
           (SELECT COUNT(*) FROM billing."ownerAddresses"),
           (SELECT COUNT(*) FROM clinic."workingSchedules"),
           (SELECT COUNT(*) FROM clinic."staffLeaves"),
           (SELECT COUNT(*) FROM inventory."productBatches"),
           (SELECT COUNT(*) FROM inventory."inventoryTransactions"),
           (SELECT COUNT(*) FROM billing."ownerVouchers")
    INTO c_owners, c_pets, c_addrs, c_scheds, c_leaves, c_batches, c_tx, c_ov;
    RAISE NOTICE 'ALL DATA03 ASSERTIONS PASSED (owners=%, pets=%, addresses=%, schedules=%, leaves=%, batches=%, inv_tx=%, owner_vouchers=%).',
        c_owners, c_pets, c_addrs, c_scheds, c_leaves, c_batches, c_tx, c_ov;
END $$;

-- MAC DINH ROLLBACK; CHI DOI THANH COMMIT; SAU KHI DUYET!
ROLLBACK;
-- COMMIT;
