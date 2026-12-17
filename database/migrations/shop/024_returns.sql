-- Chạy sau: 023_fulfillment_payments.sql.

BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
CREATE TABLE IF NOT EXISTS billing."shopReturnRequests" (
 "orderID" bigint PRIMARY KEY REFERENCES billing.orders("orderID"),
 status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','APPROVED','REJECTED')),
 reason text NOT NULL, description text NOT NULL, method text NOT NULL CHECK(method IN ('CLINIC','SHIP')),
 "refundMethod" text NOT NULL CHECK("refundMethod" IN ('CASH','BANK')),
 address jsonb, bank text, account text, holder text,
 "createdAt" timestamptz NOT NULL DEFAULT now(), "resolvedAt" timestamptz, "resolvedBy" bigint REFERENCES auth.users("userID"),
 response text, cause text, "shippingFee" numeric(14,2) NOT NULL DEFAULT 0 CHECK("shippingFee">=0),
 "feePayer" text, "feeConsent" boolean NOT NULL DEFAULT false, "estimatedRefund" numeric(14,2), "returnDeadline" timestamptz,
 CHECK(method<>'SHIP' OR (address IS NOT NULL AND "refundMethod"='BANK')),
 CHECK("refundMethod"<>'BANK' OR (bank IS NOT NULL AND account IS NOT NULL AND holder IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS billing."shopReturnItems" (
 "orderID" bigint REFERENCES billing."shopReturnRequests"("orderID"), "productID" bigint,
 quantity integer NOT NULL CHECK(quantity>0), "approvedQuantity" integer CHECK("approvedQuantity" BETWEEN 0 AND quantity),
 "unitPrice" numeric(14,2) NOT NULL CHECK("unitPrice">=0), PRIMARY KEY("orderID","productID"),
 FOREIGN KEY("orderID","productID") REFERENCES billing."orderItems"("orderID","productID")
);
CREATE TABLE IF NOT EXISTS billing."shopReturnEvidence" (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, "orderID" bigint NOT NULL REFERENCES billing."shopReturnRequests"("orderID"), mime text NOT NULL, content bytea NOT NULL CHECK(octet_length(content)<=5242880)
);
COMMIT;

BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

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

ALTER TABLE billing."shopReturnItems"
    ADD COLUMN IF NOT EXISTS "restockRefundQty" integer NOT NULL DEFAULT 0 CHECK ("restockRefundQty" >= 0),
    ADD COLUMN IF NOT EXISTS "refundNoRestockQty" integer NOT NULL DEFAULT 0 CHECK ("refundNoRestockQty" >= 0),
    ADD COLUMN IF NOT EXISTS "ineligibleQty" integer NOT NULL DEFAULT 0 CHECK ("ineligibleQty" >= 0),
    ADD COLUMN IF NOT EXISTS "missingQty" integer NOT NULL DEFAULT 0 CHECK ("missingQty" >= 0),
    ADD COLUMN IF NOT EXISTS "actualCause" text,
    ADD COLUMN IF NOT EXISTS "itemNote" text;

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

BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

ALTER TABLE billing."shopReturnRequests"
    ADD COLUMN IF NOT EXISTS "inventoryReconciled" boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS "reconciliationStatus" varchar(30) NOT NULL DEFAULT 'NONE',
    ADD COLUMN IF NOT EXISTS "shortageVerified" boolean NOT NULL DEFAULT false;

ALTER TABLE billing."shopReturnRequests"
    DROP CONSTRAINT IF EXISTS "ckShopReturnReconStatus",
    ADD CONSTRAINT "ckShopReturnReconStatus"
    CHECK ("reconciliationStatus" IN ('NONE', 'DONE', 'PENDING_REVIEW'));

ALTER TABLE billing."shopReturnItems"
    ADD COLUMN IF NOT EXISTS "receivedQuantity" integer,
    ADD COLUMN IF NOT EXISTS "clinicShortageQty" integer NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS "wrongTotalQty" integer NOT NULL DEFAULT 0;

ALTER TABLE billing."shopReturnItems"
    DROP CONSTRAINT IF EXISTS "ckShopReturnReceivedQty",
    ADD CONSTRAINT "ckShopReturnReceivedQty"
    CHECK ("receivedQuantity" IS NULL OR ("receivedQuantity" >= 0 AND "receivedQuantity" <= COALESCE("approvedQuantity", quantity))),
    DROP CONSTRAINT IF EXISTS "ckShopReturnShortageQty",
    ADD CONSTRAINT "ckShopReturnShortageQty"
    CHECK ("clinicShortageQty" >= 0),
    DROP CONSTRAINT IF EXISTS "ckShopReturnWrongQty",
    ADD CONSTRAINT "ckShopReturnWrongQty"
    CHECK ("wrongTotalQty" >= 0);

CREATE TABLE IF NOT EXISTS billing."shopReturnReconciliations" (
    "reconciliationID" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "orderID" bigint NOT NULL REFERENCES billing."shopReturnRequests"("orderID"),
    "orderedProductID" bigint NOT NULL,
    "actualProductID" bigint REFERENCES inventory.products("productID"),
    "originalBatchID" bigint REFERENCES inventory."productBatches"("batchID"),
    "actualBatchID" bigint REFERENCES inventory."productBatches"("batchID"),
    quantity integer NOT NULL CHECK (quantity > 0),
    "goodQty" integer NOT NULL DEFAULT 0 CHECK ("goodQty" >= 0),
    "damagedQty" integer NOT NULL DEFAULT 0 CHECK ("damagedQty" >= 0),
    "refundQty" integer NOT NULL DEFAULT 0 CHECK ("refundQty" >= 0),
    "adjustmentType" varchar(30) NOT NULL
        CHECK ("adjustmentType" IN ('WRONG_PRODUCT', 'WRONG_LOT', 'CLINIC_SHORTAGE')),
    "reconciliationState" varchar(30) NOT NULL DEFAULT 'APPLIED'
        CHECK ("reconciliationState" IN ('APPLIED', 'PENDING_REVIEW')),
    "originalTxID" bigint REFERENCES inventory."inventoryTransactions"("transactionID"),
    "priorAdjustedQty" integer NOT NULL DEFAULT 0 CHECK ("priorAdjustedQty" >= 0),
    "restoreAppliedQty" integer NOT NULL DEFAULT 0 CHECK ("restoreAppliedQty" >= 0),
    "deductAppliedQty" integer NOT NULL DEFAULT 0 CHECK ("deductAppliedQty" >= 0),
    "operationKey" varchar(120),
    note text,
    "verifiedByStaffID" bigint NOT NULL REFERENCES clinic."clinicStaff"("staffID"),
    "createdAt" timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY ("orderID", "orderedProductID") REFERENCES billing."shopReturnItems"("orderID", "productID"),
    CHECK ("goodQty" + "damagedQty" = quantity OR "adjustmentType" = 'CLINIC_SHORTAGE'),
    CHECK ("refundQty" >= 0 AND "refundQty" <= quantity)
);

CREATE INDEX IF NOT EXISTS "idxShopReturnReconOrder"
    ON billing."shopReturnReconciliations" ("orderID", "orderedProductID");

CREATE UNIQUE INDEX IF NOT EXISTS "uqShopReturnReconOpKey"
    ON billing."shopReturnReconciliations" ("operationKey")
    WHERE "operationKey" IS NOT NULL;

COMMIT;

BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

ALTER TABLE billing."shopReturnRequests"
    ADD COLUMN IF NOT EXISTS "shortageNote" text;

ALTER TABLE billing."shopReturnItems"
    ADD COLUMN IF NOT EXISTS "correctCause" text;

ALTER TABLE billing."shopReturnReconciliations"
    ADD COLUMN IF NOT EXISTS "priorTxID" bigint REFERENCES inventory."inventoryTransactions"("transactionID"),
    ADD COLUMN IF NOT EXISTS "priorActualTxID" bigint REFERENCES inventory."inventoryTransactions"("transactionID"),
    ADD COLUMN IF NOT EXISTS "priorDeductedQty" integer NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS "restockAppliedQty" integer NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS "resolvedByStaffID" bigint REFERENCES clinic."clinicStaff"("staffID"),
    ADD COLUMN IF NOT EXISTS "resolvedAt" timestamptz,
    ADD COLUMN IF NOT EXISTS "resolutionNote" text;

ALTER TABLE billing."shopReturnReconciliations"
    DROP CONSTRAINT IF EXISTS "ckShopReconPriorDeducted",
    ADD CONSTRAINT "ckShopReconPriorDeducted" CHECK ("priorDeductedQty" >= 0),
    DROP CONSTRAINT IF EXISTS "ckShopReconRestockApplied",
    ADD CONSTRAINT "ckShopReconRestockApplied" CHECK ("restockAppliedQty" >= 0);

COMMIT;

BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing."shopReturnRequests" ADD COLUMN IF NOT EXISTS "returnShippingStatus" text, ADD COLUMN IF NOT EXISTS "returnTrackingCode" text;
CREATE UNIQUE INDEX IF NOT EXISTS "uqReturnTrackingCode" ON billing."shopReturnRequests" ("returnTrackingCode") WHERE "returnTrackingCode" IS NOT NULL;
COMMIT;

BEGIN;
SELECT pg_advisory_xact_lock(22093, 2);
ALTER TABLE billing."shopReturnRequests"
 ADD COLUMN IF NOT EXISTS "originalShippingRefund" numeric(14,2) NOT NULL DEFAULT 0 CHECK ("originalShippingRefund" >= 0),
 ADD COLUMN IF NOT EXISTS "finalFeePayer" text CHECK ("finalFeePayer" IN ('OWNER','CLINIC'));
COMMIT;

BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing."shopReturnRequests" ADD COLUMN IF NOT EXISTS "returnPickupFailures" integer NOT NULL DEFAULT 0, ADD COLUMN IF NOT EXISTS "returnShippingAttempt" integer NOT NULL DEFAULT 0, ADD COLUMN IF NOT EXISTS "returnShippingHistory" jsonb NOT NULL DEFAULT '[]'::jsonb;
COMMIT;

BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE inventory.products ADD COLUMN IF NOT EXISTS "weightGram" integer CHECK ("weightGram">0), ADD COLUMN IF NOT EXISTS "lengthCm" integer CHECK ("lengthCm">0), ADD COLUMN IF NOT EXISTS "widthCm" integer CHECK ("widthCm">0), ADD COLUMN IF NOT EXISTS "heightCm" integer CHECK ("heightCm">0);
ALTER TABLE billing."orderItems" ADD COLUMN IF NOT EXISTS "shippingSpec" jsonb;
ALTER TABLE billing.orders ADD COLUMN IF NOT EXISTS "shippingParcel" jsonb, ADD COLUMN IF NOT EXISTS "actualShippingParcel" jsonb;
ALTER TABLE billing."shopReturnRequests" ADD COLUMN IF NOT EXISTS "returnParcel" jsonb;
COMMIT;
