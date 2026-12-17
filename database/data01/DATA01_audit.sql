-- ============================================================================
-- DATA01_audit.sql (v3) — STRICTLY READ-ONLY AUDIT SCRIPT FOR vetmate_integration
-- Chay trong transaction READ ONLY. Tuyet doi KHONG INSERT/UPDATE/DELETE/TRUNCATE.
-- ============================================================================

BEGIN READ ONLY;

-- 1. Kiem tra dung database muc tieu & phien ban PostgreSQL
SELECT current_database() AS database_name, current_user AS db_user, version();

SELECT schema_name
FROM information_schema.schemata
WHERE schema_name NOT IN ('pg_catalog', 'information_schema', 'pg_toast')
ORDER BY schema_name;

-- 2. So luong ban ghi CHINH XAC bang COUNT(*) cho toan bo 93 bang
SELECT
    table_schema,
    table_name,
    (xpath('/row/cnt/text()', query_to_xml(
        format('SELECT count(*) AS cnt FROM %I.%I', table_schema, table_name),
        false, true, ''
    )))[1]::text::bigint AS exact_row_count
FROM information_schema.tables
WHERE table_type = 'BASE TABLE'
  AND table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY table_schema, table_name;

-- 3. Thong ke rang buoc (PRIMARY KEY, FOREIGN KEY, CHECK, UNIQUE)
SELECT constraint_type, COUNT(*) AS total_constraints
FROM information_schema.table_constraints
WHERE table_schema NOT IN ('pg_catalog', 'information_schema')
GROUP BY constraint_type
ORDER BY constraint_type;

-- 4. Danh sach toan bo khoa ngoai va quy tac DELETE/UPDATE
SELECT
    tc.table_schema || '.' || tc.table_name AS child_table,
    kcu.column_name AS child_col,
    ccu.table_schema || '.' || ccu.table_name AS parent_table,
    ccu.column_name AS parent_col,
    rc.delete_rule,
    tc.constraint_name
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON tc.constraint_name = kcu.constraint_name AND tc.table_schema = kcu.table_schema
JOIN information_schema.referential_constraints rc
  ON tc.constraint_name = rc.constraint_name AND tc.constraint_schema = rc.constraint_schema
JOIN information_schema.constraint_column_usage ccu
  ON rc.unique_constraint_name = ccu.constraint_name AND rc.unique_constraint_schema = ccu.constraint_schema
WHERE tc.constraint_type = 'FOREIGN KEY'
  AND tc.table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY child_table, child_col;

-- 5. Danh sach Trigger va trang thai tgenabled ban dau
SELECT
    n.nspname || '.' || c.relname AS table_name,
    t.tgname AS trigger_name,
    t.tgenabled,
    pg_get_triggerdef(t.oid) AS trigger_def
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND n.nspname NOT IN ('pg_catalog', 'information_schema')
ORDER BY table_name, trigger_name;

-- 6. Danh sach Sequence va gia tri hien tai (KHONG reset tuy tien)
SELECT schemaname, sequencename, last_value
FROM pg_sequences
WHERE schemaname NOT IN ('pg_catalog', 'information_schema')
ORDER BY schemaname, sequencename;

-- 7. Kiem tra du lieu goc giu nguyen & anh huong verificationTokens
SELECT u."userID", u.email, u.status,
       STRING_AGG(r."roleCode", ', ' ORDER BY r."roleCode") AS roles
FROM auth.users u
LEFT JOIN auth."userRoles" ur ON ur."userID" = u."userID"
LEFT JOIN auth.roles r ON r."roleID" = ur."roleID"
GROUP BY u."userID", u.email, u.status
ORDER BY u."userID";

SELECT vt."userID", u.email, u.status, vt.purpose, vt."expiresAt", vt."usedAt",
       (vt."expiresAt" < now()) AS is_expired
FROM auth."verificationTokens" vt
JOIN auth.users u ON u."userID" = vt."userID"
ORDER BY vt."userID", vt."expiresAt";

-- 8. Kiem tra 4 thu cung giu lai (petID 1..4) va ban ghi phu thuoc cua chung
SELECT "petID", "ownerID", "petCode", name, "photoUrl", "isTemporary"
FROM medical.pets
ORDER BY "petID";

SELECT
    (SELECT COUNT(*) FROM medical."petWeightHistory" WHERE "petID" <= 4) AS weight_1_4,
    (SELECT COUNT(*) FROM medical."petWeightHistory" WHERE "petID" > 4) AS weight_demo,
    (SELECT COUNT(*) FROM booking.appointments WHERE "petID" <= 4) AS appts_1_4,
    (SELECT COUNT(*) FROM medical."medicalVisits" WHERE "petID" <= 4) AS visits_1_4,
    (SELECT COUNT(*) FROM medical."vaccinationRecords" WHERE "petID" <= 4) AS vacc_1_4,
    (SELECT COUNT(*) FROM medical."followUps" WHERE "petID" <= 4) AS followups_1_4;

