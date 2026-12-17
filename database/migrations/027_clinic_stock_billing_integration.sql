-- Chạy sau: 011_vaccinations_followups.sql, 018_inventory_stock.sql, 020_emergency_pet_profiles.sql, 026_invoices_payments.sql.

BEGIN;
ALTER TABLE billing.invoices ALTER COLUMN "customerPhone" TYPE varchar(30);
ALTER TABLE billing.invoices DROP CONSTRAINT IF EXISTS bill_invoice_type;
ALTER TABLE billing.invoices ADD CONSTRAINT bill_invoice_type CHECK (
 ("invoiceType"='CLINIC' AND "visitID" IS NOT NULL)
 OR ("invoiceType"='POS' AND "visitID" IS NULL)
 OR ("invoiceType"='ONLINE' AND "visitID" IS NULL AND "ownerID" IS NOT NULL));
COMMIT;

BEGIN;
ALTER TABLE medical.vaccines ADD COLUMN IF NOT EXISTS "stockProductID" bigint REFERENCES inventory.products("productID") ON DELETE RESTRICT;
ALTER TABLE medical."vaccinationRecords" ADD COLUMN IF NOT EXISTS "stockBatchID" bigint REFERENCES inventory."productBatches"("batchID") ON DELETE RESTRICT, ADD COLUMN IF NOT EXISTS "stockQuantity" numeric(12,3), ADD COLUMN IF NOT EXISTS "stockUnitPrice" numeric(14,2), ADD COLUMN IF NOT EXISTS "stockName" varchar(200);
ALTER TABLE inventory."inventoryTransactions" DROP CONSTRAINT IF EXISTS "inventoryTransactions_transactionType_check";
ALTER TABLE inventory."inventoryTransactions" ADD CONSTRAINT "inventoryTransactions_transactionType_check" CHECK ("transactionType" IN ('IMPORT','SALE','PRESCRIPTION','ADJUSTMENT','EXPIRED','RETURN','EXPORT','VACCINATION'));
ALTER TABLE billing."invoiceItems" DROP CONSTRAINT IF EXISTS "invoiceItems_sourceType_check";
ALTER TABLE billing."invoiceItems" ADD CONSTRAINT "invoiceItems_sourceType_check" CHECK ("sourceType" IN ('SERVICE','MEDICINE','PRODUCT','VACCINATION'));
CREATE UNIQUE INDEX IF NOT EXISTS bill_vaccination_source ON billing."invoiceItems"("sourceID") WHERE "sourceType"='VACCINATION';
CREATE UNIQUE INDEX IF NOT EXISTS uq_vaccination_stock ON inventory."inventoryTransactions"("referenceID") WHERE "transactionType"='VACCINATION';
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

 UPDATE inventory."productBatches" SET status=status WHERE "batchID"=NEW."batchID";
 SELECT * INTO b FROM inventory."productBatches" WHERE "batchID"=NEW."batchID";
 IF b."batchID" IS NULL THEN RAISE EXCEPTION 'Lô không tồn tại.'; END IF;
 IF EXISTS (SELECT 1 FROM inventory."inventoryTransactions" t WHERE t."operationKey"=NEW."operationKey"
   AND (t."transactionType",t."performedByStaffID",t."referenceType",t."referenceID") IS DISTINCT FROM
       (NEW."transactionType",NEW."performedByStaffID",NEW."referenceType",NEW."referenceID")) THEN
  RAISE EXCEPTION 'Mã phiếu đã dùng cho loại/người/nguồn nghiệp vụ khác.';
 END IF;
 IF NEW."transactionType" IN ('IMPORT','RETURN') AND NEW."quantityChange"<=0
  OR NEW."transactionType" IN ('EXPORT','SALE','PRESCRIPTION','VACCINATION','EXPIRED') AND NEW."quantityChange">=0 THEN
  RAISE EXCEPTION 'Dấu lượng không phù hợp loại giao dịch.';
 END IF;
 IF NEW.reason IS NULL OR length(trim(NEW.reason))=0 OR length(NEW.reason)>500 THEN RAISE EXCEPTION 'Bắt buộc lý do 1–500 ký tự.'; END IF;
 IF NEW."transactionType" IN ('IMPORT','EXPORT','SALE','PRESCRIPTION','VACCINATION') THEN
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
 IF NEW."transactionType"='VACCINATION' AND NOT EXISTS (SELECT 1 FROM medical."vaccinationRecords" r JOIN medical.vaccines v USING ("vaccineID") WHERE r."vaccinationID"=NEW."referenceID" AND NEW."referenceType"='VACCINATION' AND r."stockBatchID"=NEW."batchID" AND v."stockProductID"=b."productID" AND r."stockQuantity"=-NEW."quantityChange" AND b."expiryDate" IS NOT NULL) THEN
  RAISE EXCEPTION 'Giao dịch vaccine không khớp bản ghi tiêm.';
 END IF;
 SELECT coalesce(sum("quantityChange"),0) INTO book FROM inventory."inventoryTransactions" WHERE "batchID"=NEW."batchID";
 IF book+NEW."quantityChange"<0 OR book+NEW."quantityChange">999999999.999 THEN RAISE EXCEPTION 'Tồn âm hoặc vượt giới hạn lô.'; END IF;
 RETURN NEW;
END $$;

COMMIT;
