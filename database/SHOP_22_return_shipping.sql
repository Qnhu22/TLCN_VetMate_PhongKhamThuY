BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing."shopReturnRequests" ADD COLUMN IF NOT EXISTS "returnShippingStatus" text, ADD COLUMN IF NOT EXISTS "returnTrackingCode" text;
CREATE UNIQUE INDEX IF NOT EXISTS "uqReturnTrackingCode" ON billing."shopReturnRequests" ("returnTrackingCode") WHERE "returnTrackingCode" IS NOT NULL;
COMMIT;
