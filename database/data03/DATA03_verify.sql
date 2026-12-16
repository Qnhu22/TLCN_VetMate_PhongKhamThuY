-- ============================================================================
-- DATA03_verify.sql — KIEM TRA NGHIEM THU DATA03 (CHI DOC)
-- Truy van cuoi cung tra ve bang tong hop PASS/FAIL cho pgAdmin Data Output.
-- ============================================================================
BEGIN READ ONLY;

-- Chi tiet loi neu co (ky vong 0 dong moi truy van)
SELECT b."batchID", b."lotNumber", p."productCode", p.status AS product_status
FROM inventory."productBatches" b
JOIN inventory.products p USING ("productID")
WHERE p.status <> 'ACTIVE';

SELECT b."batchID", b."lotNumber", COALESCE(SUM(t."quantityChange"), 0) AS book_qty
FROM inventory."productBatches" b
LEFT JOIN inventory."inventoryTransactions" t USING ("batchID")
GROUP BY b."batchID", b."lotNumber"
HAVING COALESCE(SUM(t."quantityChange"), 0) < 0;

SELECT ws."workDate", COUNT(*) AS emerg_leads
FROM clinic."workingSchedules" ws
WHERE ws."isEmergencyLead" = TRUE
GROUP BY ws."workDate"
HAVING COUNT(*) > 1;

