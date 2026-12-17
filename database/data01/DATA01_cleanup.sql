-- ============================================================================
-- DATA01_cleanup.sql (DATA01_FINAL — Phuong an A)
-- Database muc tieu: vetmate_integration (giu nguyen dung 93 bang, KHONG tao bang archive)
--
-- YEU CAU TRUOC KHI CHAY TRONG PGADMIN:
--   1. Da backup toan bo database bang pg_dump va kiem tra restore thanh cong.
--   2. Da export chung tu SePay ra D:\Backups\VetMate\sepay_evidence_before_data01.json.
--   3. Da DUNG Flask server, Shop Scheduler (expire-shop-payments), Task Scheduler
--      va CHUA ket noi lai webhook SePay / GHN.
--   4. Mac dinh ket thuc bang ROLLBACK; — chi doi thanh COMMIT; sau khi chay thu
--      ROLLBACK thanh cong va thay thong bao "ALL DATA01_FINAL ASSERTIONS PASSED!".
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 0. KIEM TRA DUNG DATABASE MUC TIEU
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF current_database() <> 'vetmate_integration' THEN
        RAISE EXCEPTION 'ABORT: Sai database (%), bat buoc phai la vetmate_integration!', current_database();
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. CHUP SNAPSHOT TOAN BO 14 BANG GIU NGUYEN BANG to_jsonb()
--    VA DEM SO BANG / CONSTRAINT / TRIGGER / SEQUENCE TRUOC CLEANUP
-- ----------------------------------------------------------------------------
CREATE TEMP TABLE _snap_meta ON COMMIT DROP AS
SELECT
    (SELECT COUNT(*) FROM information_schema.tables
     WHERE table_type = 'BASE TABLE' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%') AS tbl_cnt,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'PRIMARY KEY' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%') AS pk_cnt,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'FOREIGN KEY' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%') AS fk_cnt,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'CHECK' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%') AS chk_cnt,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'UNIQUE' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%') AS uq_cnt,
    (SELECT COUNT(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND n.nspname NOT LIKE 'pg_temp%') AS trig_cnt,
    (SELECT COUNT(*) FROM pg_sequences
     WHERE schemaname NOT IN ('pg_catalog', 'information_schema') AND schemaname NOT LIKE 'pg_temp%') AS seq_cnt;

CREATE TEMP TABLE _snap_users      ON COMMIT DROP AS SELECT "userID"::text AS pk, to_jsonb(t) AS j FROM auth.users t;
CREATE TEMP TABLE _snap_roles      ON COMMIT DROP AS SELECT "roleID"::text AS pk, to_jsonb(t) AS j FROM auth.roles t;
CREATE TEMP TABLE _snap_perms      ON COMMIT DROP AS SELECT "permissionID"::text AS pk, to_jsonb(t) AS j FROM auth.permissions t;
CREATE TEMP TABLE _snap_user_roles ON COMMIT DROP AS SELECT ("userID"::text || ':' || "roleID"::text) AS pk, to_jsonb(t) AS j FROM auth."userRoles" t;
CREATE TEMP TABLE _snap_role_perms ON COMMIT DROP AS SELECT ("roleID"::text || ':' || "permissionID"::text) AS pk, to_jsonb(t) AS j FROM auth."rolePermissions" t;
CREATE TEMP TABLE _snap_act_links  ON COMMIT DROP AS SELECT "activationLinkID"::text AS pk, to_jsonb(t) AS j FROM auth."customerActivationLinks" t;
CREATE TEMP TABLE _snap_staff      ON COMMIT DROP AS SELECT "staffID"::text AS pk, to_jsonb(t) AS j FROM clinic."clinicStaff" t;
CREATE TEMP TABLE _snap_vets       ON COMMIT DROP AS SELECT "veterinarianID"::text AS pk, to_jsonb(t) AS j FROM clinic.veterinarians t;
CREATE TEMP TABLE _snap_owners     ON COMMIT DROP AS SELECT "ownerID"::text AS pk, to_jsonb(t) AS j FROM medical."ownerProfiles" t;
CREATE TEMP TABLE _snap_species    ON COMMIT DROP AS SELECT "speciesID"::text AS pk, to_jsonb(t) AS j FROM medical.species t;
CREATE TEMP TABLE _snap_breeds     ON COMMIT DROP AS SELECT "breedID"::text AS pk, to_jsonb(t) AS j FROM medical.breeds t;
CREATE TEMP TABLE _snap_pets_keep  ON COMMIT DROP AS SELECT "petID"::text AS pk, to_jsonb(t) AS j FROM medical.pets t WHERE "petID" BETWEEN 1 AND 4;
CREATE TEMP TABLE _snap_addresses  ON COMMIT DROP AS SELECT "addressID"::text AS pk, to_jsonb(t) AS j FROM billing."ownerAddresses" t;
CREATE TEMP TABLE _snap_audit      ON COMMIT DROP AS SELECT "eventID"::text AS pk, to_jsonb(t) AS j FROM audit.events t;

-- ----------------------------------------------------------------------------
-- 2. LUU TRANG THAI BAN DAU CUA DUNG 5 GUARD TRIGGER CAN TAM TAT
-- ----------------------------------------------------------------------------
CREATE TEMP TABLE _guard_triggers_state (
    schema_name    text NOT NULL,
    table_name     text NOT NULL,
    trigger_name   text NOT NULL,
    orig_tgenabled "char" NOT NULL
) ON COMMIT DROP;

INSERT INTO _guard_triggers_state (schema_name, table_name, trigger_name, orig_tgenabled)
SELECT n.nspname, c.relname, t.tgname, t.tgenabled
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND (
      (n.nspname = 'billing'   AND c.relname = 'orderStockReservations' AND t.tgname = 'guard_order_reservation')
   OR (n.nspname = 'inventory' AND c.relname = 'inventoryTransactions'  AND t.tgname = 'guard_inventory_transaction')
   OR (n.nspname = 'inventory' AND c.relname = 'productBatches'         AND t.tgname = 'guard_product_batch')
   OR (n.nspname = 'medical'   AND c.relname = 'prescriptionItems'      AND t.tgname = 'guard_dispensed_prescription_item')
   OR (n.nspname = 'medical'   AND c.relname = 'prescriptions'          AND t.tgname = 'guard_dispensed_prescription')
  );

DO $$
DECLARE cnt int;
BEGIN
    SELECT COUNT(*) INTO cnt FROM _guard_triggers_state;
    IF cnt <> 5 THEN
        RAISE EXCEPTION 'ABORT: Ky vong dung 5 guard trigger, tim thay %!', cnt;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 3. TAM TAT DUNG 5 GUARD TRIGGER (KHONG TAT TOAN BO TRIGGER USER)
-- ----------------------------------------------------------------------------
ALTER TABLE billing."orderStockReservations" DISABLE TRIGGER guard_order_reservation;
ALTER TABLE inventory."inventoryTransactions" DISABLE TRIGGER guard_inventory_transaction;
ALTER TABLE inventory."productBatches"        DISABLE TRIGGER guard_product_batch;
ALTER TABLE medical."prescriptionItems"       DISABLE TRIGGER guard_dispensed_prescription_item;
ALTER TABLE medical.prescriptions             DISABLE TRIGGER guard_dispensed_prescription;

-- ----------------------------------------------------------------------------
-- 4. XOA DU LIEU KIEM THU THEO DUNG THU TU KHOA NGOAI (57 BANG SACH + 2 BANG LOC)
--    Bao gom orderID = 30 (da xac nhan la test CASH, khong hoan tien that).
-- ----------------------------------------------------------------------------
DELETE FROM notification.notifications;
DELETE FROM auth."verificationTokens" WHERE "usedAt" IS NOT NULL OR "expiresAt" < now();

DELETE FROM clinic."leaveCoveragePlans";
DELETE FROM clinic."leaveImpacts";
DELETE FROM clinic."staffLeaveDays";
DELETE FROM clinic."staffLeaves";

DELETE FROM billing."invoiceReconciliations";
DELETE FROM billing."invoiceRefunds";
DELETE FROM billing."invoiceAdjustmentEvents";
DELETE FROM billing."invoiceAdjustmentItems";
DELETE FROM billing."invoiceAdjustments";
DELETE FROM billing."invoiceStockAllocations";
DELETE FROM billing."invoiceOrders";
DELETE FROM billing.payments;
DELETE FROM billing."posTransferEvents";
DELETE FROM billing."posTransfers";
DELETE FROM billing."cancelledInvoiceRefs";
DELETE FROM billing."invoiceItems";
DELETE FROM billing.invoices;

DELETE FROM billing."shopReturnReconciliations";
DELETE FROM billing."shopReturnLotInspections";
DELETE FROM billing."shopReturnRefunds";
DELETE FROM billing."shopReturnEvents";
DELETE FROM billing."shopReturnEvidence";
DELETE FROM billing."shopReturnItems";
DELETE FROM billing."shopReturnRequests";
DELETE FROM billing."orderReturnInspections";

DELETE FROM billing."sepayPaymentExceptions";
DELETE FROM billing."paymentTransactions";
DELETE FROM billing."orderRefunds";
DELETE FROM billing."orderCancelRequests";
DELETE FROM billing."pickupExtensions";
DELETE FROM billing."shippingEvents";
DELETE FROM billing."shopOrderVoucherAllocations";
DELETE FROM billing."shopOrderVouchers";
DELETE FROM billing."ownerVouchers";
DELETE FROM billing."orderStockReservations";
DELETE FROM billing."orderItems";
DELETE FROM billing.orders;
DELETE FROM billing."cartItems";
DELETE FROM billing.carts;
DELETE FROM billing."cartMergeReceipts";
DELETE FROM billing."wishlistItems";

DELETE FROM medical."diagnosticResultItems";
DELETE FROM medical."performedServices";
DELETE FROM medical."diagnosticOrders";
DELETE FROM inventory."inventoryTransactions";
DELETE FROM medical."prescriptionItems";
DELETE FROM medical.prescriptions;
DELETE FROM medical."vaccinationRecords";
DELETE FROM medical."followUps";
DELETE FROM medical."visitVeterinarians";
DELETE FROM medical."medicalVisits";
DELETE FROM medical."petWeightHistory";

DELETE FROM inventory."productBatches";

DELETE FROM booking."queueEntries";
DELETE FROM booking."appointmentRequests";
DELETE FROM booking.appointments;

DELETE FROM medical.pets WHERE "petID" BETWEEN 5 AND 28 AND "petCode" LIKE 'DEMO-PET-%';

-- ----------------------------------------------------------------------------
-- 5. KHOI PHUC DUNG TRANG THAI BAN DAU CUA 5 GUARD TRIGGER
-- ----------------------------------------------------------------------------
DO $$
DECLARE rec RECORD; cmd text;
BEGIN
    FOR rec IN SELECT * FROM _guard_triggers_state LOOP
        IF rec.orig_tgenabled = 'O' THEN
            cmd := format('ALTER TABLE %I.%I ENABLE TRIGGER %I', rec.schema_name, rec.table_name, rec.trigger_name);
        ELSIF rec.orig_tgenabled = 'A' THEN
            cmd := format('ALTER TABLE %I.%I ENABLE ALWAYS TRIGGER %I', rec.schema_name, rec.table_name, rec.trigger_name);
        ELSIF rec.orig_tgenabled = 'R' THEN
            cmd := format('ALTER TABLE %I.%I ENABLE REPLICA TRIGGER %I', rec.schema_name, rec.table_name, rec.trigger_name);
        ELSE
            cmd := format('ALTER TABLE %I.%I DISABLE TRIGGER %I', rec.schema_name, rec.table_name, rec.trigger_name);
        END IF;
        EXECUTE cmd;
    END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 6. KIEM TRA & ASSERT TOAN BO DIEU KIEN VERIFY NGAY TRONG TRANSACTION
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    diff_cnt int;
    leftover_cnt bigint;
    trig_bad_cnt int;
    pre_m RECORD;
    post_tbl int; post_pk int; post_fk int; post_chk int; post_uq int; post_trig int; post_seq int;
BEGIN
    -- 6.1. Kiem tra so luong bang (93), constraint, trigger, sequence khong doi
    SELECT * INTO pre_m FROM _snap_meta;
    SELECT COUNT(*) INTO post_tbl FROM information_schema.tables WHERE table_type = 'BASE TABLE' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%';
    SELECT COUNT(*) INTO post_pk  FROM information_schema.table_constraints WHERE constraint_type = 'PRIMARY KEY' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%';
    SELECT COUNT(*) INTO post_fk  FROM information_schema.table_constraints WHERE constraint_type = 'FOREIGN KEY' AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%';
    SELECT COUNT(*) INTO post_chk FROM information_schema.table_constraints WHERE constraint_type = 'CHECK'       AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%';
    SELECT COUNT(*) INTO post_uq  FROM information_schema.table_constraints WHERE constraint_type = 'UNIQUE'      AND table_schema NOT IN ('pg_catalog', 'information_schema') AND table_schema NOT LIKE 'pg_temp%';
    SELECT COUNT(*) INTO post_trig FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND n.nspname NOT LIKE 'pg_temp%';
    SELECT COUNT(*) INTO post_seq FROM pg_sequences WHERE schemaname NOT IN ('pg_catalog', 'information_schema') AND schemaname NOT LIKE 'pg_temp%';

    IF (pre_m.tbl_cnt, pre_m.pk_cnt, pre_m.fk_cnt, pre_m.chk_cnt, pre_m.uq_cnt, pre_m.trig_cnt, pre_m.seq_cnt)
       IS DISTINCT FROM (post_tbl, post_pk, post_fk, post_chk, post_uq, post_trig, post_seq) THEN
        RAISE EXCEPTION 'ASSERT FAIL: Metadata thay doi! truoc=%, sau=%',
            row(pre_m.tbl_cnt, pre_m.pk_cnt, pre_m.fk_cnt, pre_m.chk_cnt, pre_m.uq_cnt, pre_m.trig_cnt, pre_m.seq_cnt),
            row(post_tbl, post_pk, post_fk, post_chk, post_uq, post_trig, post_seq);
    END IF;

    -- 6.2. Doi chieu TOAN BO NOI DUNG 14 bang giu nguyen bang to_jsonb()
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "userID"::text AS pk, to_jsonb(t) AS j FROM auth.users t EXCEPT SELECT * FROM _snap_users) UNION ALL (SELECT * FROM _snap_users EXCEPT SELECT "userID"::text AS pk, to_jsonb(t) AS j FROM auth.users t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: auth.users changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "roleID"::text AS pk, to_jsonb(t) AS j FROM auth.roles t EXCEPT SELECT * FROM _snap_roles) UNION ALL (SELECT * FROM _snap_roles EXCEPT SELECT "roleID"::text AS pk, to_jsonb(t) AS j FROM auth.roles t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: auth.roles changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "permissionID"::text AS pk, to_jsonb(t) AS j FROM auth.permissions t EXCEPT SELECT * FROM _snap_perms) UNION ALL (SELECT * FROM _snap_perms EXCEPT SELECT "permissionID"::text AS pk, to_jsonb(t) AS j FROM auth.permissions t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: auth.permissions changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT ("userID"::text || ':' || "roleID"::text) AS pk, to_jsonb(t) AS j FROM auth."userRoles" t EXCEPT SELECT * FROM _snap_user_roles) UNION ALL (SELECT * FROM _snap_user_roles EXCEPT SELECT ("userID"::text || ':' || "roleID"::text) AS pk, to_jsonb(t) AS j FROM auth."userRoles" t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: auth.userRoles changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT ("roleID"::text || ':' || "permissionID"::text) AS pk, to_jsonb(t) AS j FROM auth."rolePermissions" t EXCEPT SELECT * FROM _snap_role_perms) UNION ALL (SELECT * FROM _snap_role_perms EXCEPT SELECT ("roleID"::text || ':' || "permissionID"::text) AS pk, to_jsonb(t) AS j FROM auth."rolePermissions" t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: auth.rolePermissions changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "activationLinkID"::text AS pk, to_jsonb(t) AS j FROM auth."customerActivationLinks" t EXCEPT SELECT * FROM _snap_act_links) UNION ALL (SELECT * FROM _snap_act_links EXCEPT SELECT "activationLinkID"::text AS pk, to_jsonb(t) AS j FROM auth."customerActivationLinks" t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: auth.customerActivationLinks changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "staffID"::text AS pk, to_jsonb(t) AS j FROM clinic."clinicStaff" t EXCEPT SELECT * FROM _snap_staff) UNION ALL (SELECT * FROM _snap_staff EXCEPT SELECT "staffID"::text AS pk, to_jsonb(t) AS j FROM clinic."clinicStaff" t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: clinic.clinicStaff changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "veterinarianID"::text AS pk, to_jsonb(t) AS j FROM clinic.veterinarians t EXCEPT SELECT * FROM _snap_vets) UNION ALL (SELECT * FROM _snap_vets EXCEPT SELECT "veterinarianID"::text AS pk, to_jsonb(t) AS j FROM clinic.veterinarians t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: clinic.veterinarians changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "ownerID"::text AS pk, to_jsonb(t) AS j FROM medical."ownerProfiles" t EXCEPT SELECT * FROM _snap_owners) UNION ALL (SELECT * FROM _snap_owners EXCEPT SELECT "ownerID"::text AS pk, to_jsonb(t) AS j FROM medical."ownerProfiles" t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: medical.ownerProfiles changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "speciesID"::text AS pk, to_jsonb(t) AS j FROM medical.species t EXCEPT SELECT * FROM _snap_species) UNION ALL (SELECT * FROM _snap_species EXCEPT SELECT "speciesID"::text AS pk, to_jsonb(t) AS j FROM medical.species t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: medical.species changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "breedID"::text AS pk, to_jsonb(t) AS j FROM medical.breeds t EXCEPT SELECT * FROM _snap_breeds) UNION ALL (SELECT * FROM _snap_breeds EXCEPT SELECT "breedID"::text AS pk, to_jsonb(t) AS j FROM medical.breeds t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: medical.breeds changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "petID"::text AS pk, to_jsonb(t) AS j FROM medical.pets t EXCEPT SELECT * FROM _snap_pets_keep) UNION ALL (SELECT * FROM _snap_pets_keep EXCEPT SELECT "petID"::text AS pk, to_jsonb(t) AS j FROM medical.pets t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: medical.pets (1..4) changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "addressID"::text AS pk, to_jsonb(t) AS j FROM billing."ownerAddresses" t EXCEPT SELECT * FROM _snap_addresses) UNION ALL (SELECT * FROM _snap_addresses EXCEPT SELECT "addressID"::text AS pk, to_jsonb(t) AS j FROM billing."ownerAddresses" t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: billing.ownerAddresses changed!'; END IF;

    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT "eventID"::text AS pk, to_jsonb(t) AS j FROM audit.events t EXCEPT SELECT * FROM _snap_audit) UNION ALL (SELECT * FROM _snap_audit EXCEPT SELECT "eventID"::text AS pk, to_jsonb(t) AS j FROM audit.events t)) x;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: audit.events changed!'; END IF;

    -- 6.3. Kiem tra TOAN BO 57 bang nghiep vu test da sach (= 0)
    SELECT SUM(cnt) INTO leftover_cnt FROM (
        SELECT COUNT(*) AS cnt FROM notification.notifications
        UNION ALL SELECT COUNT(*) FROM clinic."leaveCoveragePlans"
        UNION ALL SELECT COUNT(*) FROM clinic."leaveImpacts"
        UNION ALL SELECT COUNT(*) FROM clinic."staffLeaveDays"
        UNION ALL SELECT COUNT(*) FROM clinic."staffLeaves"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceReconciliations"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceRefunds"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceAdjustmentEvents"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceAdjustmentItems"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceAdjustments"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceStockAllocations"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceOrders"
        UNION ALL SELECT COUNT(*) FROM billing.payments
        UNION ALL SELECT COUNT(*) FROM billing."posTransferEvents"
        UNION ALL SELECT COUNT(*) FROM billing."posTransfers"
        UNION ALL SELECT COUNT(*) FROM billing."cancelledInvoiceRefs"
        UNION ALL SELECT COUNT(*) FROM billing."invoiceItems"
        UNION ALL SELECT COUNT(*) FROM billing.invoices
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnReconciliations"
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnLotInspections"
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnRefunds"
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnEvents"
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnEvidence"
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnItems"
        UNION ALL SELECT COUNT(*) FROM billing."shopReturnRequests"
        UNION ALL SELECT COUNT(*) FROM billing."orderReturnInspections"
        UNION ALL SELECT COUNT(*) FROM billing."sepayPaymentExceptions"
        UNION ALL SELECT COUNT(*) FROM billing."paymentTransactions"
        UNION ALL SELECT COUNT(*) FROM billing."orderRefunds"
        UNION ALL SELECT COUNT(*) FROM billing."orderCancelRequests"
        UNION ALL SELECT COUNT(*) FROM billing."pickupExtensions"
        UNION ALL SELECT COUNT(*) FROM billing."shippingEvents"
        UNION ALL SELECT COUNT(*) FROM billing."shopOrderVoucherAllocations"
        UNION ALL SELECT COUNT(*) FROM billing."shopOrderVouchers"
        UNION ALL SELECT COUNT(*) FROM billing."ownerVouchers"
        UNION ALL SELECT COUNT(*) FROM billing."orderStockReservations"
        UNION ALL SELECT COUNT(*) FROM billing."orderItems"
        UNION ALL SELECT COUNT(*) FROM billing.orders
        UNION ALL SELECT COUNT(*) FROM billing."cartItems"
        UNION ALL SELECT COUNT(*) FROM billing.carts
        UNION ALL SELECT COUNT(*) FROM billing."cartMergeReceipts"
        UNION ALL SELECT COUNT(*) FROM billing."wishlistItems"
        UNION ALL SELECT COUNT(*) FROM medical."diagnosticResultItems"
        UNION ALL SELECT COUNT(*) FROM medical."performedServices"
        UNION ALL SELECT COUNT(*) FROM medical."diagnosticOrders"
        UNION ALL SELECT COUNT(*) FROM inventory."inventoryTransactions"
        UNION ALL SELECT COUNT(*) FROM medical."prescriptionItems"
        UNION ALL SELECT COUNT(*) FROM medical.prescriptions
        UNION ALL SELECT COUNT(*) FROM medical."vaccinationRecords"
        UNION ALL SELECT COUNT(*) FROM medical."followUps"
        UNION ALL SELECT COUNT(*) FROM medical."visitVeterinarians"
        UNION ALL SELECT COUNT(*) FROM medical."medicalVisits"
        UNION ALL SELECT COUNT(*) FROM medical."petWeightHistory"
        UNION ALL SELECT COUNT(*) FROM inventory."productBatches"
        UNION ALL SELECT COUNT(*) FROM booking."queueEntries"
        UNION ALL SELECT COUNT(*) FROM booking."appointmentRequests"
        UNION ALL SELECT COUNT(*) FROM booking.appointments
    ) t;
    IF leftover_cnt <> 0 THEN
        RAISE EXCEPTION 'ASSERT FAIL: Van con % ban ghi trong 57 bang nghiep vu test!', leftover_cnt;
    END IF;

    -- 6.4. Kiem tra 5 guard trigger da khoi phuc dung trang thai ban dau
    SELECT COUNT(*) INTO trig_bad_cnt
    FROM _guard_triggers_state g
    JOIN pg_trigger t ON t.tgname = g.trigger_name
    JOIN pg_class c ON c.oid = t.tgrelid AND c.relname = g.table_name
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = g.schema_name
    WHERE t.tgenabled <> g.orig_tgenabled;
    IF trig_bad_cnt > 0 THEN
        RAISE EXCEPTION 'ASSERT FAIL: % guard trigger chua khoi phuc trang thai!', trig_bad_cnt;
    END IF;

    RAISE NOTICE 'ALL DATA01_FINAL ASSERTIONS PASSED (tables=%, pk=%, fk=%, chk=%, uq=%, trig=%, seq=%).',
        post_tbl, post_pk, post_fk, post_chk, post_uq, post_trig, post_seq;
END $$;

-- MAC DINH ROLLBACK DE KHONG THAY DOI DATABASE KHI CHUA DUOC DUYET
ROLLBACK;
-- COMMIT;
