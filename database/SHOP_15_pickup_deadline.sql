BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing.orders ADD COLUMN IF NOT EXISTS "pickupExpiresAt" timestamptz, ADD COLUMN IF NOT EXISTS "pickupReminderAt" timestamptz, ADD COLUMN IF NOT EXISTS "pickupPaidAlertAt" timestamptz;
CREATE TABLE IF NOT EXISTS billing."pickupExtensions" (
 "orderID" bigint PRIMARY KEY REFERENCES billing.orders("orderID"),
 reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500),
 status text NOT NULL CHECK(status IN ('PENDING','APPROVED','REJECTED','EXPIRED')),
 "createdAt" timestamptz NOT NULL DEFAULT now(), "resolvedAt" timestamptz,
 "resolvedBy" bigint REFERENCES auth.users("userID"), response text
);
-- Existing ready orders receive a fresh window; historical orders are untouched.
UPDATE billing.orders SET "pickupExpiresAt"=now()+interval '72 hours' WHERE status='READY_PICKUP' AND "deliveryMethod"='PICKUP' AND "pickupExpiresAt" IS NULL;
CREATE INDEX IF NOT EXISTS ix_pickup_deadline ON billing.orders("pickupExpiresAt") WHERE status='READY_PICKUP';
COMMIT;
