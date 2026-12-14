-- đã chạy 03 . Phu thuoc 02_auth.sql, 03_seed_auth.sql, 07_clinic.sql.
-- Tu tim TAT CA user ACTIVE da duoc admin gan role CLINIC_MANAGER dang hoat dong.
-- Khong can dien email; khong tao user/gan role/kich hoat lai tai khoan.
-- Chi bo sung ClinicStaff con thieu; ho so da co duoc giu nguyen.
-- Ma moi: QLPK + userID (vi du userID=25 -> QLPK25), khong bat buoc dau gach.
BEGIN;
DO $$
DECLARE
    manager_user RECORD;
    existing_staff clinic."clinicStaff"%ROWTYPE;
    generated_code VARCHAR(30);
    created_count INTEGER := 0;
    kept_count INTEGER := 0;
    review_count INTEGER := 0;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM auth.roles
                   WHERE "roleCode" = 'CLINIC_MANAGER' AND "isActive") THEN
        RAISE EXCEPTION 'Thieu role CLINIC_MANAGER hoat dong. Nho admin kiem tra truoc.';
    END IF;

    FOR manager_user IN
        SELECT u."userID" FROM auth.users u
        WHERE u.status = 'ACTIVE' AND EXISTS (
            SELECT 1 FROM auth."userRoles" ur
            JOIN auth.roles r ON r."roleID" = ur."roleID"
            WHERE ur."userID" = u."userID"
              AND r."roleCode" = 'CLINIC_MANAGER' AND r."isActive"
        )
        ORDER BY u."userID" FOR UPDATE OF u
    LOOP
        SELECT * INTO existing_staff FROM clinic."clinicStaff"
        WHERE "userID" = manager_user."userID" FOR UPDATE;
        IF FOUND THEN
            IF existing_staff."staffType" = 'CLINIC_MANAGER' AND existing_staff.status = 'ACTIVE' THEN
                kept_count := kept_count + 1;
            ELSE
                review_count := review_count + 1;
                RAISE WARNING 'UserID=% da co ho so staffID=% loai=% trang thai=%. Giu nguyen, can kiem tra rieng.',
                    manager_user."userID", existing_staff."staffID", existing_staff."staffType", existing_staff.status;
            END IF;
            CONTINUE;
        END IF;

        generated_code := 'QLPK' || manager_user."userID"::TEXT;
        IF EXISTS (SELECT 1 FROM clinic."clinicStaff" WHERE "staffCode" = generated_code) THEN
            review_count := review_count + 1;
            RAISE WARNING 'UserID=%: ma % da duoc ho so khac su dung. Khong tao trung; can kiem tra rieng.',
                manager_user."userID", generated_code;
            CONTINUE;
        END IF;
        INSERT INTO clinic."clinicStaff" ("userID", "staffCode", "staffType", status)
        VALUES (manager_user."userID", generated_code, 'CLINIC_MANAGER', 'ACTIVE');
        created_count := created_count + 1;
    END LOOP;
    RAISE NOTICE 'Ho so quan ly: tao moi=%, da hop le=%, can kiem tra rieng=%.',
        created_count, kept_count, review_count;
END $$;
COMMIT;

-- Kiem tra TAT CA tai khoan quan ly ACTIVE duoc admin gan role, ke ca ho so chua hop le.
-- Khong in passwordHash; khong sua status hoac ho so da co.
SELECT u."userID", u.email, s."staffID", s."staffCode", s."staffType", s.status,
    CASE
        WHEN s."staffID" IS NULL THEN 'CHUA_CO_HO_SO_CAN_KIEM_TRA'
        WHEN s."staffType" <> 'CLINIC_MANAGER' THEN 'SAI_LOAI_NHAN_VIEN'
        WHEN s.status <> 'ACTIVE' THEN 'HO_SO_NGUNG_HOAT_DONG'
        ELSE 'SAN_SANG'
    END AS "setupStatus"
FROM auth.users u
LEFT JOIN clinic."clinicStaff" s ON s."userID" = u."userID"
WHERE u.status = 'ACTIVE' AND EXISTS (
    SELECT 1 FROM auth."userRoles" ur JOIN auth.roles r ON r."roleID" = ur."roleID"
    WHERE ur."userID" = u."userID" AND r."roleCode" = 'CLINIC_MANAGER' AND r."isActive"
)
ORDER BY u."userID";
