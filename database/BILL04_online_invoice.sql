BEGIN;
ALTER TABLE billing.invoices DROP CONSTRAINT IF EXISTS bill_invoice_type;
ALTER TABLE billing.invoices ADD CONSTRAINT bill_invoice_type CHECK (("invoiceType"='CLINIC' AND "visitID" IS NOT NULL AND "ownerID" IS NOT NULL) OR ("invoiceType"='POS' AND "visitID" IS NULL) OR ("invoiceType"='ONLINE' AND "visitID" IS NULL AND "ownerID" IS NOT NULL));
COMMIT;
