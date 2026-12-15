BEGIN;
SET LOCAL lock_timeout = '10s';
SELECT pg_advisory_xact_lock(22093,2);
ALTER TABLE billing.orders ADD COLUMN "requestKey" uuid UNIQUE, ADD COLUMN "deliveryMethod" text CHECK ("deliveryMethod" IN ('PICKUP','DELIVERY')), ADD COLUMN "paymentMethod" text CHECK ("paymentMethod" IN ('COD','AT_CLINIC')), ADD COLUMN "shippingFee" numeric(14,2) CHECK ("shippingFee">=0), ADD COLUMN "addressSnapshot" jsonb;
CREATE TABLE billing."orderStockReservations" (
 "reservationID" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 "orderID" bigint NOT NULL, "productID" bigint NOT NULL,
 "batchID" bigint NOT NULL REFERENCES inventory."productBatches"("batchID"),
 quantity integer NOT NULL CHECK(quantity>0), status text NOT NULL DEFAULT 'RESERVED' CHECK(status IN ('RESERVED','RELEASED','CONSUMED')),
 "createdAt" timestamptz NOT NULL DEFAULT now(),
 "releasedAt" timestamptz, "consumedAt" timestamptz,
 FOREIGN KEY ("orderID","productID") REFERENCES billing."orderItems"("orderID","productID"), UNIQUE("orderID","productID","batchID")
);
CREATE INDEX ON billing."orderStockReservations"("batchID") WHERE status='RESERVED';
CREATE FUNCTION billing.guard_reserved_stock() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE held numeric; book numeric;
BEGIN
 PERFORM pg_advisory_xact_lock(22093,2);
 SELECT coalesce(sum(quantity),0) INTO held FROM billing."orderStockReservations" WHERE "batchID"=NEW."batchID" AND status='RESERVED';
 IF held=0 THEN RETURN NEW; END IF;
 SELECT coalesce(sum("quantityChange"),0) INTO book FROM inventory."inventoryTransactions" WHERE "batchID"=NEW."batchID";
 IF book+NEW."quantityChange"<held THEN RAISE EXCEPTION 'Không thể xuất/điều chỉnh vào tồn đang giữ cho đơn hàng.'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_reserved_stock BEFORE INSERT ON inventory."inventoryTransactions" FOR EACH ROW EXECUTE FUNCTION billing.guard_reserved_stock();
CREATE FUNCTION billing.guard_reserved_batch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status<>'ACTIVE' THEN
 PERFORM pg_advisory_xact_lock(22093,2);
 IF EXISTS(SELECT 1 FROM billing."orderStockReservations" WHERE "batchID"=OLD."batchID" AND status='RESERVED') THEN RAISE EXCEPTION 'Lô đang giữ cho đơn hàng.'; END IF;
 END IF; RETURN NEW;
END $$;
CREATE TRIGGER guard_reserved_batch BEFORE UPDATE ON inventory."productBatches" FOR EACH ROW EXECUTE FUNCTION billing.guard_reserved_batch();
CREATE FUNCTION billing.guard_order_reservation() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE b inventory."productBatches"%ROWTYPE; book numeric; held numeric; wanted integer; allocated numeric;
BEGIN
 IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'Không xóa lịch sử giữ hàng.'; END IF;
 IF TG_OP = 'UPDATE' THEN
  PERFORM pg_advisory_xact_lock(22093,2);
  IF OLD.status <> 'RESERVED' OR NEW.status <> 'RELEASED' OR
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
CREATE TRIGGER guard_order_reservation BEFORE INSERT OR UPDATE OR DELETE ON billing."orderStockReservations" FOR EACH ROW EXECUTE FUNCTION billing.guard_order_reservation();
COMMIT;
