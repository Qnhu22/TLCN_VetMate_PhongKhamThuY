BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
CREATE TABLE IF NOT EXISTS billing."shopReturnRequests" (
 "orderID" bigint PRIMARY KEY REFERENCES billing.orders("orderID"),
 status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','APPROVED','REJECTED')),
 reason text NOT NULL, description text NOT NULL, method text NOT NULL CHECK(method IN ('CLINIC','SHIP')),
 "refundMethod" text NOT NULL CHECK("refundMethod" IN ('CASH','BANK')),
 address jsonb, bank text, account text, holder text,
 "createdAt" timestamptz NOT NULL DEFAULT now(), "resolvedAt" timestamptz, "resolvedBy" bigint REFERENCES auth.users("userID"),
 response text, cause text, "shippingFee" numeric(14,2) NOT NULL DEFAULT 0 CHECK("shippingFee">=0),
 "feePayer" text, "feeConsent" boolean NOT NULL DEFAULT false, "estimatedRefund" numeric(14,2), "returnDeadline" timestamptz,
 CHECK(method<>'SHIP' OR (address IS NOT NULL AND "refundMethod"='BANK')),
 CHECK("refundMethod"<>'BANK' OR (bank IS NOT NULL AND account IS NOT NULL AND holder IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS billing."shopReturnItems" (
 "orderID" bigint REFERENCES billing."shopReturnRequests"("orderID"), "productID" bigint,
 quantity integer NOT NULL CHECK(quantity>0), "approvedQuantity" integer CHECK("approvedQuantity" BETWEEN 0 AND quantity),
 "unitPrice" numeric(14,2) NOT NULL CHECK("unitPrice">=0), PRIMARY KEY("orderID","productID"),
 FOREIGN KEY("orderID","productID") REFERENCES billing."orderItems"("orderID","productID")
);
CREATE TABLE IF NOT EXISTS billing."shopReturnEvidence" (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, "orderID" bigint NOT NULL REFERENCES billing."shopReturnRequests"("orderID"), mime text NOT NULL, content bytea NOT NULL CHECK(octet_length(content)<=5242880)
);
COMMIT;
