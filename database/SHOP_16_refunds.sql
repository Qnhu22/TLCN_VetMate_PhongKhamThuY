BEGIN;
CREATE TABLE IF NOT EXISTS billing."orderRefunds" (
 "orderID" bigint PRIMARY KEY REFERENCES billing.orders("orderID"),
 bank text NOT NULL, account text NOT NULL, holder text NOT NULL,
 amount numeric(16,2) NOT NULL CHECK(amount>0), ref text UNIQUE NOT NULL,
 "outTxId" bigint UNIQUE, "bankReference" text UNIQUE, "observedAt" timestamptz,
 "createdAt" timestamptz NOT NULL DEFAULT now()
);
COMMIT;
