-- MERGE09_audit.sql (READ-ONLY)
-- Kiem tra hien trang database truoc khi nang cap 033_vaccination_courses_reminders va dong bo vaccine.

BEGIN READ ONLY;

SELECT current_database() AS database_name, current_user AS db_user, now() AS audited_at;

-- 1. Kiem tra dieu kien tien quyet cac bang bat buoc
SELECT
    req.schema_name,
    req.table_name,
    (t.table_name IS NOT NULL) AS exists_in_db
FROM (VALUES
    ('medical', 'species'),
    ('medical', 'pets'),
    ('medical', 'vaccines'),
    ('medical', 'vaccinationRecords'),
    ('clinic', 'veterinarians'),
    ('booking', 'appointments'),
    ('notification', 'notifications'),
    ('inventory', 'products'),
    ('inventory', 'productBatches')
) AS req(schema_name, table_name)
LEFT JOIN information_schema.tables t
    ON t.table_schema = req.schema_name AND t.table_name = req.table_name
ORDER BY req.schema_name, req.table_name;

-- 2. Kiem tra trang thai migration 033 hien tai
SELECT
    EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'medical' AND table_name = 'vaccinationCourses'
    ) AS has_vaccination_courses_table,
    EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'medical' AND table_name = 'vaccines' AND column_name = 'speciesID'
    ) AS has_vaccines_species_id,
    EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'medical' AND table_name = 'vaccines' AND column_name = 'primaryDoseCount'
    ) AS has_vaccines_primary_dose_count,
    EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'medical' AND table_name = 'vaccinationRecords' AND column_name = 'courseID'
    ) AS has_vr_course_id,
    EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'notification' AND table_name = 'notifications' AND column_name = 'emailDelivery'
    ) AS has_notifications_email_delivery;

-- 3. Kiem tra danh muc loai (species)
SELECT "speciesID", name, "isActive"
FROM medical.species
ORDER BY "speciesID";

-- 4. Kiem tra 6 vaccine DATA02, lien ket kho va du lieu tiem phong tham chieu
SELECT
    v."vaccineID",
    v.name,
    v.manufacturer,
    v."recommendedIntervalDays",
    v."isActive",
    v."stockProductID",
    p."productCode",
    (SELECT COUNT(*) FROM medical."vaccinationRecords" vr WHERE vr."vaccineID" = v."vaccineID") AS vaccination_record_count,
    (SELECT COUNT(*) FROM inventory."productBatches" pb WHERE pb."productID" = v."stockProductID") AS batch_count
FROM medical.vaccines v
LEFT JOIN inventory.products p ON p."productID" = v."stockProductID"
ORDER BY v."vaccineID";

-- 5. Thong ke nhanh so luong ban ghi nghiep vu quan trong
SELECT 'auth.users' AS table_name, COUNT(*) AS row_count FROM auth.users
UNION ALL SELECT 'medical.ownerProfiles', COUNT(*) FROM medical."ownerProfiles"
UNION ALL SELECT 'medical.pets', COUNT(*) FROM medical.pets
UNION ALL SELECT 'booking.appointments', COUNT(*) FROM booking.appointments
UNION ALL SELECT 'medical.medicalVisits', COUNT(*) FROM medical."medicalVisits"
UNION ALL SELECT 'medical.vaccines', COUNT(*) FROM medical.vaccines
UNION ALL SELECT 'medical.vaccinationRecords', COUNT(*) FROM medical."vaccinationRecords"
UNION ALL SELECT 'medical.followUps', COUNT(*) FROM medical."followUps"
UNION ALL SELECT 'inventory.products', COUNT(*) FROM inventory.products
UNION ALL SELECT 'inventory.productBatches', COUNT(*) FROM inventory."productBatches"
UNION ALL SELECT 'inventory.inventoryTransactions', COUNT(*) FROM inventory."inventoryTransactions"
UNION ALL SELECT 'billing.orders', COUNT(*) FROM billing.orders
UNION ALL SELECT 'billing.invoices', COUNT(*) FROM billing.invoices
UNION ALL SELECT 'notification.notifications', COUNT(*) FROM notification.notifications
ORDER BY table_name;

ROLLBACK;
