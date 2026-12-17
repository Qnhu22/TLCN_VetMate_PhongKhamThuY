-- MERGE09_verify.sql (READ-ONLY)
-- Kiem tra trang thai sau khi chay MERGE09_upgrade.sql (COMMIT).

BEGIN READ ONLY;

WITH checks AS (
    SELECT 1 AS ord, 'DB_NAME' AS code,
        'Database hop le' AS description,
        CASE WHEN current_database() IN ('vetmate_integration', 'vetmate_merge09_test') THEN 'PASS' ELSE 'FAIL' END AS status,
        current_database() AS detail
    UNION ALL
    SELECT 2, 'TBL_COURSES',
        'Co bang medical."vaccinationCourses"',
        CASE WHEN EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='medical' AND table_name='vaccinationCourses') THEN 'PASS' ELSE 'FAIL' END,
        'medical.vaccinationCourses'
    UNION ALL
    SELECT 3, 'COLS_VACCINES',
        'Du 4 cot moi tren medical.vaccines',
        CASE WHEN (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema='medical' AND table_name='vaccines' AND column_name IN ('speciesID','primaryDoseCount','primaryIntervals','boosterIntervalDays')) = 4 THEN 'PASS' ELSE 'FAIL' END,
        '4 columns'
    UNION ALL
    SELECT 4, 'COLS_VR',
        'Du 4 cot moi tren medical."vaccinationRecords"',
        CASE WHEN (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema='medical' AND table_name='vaccinationRecords' AND column_name IN ('courseID','doseNumber','nextDateReason','nextAppointmentID')) = 4 THEN 'PASS' ELSE 'FAIL' END,
        '4 columns'
    UNION ALL
    SELECT 5, 'COL_NOTIF',
        'Co cot emailDelivery tren notification.notifications',
        CASE WHEN EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='notification' AND table_name='notifications' AND column_name='emailDelivery') THEN 'PASS' ELSE 'FAIL' END,
        'emailDelivery'
    UNION ALL
    SELECT 6, 'CONSTRAINTS_IDX',
        'Du 2 CHECK + 3 INDEX moi cua migration 033',
        CASE WHEN (
            SELECT COUNT(*) FROM pg_constraint WHERE conname IN ('ckVaccineCoursePlan', 'ckVaccinationCourseDose')
        ) = 2 AND (
            SELECT COUNT(*) FROM pg_indexes WHERE schemaname='medical' AND indexname IN ('idxVaccinationCoursesPet','uqVaccinationCourseDose','uqVaccinationNextAppointment')
        ) = 3 THEN 'PASS' ELSE 'FAIL' END,
        '2 checks + 3 indexes'
    UNION ALL
    SELECT 7, 'DATA02_VACCINES',
        'Bao toan 6 vaccine DATA02, stockProductID 117..122 va speciesID dung',
        CASE WHEN (
            SELECT COUNT(*) FROM medical.vaccines v
            JOIN (VALUES
                (1::BIGINT,'Vanguard Plus 5',117::BIGINT,'Chó'),
                (7::BIGINT,'Vanguard Plus 5/CV-L',118::BIGINT,'Chó'),
                (8::BIGINT,'Nobivac DHPPi',119::BIGINT,'Chó'),
                (9::BIGINT,'Felocell 4',120::BIGINT,'Mèo'),
                (10::BIGINT,'Purevax RCPCh',121::BIGINT,'Mèo'),
                (11::BIGINT,'Rabisin',122::BIGINT,NULL)
            ) e(vid,vname,pid,sp_name) ON v."vaccineID"=e.vid
            LEFT JOIN medical.species s ON s."speciesID"=v."speciesID"
            WHERE v.name=e.vname
              AND v."stockProductID"=e.pid
              AND v."boosterIntervalDays"=365
              AND COALESCE(s.name,'')=COALESCE(e.sp_name,'')
        ) = 6 AND (SELECT COUNT(*) FROM medical.vaccines) = 6 THEN 'PASS' ELSE 'FAIL' END,
        '6/6 vaccines matched'
    UNION ALL
    SELECT 8, 'HIST_RECORDS',
        'Bao toan toan bo ban ghi tiem phong cu (>= 26) va hop le course/dose',
        CASE WHEN (SELECT COUNT(*) FROM medical."vaccinationRecords") >= 26
              AND (SELECT COUNT(*) FROM medical."vaccinationRecords" WHERE NOT (("courseID" IS NULL AND "doseNumber" IS NULL) OR ("courseID" IS NOT NULL AND "doseNumber" IS NOT NULL AND "doseNumber" > 0))) = 0
        THEN 'PASS' ELSE 'FAIL' END,
        (SELECT COUNT(*)::text || ' vaccinationRecords' FROM medical."vaccinationRecords")
    UNION ALL
    SELECT 9, 'INVENTORY_OK',
        'Khong co lo hang am hoac dat cho am',
        CASE WHEN (SELECT COUNT(*) FROM inventory."productBatches" WHERE "initialQuantity" < 0) = 0
              AND (SELECT COUNT(*) FROM billing."orderStockReservations" WHERE quantity < 0) = 0
        THEN 'PASS' ELSE 'FAIL' END,
        '0 negative batches/reservations'
    UNION ALL
    SELECT 10, 'ORPHANS_OK',
        'Khong co thu cung mo coi hoac hoa don am',
        CASE WHEN (SELECT COUNT(*) FROM medical.pets p LEFT JOIN medical."ownerProfiles" o ON o."ownerID"=p."ownerID" WHERE o."ownerID" IS NULL) = 0
              AND (SELECT COUNT(*) FROM billing.invoices WHERE total < 0) = 0
        THEN 'PASS' ELSE 'FAIL' END,
        '0 orphan pets / negative invoices'
)
SELECT code, description, status, detail
FROM checks
ORDER BY ord;

ROLLBACK;
