BEGIN;
CREATE TABLE IF NOT EXISTS billing."cancelledInvoiceRefs" (
 "paymentRef" varchar(64) PRIMARY KEY,
 "invoiceID" bigint NOT NULL REFERENCES billing.invoices("invoiceID")
);
COMMIT;
