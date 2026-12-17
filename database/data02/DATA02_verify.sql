-- ============================================================================
-- DATA02_verify.sql — STRICTLY READ-ONLY VERIFICATION AFTER DATA02 COMMIT
-- Bang tong hop PASS/FAIL duoc dat o truy van CUOI CUNG de hien thi ngay
-- trong tab Data Output cua pgAdmin4.
-- ============================================================================

BEGIN READ ONLY;

-- 1. Truy van chi tiet tim ban ghi loi (tat ca phai tra ve 0 dong)
SELECT "productID", "productCode", name FROM inventory.products
WHERE status='ACTIVE' AND (name ~* 'demo|test|shopdemo' OR "productCode" ~* 'demo|test|shopdemo');

SELECT "vaccineID", name FROM medical.vaccines
WHERE "isActive"=true AND "stockProductID" IS NULL;

SELECT s."serviceID", s."serviceCode", s.name FROM clinic.services s
WHERE s.status='ACTIVE' AND NOT EXISTS (
    SELECT 1 FROM clinic."servicePrices" sp WHERE sp."serviceID"=s."serviceID" AND sp."effectiveTo" IS NULL AND sp."isCancelled"=false
);

-- 2. Thong ke chi tiet sau DATA02
SELECT
    (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE') AS active_skus,
    (SELECT COUNT(*) FROM inventory.products WHERE status='INACTIVE') AS inactive_skus,
    (SELECT COUNT(*) FROM inventory."medicineProfiles") AS medicine_profiles,
    (SELECT COUNT(*) FROM medical.vaccines WHERE "isActive"=true) AS active_vaccines,
    (SELECT COUNT(*) FROM inventory.suppliers WHERE status='ACTIVE') AS active_suppliers,
    (SELECT COUNT(*) FROM clinic.specialties WHERE "isActive"=true) AS active_specialties,
    (SELECT COUNT(*) FROM clinic.services WHERE status='ACTIVE') AS active_services,
    (SELECT COUNT(*) FROM billing."shopVouchers") AS total_vouchers,
    (SELECT COUNT(*) FROM billing."shopVouchers" WHERE "isActive"=true AND now() BETWEEN "validFrom" AND "validUntil") AS valid_active_vouchers;

-- 3. BANG TONG HOP PASS/FAIL (TRUY VAN CUOI CUNG)
WITH checks AS (
    SELECT 'DATA02-A1: Cau truc 93 bang khong doi' AS criterion,
           (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS actual_val,
           93::bigint AS expected_val,
           CASE WHEN (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) = 93 THEN 'PASS' ELSE 'FAIL' END AS status
    UNION ALL
    SELECT 'DATA02-A2: Bao toan 16 users, 5 vets, 4 pets, 0 orders/batches',
           (SELECT (SELECT COUNT(*) FROM auth.users) + (SELECT COUNT(*) FROM clinic.veterinarians) + (SELECT COUNT(*) FROM medical.pets) + (SELECT COUNT(*) FROM billing.orders) + (SELECT COUNT(*) FROM inventory."productBatches")),
           25::bigint,
           CASE WHEN (SELECT COUNT(*) FROM auth.users)=16 AND (SELECT COUNT(*) FROM clinic.veterinarians)=5 AND (SELECT COUNT(*) FROM medical.pets)=4 AND (SELECT COUNT(*) FROM billing.orders)=0 AND (SELECT COUNT(*) FROM inventory."productBatches")=0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-B1: Tong so SKU ACTIVE (60-80)',
           (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE'),
           68::bigint,
           CASE WHEN (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE') BETWEEN 60 AND 80 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-B2: So san pham ACTIVE con chu Demo/Test/SHOPDEMO (=0)',
           (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE' AND (name ~* 'demo|test|shopdemo|mô phỏng|kiểm thử' OR "productCode" ~* 'demo|test|shopdemo')),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE' AND (name ~* 'demo|test|shopdemo|mô phỏng|kiểm thử' OR "productCode" ~* 'demo|test|shopdemo')) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-B2b: So san pham ACTIVE con anh demo cu / duong dan sai (=0)',
           (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE' AND "imageUrl" IS NOT NULL),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE' AND "imageUrl" IS NOT NULL) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-B3: Thuoc/Vaccine ACTIVE ban truc tuyen tu do DIRECT (=0)',
           (SELECT COUNT(*) FROM inventory.products p LEFT JOIN inventory."medicineProfiles" mp ON mp."productID"=p."productID" WHERE p.status='ACTIVE' AND (mp."medicineProfileID" IS NOT NULL OR p."categoryID"=3) AND p."onlineSalePolicy"='DIRECT'),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM inventory.products p LEFT JOIN inventory."medicineProfiles" mp ON mp."productID"=p."productID" WHERE p.status='ACTIVE' AND (mp."medicineProfileID" IS NOT NULL OR p."categoryID"=3) AND p."onlineSalePolicy"='DIRECT') = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-C1: So thuoc ACTIVE co medicineProfiles (15-20)',
           (SELECT COUNT(*) FROM inventory."medicineProfiles" mp JOIN inventory.products p ON p."productID"=mp."productID" WHERE p.status='ACTIVE'),
           15::bigint,
           CASE WHEN (SELECT COUNT(*) FROM inventory."medicineProfiles" mp JOIN inventory.products p ON p."productID"=mp."productID" WHERE p.status='ACTIVE') BETWEEN 15 AND 20 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-C2: So vaccine ACTIVE thieu stockProductID (=0)',
           (SELECT COUNT(*) FROM medical.vaccines WHERE "isActive"=true AND "stockProductID" IS NULL),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM medical.vaccines WHERE "isActive"=true AND "stockProductID" IS NULL) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-D1: Dich vu ACTIVE thieu gia hien hanh (=0)',
           (SELECT COUNT(*) FROM clinic.services s WHERE s.status='ACTIVE' AND NOT EXISTS (SELECT 1 FROM clinic."servicePrices" sp WHERE sp."serviceID"=s."serviceID" AND sp."effectiveTo" IS NULL AND sp."isCancelled"=false)),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM clinic.services s WHERE s.status='ACTIVE' AND NOT EXISTS (SELECT 1 FROM clinic."servicePrices" sp WHERE sp."serviceID"=s."serviceID" AND sp."effectiveTo" IS NULL AND sp."isCancelled"=false)) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-D1b: Cap gia dich vu chong lan hieu luc (=0)',
           (SELECT COUNT(*) FROM clinic."servicePrices" sp1 JOIN clinic."servicePrices" sp2 ON sp1."serviceID"=sp2."serviceID" AND sp1."servicePriceID"<sp2."servicePriceID" WHERE NOT sp1."isCancelled" AND NOT sp2."isCancelled" AND tstzrange(sp1."effectiveFrom", COALESCE(sp1."effectiveTo",'infinity'::timestamptz),'[)') && tstzrange(sp2."effectiveFrom", COALESCE(sp2."effectiveTo",'infinity'::timestamptz),'[)')),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM clinic."servicePrices" sp1 JOIN clinic."servicePrices" sp2 ON sp1."serviceID"=sp2."serviceID" AND sp1."servicePriceID"<sp2."servicePriceID" WHERE NOT sp1."isCancelled" AND NOT sp2."isCancelled" AND tstzrange(sp1."effectiveFrom", COALESCE(sp1."effectiveTo",'infinity'::timestamptz),'[)') && tstzrange(sp2."effectiveFrom", COALESCE(sp2."effectiveTo",'infinity'::timestamptz),'[)')) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-D2: Dich vu dat lich can bac si nhung thieu bac si (=0)',
           (SELECT COUNT(*) FROM clinic.services s WHERE s.status='ACTIVE' AND s."isBookable"=true AND s."requiresVeterinarian"=true AND NOT EXISTS (SELECT 1 FROM clinic."veterinarianServices" vs WHERE vs."serviceID"=s."serviceID" AND vs."isActive"=true)),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM clinic.services s WHERE s.status='ACTIVE' AND s."isBookable"=true AND s."requiresVeterinarian"=true AND NOT EXISTS (SELECT 1 FROM clinic."veterinarianServices" vs WHERE vs."serviceID"=s."serviceID" AND vs."isActive"=true)) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 'DATA02-E1: Voucher hop le, khong phat sinh luot dung gia (=0)',
           (SELECT (SELECT COUNT(*) FROM billing."ownerVouchers") + (SELECT COUNT(*) FROM billing."shopOrderVouchers")),
           0::bigint,
           CASE WHEN (SELECT COUNT(*) FROM billing."ownerVouchers")=0 AND (SELECT COUNT(*) FROM billing."shopOrderVouchers")=0 THEN 'PASS' ELSE 'FAIL' END
)
SELECT criterion, actual_val, expected_val, status FROM checks;

COMMIT;
