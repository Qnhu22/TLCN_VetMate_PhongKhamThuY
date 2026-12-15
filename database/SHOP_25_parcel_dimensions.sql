-- SHOP24 feature; migration 25 because SHOP_24 already exists.
BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE inventory.products ADD COLUMN IF NOT EXISTS "weightGram" integer CHECK ("weightGram">0), ADD COLUMN IF NOT EXISTS "lengthCm" integer CHECK ("lengthCm">0), ADD COLUMN IF NOT EXISTS "widthCm" integer CHECK ("widthCm">0), ADD COLUMN IF NOT EXISTS "heightCm" integer CHECK ("heightCm">0);
ALTER TABLE billing."orderItems" ADD COLUMN IF NOT EXISTS "shippingSpec" jsonb;
ALTER TABLE billing.orders ADD COLUMN IF NOT EXISTS "shippingParcel" jsonb, ADD COLUMN IF NOT EXISTS "actualShippingParcel" jsonb;
ALTER TABLE billing."shopReturnRequests" ADD COLUMN IF NOT EXISTS "returnParcel" jsonb;
COMMIT;
