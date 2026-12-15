BEGIN;
ALTER TABLE billing.invoices ADD COLUMN IF NOT EXISTS "customerName" varchar(150), ADD COLUMN IF NOT EXISTS "customerPhone" varchar(20), ADD COLUMN IF NOT EXISTS "customerEmail" varchar(255), ADD COLUMN IF NOT EXISTS "customerAddress" text;
UPDATE billing.invoices i SET "customerName"=u."fullName", "customerPhone"=u.phone, "customerEmail"=u.email, "customerAddress"=o.address FROM medical."ownerProfiles" o JOIN auth.users u ON u."userID"=o."userID" WHERE i."ownerID"=o."ownerID" AND i."customerName" IS NULL;
CREATE TABLE IF NOT EXISTS billing."posTransfers" ("invoiceID" bigint PRIMARY KEY REFERENCES billing.invoices("invoiceID"), "paymentRef" varchar(64) UNIQUE NOT NULL, "expectedAmount" numeric(16,2) NOT NULL, status varchar(20) NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','PAID','REVIEW','CANCELLED')));
CREATE TABLE IF NOT EXISTS billing."posTransferEvents" ("sepayTxId" bigint PRIMARY KEY, "invoiceID" bigint NOT NULL REFERENCES billing.invoices("invoiceID"), amount numeric(16,2) NOT NULL, "rawPayload" jsonb NOT NULL, "receivedAt" timestamptz NOT NULL DEFAULT now());
COMMIT;
