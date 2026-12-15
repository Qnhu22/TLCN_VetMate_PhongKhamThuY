BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

-- 1. Mở rộng trạng thái và thông tin xử lý trên billing."shopReturnRequests"
DO $$
DECLARE
    c record;
BEGIN
    FOR c IN
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = 'billing."shopReturnRequests"'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%PENDING%'
          AND pg_get_constraintdef(oid) ILIKE '%REJECTED%'
    LOOP
        EXECUTE format('ALTER TABLE billing."shopReturnRequests" DROP CONSTRAINT %I', c.conname);
    END LOOP;
END $$;

ALTER TABLE billing."shopReturnRequests"
    ADD CONSTRAINT "ckShopReturnStatus"
    CHECK (status IN (
        'PENDING', 'APPROVED', 'REJECTED', 'EXPIRED',
        'RECEIVED', 'NEED_REFUND', 'REFUNDED', 'NO_REFUND'
    ));

ALTER TABLE billing."shopReturnRequests"
    ADD COLUMN IF NOT EXISTS "reminderSentAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "expiredAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "receivedAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "receivedByStaffID" bigint REFERENCES clinic."clinicStaff"("staffID"),
    ADD COLUMN IF NOT EXISTS "inspectedAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "inspectedByStaffID" bigint REFERENCES clinic."clinicStaff"("staffID"),
    ADD COLUMN IF NOT EXISTS "actualCause" text,
    ADD COLUMN IF NOT EXISTS "inspectionNote" text,
    ADD COLUMN IF NOT EXISTS "ineligibleDisposition" text
        CHECK ("ineligibleDisposition" IS NULL OR "ineligibleDisposition" IN ('RETURN_TO_OWNER', 'OWNER_AGREED_KEEP')),
    ADD COLUMN IF NOT EXISTS "goodsRefundAmount" numeric(14, 2) CHECK ("goodsRefundAmount" >= 0),
    ADD COLUMN IF NOT EXISTS "actualShippingFee" numeric(14, 2) NOT NULL DEFAULT 0 CHECK ("actualShippingFee" >= 0),
    ADD COLUMN IF NOT EXISTS "refundDeduction" numeric(14, 2) NOT NULL DEFAULT 0 CHECK ("refundDeduction" >= 0),
    ADD COLUMN IF NOT EXISTS "finalRefundAmount" numeric(14, 2) CHECK ("finalRefundAmount" >= 0),
    ADD COLUMN IF NOT EXISTS "actualRefundMethod" text
        CHECK ("actualRefundMethod" IS NULL OR "actualRefundMethod" IN ('CASH', 'BANK')),
    ADD COLUMN IF NOT EXISTS "refundedAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "refundedByStaffID" bigint REFERENCES clinic."clinicStaff"("staffID"),
    ADD COLUMN IF NOT EXISTS "refundReference" varchar(120);

CREATE INDEX IF NOT EXISTS "idxShopReturnDeadline"
    ON billing."shopReturnRequests" ("returnDeadline")
    WHERE status = 'APPROVED' AND method = 'CLINIC' AND "returnDeadline" IS NOT NULL;

-- 2. Mở rộng 4 nhóm số lượng kiểm tra trên billing."shopReturnItems"
ALTER TABLE billing."shopReturnItems"
    ADD COLUMN IF NOT EXISTS "restockRefundQty" integer NOT NULL DEFAULT 0 CHECK ("restockRefundQty" >= 0),
    ADD COLUMN IF NOT EXISTS "refundNoRestockQty" integer NOT NULL DEFAULT 0 CHECK ("refundNoRestockQty" >= 0),
    ADD COLUMN IF NOT EXISTS "ineligibleQty" integer NOT NULL DEFAULT 0 CHECK ("ineligibleQty" >= 0),
    ADD COLUMN IF NOT EXISTS "missingQty" integer NOT NULL DEFAULT 0 CHECK ("missingQty" >= 0),
    ADD COLUMN IF NOT EXISTS "actualCause" text,
    ADD COLUMN IF NOT EXISTS "itemNote" text;

