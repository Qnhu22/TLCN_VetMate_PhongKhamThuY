BEGIN;
CREATE TABLE IF NOT EXISTS billing."invoiceOrders" (
 "invoiceID" bigint NOT NULL REFERENCES billing.invoices("invoiceID"),
 "orderID" bigint PRIMARY KEY REFERENCES billing.orders("orderID"),
 "expectedAmount" numeric(16,2) NOT NULL CHECK ("expectedAmount">=0),
 "alreadyPaid" numeric(16,2) NOT NULL CHECK ("alreadyPaid">=0 AND "alreadyPaid"<="expectedAmount")
);
COMMIT;
