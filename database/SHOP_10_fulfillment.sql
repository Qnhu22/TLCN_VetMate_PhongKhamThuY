BEGIN;
SET LOCAL lock_timeout='10s';
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing.orders DROP CONSTRAINT "ckShopWorkflowStatus", ADD CONSTRAINT "ckShopWorkflowStatus" CHECK(status IN ('PENDING','CONFIRMED','READY_PICKUP','READY_SHIP','SHIPPING','DELIVERY_FAILED','COMPLETED','CANCELLED'));
ALTER TABLE billing.orders ADD COLUMN "handedAt" timestamptz, ADD COLUMN "handedBy" bigint REFERENCES clinic."clinicStaff"("staffID"), ADD COLUMN "carrier" text, ADD COLUMN "trackingCode" text, ADD COLUMN "deliveryFailure" text, ADD COLUMN "paidAt" timestamptz, ADD COLUMN "paidBy" bigint REFERENCES clinic."clinicStaff"("staffID"), ADD COLUMN "paidAmount" numeric(16,2), ADD COLUMN "paidVia" text CHECK ("paidVia" IN ('CASH','TRANSFER','COD')),
ADD CONSTRAINT "ckShopPaidFields" CHECK (("paidAt" IS NULL AND "paidBy" IS NULL AND "paidAmount" IS NULL AND "paidVia" IS NULL) OR ("paidAt" IS NOT NULL AND "paidBy" IS NOT NULL AND "paidAmount" IS NOT NULL AND "paidAmount">=0 AND "paidVia" IS NOT NULL));
CREATE OR REPLACE FUNCTION billing.guard_order_reservation() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE b inventory."productBatches"%ROWTYPE; book numeric; held numeric; wanted integer; allocated numeric;
BEGIN
 IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'Không xóa lịch sử giữ hàng.'; END IF;
 IF TG_OP = 'UPDATE' THEN
  PERFORM pg_advisory_xact_lock(22093,2);
  IF OLD.status='RESERVED' AND NEW.status='CONSUMED' AND
     (to_jsonb(NEW)-'status'-'consumedAt') IS NOT DISTINCT FROM (to_jsonb(OLD)-'status'-'consumedAt') AND
     EXISTS (SELECT 1 FROM billing.orders WHERE "orderID"=OLD."orderID" AND status IN ('READY_PICKUP','READY_SHIP')) THEN
    NEW."consumedAt":=now(); RETURN NEW;
  END IF;
  IF OLD.status <> 'RESERVED'  OR NEW.status <> 'RELEASED' OR
     (to_jsonb(NEW) - 'status' - 'releasedAt') IS DISTINCT FROM (to_jsonb(OLD) - 'status' - 'releasedAt') OR
     NOT EXISTS (SELECT 1 FROM billing.orders WHERE "orderID"=OLD."orderID" AND status='CANCELLED') THEN
    RAISE EXCEPTION 'Chuyển trạng thái giữ hàng không hợp lệ.';
  END IF;
  NEW."releasedAt" := now(); RETURN NEW;
 END IF;
 PERFORM pg_advisory_xact_lock(22093,2);
 PERFORM 1 FROM inventory.products WHERE "productID"=NEW."productID" FOR UPDATE;
 UPDATE inventory."productBatches" SET status=status WHERE "batchID"=NEW."batchID";
 SELECT * INTO b FROM inventory."productBatches" WHERE "batchID"=NEW."batchID";
 IF b."productID" IS DISTINCT FROM NEW."productID" OR b.status IS DISTINCT FROM 'ACTIVE' OR b."expiryDate" < (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date OR NEW.status <> 'RESERVED' THEN RAISE EXCEPTION 'Lô giữ hàng không hợp lệ.'; END IF;
 SELECT quantity INTO wanted FROM billing."orderItems" WHERE "orderID"=NEW."orderID" AND "productID"=NEW."productID" FOR UPDATE;
 SELECT coalesce(sum(quantity),0) INTO allocated FROM billing."orderStockReservations" WHERE "orderID"=NEW."orderID" AND "productID"=NEW."productID";
 SELECT coalesce(sum(quantity),0) INTO held FROM billing."orderStockReservations" WHERE "batchID"=NEW."batchID" AND status='RESERVED';
 SELECT coalesce(sum("quantityChange"),0) INTO book FROM inventory."inventoryTransactions" WHERE "batchID"=NEW."batchID";
 IF wanted IS NULL OR allocated+NEW.quantity>wanted OR held+NEW.quantity>book THEN RAISE EXCEPTION 'Giữ vượt số lượng đơn hoặc tồn kho.'; END IF;
 RETURN NEW;
END $$;

-- At commit every consumed reservation must have its matching immutable stock movement.
CREATE FUNCTION billing.check_consumed_sale() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.status='CONSUMED' AND NOT EXISTS (SELECT 1 FROM inventory."inventoryTransactions" t WHERE t."batchID"=NEW."batchID" AND t."referenceType"='SHOP_ORDER' AND t."referenceID"=NEW."orderID" AND t."transactionType"='SALE' AND t."operationKey"='SHOP-SALE-'||NEW."orderID" AND t."quantityChange"=-NEW.quantity) THEN
 RAISE EXCEPTION 'Thiếu giao dịch xuất kho tương ứng.';
 END IF; RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER check_consumed_sale AFTER UPDATE ON billing."orderStockReservations" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION billing.check_consumed_sale();
COMMIT;
