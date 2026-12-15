BEGIN;
SELECT pg_advisory_xact_lock(22093, 2);
ALTER TABLE billing."shopReturnRequests"
 ADD COLUMN IF NOT EXISTS "originalShippingRefund" numeric(14,2) NOT NULL DEFAULT 0 CHECK ("originalShippingRefund" >= 0),
 ADD COLUMN IF NOT EXISTS "finalFeePayer" text CHECK ("finalFeePayer" IN ('OWNER','CLINIC'));
COMMIT;
