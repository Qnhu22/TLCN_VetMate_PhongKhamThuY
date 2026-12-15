BEGIN;
ALTER TABLE billing."shippingEvents" ADD COLUMN IF NOT EXISTS "trackingCode" varchar(100);
UPDATE billing."shippingEvents" e SET "trackingCode"=o."ghnOrderCode" FROM billing.orders o WHERE e."orderID"=o."orderID" AND e."trackingCode" IS NULL AND o."ghnOrderCode" IS NOT NULL;
COMMIT;
