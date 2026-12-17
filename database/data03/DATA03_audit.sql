-- ============================================================================
-- DATA03_audit.sql — KIEM TRA DAU VAO CHI DOC TRUOC KHI CHAY DATA03
-- ============================================================================
BEGIN READ ONLY;

SELECT current_database() AS database_name,
       (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS total_tables;

SELECT
    (SELECT COUNT(*) FROM auth.users) AS users_cnt,
    (SELECT COUNT(*) FROM clinic."clinicStaff") AS staff_cnt,
    (SELECT COUNT(*) FROM clinic.veterinarians) AS vets_cnt,
    (SELECT COUNT(*) FROM medical."ownerProfiles") AS owners_cnt,
    (SELECT COUNT(*) FROM medical.pets) AS pets_cnt,
    (SELECT COUNT(*) FROM medical.species) AS species_cnt,
    (SELECT COUNT(*) FROM medical.breeds) AS breeds_cnt,
    (SELECT COUNT(*) FROM inventory.products WHERE status='ACTIVE') AS active_skus,
    (SELECT COUNT(*) FROM inventory.products WHERE status='INACTIVE') AS inactive_skus,
    (SELECT COUNT(*) FROM inventory."medicineProfiles") AS med_profiles,
    (SELECT COUNT(*) FROM medical.vaccines WHERE "isActive"=TRUE) AS active_vaccines,
    (SELECT COUNT(*) FROM inventory.suppliers WHERE status='ACTIVE') AS active_suppliers,
    (SELECT COUNT(*) FROM clinic.services WHERE status='ACTIVE') AS active_services,
    (SELECT COUNT(*) FROM billing."shopVouchers") AS vouchers_cnt,
    (SELECT COUNT(*) FROM inventory."productBatches") AS batches_cnt,
    (SELECT COUNT(*) FROM billing.orders) AS orders_cnt,
    (SELECT COUNT(*) FROM booking.appointments) AS appointments_cnt,
    (SELECT COUNT(*) FROM medical."medicalVisits") AS visits_cnt;

COMMIT;