-- 3. Chi tiết kiểm tra theo lô hàng (hỗ trợ đa lô & giao sai sản phẩm)
CREATE TABLE IF NOT EXISTS billing."shopReturnLotInspections" (
    "inspectionID" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "orderID" bigint NOT NULL REFERENCES billing."shopReturnRequests"("orderID"),
    "productID" bigint NOT NULL,
    "batchID" bigint REFERENCES inventory."productBatches"("batchID"),
    "actualProductID" bigint REFERENCES inventory.products("productID"),
    "restockQty" integer NOT NULL DEFAULT 0 CHECK ("restockQty" >= 0),
    "refundNoRestockQty" integer NOT NULL DEFAULT 0 CHECK ("refundNoRestockQty" >= 0),
    "ineligibleQty" integer NOT NULL DEFAULT 0 CHECK ("ineligibleQty" >= 0),
    "missingQty" integer NOT NULL DEFAULT 0 CHECK ("missingQty" >= 0),
    note text,
    "staffID" bigint NOT NULL REFERENCES clinic."clinicStaff"("staffID"),
    "createdAt" timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY ("orderID", "productID") REFERENCES billing."shopReturnItems"("orderID", "productID"),
    CHECK ("restockQty" = 0 OR "batchID" IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS "idxShopReturnLotOrder"
    ON billing."shopReturnLotInspections" ("orderID", "productID");

-- 4. Giao dịch hoàn tiền chuyển khoản riêng cho yêu cầu trả hàng (mã tham chiếu TR VM<orderID>)
CREATE TABLE IF NOT EXISTS billing."shopReturnRefunds" (
    "orderID" bigint PRIMARY KEY REFERENCES billing."shopReturnRequests"("orderID"),
    bank text NOT NULL,
    account text NOT NULL,
    holder text NOT NULL,
    amount numeric(16, 2) NOT NULL CHECK (amount > 0),
    ref text UNIQUE NOT NULL,
    "outTxId" bigint UNIQUE,
    "bankReference" text UNIQUE,
    "observedAt" timestamptz,
    "createdAt" timestamptz NOT NULL DEFAULT now(),
    "updatedAt" timestamptz NOT NULL DEFAULT now()
);

-- 5. Lịch sử xử lý yêu cầu trả hàng
CREATE TABLE IF NOT EXISTS billing."shopReturnEvents" (
    "eventID" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "orderID" bigint NOT NULL REFERENCES billing."shopReturnRequests"("orderID"),
    status text NOT NULL,
    note text,
    "actorUserID" bigint REFERENCES auth.users("userID"),
    "createdAt" timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS "idxShopReturnEventsOrder"
    ON billing."shopReturnEvents" ("orderID", "eventID");

-- Bảo toàn dữ liệu SHOP17.1 đã tồn tại: đồng bộ actualRefundMethod và ghi sự kiện khởi tạo nếu chưa có
UPDATE billing."shopReturnRequests"
SET "actualRefundMethod" = "refundMethod"
WHERE "actualRefundMethod" IS NULL;

INSERT INTO billing."shopReturnEvents" ("orderID", status, note, "actorUserID", "createdAt")
SELECT r."orderID", r.status,
       CASE
           WHEN r.status = 'APPROVED' THEN 'Đã duyệt yêu cầu trả hàng (SHOP17.1)'
           WHEN r.status = 'REJECTED' THEN 'Đã từ chối yêu cầu trả hàng (SHOP17.1)'
           ELSE 'Chủ nuôi gửi yêu cầu trả hàng'
       END,
       r."resolvedBy",
       COALESCE(r."resolvedAt", r."createdAt")
FROM billing."shopReturnRequests" r
WHERE NOT EXISTS (
    SELECT 1 FROM billing."shopReturnEvents" e WHERE e."orderID" = r."orderID"
);

COMMIT;
