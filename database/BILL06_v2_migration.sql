-- BILL06_v2: Bổ sung thời điểm phát hành hóa đơn (issuedAt) để tính chính xác thời hạn trả hàng 7 ngày.
-- Chạy lại an toàn (idempotent), backfill cho các hóa đơn ISSUED trước đây.

BEGIN;

ALTER TABLE billing.invoices
    ADD COLUMN IF NOT EXISTS "issuedAt" timestamptz;

UPDATE billing.invoices i
SET "issuedAt" = COALESCE(
    (SELECT max(p."paidAt") FROM billing.payments p WHERE p."invoiceID" = i."invoiceID" AND p.status = 'SUCCESS'),
    i."createdAt"
)
WHERE i.status = 'ISSUED' AND i."issuedAt" IS NULL;

CREATE INDEX IF NOT EXISTS "idxInvoicesIssuedAt"
    ON billing.invoices ("issuedAt")
    WHERE status = 'ISSUED';

COMMIT;
