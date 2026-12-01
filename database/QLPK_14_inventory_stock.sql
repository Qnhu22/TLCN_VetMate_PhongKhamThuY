-- da chay 14 Giai đoạn 7: hai bảng theo Word + hai cột và EXPORT đã được người dùng đồng ý.
--  sau khi chay SQL 07/10/13/21/14, QLPK_inventory_catalog.sql, QLPK_shared_audit.sql.
-- Tồn = SUM(inventoryTransactions.quantityChange); KHÔNG cộng initialQuantity.
BEGIN;
DO $$ BEGIN
 IF to_regclass('inventory."stockDocuments"') IS NOT NULL OR to_regclass('inventory."stockCounts"') IS NOT NULL
    OR to_regclass('inventory."stockLedger"') IS NOT NULL THEN
  RAISE EXCEPTION 'Đang có thiết kế kho cũ 5/6 bảng. Dừng đối chiếu dữ liệu, không tự DROP. Bản này dành cho trường hợp chưa chạy SQL kho cũ.';
 END IF;
 IF to_regclass('inventory.suppliers') IS NULL OR to_regclass('medical."prescriptionItems"') IS NULL
    OR to_regclass('clinic."clinicStaff"') IS NULL OR to_regclass('audit.events') IS NULL THEN
  RAISE EXCEPTION 'Thiếu DDL nền; kiểm tra SQL 07/10/13/21, QLPK_inventory_catalog và audit chung.';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype='f'
   AND c.conrelid='medical."prescriptionItems"'::regclass AND c.confrelid='inventory.products'::regclass
   AND c.conkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='medical."prescriptionItems"'::regclass AND attname='productID')]::smallint[]
   AND c.confkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory.products'::regclass AND attname='productID')]::smallint[]
   AND c.convalidated AND c.confdeltype='r') THEN
  RAISE EXCEPTION 'Thiếu FK dòng đơn -> products; kiểm tra/chạy SQL 14.';
 END IF;
END $$;


CREATE TABLE IF NOT EXISTS inventory."productBatches" (
	"batchID" BIGSERIAL NOT NULL, 
	"productID" BIGINT NOT NULL, 
	"supplierID" BIGINT NOT NULL, 
	"lotNumber" VARCHAR(100) NOT NULL, 
	"manufacturedDate" DATE NOT NULL, 
	"expiryDate" DATE, 
	"purchasePrice" NUMERIC(14, 2) NOT NULL, 
	"initialQuantity" NUMERIC(12, 3) NOT NULL, 
	"receivedAt" TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	status VARCHAR(20) DEFAULT 'ACTIVE' NOT NULL, 
	PRIMARY KEY ("batchID"), 
	CHECK (status IN ('ACTIVE','DELETED','EXPIRED','INACTIVE')), 
	CHECK ("purchasePrice">=0 AND "initialQuantity">0), 
	CHECK ("expiryDate" IS NULL OR "expiryDate">="manufacturedDate"), 
	FOREIGN KEY("productID") REFERENCES inventory.products ("productID") ON DELETE RESTRICT, 
	FOREIGN KEY("supplierID") REFERENCES inventory.suppliers ("supplierID") ON DELETE RESTRICT
)

;

DO $$ BEGIN
 IF (SELECT count(*) FROM information_schema.columns WHERE table_schema='inventory' AND table_name='productBatches' AND column_name IN ('batchID','productID','supplierID','lotNumber','manufacturedDate','expiryDate','purchasePrice','initialQuantity','receivedAt','status')) <> 10 THEN
  RAISE EXCEPTION 'Bảng productBatches đang có cấu trúc khác bản Word tích hợp. Dừng đối chiếu, không tự xóa dữ liệu.';
 END IF;
END $$;

CREATE INDEX IF NOT EXISTS "ix_inventory_productBatches_productID" ON inventory."productBatches" ("productID");

CREATE UNIQUE INDEX IF NOT EXISTS "uqProductBatchDated" ON inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "purchasePrice", "expiryDate") WHERE "expiryDate" IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS "uqProductBatchUndated" ON inventory."productBatches" ("productID", "supplierID", "lotNumber", "manufacturedDate", "purchasePrice") WHERE "expiryDate" IS NULL;

DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype='f' AND c.conrelid='inventory."productBatches"'::regclass AND c.confrelid='inventory."products"'::regclass
  AND c.convalidated AND c.confdeltype='r'
  AND c.conkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."productBatches"'::regclass AND attname='productID')]::smallint[]
  AND c.confkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."products"'::regclass AND attname='productID')]::smallint[]) THEN
  RAISE EXCEPTION 'Thiếu FK productBatches.productID; dừng đối chiếu.';
 END IF;
