BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

-- 1. Mở rộng paymentMethod trên billing.orders để hỗ trợ thanh toán online SEPAY cho đơn giao hàng.
DO $$
DECLARE
    c record;
BEGIN
    FOR c IN
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = 'billing.orders'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%paymentMethod%'
    LOOP
        EXECUTE format('ALTER TABLE billing.orders DROP CONSTRAINT %I', c.conname);
    END LOOP;
END $$;

ALTER TABLE billing.orders
    ADD CONSTRAINT "ckShopPaymentMethod"
    CHECK ("paymentMethod" IN ('COD', 'AT_CLINIC', 'SEPAY'));

-- 2. Thêm hạn thanh toán 15 phút, thông tin vận đơn GHN Sandbox và theo dõi hoàn tiền thủ công.
ALTER TABLE billing.orders
    ADD COLUMN IF NOT EXISTS "paymentExpiresAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "ghnOrderCode" varchar(100),
    ADD COLUMN IF NOT EXISTS "ghnStatus" varchar(50),
    ADD COLUMN IF NOT EXISTS "ghnFee" numeric(14, 2) CHECK ("ghnFee" >= 0),
    ADD COLUMN IF NOT EXISTS "expectedDeliveryTime" timestamptz,
    ADD COLUMN IF NOT EXISTS "ghnRawPayload" jsonb,
    ADD COLUMN IF NOT EXISTS "refundStatus" varchar(30) NOT NULL DEFAULT 'NONE'
        CHECK ("refundStatus" IN ('NONE', 'NEED_REFUND', 'REFUNDED')),
    ADD COLUMN IF NOT EXISTS "refundNote" text,
    ADD COLUMN IF NOT EXISTS "refundedAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "refundedBy" bigint REFERENCES clinic."clinicStaff"("staffID");

CREATE INDEX IF NOT EXISTS "idxShopOrdersSepayExpiry"
    ON billing.orders ("paymentExpiresAt")
    WHERE "paymentMethod" = 'SEPAY' AND "paidAt" IS NULL AND status = 'PENDING';

CREATE INDEX IF NOT EXISTS "idxShopOrdersGhnCode"
    ON billing.orders ("ghnOrderCode")
    WHERE "ghnOrderCode" IS NOT NULL;

-- 3. Thêm mã địa giới hành chính GHN cho sổ địa chỉ khách hàng để tính phí ship & tạo vận đơn thật.
ALTER TABLE billing."ownerAddresses"
    ADD COLUMN IF NOT EXISTS "ghnProvinceId" integer,
    ADD COLUMN IF NOT EXISTS "ghnDistrictId" integer,
    ADD COLUMN IF NOT EXISTS "ghnWardCode" varchar(30),
    ADD COLUMN IF NOT EXISTS "ghnDistrictName" varchar(100);

CREATE UNIQUE INDEX IF NOT EXISTS "uqShopOrdersGhnCode" ON billing.orders ("ghnOrderCode") WHERE "ghnOrderCode" IS NOT NULL;
CREATE TABLE IF NOT EXISTS billing."sepayPaymentExceptions" (
    "sepayTxId" bigint PRIMARY KEY,
    "orderID" bigint NOT NULL REFERENCES billing.orders("orderID"),
    amount numeric(16,2) NOT NULL CHECK (amount > 0),
    reason text NOT NULL,
    "rawPayload" jsonb NOT NULL,
    "createdAt" timestamptz NOT NULL DEFAULT now()
);
COMMIT;