-- Bang tong hop nghiem thu DATA03 (truy van cuoi cung de hien thi trong Data Output)
WITH checks AS (
    SELECT 1 AS ord, 'DATA03-A1: Cau truc 93 bang khong doi' AS criterion,
           '93' AS expected,
           (SELECT COUNT(*)::text FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS actual,
           CASE WHEN (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) = 93 THEN 0 ELSE 1 END AS error_count
    UNION ALL
    SELECT 2, 'DATA03-A2: Bao toan danh muc DATA02 (68 SKU, 15 thuoc, 6 vac, 22 svc, 13 voucher)',
           '124',
           ((SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE')
            + (SELECT COUNT(*) FROM inventory."medicineProfiles")
            + (SELECT COUNT(*) FROM medical.vaccines WHERE "isActive"=TRUE)
            + (SELECT COUNT(*) FROM clinic.services WHERE status='ACTIVE')
            + (SELECT COUNT(*) FROM billing."shopVouchers"))::text,
           CASE WHEN (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE')=68
                 AND (SELECT COUNT(*) FROM inventory."medicineProfiles")=15
                 AND (SELECT COUNT(*) FROM medical.vaccines WHERE "isActive"=TRUE)=6
                 AND (SELECT COUNT(*) FROM clinic.services WHERE status='ACTIVE')=22
                 AND (SELECT COUNT(*) FROM billing."shopVouchers")=13 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 3, 'DATA03-B1: Tong so chu nuoi (25-30)',
           '25-30',
           (SELECT COUNT(*)::text FROM medical."ownerProfiles"),
           CASE WHEN (SELECT COUNT(*) FROM medical."ownerProfiles") BETWEEN 25 AND 30 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 4, 'DATA03-B2: Tong so thu cung (40-50) & khong sai loai-giong',
           '40-50',
           (SELECT COUNT(*)::text FROM medical.pets),
           CASE WHEN (SELECT COUNT(*) FROM medical.pets) BETWEEN 40 AND 50
                 AND NOT EXISTS (SELECT 1 FROM medical.pets p JOIN medical.breeds b USING ("breedID") WHERE p."speciesID"<>b."speciesID") THEN 0 ELSE 1 END
    UNION ALL
    SELECT 5, 'DATA03-B3: Dia chi giao hang GHN hop le (20-30)',
           '20-30',
           (SELECT COUNT(*)::text FROM billing."ownerAddresses"),
           CASE WHEN (SELECT COUNT(*) FROM billing."ownerAddresses") BETWEEN 20 AND 30 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 6, 'DATA03-B4: Lich su can nang thu cung (>0)',
           '>0',
           (SELECT COUNT(*)::text FROM medical."petWeightHistory"),
           CASE WHEN (SELECT COUNT(*) FROM medical."petWeightHistory") > 0 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 7, 'DATA03-C1: Lich lam viec bac si bao phu qua khu - tuong lai & dung 1 BS cap cuu/ngay',
           '0 loi',
           (SELECT (COUNT(*) FILTER (WHERE cnt > 1))::text FROM (SELECT "workDate", COUNT(*) AS cnt FROM clinic."workingSchedules" WHERE "isEmergencyLead"=TRUE GROUP BY "workDate") x),
           CASE WHEN (SELECT MIN("workDate") FROM clinic."workingSchedules") <= DATE '2026-09-17'
                 AND (SELECT MAX("workDate") FROM clinic."workingSchedules") >= DATE '2027-01-30'
                 AND NOT EXISTS (SELECT 1 FROM clinic."workingSchedules" WHERE "isEmergencyLead"=TRUE GROUP BY "workDate" HAVING COUNT(*)>1) THEN 0 ELSE 1 END
    UNION ALL
    SELECT 8, 'DATA03-C2: Don nghi phep (6-8) khop staffLeaveDays',
           '6-8',
           (SELECT COUNT(*)::text FROM clinic."staffLeaves"),
           CASE WHEN (SELECT COUNT(*) FROM clinic."staffLeaves") BETWEEN 6 AND 8
                 AND NOT EXISTS (SELECT 1 FROM clinic."staffLeaves" l WHERE NOT EXISTS (SELECT 1 FROM clinic."staffLeaveDays" d WHERE d."leaveID"=l."leaveID")) THEN 0 ELSE 1 END
    UNION ALL
    SELECT 9, 'DATA03-D1: Tong so lo hang (110-150), khong lo SKU INACTIVE, khong ton am',
           '110-150',
           (SELECT COUNT(*)::text FROM inventory."productBatches"),
           CASE WHEN (SELECT COUNT(*) FROM inventory."productBatches") BETWEEN 110 AND 150
                 AND NOT EXISTS (SELECT 1 FROM inventory."productBatches" b JOIN inventory.products p USING ("productID") WHERE p.status<>'ACTIVE')
                 AND NOT EXISTS (SELECT 1 FROM inventory."inventoryTransactions" GROUP BY "batchID" HAVING SUM("quantityChange")<0) THEN 0 ELSE 1 END
    UNION ALL
    SELECT 10, 'DATA03-E1: Toi thieu 8-12 SKU nhieu lo FEFO (>=2 lo)',
            '>=10',
            (SELECT COUNT(*)::text FROM (SELECT "productID" FROM inventory."productBatches" GROUP BY "productID" HAVING COUNT(*)>=2) q),
            CASE WHEN (SELECT COUNT(*) FROM (SELECT "productID" FROM inventory."productBatches" GROUP BY "productID" HAVING COUNT(*)>=2) q) >= 10 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 11, 'DATA03-F1: Lien ket voucher chu nuoi (30-50) & 0 luot dung gia',
            '30-50',
            (SELECT COUNT(*)::text FROM billing."ownerVouchers"),
            CASE WHEN (SELECT COUNT(*) FROM billing."ownerVouchers") BETWEEN 30 AND 50
                  AND (SELECT COUNT(*) FROM billing."shopOrderVouchers") = 0 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 12, 'DATA03-G1: Khong phat sinh du lieu DATA04 (0 orders, 0 appts, 0 visits, 0 invoices)',
            '0',
            ((SELECT COUNT(*) FROM billing.orders) + (SELECT COUNT(*) FROM booking.appointments) + (SELECT COUNT(*) FROM medical."medicalVisits") + (SELECT COUNT(*) FROM billing.invoices))::text,
            CASE WHEN (SELECT COUNT(*) FROM billing.orders)=0
                  AND (SELECT COUNT(*) FROM booking.appointments)=0
                  AND (SELECT COUNT(*) FROM medical."medicalVisits")=0
                  AND (SELECT COUNT(*) FROM billing.invoices)=0 THEN 0 ELSE 1 END
)
SELECT criterion, expected, actual, error_count,
       CASE WHEN error_count = 0 THEN 'PASS' ELSE 'FAIL' END AS status
FROM checks
ORDER BY ord;

COMMIT;
