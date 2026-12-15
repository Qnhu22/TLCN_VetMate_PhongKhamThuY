BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing."shopReturnRequests" ADD COLUMN IF NOT EXISTS "returnPickupFailures" integer NOT NULL DEFAULT 0, ADD COLUMN IF NOT EXISTS "returnShippingAttempt" integer NOT NULL DEFAULT 0, ADD COLUMN IF NOT EXISTS "returnShippingHistory" jsonb NOT NULL DEFAULT '[]'::jsonb;
COMMIT;
