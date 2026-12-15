BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

-- 1. Mở rộng billing."shopReturnRequests" cho đối soát tồn kho & xác minh giao thiếu
ALTER TABLE billing."shopReturnRequests"
    ADD COLUMN IF NOT EXISTS "inventoryReconciled" boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS "reconciliationStatus" varchar(30) NOT NULL DEFAULT 'NONE',
    ADD COLUMN IF NOT EXISTS "shortageVerified" boolean NOT NULL DEFAULT false;

ALTER TABLE billing."shopReturnRequests"
    DROP CONSTRAINT IF EXISTS "ckShopReturnReconStatus",
    ADD CONSTRAINT "ckShopReturnReconStatus"
    CHECK ("reconciliationStatus" IN ('NONE', 'DONE', 'PENDING_REVIEW'));

-- 2. Mở rộng billing."shopReturnItems": số lượng thực nhận, giao thiếu, giao nhầm
-- Lưu ý: "receivedQuantity" giữ NULL cho các bản ghi cũ để không suy đoán backfill.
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

-- 3. Bảng đối soát & điều chỉnh tồn kho cho giao nhầm sản phẩm, sai lô và phòng khám giao thiếu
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
