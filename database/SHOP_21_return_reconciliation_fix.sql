BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093, 2);

-- FIX 03: Lưu ghi chú/bằng chứng xác minh giao thiếu rõ ràng trên yêu cầu trả hàng
ALTER TABLE billing."shopReturnRequests"
    ADD COLUMN IF NOT EXISTS "shortageNote" text;

-- FIX 07: Lưu nguyên nhân riêng của phần hàng giao đúng khi dòng SP vừa có giao đúng vừa có giao nhầm
ALTER TABLE billing."shopReturnItems"
    ADD COLUMN IF NOT EXISTS "correctCause" text;

-- FIX 02, FIX 04, FIX 08, FIX 09: Mở rộng bảng đối soát tồn kho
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