END $$;

DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype='f' AND c.conrelid='inventory."productBatches"'::regclass AND c.confrelid='inventory."suppliers"'::regclass
  AND c.convalidated AND c.confdeltype='r'
  AND c.conkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."productBatches"'::regclass AND attname='supplierID')]::smallint[]
  AND c.confkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."suppliers"'::regclass AND attname='supplierID')]::smallint[]) THEN
  RAISE EXCEPTION 'Thiếu FK productBatches.supplierID; dừng đối chiếu.';
 END IF;
END $$;


CREATE TABLE IF NOT EXISTS inventory."inventoryTransactions" (
	"transactionID" BIGSERIAL NOT NULL, 
	"batchID" BIGINT NOT NULL, 
	"transactionType" VARCHAR(30) NOT NULL, 
	"quantityChange" NUMERIC(12, 3) NOT NULL, 
	"referenceType" VARCHAR(50) NOT NULL, 
	"referenceID" BIGINT, 
	reason TEXT, 
	"performedByStaffID" BIGINT NOT NULL, 
	"createdAt" TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	"operationKey" VARCHAR(64) NOT NULL, 
	"prescriptionItemID" BIGINT, 
	PRIMARY KEY ("transactionID"), 
	CHECK ("quantityChange"<>0), 
	CHECK ("transactionType" IN ('IMPORT','SALE','PRESCRIPTION','ADJUSTMENT','EXPIRED','RETURN','EXPORT')), 
	CHECK (("transactionType"='PRESCRIPTION') = ("prescriptionItemID" IS NOT NULL)), 
	CHECK (length(trim("operationKey"))>0 AND length(trim("referenceType"))>0), 
	FOREIGN KEY("batchID") REFERENCES inventory."productBatches" ("batchID") ON DELETE RESTRICT, 
	FOREIGN KEY("performedByStaffID") REFERENCES clinic."clinicStaff" ("staffID") ON DELETE RESTRICT, 
	FOREIGN KEY("prescriptionItemID") REFERENCES medical."prescriptionItems" ("prescriptionItemID") ON DELETE RESTRICT
)

;

DO $$ BEGIN
 IF (SELECT count(*) FROM information_schema.columns WHERE table_schema='inventory' AND table_name='inventoryTransactions' AND column_name IN ('transactionID','batchID','transactionType','quantityChange','referenceType','referenceID','reason','performedByStaffID','createdAt','operationKey','prescriptionItemID')) <> 11 THEN
  RAISE EXCEPTION 'Bảng inventoryTransactions đang có cấu trúc khác bản Word tích hợp. Dừng đối chiếu, không tự xóa dữ liệu.';
 END IF;
END $$;

CREATE INDEX IF NOT EXISTS "ix_inventory_inventoryTransactions_batchID" ON inventory."inventoryTransactions" ("batchID");

CREATE INDEX IF NOT EXISTS "ix_inventory_inventoryTransactions_operationKey" ON inventory."inventoryTransactions" ("operationKey");

CREATE INDEX IF NOT EXISTS "ix_inventory_inventoryTransactions_prescriptionItemID" ON inventory."inventoryTransactions" ("prescriptionItemID");

CREATE UNIQUE INDEX IF NOT EXISTS "uqInventoryOperationManual" ON inventory."inventoryTransactions" ("operationKey", "batchID") WHERE "prescriptionItemID" IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS "uqInventoryOperationPrescription" ON inventory."inventoryTransactions" ("operationKey", "batchID", "prescriptionItemID") WHERE "prescriptionItemID" IS NOT NULL;

DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype='f' AND c.conrelid='inventory."inventoryTransactions"'::regclass AND c.confrelid='inventory."productBatches"'::regclass
  AND c.convalidated AND c.confdeltype='r'
  AND c.conkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."inventoryTransactions"'::regclass AND attname='batchID')]::smallint[]
  AND c.confkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."productBatches"'::regclass AND attname='batchID')]::smallint[]) THEN
  RAISE EXCEPTION 'Thiếu FK inventoryTransactions.batchID; dừng đối chiếu.';
 END IF;
END $$;

DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype='f' AND c.conrelid='inventory."inventoryTransactions"'::regclass AND c.confrelid='clinic."clinicStaff"'::regclass
  AND c.convalidated AND c.confdeltype='r'
  AND c.conkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."inventoryTransactions"'::regclass AND attname='performedByStaffID')]::smallint[]
  AND c.confkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='clinic."clinicStaff"'::regclass AND attname='staffID')]::smallint[]) THEN
  RAISE EXCEPTION 'Thiếu FK inventoryTransactions.performedByStaffID; dừng đối chiếu.';
 END IF;
END $$;

DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype='f' AND c.conrelid='inventory."inventoryTransactions"'::regclass AND c.confrelid='medical."prescriptionItems"'::regclass
  AND c.convalidated AND c.confdeltype='r'
  AND c.conkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='inventory."inventoryTransactions"'::regclass AND attname='prescriptionItemID')]::smallint[]
  AND c.confkey=ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid='medical."prescriptionItems"'::regclass AND attname='prescriptionItemID')]::smallint[]) THEN
  RAISE EXCEPTION 'Thiếu FK inventoryTransactions.prescriptionItemID; dừng đối chiếu.';
 END IF;
END $$;
-- Giao dịch ghi một lần, không có header/detail, bảng kiểm kê hoặc VIEW riêng.
CREATE OR REPLACE FUNCTION inventory.guard_inventory_transaction() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE b inventory."productBatches"%ROWTYPE; p medical."prescriptionItems"%ROWTYPE;
        rx_status text; book numeric; used numeric; product_key bigint;
