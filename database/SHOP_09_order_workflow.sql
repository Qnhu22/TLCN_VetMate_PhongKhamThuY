BEGIN;
SET LOCAL lock_timeout='10s';
SELECT pg_advisory_xact_lock(22093,2);
DO $$ DECLARE c record; BEGIN
 FOR c IN SELECT conname FROM pg_constraint WHERE conrelid='billing.orders'::regclass AND contype='c' AND pg_get_constraintdef(oid) LIKE '%PENDING%' AND pg_get_constraintdef(oid) LIKE '%COMPLETED%' LOOP
 EXECUTE format('ALTER TABLE billing.orders DROP CONSTRAINT %I',c.conname);
 END LOOP;
END $$;
ALTER TABLE billing.orders ADD CONSTRAINT "ckShopWorkflowStatus" CHECK(status IN ('PENDING','CONFIRMED','READY_PICKUP','READY_SHIP','SHIPPING','COMPLETED','CANCELLED'));
ALTER TABLE billing.orders ADD CONSTRAINT "ckShopReadyMethod" CHECK ((status NOT IN ('READY_PICKUP','READY_SHIP','SHIPPING')) OR (status='READY_PICKUP' AND "deliveryMethod" IS NOT DISTINCT FROM 'PICKUP') OR (status IN ('READY_SHIP','SHIPPING') AND "deliveryMethod" IS NOT DISTINCT FROM 'DELIVERY'));
CREATE TABLE billing."orderCancelRequests" (
 "requestID" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 "orderID" bigint NOT NULL REFERENCES billing.orders("orderID"), reason text NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500),
 status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','APPROVED','REJECTED')),
 "createdAt" timestamptz NOT NULL DEFAULT now(), "resolvedAt" timestamptz, "resolvedBy" bigint REFERENCES auth.users("userID"), response text,
 CHECK ((status='PENDING' AND "resolvedAt" IS NULL AND "resolvedBy" IS NULL) OR (status<>'PENDING' AND "resolvedAt" IS NOT NULL AND "resolvedBy" IS NOT NULL))
);
CREATE UNIQUE INDEX "uqShopPendingCancel" ON billing."orderCancelRequests"("orderID") WHERE status='PENDING';
COMMIT;
