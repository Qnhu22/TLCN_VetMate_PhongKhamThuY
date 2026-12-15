BEGIN;
CREATE OR REPLACE FUNCTION billing.shop_voucher_order_state() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.status IN ('CANCELLED','DELIVERY_FAILED','COMPLETED') THEN
 UPDATE billing."shopOrderVouchers" SET status=CASE WHEN NEW.status='COMPLETED' THEN 'USED' ELSE 'RELEASED' END,"updatedAt"=now() WHERE "orderID"=NEW."orderID" AND status='RESERVED';
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS shop_voucher_order_state ON billing.orders;
CREATE TRIGGER shop_voucher_order_state AFTER UPDATE OF status ON billing.orders FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status) EXECUTE FUNCTION billing.shop_voucher_order_state();
COMMIT;
