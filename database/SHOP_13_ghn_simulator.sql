BEGIN;
ALTER TABLE billing.orders ADD COLUMN IF NOT EXISTS "shippingSource" varchar(20) CHECK ("shippingSource" IN ('GHN_SANDBOX','GHN_DEMO','MANUAL'));
UPDATE billing.orders SET "shippingSource"=CASE WHEN "ghnOrderCode" IS NOT NULL THEN 'GHN_SANDBOX' ELSE 'MANUAL' END WHERE "shippingSource" IS NULL AND "trackingCode" IS NOT NULL;
CREATE TABLE IF NOT EXISTS billing."shippingEvents" (
 "eventID" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 "orderID" bigint NOT NULL REFERENCES billing.orders("orderID"),
 source varchar(20) NOT NULL, status varchar(50) NOT NULL,
 "createdAt" timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS "idxShippingEventsOrder" ON billing."shippingEvents" ("orderID", "eventID");
COMMIT;