BEGIN
 IF TG_OP<>'INSERT' THEN RAISE EXCEPTION 'Không sửa/xóa giao dịch đã ghi; dùng điều chỉnh có lý do.'; END IF;
 PERFORM pg_advisory_xact_lock(22093,2);
 IF NEW."transactionType"='PRESCRIPTION' THEN
  SELECT * INTO p FROM medical."prescriptionItems" WHERE "prescriptionItemID"=NEW."prescriptionItemID";
  SELECT status INTO rx_status FROM medical.prescriptions WHERE "prescriptionID"=p."prescriptionID" FOR UPDATE;
  SELECT * INTO p FROM medical."prescriptionItems" WHERE "prescriptionItemID"=NEW."prescriptionItemID" FOR UPDATE;
  IF rx_status IS DISTINCT FROM 'ACTIVE' OR NEW."referenceType"<>'PRESCRIPTION' OR NEW."referenceID" IS DISTINCT FROM p."prescriptionID" THEN
   RAISE EXCEPTION 'Đơn không ACTIVE hoặc nguồn giao dịch không khớp dòng đơn.';
  END IF;
 END IF;
 SELECT "productID" INTO product_key FROM inventory."productBatches" WHERE "batchID"=NEW."batchID";
 PERFORM "productID" FROM inventory.products WHERE "productID"=product_key FOR UPDATE;
 -- Version hàng lô làm snapshot REPEATABLE READ cũ thất bại an toàn khi có ghi cạnh tranh.
 UPDATE inventory."productBatches" SET status=status WHERE "batchID"=NEW."batchID";
 SELECT * INTO b FROM inventory."productBatches" WHERE "batchID"=NEW."batchID";
 IF b."batchID" IS NULL THEN RAISE EXCEPTION 'Lô không tồn tại.'; END IF;
 IF EXISTS (SELECT 1 FROM inventory."inventoryTransactions" t WHERE t."operationKey"=NEW."operationKey"
   AND (t."transactionType",t."performedByStaffID",t."referenceType",t."referenceID") IS DISTINCT FROM
       (NEW."transactionType",NEW."performedByStaffID",NEW."referenceType",NEW."referenceID")) THEN
  RAISE EXCEPTION 'Mã phiếu đã dùng cho loại/người/nguồn nghiệp vụ khác.';
 END IF;
 IF NEW."transactionType" IN ('IMPORT','RETURN') AND NEW."quantityChange"<=0
  OR NEW."transactionType" IN ('EXPORT','SALE','PRESCRIPTION','EXPIRED') AND NEW."quantityChange">=0 THEN
  RAISE EXCEPTION 'Dấu lượng không phù hợp loại giao dịch.';
 END IF;
 IF NEW.reason IS NULL OR length(trim(NEW.reason))=0 OR length(NEW.reason)>500 THEN RAISE EXCEPTION 'Bắt buộc lý do 1–500 ký tự.'; END IF;
 IF NEW."transactionType" IN ('IMPORT','EXPORT','SALE','PRESCRIPTION') THEN
  IF b.status<>'ACTIVE' OR b."expiryDate"<(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
    OR NOT EXISTS (SELECT 1 FROM inventory.products x JOIN inventory."productCategories" c ON c."productCategoryID"=x."categoryID"
       WHERE x."productID"=b."productID" AND x.status='ACTIVE' AND c."isActive") THEN
   RAISE EXCEPTION 'Lô/sản phẩm/nhóm ngừng hoạt động hoặc đã hết hạn.';
  END IF;
 END IF;
 IF NEW."transactionType"='IMPORT' THEN
  IF b."manufacturedDate">(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
    OR NOT EXISTS (SELECT 1 FROM inventory.suppliers WHERE "supplierID"=b."supplierID" AND status='ACTIVE')
    OR (b."expiryDate" IS NULL AND EXISTS (SELECT 1 FROM inventory."medicineProfiles" WHERE "productID"=b."productID")) THEN
   RAISE EXCEPTION 'Ngày sản xuất/nhà cung cấp/hạn dùng thuốc không hợp lệ.';
  END IF;
 END IF;
 IF NEW."transactionType"='EXPORT' AND EXISTS (SELECT 1 FROM inventory."medicineProfiles" WHERE "productID"=b."productID" AND "requiresPrescription") THEN
  RAISE EXCEPTION 'Thuốc yêu cầu đơn phải dùng giao dịch PRESCRIPTION.';
 END IF;
 IF NEW."transactionType"='ADJUSTMENT' AND b.status='DELETED' THEN RAISE EXCEPTION 'Lô đã ngừng sử dụng.'; END IF;
 IF NEW."transactionType"='PRESCRIPTION' THEN
  IF p."productID" IS DISTINCT FROM b."productID" OR NOT EXISTS (SELECT 1 FROM inventory."medicineProfiles" WHERE "productID"=b."productID") THEN
   RAISE EXCEPTION 'Lô không khớp thuốc của dòng đơn.';
  END IF;
  SELECT coalesce(-sum("quantityChange"),0) INTO used FROM inventory."inventoryTransactions"
   WHERE "prescriptionItemID"=NEW."prescriptionItemID" AND "transactionType"='PRESCRIPTION';
  IF used-NEW."quantityChange">p.quantity THEN RAISE EXCEPTION 'Cấp vượt số lượng dòng đơn.'; END IF;
 END IF;
 SELECT coalesce(sum("quantityChange"),0) INTO book FROM inventory."inventoryTransactions" WHERE "batchID"=NEW."batchID";
 IF book+NEW."quantityChange"<0 OR book+NEW."quantityChange">999999999.999 THEN RAISE EXCEPTION 'Tồn âm hoặc vượt giới hạn lô.'; END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS guard_inventory_transaction ON inventory."inventoryTransactions";
CREATE TRIGGER guard_inventory_transaction BEFORE INSERT OR UPDATE OR DELETE ON inventory."inventoryTransactions"
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_inventory_transaction();

CREATE OR REPLACE FUNCTION inventory.guard_product_batch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'Không xóa lô.'; END IF;
 IF (to_jsonb(NEW)-'status') IS DISTINCT FROM (to_jsonb(OLD)-'status') THEN RAISE EXCEPTION 'Không đổi định danh lô, ngày hoặc giá nhập lịch sử.'; END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS guard_product_batch ON inventory."productBatches";
CREATE TRIGGER guard_product_batch BEFORE UPDATE OR DELETE ON inventory."productBatches"
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_product_batch();

CREATE OR REPLACE FUNCTION inventory.guard_dispensed_prescription() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF EXISTS (SELECT 1 FROM inventory."inventoryTransactions" t JOIN medical."prescriptionItems" p ON p."prescriptionItemID"=t."prescriptionItemID"
   WHERE p."prescriptionID"=OLD."prescriptionID" AND t."transactionType"='PRESCRIPTION') THEN
  RAISE EXCEPTION 'Đơn đã từng cấp thuốc, không sửa/hủy/xóa đơn hoặc dòng đơn.';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS guard_dispensed_prescription ON medical.prescriptions;
CREATE TRIGGER guard_dispensed_prescription BEFORE UPDATE OR DELETE ON medical.prescriptions
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_dispensed_prescription();
DROP TRIGGER IF EXISTS guard_dispensed_prescription_item ON medical."prescriptionItems";
CREATE TRIGGER guard_dispensed_prescription_item BEFORE UPDATE OR DELETE ON medical."prescriptionItems"
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_dispensed_prescription();
COMMIT;
SELECT table_name FROM information_schema.tables WHERE table_schema='inventory' ORDER BY table_name;
SELECT event_object_table,trigger_name FROM information_schema.triggers WHERE trigger_schema='inventory' ORDER BY 1,2;