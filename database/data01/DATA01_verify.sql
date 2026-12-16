-- ============================================================================
-- DATA01_verify.sql (DATA01_FINAL — Phuong an A)
-- STRICTLY READ-ONLY VERIFICATION AFTER CLEANUP (khong co bang archive trong DB)
-- ============================================================================

BEGIN READ ONLY;

-- 1. Kiem tra tong quan metadata (93 bang, 93 PK, 196 FK, 859 CHECK, 57 UNIQUE, 17 trigger, 65 sequence)
SELECT
    (SELECT COUNT(*) FROM information_schema.tables
     WHERE table_type = 'BASE TABLE' AND table_schema NOT IN ('pg_catalog', 'information_schema')) AS total_tables_93,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'PRIMARY KEY' AND table_schema NOT IN ('pg_catalog', 'information_schema')) AS pk_93,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'FOREIGN KEY' AND table_schema NOT IN ('pg_catalog', 'information_schema')) AS fk_196,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'CHECK' AND table_schema NOT IN ('pg_catalog', 'information_schema')) AS chk_859,
    (SELECT COUNT(*) FROM information_schema.table_constraints
     WHERE constraint_type = 'UNIQUE' AND table_schema NOT IN ('pg_catalog', 'information_schema')) AS uq_57,
    (SELECT COUNT(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog', 'information_schema')) AS user_triggers_17,
    (SELECT COUNT(*) FROM pg_sequences
     WHERE schemaname NOT IN ('pg_catalog', 'information_schema')) AS sequences_65;

-- 2. Kiem tra du lieu 14 bang goc PHAI CON NGUYEN VEN
SELECT
    (SELECT COUNT(*) FROM auth.users) AS users_16,
    (SELECT COUNT(*) FROM auth.roles) AS roles_5,
    (SELECT COUNT(*) FROM auth.permissions) AS permissions_83,
    (SELECT COUNT(*) FROM auth."rolePermissions") AS role_perms_83,
    (SELECT COUNT(*) FROM auth."userRoles") AS user_roles_14,
    (SELECT COUNT(*) FROM auth."customerActivationLinks") AS act_links_3,
    (SELECT COUNT(*) FROM clinic."clinicStaff") AS staff_7,
    (SELECT COUNT(*) FROM clinic.veterinarians) AS vets_5,
    (SELECT COUNT(*) FROM medical."ownerProfiles") AS owners_5,
    (SELECT COUNT(*) FROM medical.species) AS species_6,
    (SELECT COUNT(*) FROM medical.breeds) AS breeds_33,
    (SELECT COUNT(*) FROM medical.pets) AS pets_4,
    (SELECT COUNT(*) FROM billing."ownerAddresses") AS addresses_2,
    (SELECT COUNT(*) FROM audit.events) AS audit_events_87;

-- 3. Kiem tra chi tiet 4 thu cung duoc giu lai (Mimi, Momo, Mumu, Mimu)
SELECT "petID", "ownerID", "petCode", name, "photoUrl", "isTemporary"
FROM medical.pets
ORDER BY "petID";

-- 4. Kiem tra TOAN BO 57 bang nghiep vu / du lieu test da sach (= 0)
SELECT table_schema, table_name,
    (xpath('/row/cnt/text()', query_to_xml(
        format('SELECT count(*) AS cnt FROM %I.%I', table_schema, table_name),
        false, true, ''
    )))[1]::text::bigint AS remaining_rows
FROM information_schema.tables
WHERE table_type = 'BASE TABLE'
  AND (
      (table_schema = 'notification' AND table_name = 'notifications')
   OR (table_schema = 'clinic' AND table_name IN ('leaveCoveragePlans', 'leaveImpacts', 'staffLeaveDays', 'staffLeaves'))
   OR (table_schema = 'booking' AND table_name IN ('queueEntries', 'appointmentRequests', 'appointments'))
   OR (table_schema = 'medical' AND table_name IN (
          'diagnosticResultItems', 'performedServices', 'diagnosticOrders',
          'prescriptionItems', 'prescriptions', 'vaccinationRecords',
          'followUps', 'visitVeterinarians', 'medicalVisits', 'petWeightHistory'
      ))
   OR (table_schema = 'inventory' AND table_name IN ('inventoryTransactions', 'productBatches'))
   OR (table_schema = 'billing' AND table_name IN (
          'invoiceReconciliations', 'invoiceRefunds', 'invoiceAdjustmentEvents',
          'invoiceAdjustmentItems', 'invoiceAdjustments', 'invoiceStockAllocations',
          'invoiceOrders', 'payments', 'posTransferEvents', 'posTransfers',
          'cancelledInvoiceRefs', 'invoiceItems', 'invoices',
          'shopReturnReconciliations', 'shopReturnLotInspections', 'shopReturnRefunds',
          'shopReturnEvents', 'shopReturnEvidence', 'shopReturnItems', 'shopReturnRequests',
          'orderReturnInspections', 'sepayPaymentExceptions', 'paymentTransactions',
          'orderRefunds', 'orderCancelRequests', 'pickupExtensions', 'shippingEvents',
          'shopOrderVoucherAllocations', 'shopOrderVouchers', 'ownerVouchers',
          'orderStockReservations', 'orderItems', 'orders',
          'cartItems', 'carts', 'cartMergeReceipts', 'wishlistItems'
      ))
  )
ORDER BY table_schema, table_name;

-- 5. Kiem tra toan bo 17 trigger nguoi dung da o trang thai 'O'
SELECT
    n.nspname || '.' || c.relname AS table_name,
    t.tgname AS trigger_name,
    t.tgenabled
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND n.nspname NOT IN ('pg_catalog', 'information_schema')
ORDER BY table_name, trigger_name;

-- 6. Kiem tra du lieu mo coi (orphan check)
SELECT
    (SELECT COUNT(*) FROM auth."userRoles" ur
     LEFT JOIN auth.users u ON u."userID" = ur."userID"
     LEFT JOIN auth.roles r ON r."roleID" = ur."roleID"
     WHERE u."userID" IS NULL OR r."roleID" IS NULL) AS orphan_user_roles,
    (SELECT COUNT(*) FROM medical.pets p
     LEFT JOIN medical."ownerProfiles" o ON o."ownerID" = p."ownerID"
     LEFT JOIN medical.species s ON s."speciesID" = p."speciesID"
     WHERE o."ownerID" IS NULL OR s."speciesID" IS NULL) AS orphan_pets,
    (SELECT COUNT(*) FROM clinic.veterinarians v
     LEFT JOIN clinic."clinicStaff" cs ON cs."staffID" = v."staffID"
     WHERE cs."staffID" IS NULL) AS orphan_vets;

COMMIT;
