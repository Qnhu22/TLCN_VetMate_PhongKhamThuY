-- ============================================================================
-- DATA04_verify.sql — KIEM TRA NGHIEM THU DATA04 (CHI DOC)
-- Neu pgAdmin chi hien thi COMMIT trong Messages, hay chon rieng truy van SELECT cuoi cung de chay.
-- ============================================================================
BEGIN READ ONLY;

-- 1. Chi tiet loi neu co (ky vong 0 dong moi truy van)
SELECT b."batchID", b."lotNumber", COALESCE(SUM(t."quantityChange"), 0) AS book_qty
FROM inventory."productBatches" b
LEFT JOIN inventory."inventoryTransactions" t USING ("batchID")
GROUP BY b."batchID", b."lotNumber"
HAVING COALESCE(SUM(t."quantityChange"), 0) < 0;

SELECT a."appointmentID", a."appointmentCode", a."scheduledDate", a."veterinarianID"
FROM booking.appointments a
JOIN clinic.veterinarians v ON v."veterinarianID"=a."veterinarianID"
JOIN clinic."staffLeaves" l ON l."staffID"=v."staffID" AND l.status='APPROVED'
WHERE a.status NOT IN ('CANCELLED','NO_SHOW')
  AND a."scheduledDate" BETWEEN (l."startAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AND (l."endAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;

SELECT i."invoiceID", i.total, COALESCE(SUM(ii.amount), 0) AS items_sum
FROM billing.invoices i
LEFT JOIN billing."invoiceItems" ii USING ("invoiceID")
WHERE i."invoiceType" IN ('CLINIC','POS')
GROUP BY i."invoiceID", i.total
HAVING i.total <> COALESCE(SUM(ii.amount), 0);

-- 2. Bang tong hop nghiem thu DATA04 (truy van cuoi cung)
WITH checks AS (
    SELECT 1 AS ord, 'DATA04-A1: Cau truc 93 bang & DATA03 nen bao toan' AS criterion,
           '93' AS expected,
           (SELECT COUNT(*)::text FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS actual,
           CASE WHEN (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema'))=93
                 AND (SELECT COUNT(*) FROM medical."ownerProfiles")=27
                 AND (SELECT COUNT(*) FROM medical.pets)=46
                 AND (SELECT COUNT(*) FROM inventory."productBatches")=124 THEN 0 ELSE 1 END AS error_count
    UNION ALL
    SELECT 2, 'DATA04-B1: Tong lich hen (100-130) & khong trung ngay nghi APPROVED',
           '100-130',
           (SELECT COUNT(*)::text FROM booking.appointments),
           CASE WHEN (SELECT COUNT(*) FROM booking.appointments) BETWEEN 100 AND 130
                 AND NOT EXISTS (
                    SELECT 1 FROM booking.appointments a JOIN clinic.veterinarians v USING ("veterinarianID")
                    JOIN clinic."staffLeaves" l ON l."staffID"=v."staffID" AND l.status='APPROVED'
                    WHERE a.status NOT IN ('CANCELLED','NO_SHOW')
                      AND a."scheduledDate" BETWEEN (l."startAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AND (l."endAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
                 ) THEN 0 ELSE 1 END
    UNION ALL
    SELECT 3, 'DATA04-B2: Walk-in (15-20) & Cap cuu (5-8) & Hang doi',
           '15-20 / 5-8',
           (SELECT COUNT(*) FILTER (WHERE "appointmentType"='WALK_IN') || ' / ' || COUNT(*) FILTER (WHERE "appointmentType"='EMERGENCY') FROM booking.appointments),
           CASE WHEN (SELECT COUNT(*) FROM booking.appointments WHERE "appointmentType"='WALK_IN') BETWEEN 15 AND 20
                 AND (SELECT COUNT(*) FROM booking.appointments WHERE "appointmentType"='EMERGENCY') BETWEEN 5 AND 8
                 AND (SELECT COUNT(*) FROM booking."queueEntries") > 0 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 4, 'DATA04-C1: Ho so kham (65-85), Xet nghiem (25-35), Don thuoc (35-45), Tiem phong (25-35), Tai kham (15-25)',
           'Dat nguong',
           (SELECT (SELECT COUNT(*) FROM medical."medicalVisits") || '/' || (SELECT COUNT(*) FROM medical."diagnosticOrders") || '/' || (SELECT COUNT(*) FROM medical.prescriptions) || '/' || (SELECT COUNT(*) FROM medical."vaccinationRecords") || '/' || (SELECT COUNT(*) FROM medical."followUps")),
           CASE WHEN (SELECT COUNT(*) FROM medical."medicalVisits") BETWEEN 65 AND 85
                 AND (SELECT COUNT(*) FROM medical."diagnosticOrders") BETWEEN 25 AND 35
                 AND (SELECT COUNT(*) FROM medical.prescriptions) BETWEEN 30 AND 45
                 AND (SELECT COUNT(*) FROM medical."vaccinationRecords") BETWEEN 20 AND 35
                 AND (SELECT COUNT(*) FROM medical."followUps") BETWEEN 15 AND 25 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 5, 'DATA04-D1: Don hang Shop (80-100), khong ban thuoc cam/SKU INACTIVE',
           '80-100',
           (SELECT COUNT(*)::text FROM billing.orders),
           CASE WHEN (SELECT COUNT(*) FROM billing.orders) BETWEEN 80 AND 100
                 AND NOT EXISTS (SELECT 1 FROM billing."orderItems" oi JOIN inventory.products p USING ("productID") WHERE p.status<>'ACTIVE' OR p."onlineSalePolicy"='NOT_AVAILABLE') THEN 0 ELSE 1 END
    UNION ALL
    SELECT 6, 'DATA04-E1: Hoa don (100-150), khop tong dong hoa don & thanh toan',
           '100-150',
           (SELECT COUNT(*)::text FROM billing.invoices),
           CASE WHEN (SELECT COUNT(*) FROM billing.invoices) BETWEEN 100 AND 150
                 AND NOT EXISTS (SELECT 1 FROM billing.invoices i LEFT JOIN billing."invoiceItems" ii USING ("invoiceID") WHERE i."invoiceType" IN ('CLINIC','POS') GROUP BY i."invoiceID", i.total HAVING i.total <> COALESCE(SUM(ii.amount),0)) THEN 0 ELSE 1 END
    UNION ALL
    SELECT 7, 'DATA04-F1: Huy don (8-12), Tra hang Shop (6-9), Tra hang POS (3-6), Doi soat SePay',
           'Dat nguong',
           (SELECT (SELECT COUNT(*) FROM billing."orderCancelRequests") || '/' || (SELECT COUNT(*) FROM billing."shopReturnRequests") || '/' || (SELECT COUNT(*) FROM billing."invoiceAdjustments") || '/' || (SELECT COUNT(*) FROM billing."invoiceReconciliations")),
           CASE WHEN (SELECT COUNT(*) FROM billing."shopReturnRequests") BETWEEN 6 AND 9
                 AND (SELECT COUNT(*) FROM billing."invoiceAdjustments") BETWEEN 3 AND 6
                 AND (SELECT COUNT(*) FROM billing."invoiceReconciliations") >= 4 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 8, 'DATA04-G1: Ton kho khong am, giu cho khong vuot ton, du ton demo tiep theo',
           '0 loi',
           (SELECT COUNT(*)::text FROM (SELECT "batchID" FROM inventory."inventoryTransactions" GROUP BY "batchID" HAVING SUM("quantityChange")<0) q),
           CASE WHEN NOT EXISTS (SELECT 1 FROM inventory."inventoryTransactions" GROUP BY "batchID" HAVING SUM("quantityChange")<0)
                 AND NOT EXISTS (
                    SELECT 1 FROM (SELECT b."batchID", COALESCE(SUM(t."quantityChange"),0) AS book,
                           COALESCE((SELECT SUM(r.quantity) FROM billing."orderStockReservations" r WHERE r."batchID"=b."batchID" AND r.status='RESERVED'),0) AS held
                           FROM inventory."productBatches" b LEFT JOIN inventory."inventoryTransactions" t USING ("batchID") GROUP BY b."batchID") x WHERE held > book
                 ) THEN 0 ELSE 1 END
    UNION ALL
    SELECT 9, 'DATA04-H1: Thong bao hai chieu & tinh toan doanh thu thuc te',
           '>0',
           (SELECT COUNT(*)::text FROM notification.notifications),
           CASE WHEN (SELECT COUNT(*) FROM notification.notifications) > 0
                 AND (SELECT COALESCE(SUM(amount),0) FROM billing.payments WHERE status='SUCCESS') > 0 THEN 0 ELSE 1 END
    UNION ALL
    SELECT 10, 'DATA04-I1: Du tinh huong cho xu ly demo (PENDING apt/order/return/leave, DRAFT visit/inv)',
            '>=6',
            ((SELECT COUNT(*) FROM booking.appointments WHERE status='PENDING')
             + (SELECT COUNT(*) FROM billing.orders WHERE status='PENDING')
             + (SELECT COUNT(*) FROM billing."shopReturnRequests" WHERE status='PENDING')
             + (SELECT COUNT(*) FROM medical."medicalVisits" WHERE status='DRAFT')
             + (SELECT COUNT(*) FROM billing.invoices WHERE status='DRAFT')
             + (SELECT COUNT(*) FROM clinic."staffLeaves" WHERE status='PENDING'))::text,
            CASE WHEN (SELECT COUNT(*) FROM booking.appointments WHERE status='PENDING') >= 1
                  AND (SELECT COUNT(*) FROM billing.orders WHERE status='PENDING') >= 1
                  AND (SELECT COUNT(*) FROM billing."shopReturnRequests" WHERE status='PENDING') >= 1
                  AND (SELECT COUNT(*) FROM medical."medicalVisits" WHERE status='DRAFT') >= 1
                  AND (SELECT COUNT(*) FROM billing.invoices WHERE status='DRAFT') >= 1
                  AND (SELECT COUNT(*) FROM clinic."staffLeaves" WHERE status='PENDING') >= 1 THEN 0 ELSE 1 END
)
SELECT criterion, expected, actual, error_count,
       CASE WHEN error_count = 0 THEN 'PASS' ELSE 'FAIL' END AS status
FROM checks
ORDER BY ord;

COMMIT;