-- 9. Kiem tra toan bo chung tu SePay, POS, hoan tien va doi soat (ke ca orderID = 30)
SELECT "paymentID", "orderID", "paymentRef", "expectedAmount", "paidAmount", status,
       "sepayTxId", "referenceCode", "transactionDate", "paidAt"
FROM billing."paymentTransactions"
ORDER BY "paymentID";

SELECT "invoiceID", "paymentRef", "expectedAmount", status
FROM billing."posTransfers"
ORDER BY "invoiceID";

SELECT "sepayTxId", "invoiceID", amount, "receivedAt"
FROM billing."posTransferEvents"
ORDER BY "receivedAt";

SELECT "paymentRef", "invoiceID" FROM billing."cancelledInvoiceRefs" ORDER BY "invoiceID";

SELECT "reconciliationID", "sepayTxId", "invoiceID", "orderID", "paymentRef",
       "expectedAmount", "receivedAmount", "differenceAmount", reason, status
FROM billing."invoiceReconciliations"
ORDER BY "reconciliationID";

SELECT "orderID", bank, account, holder, amount, ref, "outTxId", "bankReference", "observedAt"
FROM billing."orderRefunds"
ORDER BY "orderID";

SELECT "orderID", bank, account, holder, amount, ref, "outTxId", "bankReference", "observedAt"
FROM billing."shopReturnRefunds"
ORDER BY "orderID";

SELECT "refundID", "adjustmentID", "invoiceID", method, status, amount, ref, "outTxId", "bankReference", "observedAt"
FROM billing."invoiceRefunds"
ORDER BY "refundID";

-- Kiem tra rieng don orderID = 30 (TR VM30 = 217.500 d)
SELECT o."orderID", o."orderCode", o.status AS order_status, o."paymentMethod", o."paidVia",
       rr.status AS return_status, rr."refundMethod",
       srr.ref AS refund_ref, srr.amount AS refund_amount, srr."outTxId"
FROM billing.orders o
LEFT JOIN billing."shopReturnRequests" rr ON rr."orderID" = o."orderID"
LEFT JOIN billing."shopReturnRefunds" srr ON srr."orderID" = o."orderID"
WHERE o."orderID" = 30;

-- 10. Kiem tra bo dem su dung voucher & ton kho / giu cho
SELECT v."voucherID", v.code, v."usageLimit",
       COUNT(ov."orderID") AS linked_order_vouchers
FROM billing."shopVouchers" v
LEFT JOIN billing."shopOrderVouchers" ov ON ov."voucherID" = v."voucherID"
GROUP BY v."voucherID", v.code, v."usageLimit"
ORDER BY v."voucherID";

SELECT
    b."batchID",
    p."productCode",
    b."lotNumber",
    COALESCE(SUM(t."quantityChange"), 0) AS book_qty,
    COALESCE((
        SELECT SUM(r.quantity)
        FROM billing."orderStockReservations" r
        WHERE r."batchID" = b."batchID" AND r.status = 'RESERVED'
    ), 0) AS active_reserved_qty
FROM inventory."productBatches" b
JOIN inventory.products p ON p."productID" = b."productID"
LEFT JOIN inventory."inventoryTransactions" t ON t."batchID" = b."batchID"
GROUP BY b."batchID", p."productCode", b."lotNumber"
HAVING COALESCE(SUM(t."quantityChange"), 0) < 0
    OR COALESCE((
        SELECT SUM(r.quantity)
        FROM billing."orderStockReservations" r
        WHERE r."batchID" = b."batchID" AND r.status = 'RESERVED'
    ), 0) > 0
ORDER BY b."batchID";

-- 11. Kiem tra tham chieu file anh tren dia (sua dung photoUrl, imageUrl; shopReturnEvidence luu bytea)
SELECT 'medical.pets.photoUrl' AS source_col, "petID"::text AS ref_id, "photoUrl" AS file_path
FROM medical.pets WHERE "photoUrl" IS NOT NULL AND "photoUrl" <> ''
UNION ALL
SELECT 'inventory.products.imageUrl', "productID"::text, "imageUrl"
FROM inventory.products WHERE "imageUrl" IS NOT NULL AND "imageUrl" <> ''
UNION ALL
SELECT 'auth.users.avatarUrl', "userID"::text, "avatarUrl"
FROM auth.users WHERE "avatarUrl" IS NOT NULL AND "avatarUrl" <> '';

SELECT COUNT(*) AS return_evidence_blob_rows,
       COALESCE(SUM(octet_length(content)), 0) AS total_bytes_in_db
FROM billing."shopReturnEvidence";

COMMIT;
