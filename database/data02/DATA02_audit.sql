-- ============================================================================
-- DATA02_audit.sql — STRICTLY READ-ONLY PRE-CHECK BEFORE DATA02
-- ============================================================================

BEGIN READ ONLY;

SELECT current_database() AS database_name, current_user AS db_user;

-- 1. Kiem tra dieu kien sau DATA01 (cac bang nghiep vu phai = 0)
SELECT
    (SELECT COUNT(*) FROM auth.users) AS users_16,
    (SELECT COUNT(*) FROM medical.pets) AS pets_4,
    (SELECT COUNT(*) FROM clinic."clinicStaff") AS staff_7,
    (SELECT COUNT(*) FROM clinic.veterinarians) AS vets_5,
    (SELECT COUNT(*) FROM billing.orders) AS orders_0,
    (SELECT COUNT(*) FROM billing.invoices) AS invoices_0,
    (SELECT COUNT(*) FROM inventory."productBatches") AS batches_0,
    (SELECT COUNT(*) FROM inventory."inventoryTransactions") AS inv_tx_0,
    (SELECT COUNT(*) FROM booking.appointments) AS appts_0,
    (SELECT COUNT(*) FROM medical."medicalVisits") AS visits_0;

-- 2. So ban ghi hien tai cua 18 bang DATA02 + 3 bang lich lam viec (chi doc)
SELECT
    (SELECT COUNT(*) FROM inventory."productGroups") AS product_groups,
    (SELECT COUNT(*) FROM inventory."productCategories") AS product_categories,
    (SELECT COUNT(*) FROM inventory.products) AS products,
    (SELECT COUNT(*) FROM inventory."medicineProfiles") AS medicine_profiles,
    (SELECT COUNT(*) FROM inventory."productSpecies") AS product_species,
    (SELECT COUNT(*) FROM inventory."productPriceChanges") AS price_changes,
    (SELECT COUNT(*) FROM inventory.suppliers) AS suppliers,
    (SELECT COUNT(*) FROM medical.vaccines) AS vaccines,
    (SELECT COUNT(*) FROM clinic.specialties) AS specialties,
    (SELECT COUNT(*) FROM clinic."serviceCategories") AS service_categories,
    (SELECT COUNT(*) FROM clinic.services) AS services,
    (SELECT COUNT(*) FROM clinic."servicePrices") AS service_prices,
    (SELECT COUNT(*) FROM clinic."serviceSpecialties") AS service_specialties,
    (SELECT COUNT(*) FROM clinic."veterinarianServices") AS vet_services,
    (SELECT COUNT(*) FROM clinic."veterinarianSpecialties") AS vet_specialties,
    (SELECT COUNT(*) FROM billing."shopVouchers") AS shop_vouchers,
    (SELECT COUNT(*) FROM billing."shopVoucherCategories") AS voucher_cats,
    (SELECT COUNT(*) FROM billing."shopVoucherProducts") AS voucher_prods,
    (SELECT COUNT(*) FROM clinic."scheduleTeams") AS schedule_teams,
    (SELECT COUNT(*) FROM clinic."scheduleTeamRules") AS schedule_rules,
    (SELECT COUNT(*) FROM clinic."workingSchedules") AS working_schedules;

-- 3. Danh sach danh muc cu can chuan hoa
SELECT "productID", "productCode", name, "categoryID", "salePrice", "onlineSalePolicy", "isPublished", status
FROM inventory.products ORDER BY "productID";

SELECT "vaccineID", name, "stockProductID", "isActive" FROM medical.vaccines ORDER BY "vaccineID";
SELECT "serviceID", "serviceCode", name, price, "isBookable", "isEmergency", status FROM clinic.services ORDER BY "serviceID";
SELECT "voucherID", code, name, kind, "isActive" FROM billing."shopVouchers" ORDER BY "voucherID";

COMMIT;
