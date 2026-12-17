-- ============================================================================
-- DATA04_audit.sql — KIEM TRA DAU VAO CHI DOC TRUOC KHI CHAY DATA04
-- ============================================================================
BEGIN READ ONLY;

SELECT current_database() AS database_name,
       (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS total_tables;

SELECT
    (SELECT COUNT(*) FROM medical."ownerProfiles") AS owners_cnt,
    (SELECT COUNT(*) FROM medical.pets) AS pets_cnt,
    (SELECT COUNT(*) FROM billing."ownerAddresses") AS addresses_cnt,
    (SELECT COUNT(*) FROM clinic."workingSchedules") AS schedules_cnt,
    (SELECT COUNT(*) FROM clinic."staffLeaves") AS leaves_cnt,
    (SELECT COUNT(*) FROM inventory."productBatches") AS batches_cnt,
    (SELECT COUNT(*) FROM inventory."inventoryTransactions") AS inv_tx_cnt,
    (SELECT COUNT(*) FROM billing."ownerVouchers") AS owner_vouchers_cnt,
    (SELECT COUNT(*) FROM booking.appointments) AS appointments_cnt,
    (SELECT COUNT(*) FROM medical."medicalVisits") AS visits_cnt,
    (SELECT COUNT(*) FROM billing.orders) AS orders_cnt,
    (SELECT COUNT(*) FROM billing.invoices) AS invoices_cnt;

COMMIT;
