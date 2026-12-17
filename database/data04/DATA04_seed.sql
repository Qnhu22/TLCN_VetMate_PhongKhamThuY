-- ============================================================================
-- DATA04_seed.sql — DU LIEU NGHIEP VU LIEN KET VETMATE (ROLLBACK DEFAULT)
-- Database muc tieu: vetmate_integration (sau khi da nghiem thu DATA03)
-- KHONG tu COMMIT. Chi doi ROLLBACK; thanh COMMIT; sau khi duyet & chay thu.
-- ============================================================================

BEGIN;

-- 0. Kiem tra dung database, trang thai DATA03 sach & chong chay lap
DO $$
BEGIN
    IF current_database() <> 'vetmate_integration' THEN
        RAISE EXCEPTION 'ABORT: Sai database (%), phai la vetmate_integration!', current_database();
    END IF;
    IF (SELECT COUNT(*) FROM medical."ownerProfiles") < 25 OR (SELECT COUNT(*) FROM inventory."productBatches") < 110 THEN
        RAISE EXCEPTION 'ABORT: Database chua co du lieu nen DATA03!';
    END IF;
    IF EXISTS (SELECT 1 FROM booking.appointments WHERE "appointmentCode" LIKE 'APT-D04-%') OR EXISTS (SELECT 1 FROM billing.orders WHERE "orderCode" LIKE 'ORD-D04-%') THEN
        RAISE EXCEPTION 'ABORT: DATA04 da duoc ap dung truoc do!';
    END IF;
END $$;

CREATE TEMP TABLE _d4_snap_meta ON COMMIT DROP AS
SELECT (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS tbl_cnt,
       (SELECT COUNT(*) FROM pg_constraint WHERE contype='f' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS fk_cnt,
       (SELECT COUNT(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog','information_schema')) AS trig_cnt;
CREATE TEMP TABLE _d4_snap_0 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "auth"."users" t ORDER BY "userID";
CREATE TEMP TABLE _d4_snap_1 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "auth"."roles" t ORDER BY "roleID";
CREATE TEMP TABLE _d4_snap_2 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "auth"."permissions" t ORDER BY "permissionID";
CREATE TEMP TABLE _d4_snap_3 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."clinicStaff" t ORDER BY "staffID";
CREATE TEMP TABLE _d4_snap_4 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."veterinarians" t ORDER BY "veterinarianID";
CREATE TEMP TABLE _d4_snap_5 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "inventory"."products" t ORDER BY "productID";
CREATE TEMP TABLE _d4_snap_6 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "inventory"."medicineProfiles" t ORDER BY "medicineProfileID";
CREATE TEMP TABLE _d4_snap_7 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "inventory"."suppliers" t ORDER BY "supplierID";
CREATE TEMP TABLE _d4_snap_8 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "medical"."vaccines" t ORDER BY "vaccineID";
CREATE TEMP TABLE _d4_snap_9 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "clinic"."services" t ORDER BY "serviceID";
CREATE TEMP TABLE _d4_snap_10 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "billing"."shopVouchers" t ORDER BY "voucherID";
CREATE TEMP TABLE _d4_snap_11 ON COMMIT DROP AS SELECT to_jsonb(t) AS row_j FROM "audit"."events" t ORDER BY "eventID";

-- A. DAT LICH, HANG DOI, HO SO KHAM, XET NGHIEM, DON THUOC, TIEM PHONG, TAI KHAM, HOA DON KHAM
DO $$
DECLARE
    v_apt_id bigint; v_vis_id bigint; v_diag_id bigint; v_rx_id bigint; v_rxi_id bigint; v_vac_id bigint;
    v_ps_id bigint; v_dps_id bigint;
    v_inv_id bigint; v_ii_id bigint; v_bid bigint; v_staff_rec bigint; v_staff_vet bigint; v_uid bigint; v_oid bigint; v_pid bigint;
    v_fu_apt_id bigint;
BEGIN
    SELECT "staffID" INTO v_staff_rec FROM clinic."clinicStaff" WHERE "staffCode"='LT31';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0001', 1, 5, 1, 'EMERGENCY', 'URGENT', '2026-12-06'::date, '08:00:00'::time, NULL, 'Nôn nhiều, có dấu hiệu mất nước', 'COMPLETED', v_staff_rec, '2026-12-06T08:00:00+07:00'::timestamptz - interval '1 day', '2026-12-06T08:00:00+07:00'::timestamptz, v_uid, '2026-12-06T08:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-06'::date, 1, '2026-12-06T08:00:00+07:00'::timestamptz, '2026-12-06T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-06T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-06T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 1, '2026-12-06'::date, 'VIS-D04-0001', 'Nôn nhiều, có dấu hiệu mất nước', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Nôn nhiều, có dấu hiệu mất nước (ca cấp cứu mô phỏng)', 'Nôn nhiều, có dấu hiệu mất nước (ca cấp cứu mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-06T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-06T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 5, NULL, 'PRIMARY', v_vis_id, '2026-12-06T08:30:00+07:00'::timestamptz, 32, 300000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 1, v_staff_vet, 'COMPLETED', '2026-12-06T08:00:00+07:00'::timestamptz + interval '6 minutes', '2026-12-06T08:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-06T08:00:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (1, v_vis_id, 9, 1, '2026-12-06'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 180000, 'Felocell 4')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-06T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0001');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 1, v_staff_rec, '2026-12-06T08:30:00+07:00'::timestamptz, 'ISSUED', 660000, 'CLINIC', '2026-12-06T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiếp nhận cấp cứu thú cưng', 1, 300000, 300000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Felocell 4', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 660000, 'SUCCESS', 'CASH', '2026-12-06T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=13;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0002', 4, 5, 2, 'EMERGENCY', 'URGENT', '2026-11-29'::date, '08:30:00'::time, NULL, 'Chấn thương nhẹ bàn chân sau khi té', 'COMPLETED', v_staff_rec, '2026-11-29T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-29T08:30:00+07:00'::timestamptz, v_uid, '2026-11-29T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-29'::date, 1, '2026-11-29T08:30:00+07:00'::timestamptz, '2026-11-29T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-29T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 4, '2026-11-29'::date, 'VIS-D04-0002', 'Chấn thương nhẹ bàn chân sau khi té', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Chấn thương nhẹ bàn chân sau khi té (ca cấp cứu mô phỏng)', 'Chấn thương nhẹ bàn chân sau khi té (ca cấp cứu mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-29T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 5, NULL, 'PRIMARY', v_vis_id, '2026-11-29T09:00:00+07:00'::timestamptz, 32, 300000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 2, v_staff_vet, 'COMPLETED', '2026-11-29T08:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-29T08:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-29T08:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0001', '2026-11-29T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 116, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-29T09:00:00+07:00'::timestamptz, 'DATA04-RX-0001-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 13, v_staff_rec, '2026-11-29T09:00:00+07:00'::timestamptz, 'ISSUED', 616000, 'CLINIC', '2026-11-29T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiếp nhận cấp cứu thú cưng', 1, 300000, 300000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Men Vi Sinh Tiêu Hóa Thú Cưng Bio-Pro (Gói 5g)', 2, 18000, 36000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 616000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-29T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0003', 73, 5, 3, 'EMERGENCY', 'URGENT', '2026-11-22'::date, '09:00:00'::time, NULL, 'Khó thở nhẹ sau vận động', 'COMPLETED', v_staff_rec, '2026-11-22T09:00:00+07:00'::timestamptz - interval '1 day', '2026-11-22T09:00:00+07:00'::timestamptz, v_uid, '2026-11-22T09:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-22'::date, 1, '2026-11-22T09:00:00+07:00'::timestamptz, '2026-11-22T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-22T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-22T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 73, '2026-11-22'::date, 'VIS-D04-0003', 'Khó thở nhẹ sau vận động', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Khó thở nhẹ sau vận động (ca cấp cứu mô phỏng)', 'Khó thở nhẹ sau vận động (ca cấp cứu mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-22T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-22T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 5, NULL, 'PRIMARY', v_vis_id, '2026-11-22T09:30:00+07:00'::timestamptz, 32, 300000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 3, v_staff_vet, 'COMPLETED', '2026-11-22T09:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-22T09:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-22T09:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-003-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (73, v_vis_id, 8, 3, '2026-11-22'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-003-L1', '2026-11-29'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 150000, 'Nobivac DHPPi')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-22T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0003');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 37, v_staff_rec, '2026-11-22T09:30:00+07:00'::timestamptz, 'ISSUED', 570000, 'CLINIC', '2026-11-22T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiếp nhận cấp cứu thú cưng', 1, 300000, 300000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Nobivac DHPPi', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 570000, 'SUCCESS', 'CASH', '2026-11-22T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0004', 76, 5, 4, 'EMERGENCY', 'URGENT', '2026-11-15'::date, '09:30:00'::time, NULL, 'Nghi nuốt dị vật đồ chơi nhỏ', 'COMPLETED', v_staff_rec, '2026-11-15T09:30:00+07:00'::timestamptz - interval '1 day', '2026-11-15T09:30:00+07:00'::timestamptz, v_uid, '2026-11-15T09:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-15'::date, 1, '2026-11-15T09:30:00+07:00'::timestamptz, '2026-11-15T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-15T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-15T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 76, '2026-11-15'::date, 'VIS-D04-0004', 'Nghi nuốt dị vật đồ chơi nhỏ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Nghi nuốt dị vật đồ chơi nhỏ (ca cấp cứu mô phỏng)', 'Nghi nuốt dị vật đồ chơi nhỏ (ca cấp cứu mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-15T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-15T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 5, NULL, 'PRIMARY', v_vis_id, '2026-11-15T10:00:00+07:00'::timestamptz, 32, 300000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 4, v_staff_vet, 'COMPLETED', '2026-11-15T09:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-15T09:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-15T09:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 39, v_staff_rec, '2026-11-15T10:00:00+07:00'::timestamptz, 'ISSUED', 500000, 'CLINIC', '2026-11-15T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiếp nhận cấp cứu thú cưng', 1, 300000, 300000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 500000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-15T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0005', 79, 5, 1, 'EMERGENCY', 'URGENT', '2026-11-08'::date, '10:00:00'::time, NULL, 'Tiêu chảy cấp kèm mệt lả', 'COMPLETED', v_staff_rec, '2026-11-08T10:00:00+07:00'::timestamptz - interval '1 day', '2026-11-08T10:00:00+07:00'::timestamptz, v_uid, '2026-11-08T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-08'::date, 1, '2026-11-08T10:00:00+07:00'::timestamptz, '2026-11-08T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-08T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-08T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 79, '2026-11-08'::date, 'VIS-D04-0005', 'Tiêu chảy cấp kèm mệt lả', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Tiêu chảy cấp kèm mệt lả (ca cấp cứu mô phỏng)', 'Tiêu chảy cấp kèm mệt lả (ca cấp cứu mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-08T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-08T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 5, NULL, 'PRIMARY', v_vis_id, '2026-11-08T10:30:00+07:00'::timestamptz, 32, 300000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 1, v_staff_vet, 'COMPLETED', '2026-11-08T10:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-08T10:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-08T10:00:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 40, v_staff_rec, '2026-11-08T10:30:00+07:00'::timestamptz, 'ISSUED', 480000, 'CLINIC', '2026-11-08T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiếp nhận cấp cứu thú cưng', 1, 300000, 300000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 480000, 'SUCCESS', 'CASH', '2026-11-08T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=46;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0006', 93, 34, 3, 'WALK_IN', 'NORMAL', '2026-12-14'::date, '10:30:00'::time, NULL, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-12-14T10:30:00+07:00'::timestamptz - interval '1 day', '2026-12-14T10:30:00+07:00'::timestamptz, v_uid, '2026-12-14T10:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-14'::date, 1, '2026-12-14T10:30:00+07:00'::timestamptz, '2026-12-14T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-14T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-14T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 93, '2026-12-14'::date, 'VIS-D04-0006', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-14T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-14T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-12-14T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 3, v_staff_vet, 'COMPLETED', '2026-12-14T10:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-14T10:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-14T10:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0002', '2026-12-14T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 111, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-14T11:00:00+07:00'::timestamptz, 'DATA04-RX-0002-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 46, v_staff_rec, '2026-12-14T11:00:00+07:00'::timestamptz, 'ISSUED', 438000, 'CLINIC', '2026-12-14T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Drontal Cho Mèo (Viên 4kg)', 1, 38000, 38000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 438000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-14T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=49;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0007', 98, 1, 1, 'WALK_IN', 'NORMAL', '2026-12-11'::date, '08:00:00'::time, NULL, 'Khám sức khỏe tổng quát định kỳ', 'COMPLETED', v_staff_rec, '2026-12-11T08:00:00+07:00'::timestamptz - interval '1 day', '2026-12-11T08:00:00+07:00'::timestamptz, v_uid, '2026-12-11T08:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-11'::date, 1, '2026-12-11T08:00:00+07:00'::timestamptz, '2026-12-11T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-11T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-11T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 98, '2026-12-11'::date, 'VIS-D04-0007', 'Khám sức khỏe tổng quát định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Khỏe mạnh bình thường', 'Khỏe mạnh bình thường', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-11T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-11T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 1, NULL, 'PRIMARY', v_vis_id, '2026-12-11T08:30:00+07:00'::timestamptz, 28, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 1, v_staff_vet, 'COMPLETED', '2026-12-11T08:00:00+07:00'::timestamptz + interval '6 minutes', '2026-12-11T08:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-11T08:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 1, 'RX-D04-0003', '2026-12-11T08:30:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 17, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-11T08:30:00+07:00'::timestamptz, 'DATA04-RX-0003-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 49, v_staff_rec, '2026-12-11T08:30:00+07:00'::timestamptz, 'ISSUED', 425000, 'CLINIC', '2026-12-11T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám sức khỏe tổng quát', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Advocate Nhỏ Gáy Cho Mèo (<4kg - Tuýp 0.4ml)', 1, 185000, 185000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 425000, 'SUCCESS', 'CASH', '2026-12-11T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=54;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0008', 103, 2, 2, 'WALK_IN', 'NORMAL', '2026-12-08'::date, '08:30:00'::time, NULL, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-12-08T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-08T08:30:00+07:00'::timestamptz, v_uid, '2026-12-08T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-08'::date, 1, '2026-12-08T08:30:00+07:00'::timestamptz, '2026-12-08T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-08T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-08T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 103, '2026-12-08'::date, 'VIS-D04-0008', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-08T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-08T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-12-08T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 2, v_staff_vet, 'COMPLETED', '2026-12-08T08:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-08T08:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-08T08:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0004', '2026-12-08T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 110, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-08T09:00:00+07:00'::timestamptz, 'DATA04-RX-0004-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 54, v_staff_rec, '2026-12-08T09:00:00+07:00'::timestamptz, 'ISSUED', 575000, 'CLINIC', '2026-12-08T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Revolution Plus Nhỏ Gáy Cho Mèo (2.5-5kg - Tuýp 0.5ml)', 1, 215000, 215000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 575000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-08T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=57;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0009', 108, 23, 4, 'WALK_IN', 'NORMAL', '2026-12-05'::date, '09:00:00'::time, NULL, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-12-05T09:00:00+07:00'::timestamptz - interval '1 day', '2026-12-05T09:00:00+07:00'::timestamptz, v_uid, '2026-12-05T09:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-05'::date, 1, '2026-12-05T09:00:00+07:00'::timestamptz, '2026-12-05T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-05T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-05T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 108, '2026-12-05'::date, 'VIS-D04-0009', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-05T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-05T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-12-05T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 4, v_staff_vet, 'COMPLETED', '2026-12-05T09:00:00+07:00'::timestamptz + interval '6 minutes', '2026-12-05T09:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-05T09:00:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (108, v_vis_id, 1, 4, '2026-12-05'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 160000, 'Vanguard Plus 5')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-05T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0009');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 57, v_staff_rec, '2026-12-05T09:30:00+07:00'::timestamptz, 'ISSUED', 500000, 'CLINIC', '2026-12-05T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 500000, 'SUCCESS', 'CASH', '2026-12-05T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0010', 1, 24, 5, 'WALK_IN', 'NORMAL', '2026-12-02'::date, '09:30:00'::time, NULL, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-12-02T09:30:00+07:00'::timestamptz - interval '1 day', '2026-12-02T09:30:00+07:00'::timestamptz, v_uid, '2026-12-02T09:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-02'::date, 1, '2026-12-02T09:30:00+07:00'::timestamptz, '2026-12-02T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-02T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-02T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 1, '2026-12-02'::date, 'VIS-D04-0010', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-02T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-02T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-12-02T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 5, v_staff_vet, 'COMPLETED', '2026-12-02T09:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-02T09:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-02T09:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0005', '2026-12-02T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 112, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-02T10:00:00+07:00'::timestamptz, 'DATA04-RX-0005-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 1, v_staff_rec, '2026-12-02T10:00:00+07:00'::timestamptz, 'ISSUED', 454000, 'CLINIC', '2026-12-02T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Synulox 50mg (Chó & Mèo)', 2, 12000, 24000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 454000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-02T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0011', 72, 25, 1, 'WALK_IN', 'NORMAL', '2026-11-29'::date, '10:00:00'::time, NULL, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-11-29T10:00:00+07:00'::timestamptz - interval '1 day', '2026-11-29T10:00:00+07:00'::timestamptz, v_uid, '2026-11-29T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-29'::date, 2, '2026-11-29T10:00:00+07:00'::timestamptz, '2026-11-29T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-29T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 72, '2026-11-29'::date, 'VIS-D04-0011', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-29T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-11-29T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 1, v_staff_vet, 'COMPLETED', '2026-11-29T10:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-29T10:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-29T10:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (72, v_vis_id, 10, 1, '2026-11-29'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-002-L1', '2026-12-06'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 230000, 'Purevax RCPCh')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-29T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0011');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 37, v_staff_rec, '2026-11-29T10:30:00+07:00'::timestamptz, 'ISSUED', 450000, 'CLINIC', '2026-11-29T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Purevax RCPCh', 1, 230000, 230000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 450000, 'SUCCESS', 'CASH', '2026-11-29T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0012', 77, 34, 3, 'WALK_IN', 'NORMAL', '2026-11-26'::date, '10:30:00'::time, NULL, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-11-26T10:30:00+07:00'::timestamptz - interval '1 day', '2026-11-26T10:30:00+07:00'::timestamptz, v_uid, '2026-11-26T10:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-26'::date, 1, '2026-11-26T10:30:00+07:00'::timestamptz, '2026-11-26T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-26T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-26T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 77, '2026-11-26'::date, 'VIS-D04-0012', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-26T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-26T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-11-26T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 3, v_staff_vet, 'COMPLETED', '2026-11-26T10:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-26T10:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-26T10:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0006', '2026-11-26T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 14, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-26T11:00:00+07:00'::timestamptz, 'DATA04-RX-0006-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 39, v_staff_rec, '2026-11-26T11:00:00+07:00'::timestamptz, 'ISSUED', 485000, 'CLINIC', '2026-11-26T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'NexGard 28.3mg (Chó 4-10kg)', 1, 165000, 165000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 485000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-26T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0013', 82, 1, 1, 'WALK_IN', 'NORMAL', '2026-11-23'::date, '08:00:00'::time, NULL, 'Khám sức khỏe tổng quát định kỳ', 'COMPLETED', v_staff_rec, '2026-11-23T08:00:00+07:00'::timestamptz - interval '1 day', '2026-11-23T08:00:00+07:00'::timestamptz, v_uid, '2026-11-23T08:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-23'::date, 1, '2026-11-23T08:00:00+07:00'::timestamptz, '2026-11-23T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-23T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-23T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 82, '2026-11-23'::date, 'VIS-D04-0013', 'Khám sức khỏe tổng quát định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Khỏe mạnh bình thường', 'Khỏe mạnh bình thường', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-23T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-23T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 1, NULL, 'PRIMARY', v_vis_id, '2026-11-23T08:30:00+07:00'::timestamptz, 28, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 1, v_staff_vet, 'COMPLETED', '2026-11-23T08:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-23T08:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-23T08:00:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 1, 'RX-D04-0007', '2026-11-23T08:30:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 111, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-23T08:30:00+07:00'::timestamptz, 'DATA04-RX-0007-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 41, v_staff_rec, '2026-11-23T08:30:00+07:00'::timestamptz, 'ISSUED', 338000, 'CLINIC', '2026-11-23T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám sức khỏe tổng quát', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Drontal Cho Mèo (Viên 4kg)', 1, 38000, 38000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 338000, 'SUCCESS', 'CASH', '2026-11-23T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=44;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0014', 87, 2, 5, 'WALK_IN', 'NORMAL', '2026-11-20'::date, '08:30:00'::time, NULL, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-11-20T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-20T08:30:00+07:00'::timestamptz, v_uid, '2026-11-20T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-20'::date, 1, '2026-11-20T08:30:00+07:00'::timestamptz, '2026-11-20T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-20T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-20T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 87, '2026-11-20'::date, 'VIS-D04-0014', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-20T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-20T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-11-20T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 5, v_staff_vet, 'COMPLETED', '2026-11-20T08:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-20T08:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-20T08:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0008', '2026-11-20T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 116, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-20T09:00:00+07:00'::timestamptz, 'DATA04-RX-0008-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 44, v_staff_rec, '2026-11-20T09:00:00+07:00'::timestamptz, 'ISSUED', 476000, 'CLINIC', '2026-11-20T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Men Vi Sinh Tiêu Hóa Thú Cưng Bio-Pro (Gói 5g)', 2, 18000, 36000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 476000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-20T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=46;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0015', 92, 23, 4, 'WALK_IN', 'NORMAL', '2026-11-17'::date, '09:00:00'::time, NULL, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-11-17T09:00:00+07:00'::timestamptz - interval '1 day', '2026-11-17T09:00:00+07:00'::timestamptz, v_uid, '2026-11-17T09:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-17'::date, 1, '2026-11-17T09:00:00+07:00'::timestamptz, '2026-11-17T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-17T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-17T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 92, '2026-11-17'::date, 'VIS-D04-0015', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-17T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-17T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-11-17T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 4, v_staff_vet, 'COMPLETED', '2026-11-17T09:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-17T09:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-17T09:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 46, v_staff_rec, '2026-11-17T09:30:00+07:00'::timestamptz, 'ISSUED', 280000, 'CLINIC', '2026-11-17T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 280000, 'SUCCESS', 'CASH', '2026-11-17T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=49;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0016', 97, 24, 2, 'WALK_IN', 'NORMAL', '2026-11-14'::date, '09:30:00'::time, NULL, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-11-14T09:30:00+07:00'::timestamptz - interval '1 day', '2026-11-14T09:30:00+07:00'::timestamptz, v_uid, '2026-11-14T09:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-14'::date, 1, '2026-11-14T09:30:00+07:00'::timestamptz, '2026-11-14T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-14T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-14T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 97, '2026-11-14'::date, 'VIS-D04-0016', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-14T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-14T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-11-14T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 2, v_staff_vet, 'COMPLETED', '2026-11-14T09:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-14T09:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-14T09:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 49, v_staff_rec, '2026-11-14T10:00:00+07:00'::timestamptz, 'ISSUED', 350000, 'CLINIC', '2026-11-14T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 350000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-14T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=54;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0017', 102, 25, 4, 'WALK_IN', 'NORMAL', '2026-11-11'::date, '10:00:00'::time, NULL, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-11-11T10:00:00+07:00'::timestamptz - interval '1 day', '2026-11-11T10:00:00+07:00'::timestamptz, v_uid, '2026-11-11T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-11'::date, 1, '2026-11-11T10:00:00+07:00'::timestamptz, '2026-11-11T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-11T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-11T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 102, '2026-11-11'::date, 'VIS-D04-0017', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-11T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-11T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-11-11T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 4, v_staff_vet, 'COMPLETED', '2026-11-11T10:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-11T10:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-11T10:00:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 54, v_staff_rec, '2026-11-11T10:30:00+07:00'::timestamptz, 'ISSUED', 280000, 'CLINIC', '2026-11-11T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 280000, 'SUCCESS', 'CASH', '2026-11-11T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=56;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0018', 107, 34, 3, 'WALK_IN', 'NORMAL', '2026-11-08'::date, '10:30:00'::time, NULL, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-11-08T10:30:00+07:00'::timestamptz - interval '1 day', '2026-11-08T10:30:00+07:00'::timestamptz, v_uid, '2026-11-08T10:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-08'::date, 2, '2026-11-08T10:30:00+07:00'::timestamptz, '2026-11-08T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-08T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-08T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 107, '2026-11-08'::date, 'VIS-D04-0018', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-08T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-08T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-11-08T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 3, v_staff_vet, 'COMPLETED', '2026-11-08T10:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-08T10:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-08T10:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 56, v_staff_rec, '2026-11-08T11:00:00+07:00'::timestamptz, 'ISSUED', 400000, 'CLINIC', '2026-11-08T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 400000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-08T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0019', 112, 1, 1, 'WALK_IN', 'NORMAL', '2026-11-05'::date, '08:00:00'::time, NULL, 'Khám sức khỏe tổng quát định kỳ', 'COMPLETED', v_staff_rec, '2026-11-05T08:00:00+07:00'::timestamptz - interval '1 day', '2026-11-05T08:00:00+07:00'::timestamptz, v_uid, '2026-11-05T08:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-05'::date, 1, '2026-11-05T08:00:00+07:00'::timestamptz, '2026-11-05T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-05T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-05T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 112, '2026-11-05'::date, 'VIS-D04-0019', 'Khám sức khỏe tổng quát định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Khỏe mạnh bình thường', 'Khỏe mạnh bình thường', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-05T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-05T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 1, NULL, 'PRIMARY', v_vis_id, '2026-11-05T08:30:00+07:00'::timestamptz, 28, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 1, v_staff_vet, 'COMPLETED', '2026-11-05T08:00:00+07:00'::timestamptz + interval '6 minutes', '2026-11-05T08:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-05T08:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 58, v_staff_rec, '2026-11-05T08:30:00+07:00'::timestamptz, 'ISSUED', 240000, 'CLINIC', '2026-11-05T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám sức khỏe tổng quát', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 240000, 'SUCCESS', 'CASH', '2026-11-05T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0020', 71, 2, 5, 'WALK_IN', 'NORMAL', '2026-11-02'::date, '08:30:00'::time, NULL, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-11-02T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-02T08:30:00+07:00'::timestamptz, v_uid, '2026-11-02T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-02'::date, 1, '2026-11-02T08:30:00+07:00'::timestamptz, '2026-11-02T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-02T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-02T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 71, '2026-11-02'::date, 'VIS-D04-0020', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-02T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-02T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-11-02T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 5, v_staff_vet, 'COMPLETED', '2026-11-02T08:30:00+07:00'::timestamptz + interval '6 minutes', '2026-11-02T08:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-11-02T08:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 37, v_staff_rec, '2026-11-02T09:00:00+07:00'::timestamptz, 'ISSUED', 360000, 'CLINIC', '2026-11-02T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 360000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-02T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0021', 3, 23, 4, 'SCHEDULED', 'NORMAL', '2026-12-15'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-12-15T09:00:00+07:00'::timestamptz - interval '1 day', '2026-12-15T09:00:00+07:00'::timestamptz, v_uid, '2026-12-15T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-15'::date, 1, '2026-12-15T09:00:00+07:00'::timestamptz, '2026-12-15T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-15T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-15T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 3, '2026-12-15'::date, 'VIS-D04-0021', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-15T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-15T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-12-15T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 4, v_staff_vet, 'COMPLETED', '2026-12-15T09:00:00+07:00'::timestamptz + interval '6 minutes', '2026-12-15T09:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-15T09:00:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 4, 'RX-D04-0009', '2026-12-15T09:30:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 110, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-15T09:30:00+07:00'::timestamptz, 'DATA04-RX-0009-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 1, v_staff_rec, '2026-12-15T09:30:00+07:00'::timestamptz, 'ISSUED', 555000, 'CLINIC', '2026-12-15T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Revolution Plus Nhỏ Gáy Cho Mèo (2.5-5kg - Tuýp 0.5ml)', 1, 215000, 215000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 555000, 'SUCCESS', 'CASH', '2026-12-15T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0022', 76, 24, 5, 'SCHEDULED', 'NORMAL', '2026-12-14'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-12-14T09:30:00+07:00'::timestamptz - interval '1 day', '2026-12-14T09:30:00+07:00'::timestamptz, v_uid, '2026-12-14T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-14'::date, 2, '2026-12-14T09:30:00+07:00'::timestamptz, '2026-12-14T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-14T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-14T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 76, '2026-12-14'::date, 'VIS-D04-0022', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-14T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-14T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-12-14T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 5, v_staff_vet, 'COMPLETED', '2026-12-14T09:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-14T09:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-14T09:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0010', '2026-12-14T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 15, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-14T10:00:00+07:00'::timestamptz, 'DATA04-RX-0010-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 39, v_staff_rec, '2026-12-14T10:00:00+07:00'::timestamptz, 'ISSUED', 675000, 'CLINIC', '2026-12-14T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'NexGard Spectra M (Chó 7.5-15kg)', 1, 245000, 245000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 675000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-14T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0023', 83, 25, 1, 'SCHEDULED', 'NORMAL', '2026-12-13'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-12-13T10:00:00+07:00'::timestamptz - interval '1 day', '2026-12-13T10:00:00+07:00'::timestamptz, v_uid, '2026-12-13T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-13'::date, 1, '2026-12-13T10:00:00+07:00'::timestamptz, '2026-12-13T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-13T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-13T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 83, '2026-12-13'::date, 'VIS-D04-0023', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-13T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-13T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-12-13T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 1, v_staff_vet, 'COMPLETED', '2026-12-13T10:00:00+07:00'::timestamptz + interval '6 minutes', '2026-12-13T10:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-13T10:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-003-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (83, v_vis_id, 8, 1, '2026-12-13'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-003-L1', '2027-01-03'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 150000, 'Nobivac DHPPi')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-13T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0023');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 42, v_staff_rec, '2026-12-13T10:30:00+07:00'::timestamptz, 'ISSUED', 370000, 'CLINIC', '2026-12-13T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Nobivac DHPPi', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 370000, 'SUCCESS', 'CASH', '2026-12-13T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=45;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0024', 90, 34, 3, 'SCHEDULED', 'NORMAL', '2026-12-12'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-12-12T10:30:00+07:00'::timestamptz - interval '1 day', '2026-12-12T10:30:00+07:00'::timestamptz, v_uid, '2026-12-12T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-12'::date, 1, '2026-12-12T10:30:00+07:00'::timestamptz, '2026-12-12T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-12T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-12T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 90, '2026-12-12'::date, 'VIS-D04-0024', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-12T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-12T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-12-12T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 3, v_staff_vet, 'COMPLETED', '2026-12-12T10:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-12T10:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-12T10:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0011', '2026-12-12T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 116, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-12T11:00:00+07:00'::timestamptz, 'DATA04-RX-0011-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 45, v_staff_rec, '2026-12-12T11:00:00+07:00'::timestamptz, 'ISSUED', 356000, 'CLINIC', '2026-12-12T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Men Vi Sinh Tiêu Hóa Thú Cưng Bio-Pro (Gói 5g)', 2, 18000, 36000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 356000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-12T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0025', 76, 4, 1, 'SCHEDULED', 'NORMAL', '2026-12-11'::date, '08:30:00'::time, '09:00:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-12-11T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-11T08:30:00+07:00'::timestamptz, v_uid, '2026-12-11T08:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-11'::date, 2, '2026-12-11T08:30:00+07:00'::timestamptz, '2026-12-11T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-11T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-11T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 76, '2026-12-11'::date, 'VIS-D04-0025', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-11T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-11T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 4, NULL, 'PRIMARY', v_vis_id, '2026-12-11T09:00:00+07:00'::timestamptz, 31, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 3, 1, v_staff_vet, 'COMPLETED', '2026-12-11T08:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-11T08:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 3, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-11T08:30:00+07:00'::timestamptz + interval '20 minutes', 30, 180000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (76, v_vis_id, 1, 1, '2026-12-11'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 160000, 'Vanguard Plus 5')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-11T09:00:00+07:00'::timestamptz, 'DATA04-VAC-0025');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 39, v_staff_rec, '2026-12-11T09:00:00+07:00'::timestamptz, 'ISSUED', 410000, 'CLINIC', '2026-12-11T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho chó (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm công thức máu', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 410000, 'SUCCESS', 'CASH', '2026-12-11T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=55;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0026', 104, 2, 2, 'SCHEDULED', 'NORMAL', '2026-12-10'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-12-10T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-10T08:30:00+07:00'::timestamptz, v_uid, '2026-12-10T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-10'::date, 1, '2026-12-10T08:30:00+07:00'::timestamptz, '2026-12-10T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-10T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-10T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 104, '2026-12-10'::date, 'VIS-D04-0026', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-10T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-10T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-12-10T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 26, 2, v_staff_vet, 'COMPLETED', '2026-12-10T08:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-10T08:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 26, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-10T08:30:00+07:00'::timestamptz + interval '20 minutes', 36, 280000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0012', '2026-12-10T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 14, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-10T09:00:00+07:00'::timestamptz, 'DATA04-RX-0012-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 55, v_staff_rec, '2026-12-10T09:00:00+07:00'::timestamptz, 'ISSUED', 605000, 'CLINIC', '2026-12-10T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm sinh hóa máu (Gan - Thận)', 1, 280000, 280000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'NexGard 28.3mg (Chó 4-10kg)', 1, 165000, 165000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 605000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-10T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0027', 111, 23, 4, 'SCHEDULED', 'NORMAL', '2026-12-09'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-12-09T09:00:00+07:00'::timestamptz - interval '1 day', '2026-12-09T09:00:00+07:00'::timestamptz, v_uid, '2026-12-09T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-09'::date, 1, '2026-12-09T09:00:00+07:00'::timestamptz, '2026-12-09T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-09T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-09T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 111, '2026-12-09'::date, 'VIS-D04-0027', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-09T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-09T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-12-09T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 27, 4, v_staff_vet, 'COMPLETED', '2026-12-09T09:00:00+07:00'::timestamptz + interval '6 minutes', '2026-12-09T09:00:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 27, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-09T09:00:00+07:00'::timestamptz + interval '20 minutes', 37, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (111, v_vis_id, 11, 4, '2026-12-09'::date, '1 liều (mô phỏng)', 'LOT-VAC-ALL-001-L1', '2026-12-30'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 90000, 'Rabisin')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-09T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0027');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 58, v_staff_rec, '2026-12-09T09:30:00+07:00'::timestamptz, 'ISSUED', 370000, 'CLINIC', '2026-12-09T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Xét nghiệm phân tìm ký sinh trùng', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Rabisin', 1, 90000, 90000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 370000, 'SUCCESS', 'CASH', '2026-12-09T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0028', 72, 24, 2, 'SCHEDULED', 'NORMAL', '2026-12-08'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-12-08T09:30:00+07:00'::timestamptz - interval '1 day', '2026-12-08T09:30:00+07:00'::timestamptz, v_uid, '2026-12-08T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-08'::date, 2, '2026-12-08T09:30:00+07:00'::timestamptz, '2026-12-08T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-08T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-08T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 72, '2026-12-08'::date, 'VIS-D04-0028', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-08T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-08T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-12-08T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical."diagnosticOrders" ("visitID", "serviceID", "orderedByVeterinarianID", "performedByStaffID", status, "orderedAt", "performedAt", "resultSummary", conclusion)
    VALUES (v_vis_id, 30, 2, v_staff_vet, 'COMPLETED', '2026-12-08T09:30:00+07:00'::timestamptz + interval '6 minutes', '2026-12-08T09:30:00+07:00'::timestamptz + interval '20 minutes', 'Các chỉ số xét nghiệm/chẩn đoán nằm trong giới hạn theo dõi', 'Kết quả bình thường hoặc phù hợp chẩn đoán ban đầu (mô phỏng)')
    RETURNING "diagnosticOrderID" INTO v_diag_id;
    INSERT INTO medical."diagnosticResultItems" ("diagnosticOrderID", "parameterName", "valueNumeric", unit, "referenceRange", "abnormalFlag")
    VALUES (v_diag_id, 'WBC (Bạch cầu)', 11.4, '10^9/L', '6.0 - 17.0', 'NORMAL');
    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 30, v_diag_id, 'DIAGNOSTIC', v_diag_id, '2026-12-08T09:30:00+07:00'::timestamptz + interval '20 minutes', 40, 200000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_dps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0013', '2026-12-08T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 17, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-08T10:00:00+07:00'::timestamptz, 'DATA04-RX-0013-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 37, v_staff_rec, '2026-12-08T10:00:00+07:00'::timestamptz, 'ISSUED', 535000, 'CLINIC', '2026-12-08T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_dps_id, 'Siêu âm ổ bụng tổng quát', 1, 200000, 200000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Advocate Nhỏ Gáy Cho Mèo (<4kg - Tuýp 0.4ml)', 1, 185000, 185000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 535000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-08T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0029', 79, 25, 4, 'SCHEDULED', 'NORMAL', '2026-12-07'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-12-07T10:00:00+07:00'::timestamptz - interval '1 day', '2026-12-07T10:00:00+07:00'::timestamptz, v_uid, '2026-12-07T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-07'::date, 1, '2026-12-07T10:00:00+07:00'::timestamptz, '2026-12-07T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-07T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-07T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 79, '2026-12-07'::date, 'VIS-D04-0029', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-07T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-07T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-12-07T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (79, v_vis_id, 1, 4, '2026-12-07'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 160000, 'Vanguard Plus 5')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-07T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0029');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 40, v_staff_rec, '2026-12-07T10:30:00+07:00'::timestamptz, 'ISSUED', 260000, 'CLINIC', '2026-12-07T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 260000, 'SUCCESS', 'CASH', '2026-12-07T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=43;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0030', 86, 34, 3, 'SCHEDULED', 'NORMAL', '2026-12-06'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-12-06T10:30:00+07:00'::timestamptz - interval '1 day', '2026-12-06T10:30:00+07:00'::timestamptz, v_uid, '2026-12-06T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-06'::date, 2, '2026-12-06T10:30:00+07:00'::timestamptz, '2026-12-06T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-06T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-06T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 86, '2026-12-06'::date, 'VIS-D04-0030', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-06T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-06T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-12-06T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0014', '2026-12-06T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 110, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-06T11:00:00+07:00'::timestamptz, 'DATA04-RX-0014-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 43, v_staff_rec, '2026-12-06T11:00:00+07:00'::timestamptz, 'ISSUED', 335000, 'CLINIC', '2026-12-06T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Revolution Plus Nhỏ Gáy Cho Mèo (2.5-5kg - Tuýp 0.5ml)', 1, 215000, 215000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 335000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-06T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=56;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0031', 107, 32, 1, 'SCHEDULED', 'NORMAL', '2026-12-05'::date, '08:00:00'::time, '08:30:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-12-05T08:00:00+07:00'::timestamptz - interval '1 day', '2026-12-05T08:00:00+07:00'::timestamptz, v_uid, '2026-12-05T08:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-05'::date, 2, '2026-12-05T08:00:00+07:00'::timestamptz, '2026-12-05T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-05T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-05T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 107, '2026-12-05'::date, 'VIS-D04-0031', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-05T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-05T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 32, NULL, 'PRIMARY', v_vis_id, '2026-12-05T08:30:00+07:00'::timestamptz, 42, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (107, v_vis_id, 9, 1, '2026-12-05'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-001-L1', '2026-12-12'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 180000, 'Felocell 4')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-05T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0031');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 56, v_staff_rec, '2026-12-05T08:30:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-12-05T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho mèo (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Felocell 4', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-12-05T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=53;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0032', 100, 2, 5, 'SCHEDULED', 'NORMAL', '2026-12-04'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-12-04T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-04T08:30:00+07:00'::timestamptz, v_uid, '2026-12-04T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-04'::date, 1, '2026-12-04T08:30:00+07:00'::timestamptz, '2026-12-04T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-04T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-04T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 100, '2026-12-04'::date, 'VIS-D04-0032', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-04T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-04T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-12-04T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0015', '2026-12-04T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 18, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-04T09:00:00+07:00'::timestamptz, 'DATA04-RX-0015-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 53, v_staff_rec, '2026-12-04T09:00:00+07:00'::timestamptz, 'ISSUED', 205000, 'CLINIC', '2026-12-04T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Drontal Plus Flavour Cho Chó (Viên 10kg)', 1, 45000, 45000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 205000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-04T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=56;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0033', 107, 23, 4, 'SCHEDULED', 'NORMAL', '2026-12-03'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-12-03T09:00:00+07:00'::timestamptz - interval '1 day', '2026-12-03T09:00:00+07:00'::timestamptz, v_uid, '2026-12-03T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-03'::date, 1, '2026-12-03T09:00:00+07:00'::timestamptz, '2026-12-03T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-03T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-03T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 107, '2026-12-03'::date, 'VIS-D04-0033', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-03T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-03T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-12-03T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (107, v_vis_id, 11, 4, '2026-12-03'::date, '1 liều (mô phỏng)', 'LOT-VAC-ALL-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 90000, 'Rabisin')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-03T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0033');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 56, v_staff_rec, '2026-12-03T09:30:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-12-03T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Rabisin', 1, 90000, 90000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-12-03T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0034', 2, 24, 5, 'SCHEDULED', 'NORMAL', '2026-12-02'::date, '10:00:00'::time, '10:30:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-12-02T10:00:00+07:00'::timestamptz - interval '1 day', '2026-12-02T10:00:00+07:00'::timestamptz, v_uid, '2026-12-02T10:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-02'::date, 2, '2026-12-02T10:00:00+07:00'::timestamptz, '2026-12-02T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-02T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-02T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 2, '2026-12-02'::date, 'VIS-D04-0034', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-02T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-02T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-12-02T10:30:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0016', '2026-12-02T10:30:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 15, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-02T10:30:00+07:00'::timestamptz, 'DATA04-RX-0016-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 1, v_staff_rec, '2026-12-02T10:30:00+07:00'::timestamptz, 'ISSUED', 395000, 'CLINIC', '2026-12-02T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'NexGard Spectra M (Chó 7.5-15kg)', 1, 245000, 245000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 395000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-02T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=38;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0035', 75, 25, 1, 'SCHEDULED', 'NORMAL', '2026-12-01'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-12-01T10:00:00+07:00'::timestamptz - interval '1 day', '2026-12-01T10:00:00+07:00'::timestamptz, v_uid, '2026-12-01T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-01'::date, 1, '2026-12-01T10:00:00+07:00'::timestamptz, '2026-12-01T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-01T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-01T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 75, '2026-12-01'::date, 'VIS-D04-0035', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-01T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-01T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-12-01T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-003-L2';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (75, v_vis_id, 8, 1, '2026-12-01'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-003-L2', '2026-12-08'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 150000, 'Nobivac DHPPi')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-01T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0035');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 38, v_staff_rec, '2026-12-01T10:30:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-12-01T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Nobivac DHPPi', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-003-L2';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-12-01T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0036', 82, 34, 3, 'SCHEDULED', 'NORMAL', '2026-11-30'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-11-30T10:30:00+07:00'::timestamptz - interval '1 day', '2026-11-30T10:30:00+07:00'::timestamptz, v_uid, '2026-11-30T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-30'::date, 1, '2026-11-30T10:30:00+07:00'::timestamptz, '2026-11-30T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-30T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-30T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 82, '2026-11-30'::date, 'VIS-D04-0036', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-30T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-30T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-11-30T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0017', '2026-11-30T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 111, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-30T11:00:00+07:00'::timestamptz, 'DATA04-RX-0017-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 41, v_staff_rec, '2026-11-30T11:00:00+07:00'::timestamptz, 'ISSUED', 158000, 'CLINIC', '2026-11-30T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Drontal Cho Mèo (Viên 4kg)', 1, 38000, 38000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 158000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-30T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=55;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0037', 105, 4, 1, 'SCHEDULED', 'NORMAL', '2026-11-29'::date, '08:00:00'::time, '08:30:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-11-29T08:00:00+07:00'::timestamptz - interval '1 day', '2026-11-29T08:00:00+07:00'::timestamptz, v_uid, '2026-11-29T08:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-29'::date, 3, '2026-11-29T08:00:00+07:00'::timestamptz, '2026-11-29T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-29T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 105, '2026-11-29'::date, 'VIS-D04-0037', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-29T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 4, NULL, 'PRIMARY', v_vis_id, '2026-11-29T08:30:00+07:00'::timestamptz, 31, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (105, v_vis_id, 1, 1, '2026-11-29'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 160000, 'Vanguard Plus 5')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-29T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0037');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 55, v_staff_rec, '2026-11-29T08:30:00+07:00'::timestamptz, 'ISSUED', 230000, 'CLINIC', '2026-11-29T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho chó (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 230000, 'SUCCESS', 'CASH', '2026-11-29T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=48;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0038', 96, 2, 2, 'SCHEDULED', 'NORMAL', '2026-11-28'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-11-28T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-28T08:30:00+07:00'::timestamptz, v_uid, '2026-11-28T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-28'::date, 1, '2026-11-28T08:30:00+07:00'::timestamptz, '2026-11-28T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-28T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-28T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 96, '2026-11-28'::date, 'VIS-D04-0038', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-28T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-28T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-11-28T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0018', '2026-11-28T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 17, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-28T09:00:00+07:00'::timestamptz, 'DATA04-RX-0018-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 48, v_staff_rec, '2026-11-28T09:00:00+07:00'::timestamptz, 'ISSUED', 345000, 'CLINIC', '2026-11-28T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Advocate Nhỏ Gáy Cho Mèo (<4kg - Tuýp 0.4ml)', 1, 185000, 185000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 345000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-28T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=54;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0039', 103, 23, 4, 'SCHEDULED', 'NORMAL', '2026-11-27'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-11-27T09:00:00+07:00'::timestamptz - interval '1 day', '2026-11-27T09:00:00+07:00'::timestamptz, v_uid, '2026-11-27T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-27'::date, 1, '2026-11-27T09:00:00+07:00'::timestamptz, '2026-11-27T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-27T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-27T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 103, '2026-11-27'::date, 'VIS-D04-0039', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-27T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-27T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-11-27T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (103, v_vis_id, 11, 4, '2026-11-27'::date, '1 liều (mô phỏng)', 'LOT-VAC-ALL-001-L1', '2026-12-04'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 90000, 'Rabisin')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-27T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0039');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 54, v_staff_rec, '2026-11-27T09:30:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-11-27T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Rabisin', 1, 90000, 90000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-11-27T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0040', 110, 24, 2, 'SCHEDULED', 'NORMAL', '2026-11-26'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-11-26T09:30:00+07:00'::timestamptz - interval '1 day', '2026-11-26T09:30:00+07:00'::timestamptz, v_uid, '2026-11-26T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-26'::date, 2, '2026-11-26T09:30:00+07:00'::timestamptz, '2026-11-26T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-26T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-26T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 110, '2026-11-26'::date, 'VIS-D04-0040', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-26T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-26T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-11-26T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0019', '2026-11-26T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 110, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-26T10:00:00+07:00'::timestamptz, 'DATA04-RX-0019-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 58, v_staff_rec, '2026-11-26T10:00:00+07:00'::timestamptz, 'ISSUED', 365000, 'CLINIC', '2026-11-26T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Revolution Plus Nhỏ Gáy Cho Mèo (2.5-5kg - Tuýp 0.5ml)', 1, 215000, 215000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 365000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-26T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0041', 71, 25, 4, 'SCHEDULED', 'NORMAL', '2026-11-25'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-11-25T10:00:00+07:00'::timestamptz - interval '1 day', '2026-11-25T10:00:00+07:00'::timestamptz, v_uid, '2026-11-25T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-25'::date, 1, '2026-11-25T10:00:00+07:00'::timestamptz, '2026-11-25T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-25T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-25T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 71, '2026-11-25'::date, 'VIS-D04-0041', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-25T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-25T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-11-25T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (71, v_vis_id, 7, 4, '2026-11-25'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-002-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 210000, 'Vanguard Plus 5/CV-L')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-25T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0041');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 37, v_staff_rec, '2026-11-25T10:30:00+07:00'::timestamptz, 'ISSUED', 310000, 'CLINIC', '2026-11-25T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5/CV-L', 1, 210000, 210000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 310000, 'SUCCESS', 'CASH', '2026-11-25T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0042', 78, 34, 3, 'SCHEDULED', 'NORMAL', '2026-11-24'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-11-24T10:30:00+07:00'::timestamptz - interval '1 day', '2026-11-24T10:30:00+07:00'::timestamptz, v_uid, '2026-11-24T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-24'::date, 1, '2026-11-24T10:30:00+07:00'::timestamptz, '2026-11-24T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-24T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-24T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 78, '2026-11-24'::date, 'VIS-D04-0042', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-24T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-24T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-11-24T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0020', '2026-11-24T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 112, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-24T11:00:00+07:00'::timestamptz, 'DATA04-RX-0020-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 40, v_staff_rec, '2026-11-24T11:00:00+07:00'::timestamptz, 'ISSUED', 144000, 'CLINIC', '2026-11-24T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Synulox 50mg (Chó & Mèo)', 2, 12000, 24000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 144000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-24T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=45;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0043', 90, 32, 1, 'SCHEDULED', 'NORMAL', '2026-11-23'::date, '08:30:00'::time, '09:00:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-11-23T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-23T08:30:00+07:00'::timestamptz, v_uid, '2026-11-23T08:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-23'::date, 2, '2026-11-23T08:30:00+07:00'::timestamptz, '2026-11-23T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-23T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-23T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 90, '2026-11-23'::date, 'VIS-D04-0043', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-23T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-23T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 32, NULL, 'PRIMARY', v_vis_id, '2026-11-23T09:00:00+07:00'::timestamptz, 42, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (90, v_vis_id, 9, 1, '2026-11-23'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-001-L1', '2026-11-30'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 180000, 'Felocell 4')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-23T09:00:00+07:00'::timestamptz, 'DATA04-VAC-0043');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 45, v_staff_rec, '2026-11-23T09:00:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-11-23T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho mèo (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Felocell 4', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-11-23T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=46;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0044', 92, 2, 2, 'SCHEDULED', 'NORMAL', '2026-11-22'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-11-22T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-22T08:30:00+07:00'::timestamptz, v_uid, '2026-11-22T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-22'::date, 2, '2026-11-22T08:30:00+07:00'::timestamptz, '2026-11-22T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-22T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-22T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 92, '2026-11-22'::date, 'VIS-D04-0044', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-22T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-22T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-11-22T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0021', '2026-11-22T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 116, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-22T09:00:00+07:00'::timestamptz, 'DATA04-RX-0021-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 46, v_staff_rec, '2026-11-22T09:00:00+07:00'::timestamptz, 'ISSUED', 196000, 'CLINIC', '2026-11-22T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Men Vi Sinh Tiêu Hóa Thú Cưng Bio-Pro (Gói 5g)', 2, 18000, 36000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 196000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-22T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=50;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0045', 99, 23, 4, 'SCHEDULED', 'NORMAL', '2026-11-21'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-11-21T09:00:00+07:00'::timestamptz - interval '1 day', '2026-11-21T09:00:00+07:00'::timestamptz, v_uid, '2026-11-21T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-21'::date, 1, '2026-11-21T09:00:00+07:00'::timestamptz, '2026-11-21T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-21T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-21T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 99, '2026-11-21'::date, 'VIS-D04-0045', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-21T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-21T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-11-21T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (99, v_vis_id, 11, 4, '2026-11-21'::date, '1 liều (mô phỏng)', 'LOT-VAC-ALL-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 90000, 'Rabisin')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-21T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0045');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 50, v_staff_rec, '2026-11-21T09:30:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-11-21T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Rabisin', 1, 90000, 90000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-11-21T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=56;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0046', 106, 24, 5, 'SCHEDULED', 'NORMAL', '2026-11-20'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-11-20T09:30:00+07:00'::timestamptz - interval '1 day', '2026-11-20T09:30:00+07:00'::timestamptz, v_uid, '2026-11-20T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-20'::date, 2, '2026-11-20T09:30:00+07:00'::timestamptz, '2026-11-20T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-20T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-20T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 106, '2026-11-20'::date, 'VIS-D04-0046', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-20T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-20T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-11-20T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0022', '2026-11-20T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 15, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-11-20T10:00:00+07:00'::timestamptz, 'DATA04-RX-0022-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 56, v_staff_rec, '2026-11-20T10:00:00+07:00'::timestamptz, 'ISSUED', 395000, 'CLINIC', '2026-11-20T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'NexGard Spectra M (Chó 7.5-15kg)', 1, 245000, 245000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 395000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-20T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0047', 1, 25, 1, 'SCHEDULED', 'NORMAL', '2026-11-19'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-11-19T10:00:00+07:00'::timestamptz - interval '1 day', '2026-11-19T10:00:00+07:00'::timestamptz, v_uid, '2026-11-19T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-19'::date, 1, '2026-11-19T10:00:00+07:00'::timestamptz, '2026-11-19T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-19T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-19T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 1, '2026-11-19'::date, 'VIS-D04-0047', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-19T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-19T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-11-19T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (1, v_vis_id, 10, 1, '2026-11-19'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-002-L1', '2026-11-26'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 230000, 'Purevax RCPCh')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-19T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0047');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 1, v_staff_rec, '2026-11-19T10:30:00+07:00'::timestamptz, 'ISSUED', 330000, 'CLINIC', '2026-11-19T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Purevax RCPCh', 1, 230000, 230000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 330000, 'SUCCESS', 'CASH', '2026-11-19T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=38;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0048', 74, 34, 3, 'SCHEDULED', 'NORMAL', '2026-12-15'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-12-15T10:30:00+07:00'::timestamptz - interval '1 day', '2026-12-15T10:30:00+07:00'::timestamptz, v_uid, '2026-12-15T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-15'::date, 2, '2026-12-15T10:30:00+07:00'::timestamptz, '2026-12-15T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-15T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-15T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 74, '2026-12-15'::date, 'VIS-D04-0048', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-15T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-15T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-12-15T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0023', '2026-12-15T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 17, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-15T11:00:00+07:00'::timestamptz, 'DATA04-RX-0023-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 38, v_staff_rec, '2026-12-15T11:00:00+07:00'::timestamptz, 'ISSUED', 305000, 'CLINIC', '2026-12-15T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Advocate Nhỏ Gáy Cho Mèo (<4kg - Tuýp 0.4ml)', 1, 185000, 185000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 305000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-15T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=43;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0049', 85, 4, 1, 'SCHEDULED', 'NORMAL', '2026-12-14'::date, '08:00:00'::time, '08:30:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-12-14T08:00:00+07:00'::timestamptz - interval '1 day', '2026-12-14T08:00:00+07:00'::timestamptz, v_uid, '2026-12-14T08:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-14'::date, 3, '2026-12-14T08:00:00+07:00'::timestamptz, '2026-12-14T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-14T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-14T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 85, '2026-12-14'::date, 'VIS-D04-0049', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-14T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-14T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 4, NULL, 'PRIMARY', v_vis_id, '2026-12-14T08:30:00+07:00'::timestamptz, 31, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (85, v_vis_id, 1, 1, '2026-12-14'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 160000, 'Vanguard Plus 5')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-14T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0049');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 43, v_staff_rec, '2026-12-14T08:30:00+07:00'::timestamptz, 'ISSUED', 230000, 'CLINIC', '2026-12-14T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho chó (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 230000, 'SUCCESS', 'CASH', '2026-12-14T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=44;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0050', 88, 2, 2, 'SCHEDULED', 'NORMAL', '2026-12-13'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-12-13T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-13T08:30:00+07:00'::timestamptz, v_uid, '2026-12-13T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-13'::date, 2, '2026-12-13T08:30:00+07:00'::timestamptz, '2026-12-13T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-13T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-13T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 88, '2026-12-13'::date, 'VIS-D04-0050', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-13T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-13T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-12-13T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0024', '2026-12-13T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 110, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-13T09:00:00+07:00'::timestamptz, 'DATA04-RX-0024-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 44, v_staff_rec, '2026-12-13T09:00:00+07:00'::timestamptz, 'ISSUED', 375000, 'CLINIC', '2026-12-13T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Revolution Plus Nhỏ Gáy Cho Mèo (2.5-5kg - Tuýp 0.5ml)', 1, 215000, 215000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 375000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-13T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=48;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0051', 95, 23, 4, 'SCHEDULED', 'NORMAL', '2026-12-12'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-12-12T09:00:00+07:00'::timestamptz - interval '1 day', '2026-12-12T09:00:00+07:00'::timestamptz, v_uid, '2026-12-12T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-12'::date, 2, '2026-12-12T09:00:00+07:00'::timestamptz, '2026-12-12T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-12T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-12T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 95, '2026-12-12'::date, 'VIS-D04-0051', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-12T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-12T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-12-12T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (95, v_vis_id, 11, 4, '2026-12-12'::date, '1 liều (mô phỏng)', 'LOT-VAC-ALL-001-L1', '2027-01-02'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 90000, 'Rabisin')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-12T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0051');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 48, v_staff_rec, '2026-12-12T09:30:00+07:00'::timestamptz, 'ISSUED', 250000, 'CLINIC', '2026-12-12T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Rabisin', 1, 90000, 90000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-ALL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-12-12T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=54;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0052', 102, 24, 5, 'SCHEDULED', 'NORMAL', '2026-12-11'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-12-11T09:30:00+07:00'::timestamptz - interval '1 day', '2026-12-11T09:30:00+07:00'::timestamptz, v_uid, '2026-12-11T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-11'::date, 3, '2026-12-11T09:30:00+07:00'::timestamptz, '2026-12-11T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-11T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-11T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 102, '2026-12-11'::date, 'VIS-D04-0052', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-11T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-11T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-12-11T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0025', '2026-12-11T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 112, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-11T10:00:00+07:00'::timestamptz, 'DATA04-RX-0025-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 54, v_staff_rec, '2026-12-11T10:00:00+07:00'::timestamptz, 'ISSUED', 174000, 'CLINIC', '2026-12-11T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Synulox 50mg (Chó & Mèo)', 2, 12000, 24000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 174000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-11T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0053', 109, 25, 1, 'SCHEDULED', 'NORMAL', '2026-12-10'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-12-10T10:00:00+07:00'::timestamptz - interval '1 day', '2026-12-10T10:00:00+07:00'::timestamptz, v_uid, '2026-12-10T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-10'::date, 2, '2026-12-10T10:00:00+07:00'::timestamptz, '2026-12-10T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-10T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-10T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 109, '2026-12-10'::date, 'VIS-D04-0053', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-10T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-10T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-12-10T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (109, v_vis_id, 10, 1, '2026-12-10'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-002-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 230000, 'Purevax RCPCh')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-10T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0053');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 58, v_staff_rec, '2026-12-10T10:30:00+07:00'::timestamptz, 'ISSUED', 330000, 'CLINIC', '2026-12-10T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Purevax RCPCh', 1, 230000, 230000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 330000, 'SUCCESS', 'CASH', '2026-12-10T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=13;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0054', 4, 34, 3, 'SCHEDULED', 'NORMAL', '2026-12-09'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-12-09T10:30:00+07:00'::timestamptz - interval '1 day', '2026-12-09T10:30:00+07:00'::timestamptz, v_uid, '2026-12-09T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-09'::date, 2, '2026-12-09T10:30:00+07:00'::timestamptz, '2026-12-09T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-09T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-09T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 4, '2026-12-09'::date, 'VIS-D04-0054', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-09T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-09T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-12-09T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0026', '2026-12-09T11:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 116, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-09T11:00:00+07:00'::timestamptz, 'DATA04-RX-0026-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 13, v_staff_rec, '2026-12-09T11:00:00+07:00'::timestamptz, 'ISSUED', 156000, 'CLINIC', '2026-12-09T11:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Men Vi Sinh Tiêu Hóa Thú Cưng Bio-Pro (Gói 5g)', 2, 18000, 36000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-GI-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 156000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-09T11:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0055', 78, 32, 1, 'SCHEDULED', 'NORMAL', '2026-12-08'::date, '08:00:00'::time, '08:30:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-12-08T08:00:00+07:00'::timestamptz - interval '1 day', '2026-12-08T08:00:00+07:00'::timestamptz, v_uid, '2026-12-08T08:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-08'::date, 3, '2026-12-08T08:00:00+07:00'::timestamptz, '2026-12-08T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-08T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-08T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 78, '2026-12-08'::date, 'VIS-D04-0055', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-08T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-08T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 32, NULL, 'PRIMARY', v_vis_id, '2026-12-08T08:30:00+07:00'::timestamptz, 42, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (78, v_vis_id, 9, 1, '2026-12-08'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-001-L1', '2026-12-29'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 180000, 'Felocell 4')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-08T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0055');

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 1, 'RX-D04-0027', '2026-12-08T08:30:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 111, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-08T08:30:00+07:00'::timestamptz, 'DATA04-RX-0027-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 40, v_staff_rec, '2026-12-08T08:30:00+07:00'::timestamptz, 'ISSUED', 288000, 'CLINIC', '2026-12-08T08:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho mèo (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Felocell 4', 1, 180000, 180000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Drontal Cho Mèo (Viên 4kg)', 1, 38000, 38000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-DEW-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 288000, 'SUCCESS', 'CASH', '2026-12-08T08:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0056', 84, 2, 5, 'SCHEDULED', 'NORMAL', '2026-12-07'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-12-07T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-07T08:30:00+07:00'::timestamptz, v_uid, '2026-12-07T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-07'::date, 2, '2026-12-07T08:30:00+07:00'::timestamptz, '2026-12-07T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-07T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-07T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 84, '2026-12-07'::date, 'VIS-D04-0056', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-07T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-07T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-12-07T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 5, 'RX-D04-0028', '2026-12-07T09:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 17, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-07T09:00:00+07:00'::timestamptz, 'DATA04-RX-0028-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 42, v_staff_rec, '2026-12-07T09:00:00+07:00'::timestamptz, 'ISSUED', 345000, 'CLINIC', '2026-12-07T09:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Advocate Nhỏ Gáy Cho Mèo (<4kg - Tuýp 0.4ml)', 1, 185000, 185000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 345000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-07T09:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=46;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0057', 91, 23, 4, 'SCHEDULED', 'NORMAL', '2026-12-06'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-12-06T09:00:00+07:00'::timestamptz - interval '1 day', '2026-12-06T09:00:00+07:00'::timestamptz, v_uid, '2026-12-06T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-06'::date, 3, '2026-12-06T09:00:00+07:00'::timestamptz, '2026-12-06T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-06T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-06T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 91, '2026-12-06'::date, 'VIS-D04-0057', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-06T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-06T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-12-06T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 4, 'RX-D04-0029', '2026-12-06T09:30:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 110, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -1, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-06T09:30:00+07:00'::timestamptz, 'DATA04-RX-0029-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 46, v_staff_rec, '2026-12-06T09:30:00+07:00'::timestamptz, 'ISSUED', 375000, 'CLINIC', '2026-12-06T09:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Da liễu', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Revolution Plus Nhỏ Gáy Cho Mèo (2.5-5kg - Tuýp 0.5ml)', 1, 215000, 215000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-PAR-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 375000, 'SUCCESS', 'CASH', '2026-12-06T09:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=49;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0058', 98, 24, 2, 'SCHEDULED', 'NORMAL', '2026-12-05'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-12-05T09:30:00+07:00'::timestamptz - interval '1 day', '2026-12-05T09:30:00+07:00'::timestamptz, v_uid, '2026-12-05T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-05'::date, 3, '2026-12-05T09:30:00+07:00'::timestamptz, '2026-12-05T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-05T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-05T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 98, '2026-12-05'::date, 'VIS-D04-0058', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-05T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-05T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-12-05T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0030', '2026-12-05T10:00:00+07:00'::timestamptz, 'Dùng theo hướng dẫn tại phòng khám (dữ liệu mô phỏng)', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route, instruction)
    VALUES (v_rx_id, 112, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL', 'Uống sau ăn')
    RETURNING "prescriptionItemID" INTO v_rxi_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", "prescriptionItemID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'PRESCRIPTION', -2, 'PRESCRIPTION', v_rx_id, v_rxi_id, 'Cấp thuốc theo đơn khám DATA04', v_staff_rec, '2026-12-05T10:00:00+07:00'::timestamptz, 'DATA04-RX-0030-1');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 49, v_staff_rec, '2026-12-05T10:00:00+07:00'::timestamptz, 'ISSUED', 174000, 'CLINIC', '2026-12-05T10:00:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám Mắt & Tai chuyên sâu', 1, 150000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'MEDICINE', v_rxi_id, 'Synulox 50mg (Chó & Mèo)', 2, 12000, 24000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-MED-ABX-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 174000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-05T10:00:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=55;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0059', 105, 25, 4, 'SCHEDULED', 'NORMAL', '2026-12-04'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-12-04T10:00:00+07:00'::timestamptz - interval '1 day', '2026-12-04T10:00:00+07:00'::timestamptz, v_uid, '2026-12-04T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-04'::date, 2, '2026-12-04T10:00:00+07:00'::timestamptz, '2026-12-04T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-04T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-04T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 105, '2026-12-04'::date, 'VIS-D04-0059', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-04T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-04T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-12-04T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (105, v_vis_id, 7, 4, '2026-12-04'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-002-L1', '2026-12-11'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 210000, 'Vanguard Plus 5/CV-L')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-04T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0059');

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 4, 'RX-D04-0031', '2026-12-04T10:30:00+07:00'::timestamptz, 'Đơn thuốc chờ quầy dược cấp phát', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route)
    VALUES (v_rx_id, 112, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 55, v_staff_rec, '2026-12-04T10:30:00+07:00'::timestamptz, 'ISSUED', 310000, 'CLINIC', '2026-12-04T10:30:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tư vấn dinh dưỡng & chăm sóc', 1, 100000, 100000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5/CV-L', 1, 210000, 210000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 310000, 'SUCCESS', 'CASH', '2026-12-04T10:30:00+07:00'::timestamptz, v_staff_rec);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0060', 112, 34, 3, 'SCHEDULED', 'NORMAL', '2026-12-03'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-12-03T10:30:00+07:00'::timestamptz - interval '1 day', '2026-12-03T10:30:00+07:00'::timestamptz, v_uid, '2026-12-03T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-03'::date, 2, '2026-12-03T10:30:00+07:00'::timestamptz, '2026-12-03T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-03T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-03T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 112, '2026-12-03'::date, 'VIS-D04-0060', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-03T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-03T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-12-03T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 3, 'RX-D04-0032', '2026-12-03T11:00:00+07:00'::timestamptz, 'Đơn thuốc chờ quầy dược cấp phát', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route)
    VALUES (v_rx_id, 116, 2, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 58, v_staff_rec, '2026-12-03T11:00:00+07:00'::timestamptz, 'DRAFT', 120000, 'CLINIC', NULL)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Chăm sóc & rửa vết thương', 1, 120000, 120000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0061', 2, 4, 1, 'SCHEDULED', 'NORMAL', '2026-12-02'::date, '08:00:00'::time, '08:30:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-12-02T08:00:00+07:00'::timestamptz - interval '1 day', '2026-12-02T08:00:00+07:00'::timestamptz, v_uid, '2026-12-02T08:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-02'::date, 3, '2026-12-02T08:00:00+07:00'::timestamptz, '2026-12-02T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-12-02T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-02T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 2, '2026-12-02'::date, 'VIS-D04-0061', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-02T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-12-02T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 4, NULL, 'PRIMARY', v_vis_id, '2026-12-02T08:30:00+07:00'::timestamptz, 31, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (2, v_vis_id, 1, 1, '2026-12-02'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-001-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 160000, 'Vanguard Plus 5')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-12-02T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0061');

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 1, 'RX-D04-0033', '2026-12-02T08:30:00+07:00'::timestamptz, 'Đơn thuốc chờ quầy dược cấp phát', 'ACTIVE')
    RETURNING "prescriptionID" INTO v_rx_id;
    INSERT INTO medical."prescriptionItems" ("prescriptionID", "productID", quantity, dose, frequency, "durationDays", route)
    VALUES (v_rx_id, 18, 1, 'Theo đơn mô phỏng', 'Theo chỉ dẫn', 5, 'ORAL');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 1, v_staff_rec, '2026-12-02T08:30:00+07:00'::timestamptz, 'DRAFT', 230000, 'CLINIC', NULL)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Tiêm phòng cho chó (Phí thực hiện)', 1, 70000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'VACCINATION', v_vac_id, 'Vanguard Plus 5', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0062', 80, 2, 2, 'SCHEDULED', 'NORMAL', '2026-12-01'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-12-01T08:30:00+07:00'::timestamptz - interval '1 day', '2026-12-01T08:30:00+07:00'::timestamptz, v_uid, '2026-12-01T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-12-01'::date, 2, '2026-12-01T08:30:00+07:00'::timestamptz, '2026-12-01T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-12-01T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-01T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 80, '2026-12-01'::date, 'VIS-D04-0062', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-12-01T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-12-01T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-12-01T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0034', '2026-12-01T09:00:00+07:00'::timestamptz, 'Đơn thuốc đã hủy trước khi cấp', 'CANCELLED');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (v_vis_id, 41, v_staff_rec, '2026-12-01T09:00:00+07:00'::timestamptz, 'DRAFT', 160000, 'CLINIC', NULL)
    RETURNING "invoiceID" INTO v_inv_id;

    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'SERVICE', v_ps_id, 'Khám chuyên khoa Nội', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=44;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0063', 87, 23, 4, 'SCHEDULED', 'NORMAL', '2026-11-30'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-11-30T09:00:00+07:00'::timestamptz - interval '1 day', '2026-11-30T09:00:00+07:00'::timestamptz, v_uid, '2026-11-30T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-30'::date, 2, '2026-11-30T09:00:00+07:00'::timestamptz, '2026-11-30T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-30T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-30T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 87, '2026-11-30'::date, 'VIS-D04-0063', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-30T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-30T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-11-30T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-DOG-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (87, v_vis_id, 7, 4, '2026-11-30'::date, '1 liều (mô phỏng)', 'LOT-VAC-DOG-002-L1', '2026-12-07'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 210000, 'Vanguard Plus 5/CV-L')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-30T09:30:00+07:00'::timestamptz, 'DATA04-VAC-0063');

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 4, 'RX-D04-0035', '2026-11-30T09:30:00+07:00'::timestamptz, 'Đơn thuốc đã hủy trước khi cấp', 'CANCELLED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=47;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=2;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0064', 94, 24, 2, 'SCHEDULED', 'NORMAL', '2026-11-29'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-11-29T09:30:00+07:00'::timestamptz - interval '1 day', '2026-11-29T09:30:00+07:00'::timestamptz, v_uid, '2026-11-29T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-29'::date, 4, '2026-11-29T09:30:00+07:00'::timestamptz, '2026-11-29T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-29T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 94, '2026-11-29'::date, 'VIS-D04-0064', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-29T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-29T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 2, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-11-29T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    INSERT INTO medical.prescriptions ("visitID", "veterinarianID", "prescriptionNumber", "prescribedAt", "generalInstruction", status)
    VALUES (v_vis_id, 2, 'RX-D04-0036', '2026-11-29T10:00:00+07:00'::timestamptz, 'Đơn thuốc đã hủy trước khi cấp', 'CANCELLED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=53;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0065', 101, 25, 1, 'SCHEDULED', 'NORMAL', '2026-11-28'::date, '10:00:00'::time, '10:30:00'::time, 'Tư vấn dinh dưỡng tăng cân', 'COMPLETED', v_staff_rec, '2026-11-28T10:00:00+07:00'::timestamptz - interval '1 day', '2026-11-28T10:00:00+07:00'::timestamptz, v_uid, '2026-11-28T10:00:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-28'::date, 2, '2026-11-28T10:00:00+07:00'::timestamptz, '2026-11-28T10:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-28T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-28T10:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 101, '2026-11-28'::date, 'VIS-D04-0065', 'Tư vấn dinh dưỡng tăng cân', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Thể trạng bình thường, cần cân đối khẩu phần', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-28T10:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-28T10:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 25, NULL, 'PRIMARY', v_vis_id, '2026-11-28T10:30:00+07:00'::timestamptz, 35, 100000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-002-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (101, v_vis_id, 10, 1, '2026-11-28'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-002-L1', '2026-12-16'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 230000, 'Purevax RCPCh')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-28T10:30:00+07:00'::timestamptz, 'DATA04-VAC-0065');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=57;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=3;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0066', 108, 34, 3, 'SCHEDULED', 'NORMAL', '2026-11-27'::date, '10:30:00'::time, '11:00:00'::time, 'Vết trầy xước ngoài da chân sau', 'COMPLETED', v_staff_rec, '2026-11-27T10:30:00+07:00'::timestamptz - interval '1 day', '2026-11-27T10:30:00+07:00'::timestamptz, v_uid, '2026-11-27T10:30:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-27'::date, 2, '2026-11-27T10:30:00+07:00'::timestamptz, '2026-11-27T10:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-27T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-27T11:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 108, '2026-11-27'::date, 'VIS-D04-0066', 'Vết trầy xước ngoài da chân sau', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Vết thương phần mềm nông (mô phỏng)', 'Vết thương phần mềm nông (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-27T10:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-27T11:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 3, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 34, NULL, 'PRIMARY', v_vis_id, '2026-11-27T11:00:00+07:00'::timestamptz, 44, 120000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0067', 110, 32, 1, 'SCHEDULED', 'NORMAL', '2026-11-26'::date, '08:00:00'::time, '08:30:00'::time, 'Khám sàng lọc và tiêm phòng định kỳ', 'COMPLETED', v_staff_rec, '2026-11-26T08:00:00+07:00'::timestamptz - interval '1 day', '2026-11-26T08:00:00+07:00'::timestamptz, v_uid, '2026-11-26T08:00:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-26'::date, 3, '2026-11-26T08:00:00+07:00'::timestamptz, '2026-11-26T08:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-26T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-26T08:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 110, '2026-11-26'::date, 'VIS-D04-0067', 'Khám sàng lọc và tiêm phòng định kỳ', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Đủ điều kiện sức khỏe tiêm phòng', 'Đủ điều kiện sức khỏe tiêm phòng', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-26T08:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-26T08:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 1, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 32, NULL, 'PRIMARY', v_vis_id, '2026-11-26T08:30:00+07:00'::timestamptz, 42, 70000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-VAC-CAT-001-L1';
    INSERT INTO medical."vaccinationRecords" ("petID", "visitID", "vaccineID", "veterinarianID", "vaccinationDate", dose, "lotNumber", "nextDueDate", reaction, "stockBatchID", "stockQuantity", "stockUnitPrice", "stockName")
    VALUES (110, v_vis_id, 9, 1, '2026-11-26'::date, '1 liều (mô phỏng)', 'LOT-VAC-CAT-001-L1', '2026-12-03'::date, 'Không ghi nhận phản ứng bất thường sau tiêm', v_bid, 1, 180000, 'Felocell 4')
    RETURNING "vaccinationID" INTO v_vac_id;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'VACCINATION', -1, 'VACCINATION', v_vac_id, 'Xuất vaccine tiêm phòng DATA04', v_staff_vet, '2026-11-26T08:30:00+07:00'::timestamptz, 'DATA04-VAC-0067');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0068', 76, 2, 5, 'SCHEDULED', 'NORMAL', '2026-11-25'::date, '08:30:00'::time, '09:00:00'::time, 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'COMPLETED', v_staff_rec, '2026-11-25T08:30:00+07:00'::timestamptz - interval '1 day', '2026-11-25T08:30:00+07:00'::timestamptz, v_uid, '2026-11-25T08:30:00+07:00'::timestamptz - interval '2 days', 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-25'::date, 2, '2026-11-25T08:30:00+07:00'::timestamptz, '2026-11-25T08:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-25T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-25T09:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 76, '2026-11-25'::date, 'VIS-D04-0068', 'Rối loạn tiêu hóa nhẹ, đi phân mềm', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Viêm ruột cấp nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-25T08:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-25T09:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 2, NULL, 'PRIMARY', v_vis_id, '2026-11-25T09:00:00+07:00'::timestamptz, 29, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=4;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0069', 83, 23, 4, 'SCHEDULED', 'NORMAL', '2026-11-24'::date, '09:00:00'::time, '09:30:00'::time, 'Ngứa và rụng lông vùng lưng', 'COMPLETED', v_staff_rec, '2026-11-24T09:00:00+07:00'::timestamptz - interval '1 day', '2026-11-24T09:00:00+07:00'::timestamptz, v_uid, '2026-11-24T09:00:00+07:00'::timestamptz - interval '2 days', 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-24'::date, 2, '2026-11-24T09:00:00+07:00'::timestamptz, '2026-11-24T09:00:00+07:00'::timestamptz + interval '3 minutes', '2026-11-24T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-24T09:30:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 83, '2026-11-24'::date, 'VIS-D04-0069', 'Ngứa và rụng lông vùng lưng', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Viêm da dị ứng / ký sinh ngoài da (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-24T09:00:00+07:00'::timestamptz + interval '5 minutes', '2026-11-24T09:30:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 4, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 23, NULL, 'PRIMARY', v_vis_id, '2026-11-24T09:30:00+07:00'::timestamptz, 33, 160000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=45;
    SELECT v."staffID" INTO v_staff_vet FROM clinic.veterinarians v WHERE v."veterinarianID"=5;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "confirmedByStaffID", "confirmedAt", "checkedInAt", "createdByUserID", "createdAt", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0070', 90, 24, 5, 'SCHEDULED', 'NORMAL', '2026-11-23'::date, '09:30:00'::time, '10:00:00'::time, 'Chảy nước mắt và dụi tai', 'COMPLETED', v_staff_rec, '2026-11-23T09:30:00+07:00'::timestamptz - interval '1 day', '2026-11-23T09:30:00+07:00'::timestamptz, v_uid, '2026-11-23T09:30:00+07:00'::timestamptz - interval '2 days', 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", "calledAt", "startedAt", "completedAt", status)
    VALUES (v_apt_id, '2026-11-23'::date, 3, '2026-11-23T09:30:00+07:00'::timestamptz, '2026-11-23T09:30:00+07:00'::timestamptz + interval '3 minutes', '2026-11-23T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-23T10:00:00+07:00'::timestamptz, 'DONE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", symptoms, "weightKg", "temperatureC", "heartRate", "respiratoryRate", "clinicalExamination", "preliminaryDiagnosis", "finalDiagnosis", "treatmentPlan", "careInstructions", status, "startedAt", "completedAt")
    VALUES (v_apt_id, 90, '2026-11-23'::date, 'VIS-D04-0070', 'Chảy nước mắt và dụi tai', 'Theo dõi lâm sàng tại phòng khám', 5.200, 38.50, 105, 24, 'Khám tổng quát hệ hô hấp, tiêu hóa và da lông', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Viêm tai ngoài mức độ nhẹ (mô phỏng)', 'Xử trí theo phác đồ phòng khám (dữ liệu mô phỏng)', 'Theo dõi ăn uống và tái khám nếu có bất thường', 'COMPLETED', '2026-11-23T09:30:00+07:00'::timestamptz + interval '5 minutes', '2026-11-23T10:00:00+07:00'::timestamptz)
    RETURNING "visitID" INTO v_vis_id;

    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole")
    VALUES (v_vis_id, 5, 'PRIMARY');

    INSERT INTO medical."performedServices" ("visitID", "serviceID", "diagnosticOrderID", "sourceType", "sourceID", "performedAt", "servicePriceID", "unitPriceSnapshot", quantity, "performedByStaffID")
    VALUES (v_vis_id, 24, NULL, 'PRIMARY', v_vis_id, '2026-11-23T10:00:00+07:00'::timestamptz, 34, 150000.00, 1, v_staff_vet)
    RETURNING "performedServiceID" INTO v_ps_id;

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0001';
    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0071', 1, 1, 1, 'SCHEDULED', 'NORMAL', '2026-12-13'::date, '14:30:00'::time, '15:00:00'::time, 'Tái khám theo lịch hẹn bác sĩ', 'CONFIRMED', v_uid, 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_fu_apt_id;
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status, "appointmentID")
    VALUES (v_vis_id, 1, 1, '2026-12-13'::date, 'Tái khám đánh giá tiến triển sau điều trị', 'COMPLETED', v_fu_apt_id);

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0004';
    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0072', 76, 1, 4, 'SCHEDULED', 'NORMAL', '2026-11-22'::date, '14:30:00'::time, '15:00:00'::time, 'Tái khám theo lịch hẹn bác sĩ', 'CONFIRMED', v_uid, 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_fu_apt_id;
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status, "appointmentID")
    VALUES (v_vis_id, 76, 4, '2026-11-22'::date, 'Tái khám đánh giá tiến triển sau điều trị', 'COMPLETED', v_fu_apt_id);

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0007';
    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=49;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0073', 98, 1, 1, 'SCHEDULED', 'NORMAL', '2026-12-16'::date, '14:30:00'::time, '15:00:00'::time, 'Tái khám theo lịch hẹn bác sĩ', 'CONFIRMED', v_uid, 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_fu_apt_id;
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status, "appointmentID")
    VALUES (v_vis_id, 98, 1, '2026-12-16'::date, 'Tái khám đánh giá tiến triển sau điều trị', 'COMPLETED', v_fu_apt_id);

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0010';
    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0074', 1, 1, 5, 'SCHEDULED', 'NORMAL', '2026-12-09'::date, '14:30:00'::time, '15:00:00'::time, 'Tái khám theo lịch hẹn bác sĩ', 'CONFIRMED', v_uid, 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_fu_apt_id;
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status, "appointmentID")
    VALUES (v_vis_id, 1, 5, '2026-12-09'::date, 'Tái khám đánh giá tiến triển sau điều trị', 'COMPLETED', v_fu_apt_id);

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0013';
    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0075', 82, 1, 1, 'SCHEDULED', 'NORMAL', '2026-11-30'::date, '14:30:00'::time, '15:00:00'::time, 'Tái khám theo lịch hẹn bác sĩ', 'CONFIRMED', v_uid, 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_fu_apt_id;
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status, "appointmentID")
    VALUES (v_vis_id, 82, 1, '2026-11-30'::date, 'Tái khám đánh giá tiến triển sau điều trị', 'COMPLETED', v_fu_apt_id);

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0016';
    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=49;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0076', 97, 1, 2, 'SCHEDULED', 'NORMAL', '2026-11-21'::date, '14:30:00'::time, '15:00:00'::time, 'Tái khám theo lịch hẹn bác sĩ', 'CONFIRMED', v_uid, 'RECEPTION', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_fu_apt_id;
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status, "appointmentID")
    VALUES (v_vis_id, 97, 2, '2026-11-21'::date, 'Tái khám đánh giá tiến triển sau điều trị', 'COMPLETED', v_fu_apt_id);

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0019';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 112, 1, '2026-12-16'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0022';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 76, 5, '2026-12-16'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0025';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 76, 1, '2026-12-16'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0028';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 72, 2, '2026-12-16'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0031';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 107, 1, '2026-12-31'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0034';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 2, 5, '2027-01-01'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0037';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 105, 1, '2027-01-02'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0040';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 110, 2, '2027-01-03'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'UPCOMING');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0043';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 90, 1, '2026-12-13'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'OVERDUE');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0046';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 106, 5, '2026-12-13'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'OVERDUE');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0049';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 85, 1, '2026-12-26'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'CANCELLED');

    SELECT "visitID" INTO v_vis_id FROM medical."medicalVisits" WHERE "visitCode"='VIS-D04-0052';
    INSERT INTO medical."followUps" ("visitID", "petID", "veterinarianID", "scheduledDate", reason, status)
    VALUES (v_vis_id, 102, 5, '2026-12-26'::date, 'Tái khám kiểm tra định kỳ sau điều trị', 'CANCELLED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0077', 1, 1, 1, 'SCHEDULED', 'NORMAL', '2026-12-16'::date, '13:30:00'::time, '14:00:00'::time, 'Khám sức khỏe tổng quát hôm nay', 'IN_PROGRESS', v_uid, 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", status)
    VALUES (v_apt_id, '2026-12-16'::date, 1, now() - interval '20 minutes', 'IN_SERVICE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", status, "startedAt")
    VALUES (v_apt_id, 1, '2026-12-16'::date, 'VIS-D04-0071', 'Khám sức khỏe tổng quát hôm nay', 'DRAFT', now() - interval '10 minutes')
    RETURNING "visitID" INTO v_vis_id;
    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole") VALUES (v_vis_id, 1, 'PRIMARY');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0078', 3, 5, 3, 'EMERGENCY', 'URGENT', '2026-12-16'::date, '14:00:00'::time, NULL, 'Cấp cứu khó thở nhẹ đang xử lý', 'IN_PROGRESS', v_uid, 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", status)
    VALUES (v_apt_id, '2026-12-16'::date, 2, now() - interval '20 minutes', 'IN_SERVICE');

    INSERT INTO medical."medicalVisits" ("appointmentID", "petID", "visitDate", "visitCode", "chiefComplaint", status, "startedAt")
    VALUES (v_apt_id, 3, '2026-12-16'::date, 'VIS-D04-0072', 'Cấp cứu khó thở nhẹ đang xử lý', 'DRAFT', now() - interval '10 minutes')
    RETURNING "visitID" INTO v_vis_id;
    INSERT INTO medical."visitVeterinarians" ("visitID", "veterinarianID", "participationRole") VALUES (v_vis_id, 3, 'PRIMARY');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0079', 71, 5, 3, 'EMERGENCY', 'URGENT', '2026-12-16'::date, '14:30:00'::time, NULL, 'Cấp cứu nghi nuốt dị vật chờ bác sĩ', 'CHECKED_IN', v_uid, 'RECEPTION', 'EMERGENCY')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", status)
    VALUES (v_apt_id, '2026-12-16'::date, 3, now() - interval '20 minutes', 'WAITING');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0080', 73, 2, 5, 'WALK_IN', 'NORMAL', '2026-12-16'::date, '15:00:00'::time, NULL, 'Khách vãng lai đến khám tiêu hóa', 'CHECKED_IN', v_uid, 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", status)
    VALUES (v_apt_id, '2026-12-16'::date, 4, now() - interval '20 minutes', 'WAITING');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=38;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0081', 75, 23, 4, 'WALK_IN', 'NORMAL', '2026-12-16'::date, '15:30:00'::time, NULL, 'Khách vãng lai khám da liễu đã gọi số', 'CHECKED_IN', v_uid, 'RECEPTION', 'WALK_IN')
    RETURNING "appointmentID" INTO v_apt_id;

    INSERT INTO booking."queueEntries" ("appointmentID", "queueDate", "queueNumber", "checkedInAt", status)
    VALUES (v_apt_id, '2026-12-16'::date, 5, now() - interval '20 minutes', 'CALLED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0082', 77, 1, 5, 'SCHEDULED', 'NORMAL', '2026-12-16'::date, '13:30:00'::time, '14:00:00'::time, 'Lịch hẹn hôm nay đã xác nhận chờ check-in', 'CONFIRMED', v_uid, 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0083', 79, 4, 4, 'SCHEDULED', 'NORMAL', '2026-12-16'::date, '14:00:00'::time, '14:30:00'::time, 'Lịch tiêm phòng chó hôm nay chờ check-in', 'CONFIRMED', v_uid, 'PHONE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0084', 81, 1, 4, 'SCHEDULED', 'NORMAL', '2026-12-18'::date, '14:30:00'::time, '15:00:00'::time, 'Yêu cầu đặt lịch trực tuyến chờ lễ tân duyệt', 'PENDING', v_uid, 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0085', 83, 2, 2, 'SCHEDULED', 'NORMAL', '2026-12-19'::date, '15:00:00'::time, '15:30:00'::time, 'Đặt lịch khám nội khoa chờ xác nhận', 'PENDING', v_uid, 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=43;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0086', 85, 32, 4, 'SCHEDULED', 'NORMAL', '2026-12-20'::date, '15:30:00'::time, '16:00:00'::time, 'Đặt lịch tiêm phòng mèo chờ duyệt', 'PENDING', v_uid, 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=44;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0087', 87, 25, 4, 'SCHEDULED', 'NORMAL', '2026-12-21'::date, '13:30:00'::time, '14:00:00'::time, 'Đặt lịch tư vấn dinh dưỡng chờ duyệt', 'PENDING', v_uid, 'ONLINE', 'SCHEDULED')
    RETURNING "appointmentID" INTO v_apt_id;

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0088', 3, 1, 1, 'SCHEDULED', 'NORMAL', '2026-12-18'::date, '08:00:00'::time, '08:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0089', 72, 2, 2, 'SCHEDULED', 'NORMAL', '2026-12-20'::date, '08:30:00'::time, '09:00:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=38;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0090', 75, 4, 1, 'SCHEDULED', 'NORMAL', '2026-12-22'::date, '09:00:00'::time, '09:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0091', 78, 25, 4, 'SCHEDULED', 'NORMAL', '2026-12-24'::date, '09:30:00'::time, '10:00:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0092', 81, 1, 1, 'SCHEDULED', 'NORMAL', '2026-12-26'::date, '10:00:00'::time, '10:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0093', 84, 2, 5, 'SCHEDULED', 'NORMAL', '2026-12-28'::date, '10:30:00'::time, '11:00:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=44;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0094', 87, 4, 4, 'SCHEDULED', 'NORMAL', '2026-12-30'::date, '13:30:00'::time, '14:00:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=45;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0095', 90, 25, 4, 'SCHEDULED', 'NORMAL', '2027-01-01'::date, '14:00:00'::time, '14:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=46;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0096', 93, 1, 1, 'SCHEDULED', 'NORMAL', '2027-01-03'::date, '08:00:00'::time, '08:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=48;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0097', 96, 2, 2, 'SCHEDULED', 'NORMAL', '2027-01-05'::date, '08:30:00'::time, '09:00:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=50;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0098', 99, 4, 2, 'SCHEDULED', 'NORMAL', '2027-01-07'::date, '09:00:00'::time, '09:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=54;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0099', 102, 25, 4, 'SCHEDULED', 'NORMAL', '2027-01-09'::date, '09:30:00'::time, '10:00:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=55;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0100', 105, 1, 1, 'SCHEDULED', 'NORMAL', '2027-01-11'::date, '10:00:00'::time, '10:30:00'::time, 'Đặt lịch khám định kỳ', 'CONFIRMED', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=57;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0101', 108, 2, 5, 'SCHEDULED', 'NORMAL', '2026-11-30'::date, '10:30:00'::time, '11:00:00'::time, 'Đặt lịch khám định kỳ', 'CANCELLED', 'Chủ nuôi bận việc đột xuất xin hủy lịch', v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=58;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0102', 111, 4, 4, 'SCHEDULED', 'NORMAL', '2026-11-29'::date, '13:30:00'::time, '14:00:00'::time, 'Đặt lịch khám định kỳ', 'CANCELLED', 'Chủ nuôi bận việc đột xuất xin hủy lịch', v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0103', 2, 25, 4, 'SCHEDULED', 'NORMAL', '2026-11-28'::date, '14:00:00'::time, '14:30:00'::time, 'Đặt lịch khám định kỳ', 'CANCELLED', 'Chủ nuôi bận việc đột xuất xin hủy lịch', v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0104', 71, 1, 4, 'SCHEDULED', 'NORMAL', '2026-11-27'::date, '08:00:00'::time, '08:30:00'::time, 'Đặt lịch khám định kỳ', 'CANCELLED', 'Chủ nuôi bận việc đột xuất xin hủy lịch', v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=38;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0105', 74, 2, 2, 'SCHEDULED', 'NORMAL', '2026-11-26'::date, '08:30:00'::time, '09:00:00'::time, 'Đặt lịch khám định kỳ', 'CANCELLED', 'Chủ nuôi bận việc đột xuất xin hủy lịch', v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0106', 77, 4, 1, 'SCHEDULED', 'NORMAL', '2026-11-26'::date, '09:00:00'::time, '09:30:00'::time, 'Đặt lịch khám định kỳ', 'NO_SHOW', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0107', 80, 25, 4, 'SCHEDULED', 'NORMAL', '2026-11-25'::date, '09:30:00'::time, '10:00:00'::time, 'Đặt lịch khám định kỳ', 'NO_SHOW', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    INSERT INTO booking.appointments ("appointmentCode", "petID", "serviceID", "veterinarianID", "appointmentType", priority, "scheduledDate", "startTime", "endTime", reason, status, "cancelReason", "createdByUserID", "bookingSource", "intakeMode")
    VALUES ('APT-D04-0108', 83, 1, 1, 'SCHEDULED', 'NORMAL', '2026-11-24'::date, '10:00:00'::time, '10:30:00'::time, 'Đặt lịch khám định kỳ', 'NO_SHOW', NULL, v_uid, 'ONLINE', 'SCHEDULED');

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=39;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'PENDING', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0082';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'ACCEPTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2026-12-18'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0083';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=1;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'REJECTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0088';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=37;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'WITHDRAWN', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2026-12-22'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0089';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=38;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'PENDING', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0090';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=40;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'ACCEPTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2026-12-26'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0091';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=41;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'REJECTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0092';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=42;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'WITHDRAWN', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2026-12-30'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0093';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=44;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'PENDING', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0094';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=45;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'ACCEPTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2027-01-03'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0095';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=46;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'REJECTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0096';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=48;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'WITHDRAWN', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2027-01-07'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'WITHDRAWN'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0097';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=50;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'PENDING', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'PENDING'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0098';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=54;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "proposedVeterinarianID", "proposedDate", "proposedStartTime", "proposedEndTime", "expiresAt", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'RESCHEDULE', v_uid, 'PET_OWNER', 'Xin đổi sang ngày khác phù hợp hơn', 'ACCEPTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           4, '2027-01-11'::date, '09:00:00'::time, '09:30:00'::time, now() + interval '3 days',
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE 'Đã phản hồi yêu cầu đổi lịch' END,
           CASE WHEN 'ACCEPTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0099';

    SELECT o."userID" INTO v_uid FROM medical."ownerProfiles" o WHERE o."ownerID"=55;
    INSERT INTO booking."appointmentRequests" ("appointmentID", "requestType", "requestedByUserID", "requestedByRole", reason, status, "originalStatus", "originalUpdatedAt", "originalPetID", "originalServiceID", "originalVeterinarianID", "originalDate", "originalStartTime", "originalEndTime", "respondedByUserID", "responseNote", "respondedAt")
    SELECT a."appointmentID", 'CANCEL', v_uid, 'PET_OWNER', 'Xin hủy lịch hẹn do thay đổi kế hoạch', 'REJECTED', 'CONFIRMED', a."updatedAt", a."petID", a."serviceID", a."veterinarianID", a."scheduledDate", a."startTime", a."endTime",
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE (SELECT "userID" FROM auth.users WHERE email='reception01.test@example.com') END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE 'Đã xử lý yêu cầu hủy lịch' END,
           CASE WHEN 'REJECTED'='PENDING' THEN NULL ELSE now() END
    FROM booking.appointments a WHERE a."appointmentCode"='APT-D04-0100';

    INSERT INTO clinic."leaveImpacts" ("leaveID", "impactType", "scheduleID", status, "handledByStaffID", "resolutionNote", "resolvedAt")
    SELECT l."leaveID", 'EMERGENCY_LEAD', ws."scheduleID", 'RESOLVED',
           (SELECT "staffID" FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30'),
           'Đã chuyển phân công trực cấp cứu sang bác sĩ khác trong ngày nghỉ', now()
    FROM clinic."staffLeaves" l
    JOIN clinic."clinicStaff" cs ON cs."staffID"=l."staffID"
    JOIN clinic.veterinarians v ON v."staffID"=cs."staffID"
    JOIN clinic."workingSchedules" ws ON ws."veterinarianID"=v."veterinarianID" AND ws."workDate"=DATE '2026-12-22'
    WHERE cs."staffCode"='BS32' AND l.status='APPROVED'
    ON CONFLICT DO NOTHING;

    INSERT INTO clinic."leaveCoveragePlans" ("leaveDayID", "requirementKey", "serviceID", "veterinarianID", "recordedByStaffID")
    SELECT ld."leaveDayID", 'COV-SVC-KHAM-01', 1, 1, (SELECT "staffID" FROM clinic."clinicStaff" WHERE "staffCode"='QLPK30')
    FROM clinic."staffLeaveDays" ld
    JOIN clinic."staffLeaves" l ON l."leaveID"=ld."leaveID"
    JOIN clinic."clinicStaff" cs ON cs."staffID"=l."staffID"
    WHERE cs."staffCode"='BS32' AND l.status='APPROVED' AND ld."workDate"=DATE '2026-12-22'
    ON CONFLICT DO NOTHING;

END $$;

-- B. DON HANG SHOP (85), GIU CHO TON KHO, VOUCHER, HUY DON & TRA HANG SHOP
DO $$
DECLARE
    v_oid bigint; v_ord_id bigint; v_pid bigint; v_bid bigint; v_staff_rec bigint; v_uid_rec bigint; v_vid bigint;
    v_inv_id bigint; v_ii_id bigint;
BEGIN
    SELECT "staffID", "userID" INTO v_staff_rec, v_uid_rec FROM clinic."clinicStaff" WHERE "staffCode"='LT31';

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0001', 1, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Quỳnh Như", "phone": "0837593846", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "484, Lê Văn Việt", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-15T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0001', '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 1600000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 6, 'Royal Canin Mini Adult 800g', 'Gói 800g', 'Gói', 8, 165000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-001-L2';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 6, v_bid, 6, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=6 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -6, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-001-L3';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 6, v_bid, 2, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=6 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 103, 'Đồ Chơi Cao Su KONG Classic Size M', 'Size M', 'Cái', 1, 255000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 103, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=103 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0001');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0001', 1600000, 1600000, 'PAID', 880000, 'SP-D04-0001', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0002', 37, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Nguyễn Minh Anh", "phone": "0901234501", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "12 Nguyễn Văn Cừ", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-14T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0002', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 180000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 7, 'Royal Canin Indoor 27 400g', 'Gói 400g', 'Gói', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-001-L2';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 7, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=7 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0002');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0003', 38, 'READY_SHIP', '2026-12-13T10:15:00+07:00'::timestamptz, '2026-12-13T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Trần Ngọc Mai", "phone": "0901234502", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "45 Lê Lợi", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-13T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0003', '2026-12-13T10:15:00+07:00'::timestamptz, NULL, 140000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 24, 'Dây Dắt Kèm Yếm Thoáng Khí Size S', 'Size S', 'Bộ', 1, 115000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 24, v_bid, 1, 'RESERVED', '2026-12-13T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=24 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-13T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0003');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0003', 140000, 140000, 'PAID', 880002, 'SP-D04-0003', '2026-12-13T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0004', 39, 'READY_SHIP', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Lê Hoàng Nam", "phone": "0901234503", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "88 Võ Văn Ngân", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-12T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0004', '2026-12-12T10:15:00+07:00'::timestamptz, NULL, 320000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 104, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 'Size M', 'Bộ', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 104, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=104 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-12T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 12, 'Royal Canin Kitten 400g', 'Gói 400g', 'Gói', 1, 160000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 12, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=12 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-12T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0004');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0005', 40, 'READY_SHIP', '2026-12-11T10:15:00+07:00'::timestamptz, '2026-12-11T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Phạm Thu Hà", "phone": "0901234504", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "210 Phan Xích Long", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-11T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0005', '2026-12-11T10:15:00+07:00'::timestamptz, NULL, 365000, 'TRANSFER', 'GHN_DEMO', 50000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 28, 'Đồ Chơi Cao Su KONG Classic Size S', 'Size S', 'Cái', 2, 195000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 28, v_bid, 2, 'RESERVED', '2026-12-11T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=28 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-11T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 1, 40, 'PRODUCT', 'RESERVED', 50000, '{"code": "PETDEC15", "kind": "PRODUCT_PERCENT", "value": 15}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 1, 28, 50000);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0005');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0005', 365000, 365000, 'PAID', 880004, 'SP-D04-0005', '2026-12-11T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0006', 41, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Võ Thanh Trúc", "phone": "0901234505", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "15 Cách Mạng Tháng 8", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-15T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0006', '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 280000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 103, 'Đồ Chơi Cao Su KONG Classic Size M', 'Size M', 'Cái', 1, 255000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 103, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=103 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0006');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0007', 42, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Đặng Quốc Huy", "phone": "0901234506", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "67 Nguyễn Thị Thập", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-14T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0007', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 290000, 'TRANSFER', 'GHN_DEMO', 0, 25000, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 7, 'Royal Canin Indoor 27 400g', 'Gói 400g', 'Gói', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-001-L2';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 7, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=7 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 93, 'Whiskas Hạt Khô Vị Cá Biển 1.2kg', NULL, 'Gói', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-006-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 93, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=93 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 3, 42, 'SHIPPING', 'RESERVED', 25000, '{"code": "PETSHIP25", "kind": "SHIPPING_FIXED", "value": 25000}'::jsonb);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0007');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0007', 290000, 290000, 'PAID', 880006, 'SP-D04-0007', '2026-12-14T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0008', 43, 'READY_SHIP', '2026-12-13T10:15:00+07:00'::timestamptz, '2026-12-13T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Bùi Khánh Linh", "phone": "0901234507", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "104 Cộng Hòa", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-13T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0008', '2026-12-13T10:15:00+07:00'::timestamptz, NULL, 570000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 37, 'Royal Canin Indoor 27 2kg', 'Gói 2kg', 'Gói', 1, 545000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 37, v_bid, 1, 'RESERVED', '2026-12-13T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=37 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-13T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0008');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0009', 44, 'READY_SHIP', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Hồ Gia Hân", "phone": "0901234508", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "29 Hai Bà Trưng", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-12T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0009', '2026-12-12T10:15:00+07:00'::timestamptz, NULL, 315000, 'TRANSFER', 'GHN_DEMO', 30000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 12, 'Royal Canin Kitten 400g', 'Gói 400g', 'Gói', 2, 160000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 12, v_bid, 2, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=12 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-12T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 2, 44, 'PRODUCT', 'RESERVED', 30000, '{"code": "PET30K", "kind": "PRODUCT_FIXED", "value": 30000}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 2, 12, 30000);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0009');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0009', 315000, 315000, 'PAID', 880008, 'SP-D04-0009', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0010', 45, 'READY_SHIP', '2026-12-11T10:15:00+07:00'::timestamptz, '2026-12-11T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Ngô Quang Minh", "phone": "0901234509", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "320 Lý Thường Kiệt", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-11T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0010', '2026-12-11T10:15:00+07:00'::timestamptz, NULL, 715000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 91, 'Royal Canin Kitten 2kg', 'Gói 2kg', 'Gói', 1, 565000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 91, v_bid, 1, 'RESERVED', '2026-12-11T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=91 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-11T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 95, 'Me-O Kitten Vị Cá Biển 1.1kg', NULL, 'Gói', 1, 125000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-009-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 95, v_bid, 1, 'RESERVED', '2026-12-11T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=95 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-11T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0010');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0011', 46, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Đỗ Thùy Dương", "phone": "0901234510", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "56 Điện Biên Phủ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-15T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0011', '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 190000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 92, 'Royal Canin Mother & Babycat 400g', NULL, 'Gói', 1, 165000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-005-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 92, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=92 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0011');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0011', 190000, 190000, 'PAID', 880010, 'SP-D04-0011', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 46, v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'ISSUED', 190000, 'ONLINE', '2026-12-15T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 190000, 190000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0012', 47, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Vũ Tuấn Kiệt", "phone": "0901234511", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "190 Trường Chinh", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-14T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0012', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 160000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 93, 'Whiskas Hạt Khô Vị Cá Biển 1.2kg', NULL, 'Gói', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-006-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 93, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=93 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0012');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 47, v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'ISSUED', 160000, 'ONLINE', '2026-12-14T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 160000, 160000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0013', 48, 'READY_SHIP', '2026-11-26T10:15:00+07:00'::timestamptz, '2026-11-26T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Lý Bảo Ngọc", "phone": "0901234512", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "78 Hoàng Văn Thụ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-26T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0013', '2026-11-26T10:15:00+07:00'::timestamptz, NULL, 711000, 'TRANSFER', 'GHN_DEMO', 30000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 8, 'Whiskas Pate Cho Mèo Vị Cá Ngừ 80g', NULL, 'Gói', 2, 13000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-007-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 8, v_bid, 2, 'RESERVED', '2026-11-26T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=8 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-26T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 86, 'Royal Canin Medium Adult 4kg', NULL, 'Bao', 1, 690000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 86, v_bid, 1, 'RESERVED', '2026-11-26T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=86 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-26T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 2, 48, 'PRODUCT', 'RESERVED', 30000, '{"code": "PET30K", "kind": "PRODUCT_FIXED", "value": 30000}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 2, 8, 30000);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0013');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0013', 711000, 711000, 'PAID', 880012, 'SP-D04-0013', '2026-11-26T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 48, v_staff_rec, '2026-11-26T10:15:00+07:00'::timestamptz, 'ISSUED', 711000, 'ONLINE', '2026-11-26T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 711000, 711000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0014', 49, 'READY_SHIP', '2026-11-25T10:15:00+07:00'::timestamptz, '2026-11-25T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Trương Gia Bảo", "phone": "0901234513", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "142 Kinh Dương Vương", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-25T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0014', '2026-11-25T10:15:00+07:00'::timestamptz, NULL, 140000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 94, 'Me-O Hạt Cho Mèo Trưởng Thành Vị Cá Ngừ 1.1kg', NULL, 'Gói', 1, 115000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-008-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 94, v_bid, 1, 'RESERVED', '2026-11-25T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=94 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-25T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0014');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 49, v_staff_rec, '2026-11-25T10:15:00+07:00'::timestamptz, 'ISSUED', 140000, 'ONLINE', '2026-11-25T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 140000, 140000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0015', 51, 'READY_SHIP', '2026-11-24T10:15:00+07:00'::timestamptz, '2026-11-24T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Phan Anh Tuấn", "phone": "0901234515", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "401 Xa Lộ Hà Nội", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-24T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0015', '2026-11-24T10:15:00+07:00'::timestamptz, NULL, 150000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 95, 'Me-O Kitten Vị Cá Biển 1.1kg', NULL, 'Gói', 1, 125000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-009-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 95, v_bid, 1, 'RESERVED', '2026-11-24T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=95 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-24T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0015');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0015', 150000, 150000, 'PAID', 880014, 'SP-D04-0015', '2026-11-24T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 51, v_staff_rec, '2026-11-24T10:15:00+07:00'::timestamptz, 'ISSUED', 150000, 'ONLINE', '2026-11-24T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 150000, 150000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0016', 58, 'READY_SHIP', '2026-11-23T10:15:00+07:00'::timestamptz, '2026-11-23T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Vương Thảo Vy", "phone": "0901234522", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "33 Nguyễn Đình Chiểu", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-23T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0016', '2026-11-23T10:15:00+07:00'::timestamptz, NULL, 595000, 'COD', 'GHN_DEMO', 50000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 85, 'Royal Canin Mini Adult 2kg', 'Gói 2kg', 'Gói', 1, 385000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 85, v_bid, 1, 'RESERVED', '2026-11-23T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=85 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-23T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 88, 'Pedigree Adult Vị Bò & Rau Củ 3kg', 'Bao 3kg', 'Bao', 1, 235000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-006-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 88, v_bid, 1, 'RESERVED', '2026-11-23T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=88 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-23T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 1, 58, 'PRODUCT', 'RESERVED', 50000, '{"code": "PETDEC15", "kind": "PRODUCT_PERCENT", "value": 15}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 1, 85, 50000);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0016');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 58, v_staff_rec, '2026-11-23T10:15:00+07:00'::timestamptz, 'ISSUED', 595000, 'ONLINE', '2026-11-23T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 595000, 595000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0017', 1, 'READY_SHIP', '2026-11-22T10:15:00+07:00'::timestamptz, '2026-11-22T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Quỳnh Như", "phone": "0837593846", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "484, Lê Văn Việt", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-22T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0017', '2026-11-22T10:15:00+07:00'::timestamptz, NULL, 795000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 85, 'Royal Canin Mini Adult 2kg', 'Gói 2kg', 'Gói', 2, 385000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 85, v_bid, 2, 'RESERVED', '2026-11-22T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=85 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-22T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0017');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0017', 795000, 795000, 'PAID', 880016, 'SP-D04-0017', '2026-11-22T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 1, v_staff_rec, '2026-11-22T10:15:00+07:00'::timestamptz, 'ISSUED', 795000, 'ONLINE', '2026-11-22T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 795000, 795000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0018', 37, 'READY_SHIP', '2026-11-21T10:15:00+07:00'::timestamptz, '2026-11-21T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Nguyễn Minh Anh", "phone": "0901234501", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "12 Nguyễn Văn Cừ", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-21T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0018', '2026-11-21T10:15:00+07:00'::timestamptz, NULL, 715000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 86, 'Royal Canin Medium Adult 4kg', NULL, 'Bao', 1, 690000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 86, v_bid, 1, 'RESERVED', '2026-11-21T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=86 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-21T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0018');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 37, v_staff_rec, '2026-11-21T10:15:00+07:00'::timestamptz, 'ISSUED', 715000, 'ONLINE', '2026-11-21T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 715000, 715000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0019', 38, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Trần Ngọc Mai", "phone": "0901234502", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "45 Lê Lợi", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0019', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 840000, 'TRANSFER', 'GHN_DEMO', 50000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 87, 'Royal Canin Maxi Puppy 4kg', NULL, 'Bao', 1, 720000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 87, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=87 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 30, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 60ml', 'Chai 60ml', 'Chai', 1, 145000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 30, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=30 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 1, 38, 'PRODUCT', 'RESERVED', 50000, '{"code": "PETDEC15", "kind": "PRODUCT_PERCENT", "value": 15}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 1, 87, 50000);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0019');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0019', 840000, 840000, 'PAID', 880018, 'SP-D04-0019', '2026-11-20T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 38, v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'ISSUED', 840000, 'ONLINE', '2026-11-20T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 840000, 840000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0020', 39, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Lê Hoàng Nam", "phone": "0901234503", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "88 Võ Văn Ngân", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0020', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 150000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 9, 'Pedigree Adult Vị Bò & Rau Củ 1.5kg', 'Gói 1.5kg', 'Gói', 1, 125000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-005-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 9, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=9 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0020');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "issuedAt")
    VALUES (NULL, 39, v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'ISSUED', 150000, 'ONLINE', '2026-11-20T10:15:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceOrders" ("invoiceID", "orderID", "expectedAmount", "alreadyPaid")
    VALUES (v_inv_id, v_ord_id, 150000, 150000);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0021', 40, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Phạm Thu Hà", "phone": "0901234504", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "210 Phan Xích Long", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0021', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 495000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 88, 'Pedigree Adult Vị Bò & Rau Củ 3kg', 'Bao 3kg', 'Bao', 2, 235000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-006-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 88, v_bid, 2, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=88 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0021');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0021', 495000, 495000, 'PAID', 880020, 'SP-D04-0021', '2026-11-20T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0022', 41, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Võ Thanh Trúc", "phone": "0901234505", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "15 Cách Mạng Tháng 8", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0022', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 298000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 13, 'SmartHeart Adult Vị Bò Nướng 1.5kg', NULL, 'Gói', 1, 118000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-007-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 13, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=13 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 31, 'Cát Gỗ Hữu Cơ Cat''s Best Original 5L', 'Túi 5L', 'Túi', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 31, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=31 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0022');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0023', 42, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Đặng Quốc Huy", "phone": "0901234506", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "67 Nguyễn Thị Thập", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0023', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 128000, 'TRANSFER', 'GHN_DEMO', 0, 25000, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 89, 'SmartHeart Puppy Vị Bò & Sữa 1.5kg', NULL, 'Gói', 1, 128000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-008-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 89, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=89 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 3, 42, 'SHIPPING', 'RESERVED', 25000, '{"code": "PETSHIP25", "kind": "SHIPPING_FIXED", "value": 25000}'::jsonb);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0023');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0023', 128000, 128000, 'PAID', 880022, 'SP-D04-0023', '2026-11-20T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0024', 43, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Bùi Khánh Linh", "phone": "0901234507", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "104 Cộng Hòa", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0024', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 170000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 30, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 60ml', 'Chai 60ml', 'Chai', 1, 145000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 30, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=30 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0024');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0025', 44, 'READY_SHIP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Hồ Gia Hân", "phone": "0901234508", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "29 Hai Bà Trưng", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0025', '2026-11-20T10:15:00+07:00'::timestamptz, NULL, 690000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 102, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 125ml', 'Chai 125ml', 'Chai', 2, 245000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 102, v_bid, 2, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=102 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 101, 'Cát Gỗ Cat''s Best Smart Pellets 5L', NULL, 'Túi', 1, 175000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 101, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=101 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0025');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0025', 690000, 690000, 'PAID', 880024, 'SP-D04-0025', '2026-11-20T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0026', 45, 'READY_SHIP', '2026-12-08T10:15:00+07:00'::timestamptz, '2026-12-08T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Ngô Quang Minh", "phone": "0901234509", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "320 Lý Thường Kiệt", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-08T10:15:00+07:00'::timestamptz, v_staff_rec, 'GHN', 'GHN-DEMO-0026', '2026-12-08T10:15:00+07:00'::timestamptz, NULL, 43000, 'COD', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 32, 'Túi Dọn Vệ Sinh Thú Cưng Tự Hủy (Cuộn 15 túi)', NULL, 'Cuộn', 1, 18000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 32, v_bid, 1, 'RESERVED', '2026-12-08T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=32 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-08T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivered', 'GHN-DEMO-0026');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0027', 46, 'READY_PICKUP', '2026-12-07T10:15:00+07:00'::timestamptz, '2026-12-07T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Đỗ Thùy Dương", "phone": "0901234510", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "56 Điện Biên Phủ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-07T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-07T10:15:00+07:00'::timestamptz, v_staff_rec, 65000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 33, 'Bàn Chải Tắm Massage Cao Su Cho Chó Mèo', NULL, 'Cái', 1, 65000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 33, v_bid, 1, 'RESERVED', '2026-12-07T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=33 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-07T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0028', 47, 'READY_PICKUP', '2026-12-06T10:15:00+07:00'::timestamptz, '2026-12-06T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Vũ Tuấn Kiệt", "phone": "0901234511", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "190 Trường Chinh", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-06T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-06T10:15:00+07:00'::timestamptz, v_staff_rec, 240000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 31, 'Cát Gỗ Hữu Cơ Cat''s Best Original 5L', 'Túi 5L', 'Túi', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 31, v_bid, 1, 'RESERVED', '2026-12-06T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=31 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-06T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 107, 'Cỏ Khô Timothy Sấy Lạnh Cho Thỏ & Bọ Ú 500g', NULL, 'Gói', 1, 85000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 107, v_bid, 1, 'RESERVED', '2026-12-06T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=107 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-06T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0029', 48, 'READY_PICKUP', '2026-12-05T10:15:00+07:00'::timestamptz, '2026-12-05T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Lý Bảo Ngọc", "phone": "0901234512", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "78 Hoàng Văn Thụ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-05T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-05T10:15:00+07:00'::timestamptz, v_staff_rec, 570000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 100, 'Cát Gỗ Hữu Cơ Cat''s Best Original 10L', 'Bao 10L', 'Bao', 2, 285000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 100, v_bid, 2, 'RESERVED', '2026-12-05T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=100 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-05T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0030', 49, 'READY_PICKUP', '2026-12-04T10:15:00+07:00'::timestamptz, '2026-12-04T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Trương Gia Bảo", "phone": "0901234513", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "142 Kinh Dương Vương", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-04T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-04T10:15:00+07:00'::timestamptz, v_staff_rec, 175000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 101, 'Cát Gỗ Cat''s Best Smart Pellets 5L', NULL, 'Túi', 1, 175000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 101, v_bid, 1, 'RESERVED', '2026-12-04T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=101 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-04T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0031', 51, 'READY_PICKUP', '2026-12-03T10:15:00+07:00'::timestamptz, '2026-12-03T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Phan Anh Tuấn", "phone": "0901234515", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "401 Xa Lộ Hà Nội", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-12-03T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-03T10:15:00+07:00'::timestamptz, v_staff_rec, 133000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 105, 'Versele-Laga Crispy Muesli Hamster 400g', NULL, 'Gói', 1, 95000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 105, v_bid, 1, 'RESERVED', '2026-12-03T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=105 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-03T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 10, 'Pedigree Dentastix Chó Nhỏ (75g - 5 thanh)', 'Chó nhỏ (75g)', 'Gói', 1, 38000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 10, v_bid, 1, 'RESERVED', '2026-12-03T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=10 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-03T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0032', 58, 'READY_PICKUP', '2026-12-02T10:15:00+07:00'::timestamptz, '2026-12-02T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Vương Thảo Vy", "phone": "0901234522", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "33 Nguyễn Đình Chiểu", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-02T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-02T10:15:00+07:00'::timestamptz, v_staff_rec, 155000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 106, 'Versele-Laga Cuni Complete Cho Thỏ 500g', NULL, 'Gói', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 106, v_bid, 1, 'RESERVED', '2026-12-02T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=106 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-02T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0033', 1, 'READY_PICKUP', '2026-12-01T10:15:00+07:00'::timestamptz, '2026-12-01T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Quỳnh Như", "phone": "0837593846", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "484, Lê Văn Việt", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-12-01T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-12-01T10:15:00+07:00'::timestamptz, v_staff_rec, 170000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 107, 'Cỏ Khô Timothy Sấy Lạnh Cho Thỏ & Bọ Ú 500g', NULL, 'Gói', 2, 85000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 107, v_bid, 2, 'RESERVED', '2026-12-01T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=107 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-01T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0034', 37, 'READY_PICKUP', '2026-11-30T10:15:00+07:00'::timestamptz, '2026-11-30T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Nguyễn Minh Anh", "phone": "0901234501", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "12 Nguyễn Văn Cừ", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-30T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-30T10:15:00+07:00'::timestamptz, v_staff_rec, 123000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 11, 'Súp Thưởng CIAO Churu Vị Cá Ngừ (4x14g)', NULL, 'Gói', 1, 48000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 11, v_bid, 1, 'RESERVED', '2026-11-30T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=11 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-30T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 26, 'Bát Ăn Inox Đế Cao Su Chống Trượt 500ml', NULL, 'Cái', 1, 75000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-BOWL-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 26, v_bid, 1, 'RESERVED', '2026-11-30T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=26 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-30T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0035', 38, 'READY_PICKUP', '2026-11-29T10:15:00+07:00'::timestamptz, '2026-11-29T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Trần Ngọc Mai", "phone": "0901234502", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "45 Lê Lợi", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-29T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-29T10:15:00+07:00'::timestamptz, v_staff_rec, 48000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 96, 'Súp Thưởng CIAO Churu Vị Gà & Sò Điệp (4x14g)', NULL, 'Gói', 1, 48000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 96, v_bid, 1, 'RESERVED', '2026-11-29T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=96 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-29T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0036', 39, 'READY_PICKUP', '2026-11-28T10:15:00+07:00'::timestamptz, '2026-11-28T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Lê Hoàng Nam", "phone": "0901234503", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "88 Võ Văn Ngân", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-28T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-28T10:15:00+07:00'::timestamptz, v_staff_rec, 38000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 10, 'Pedigree Dentastix Chó Nhỏ (75g - 5 thanh)', 'Chó nhỏ (75g)', 'Gói', 1, 38000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 10, v_bid, 1, 'RESERVED', '2026-11-28T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=10 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-28T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0037', 40, 'READY_PICKUP', '2026-11-27T10:15:00+07:00'::timestamptz, '2026-11-27T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Phạm Thu Hà", "phone": "0901234504", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "210 Phan Xích Long", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-27T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-27T10:15:00+07:00'::timestamptz, v_staff_rec, 251000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 98, 'Pedigree Dentastix Chó Vừa (180g - 7 thanh)', 'Chó vừa (180g)', 'Gói', 2, 58000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 98, v_bid, 2, 'RESERVED', '2026-11-27T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=98 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-27T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 104, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 'Size M', 'Bộ', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 104, v_bid, 1, 'RESERVED', '2026-11-27T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=104 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-27T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0038', 41, 'READY_PICKUP', '2026-11-26T10:15:00+07:00'::timestamptz, '2026-11-26T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Võ Thanh Trúc", "phone": "0901234505", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "15 Cách Mạng Tháng 8", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-26T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-26T10:15:00+07:00'::timestamptz, v_staff_rec, 35000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 99, 'Bánh Thưởng SmartHeart Vị Thịt Xông Khói 100g', NULL, 'Gói', 1, 35000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 99, v_bid, 1, 'RESERVED', '2026-11-26T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=99 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-26T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0039', 42, 'READY_PICKUP', '2026-11-25T10:15:00+07:00'::timestamptz, '2026-11-25T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Đặng Quốc Huy", "phone": "0901234506", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "67 Nguyễn Thị Thập", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-25T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-25T10:15:00+07:00'::timestamptz, v_staff_rec, 75000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 26, 'Bát Ăn Inox Đế Cao Su Chống Trượt 500ml', NULL, 'Cái', 1, 75000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-BOWL-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 26, v_bid, 1, 'RESERVED', '2026-11-25T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=26 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-25T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0040', 43, 'READY_PICKUP', '2026-11-24T10:15:00+07:00'::timestamptz, '2026-11-24T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Bùi Khánh Linh", "phone": "0901234507", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "104 Cộng Hòa", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-24T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-24T10:15:00+07:00'::timestamptz, v_staff_rec, 200000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 25, 'Vòng Cổ Mèo Vải Mềm Có Chuông', NULL, 'Cái', 1, 45000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-COL-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 25, v_bid, 1, 'RESERVED', '2026-11-24T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=25 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-24T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 7, 'Royal Canin Indoor 27 400g', 'Gói 400g', 'Gói', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-001-L2';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 7, v_bid, 1, 'RESERVED', '2026-11-24T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=7 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-24T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0041', 44, 'READY_PICKUP', '2026-11-23T10:15:00+07:00'::timestamptz, '2026-11-23T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Hồ Gia Hân", "phone": "0901234508", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "29 Hai Bà Trưng", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-23T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-23T10:15:00+07:00'::timestamptz, v_staff_rec, 230000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 24, 'Dây Dắt Kèm Yếm Thoáng Khí Size S', 'Size S', 'Bộ', 2, 115000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 24, v_bid, 2, 'RESERVED', '2026-11-23T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=24 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-23T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0042', 45, 'READY_PICKUP', '2026-11-22T10:15:00+07:00'::timestamptz, '2026-11-22T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Ngô Quang Minh", "phone": "0901234509", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "320 Lý Thường Kiệt", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-22T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-22T10:15:00+07:00'::timestamptz, v_staff_rec, 135000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 104, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 'Size M', 'Bộ', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 104, v_bid, 1, 'RESERVED', '2026-11-22T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=104 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-22T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0043', 46, 'READY_PICKUP', '2026-11-21T10:15:00+07:00'::timestamptz, '2026-11-21T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Đỗ Thùy Dương", "phone": "0901234510", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "56 Điện Biên Phủ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, '2026-11-21T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-21T10:15:00+07:00'::timestamptz, v_staff_rec, 760000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 28, 'Đồ Chơi Cao Su KONG Classic Size S', 'Size S', 'Cái', 1, 195000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 28, v_bid, 1, 'RESERVED', '2026-11-21T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=28 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-21T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 91, 'Royal Canin Kitten 2kg', 'Gói 2kg', 'Gói', 1, 565000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 91, v_bid, 1, 'RESERVED', '2026-11-21T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=91 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-21T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0044', 47, 'READY_PICKUP', '2026-11-20T10:15:00+07:00'::timestamptz, '2026-11-20T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Vũ Tuấn Kiệt", "phone": "0901234511", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "190 Trường Chinh", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, NULL, NULL, '2026-11-20T10:15:00+07:00'::timestamptz, v_staff_rec, 255000, 'CASH', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 103, 'Đồ Chơi Cao Su KONG Classic Size M', 'Size M', 'Cái', 1, 255000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 103, v_bid, 1, 'RESERVED', '2026-11-20T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=103 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-11-20T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='COMPLETED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0045', 48, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Lý Bảo Ngọc", "phone": "0901234512", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "78 Hoàng Văn Thụ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0045', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 335000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 7, 'Royal Canin Indoor 27 400g', 'Gói 400g', 'Gói', 2, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-001-L2';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 7, v_bid, 2, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=7 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0045');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0045', 335000, 335000, 'PAID', 880044, 'SP-D04-0045', '2026-12-14T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0046', 49, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Trương Gia Bảo", "phone": "0901234513", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "142 Kinh Dương Vương", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0046', NULL, NULL, NULL, NULL, 'GHN_DEMO', 50000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 37, 'Royal Canin Indoor 27 2kg', 'Gói 2kg', 'Gói', 1, 545000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 37, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=37 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 8, 'Whiskas Pate Cho Mèo Vị Cá Ngừ 80g', NULL, 'Gói', 1, 13000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-007-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 8, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=8 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 1, 49, 'PRODUCT', 'RESERVED', 50000, '{"code": "PETDEC15", "kind": "PRODUCT_PERCENT", "value": 15}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 1, 37, 50000);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0046');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0047', 51, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Phan Anh Tuấn", "phone": "0901234515", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "401 Xa Lộ Hà Nội", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0047', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 185000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 12, 'Royal Canin Kitten 400g', 'Gói 400g', 'Gói', 1, 160000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 12, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=12 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0047');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0047', 185000, 185000, 'PAID', 880046, 'SP-D04-0047', '2026-12-14T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0048', 58, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Vương Thảo Vy", "phone": "0901234522", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "33 Nguyễn Đình Chiểu", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0048', NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 91, 'Royal Canin Kitten 2kg', 'Gói 2kg', 'Gói', 1, 565000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 91, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=91 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0048');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0049', 1, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Quỳnh Như", "phone": "0837593846", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "484, Lê Văn Việt", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0049', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 520000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 92, 'Royal Canin Mother & Babycat 400g', NULL, 'Gói', 2, 165000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-005-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 92, v_bid, 2, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=92 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 6, 'Royal Canin Mini Adult 800g', 'Gói 800g', 'Gói', 1, 165000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-001-L3';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 6, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=6 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0049');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0049', 520000, 520000, 'PAID', 880048, 'SP-D04-0049', '2026-12-14T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0050', 37, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Nguyễn Minh Anh", "phone": "0901234501", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "12 Nguyễn Văn Cừ", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0050', NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 93, 'Whiskas Hạt Khô Vị Cá Biển 1.2kg', NULL, 'Gói', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-006-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 93, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=93 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0050');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0051', 38, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Trần Ngọc Mai", "phone": "0901234502", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "45 Lê Lợi", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0051', '2026-12-14T10:15:00+07:00'::timestamptz, NULL, 38000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 8, 'Whiskas Pate Cho Mèo Vị Cá Ngừ 80g', NULL, 'Gói', 1, 13000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-007-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 8, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=8 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0051');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0051', 38000, 38000, 'PAID', 880050, 'SP-D04-0051', '2026-12-14T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0052', 39, 'READY_SHIP', '2026-12-14T10:15:00+07:00'::timestamptz, '2026-12-14T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Lê Hoàng Nam", "phone": "0901234503", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "88 Võ Văn Ngân", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0052', NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 94, 'Me-O Hạt Cho Mèo Trưởng Thành Vị Cá Ngừ 1.1kg', NULL, 'Gói', 1, 115000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-008-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 94, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=94 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 87, 'Royal Canin Maxi Puppy 4kg', NULL, 'Bao', 1, 720000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 87, v_bid, 1, 'RESERVED', '2026-12-14T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=87 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-14T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='SHIPPING', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivering', 'GHN-DEMO-0052');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0053', 40, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Phạm Thu Hà", "phone": "0901234504", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "210 Phan Xích Long", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 275000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 95, 'Me-O Kitten Vị Cá Biển 1.1kg', NULL, 'Gói', 2, 125000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-009-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 95, v_bid, 2, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=95 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0053', 275000, 275000, 'PAID', 880052, 'SP-D04-0053', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0054', 41, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Võ Thanh Trúc", "phone": "0901234505", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "15 Cách Mạng Tháng 8", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 190000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 6, 'Royal Canin Mini Adult 800g', 'Gói 800g', 'Gói', 1, 165000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-001-L3';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 6, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=6 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0054', 190000, 190000, 'PAID', 880053, 'SP-D04-0054', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0055', 42, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Đặng Quốc Huy", "phone": "0901234506", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "67 Nguyễn Thị Thập", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 528000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 85, 'Royal Canin Mini Adult 2kg', 'Gói 2kg', 'Gói', 1, 385000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 85, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=85 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 13, 'SmartHeart Adult Vị Bò Nướng 1.5kg', NULL, 'Gói', 1, 118000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-007-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 13, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=13 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0055', 528000, 528000, 'PAID', 880054, 'SP-D04-0055', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0056', 43, 'READY_SHIP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Bùi Khánh Linh", "phone": "0901234507", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "104 Cộng Hòa", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 715000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 86, 'Royal Canin Medium Adult 4kg', NULL, 'Bao', 1, 690000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 86, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=86 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0056', 715000, 715000, 'PAID', 880055, 'SP-D04-0056', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0057', 44, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'SEPAY', 0, '{"recipientName": "Hồ Gia Hân", "phone": "0901234508", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "29 Hai Bà Trưng", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, NULL, NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 250000, 'TRANSFER', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 9, 'Pedigree Adult Vị Bò & Rau Củ 1.5kg', 'Gói 1.5kg', 'Gói', 2, 125000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-005-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 9, v_bid, 2, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=9 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."pickupExtensions" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Xin gia hạn thêm 24h đến nhận hàng tại phòng khám', 'PENDING', NULL, NULL, NULL);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0057', 250000, 250000, 'PAID', 880056, 'SP-D04-0057', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0058', 45, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'SEPAY', 0, '{"recipientName": "Ngô Quang Minh", "phone": "0901234509", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "320 Lý Thường Kiệt", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 320000, 'TRANSFER', 'MANUAL', 50000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 9, 'Pedigree Adult Vị Bò & Rau Củ 1.5kg', 'Gói 1.5kg', 'Gói', 1, 125000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-005-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 9, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=9 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 102, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 125ml', 'Chai 125ml', 'Chai', 1, 245000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 102, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=102 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 1, 45, 'PRODUCT', 'RESERVED', 50000, '{"code": "PETDEC15", "kind": "PRODUCT_PERCENT", "value": 15}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 1, 9, 50000);

    INSERT INTO billing."pickupExtensions" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Xin gia hạn thêm 24h đến nhận hàng tại phòng khám', 'APPROVED', now(), v_uid_rec, 'Đã gia hạn 24h');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0058', 320000, 320000, 'PAID', 880057, 'SP-D04-0058', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0059', 46, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'SEPAY', 0, '{"recipientName": "Đỗ Thùy Dương", "phone": "0901234510", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "56 Điện Biên Phủ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, NULL, NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 235000, 'TRANSFER', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 88, 'Pedigree Adult Vị Bò & Rau Củ 3kg', 'Bao 3kg', 'Bao', 1, 235000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-006-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 88, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=88 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0059', 235000, 235000, 'PAID', 880058, 'SP-D04-0059', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0060', 47, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'SEPAY', 0, '{"recipientName": "Vũ Tuấn Kiệt", "phone": "0901234511", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "190 Trường Chinh", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, '2026-12-15T10:15:00+07:00'::timestamptz, NULL, 118000, 'TRANSFER', 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 13, 'SmartHeart Adult Vị Bò Nướng 1.5kg', NULL, 'Gói', 1, 118000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-007-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 13, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=13 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0060', 118000, 118000, 'PAID', 880059, 'SP-D04-0060', '2026-12-15T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0061', 48, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Lý Bảo Ngọc", "phone": "0901234512", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "78 Hoàng Văn Thụ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 89, 'SmartHeart Puppy Vị Bò & Sữa 1.5kg', NULL, 'Gói', 2, 128000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-008-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 89, v_bid, 2, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=89 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 31, 'Cát Gỗ Hữu Cơ Cat''s Best Original 5L', 'Túi 5L', 'Túi', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 31, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=31 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0062', 49, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Trương Gia Bảo", "phone": "0901234513", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "142 Kinh Dương Vương", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 30, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 60ml', 'Chai 60ml', 'Chai', 1, 145000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 30, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=30 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0063', 51, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Phan Anh Tuấn", "phone": "0901234515", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "401 Xa Lộ Hà Nội", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 102, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 125ml', 'Chai 125ml', 'Chai', 1, 245000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 102, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=102 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0064', 58, 'READY_PICKUP', '2026-12-15T10:15:00+07:00'::timestamptz, '2026-12-15T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Vương Thảo Vy", "phone": "0901234522", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "33 Nguyễn Đình Chiểu", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 32, 'Túi Dọn Vệ Sinh Thú Cưng Tự Hủy (Cuộn 15 túi)', NULL, 'Cuộn', 1, 18000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 32, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=32 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 105, 'Versele-Laga Crispy Muesli Hamster 400g', NULL, 'Gói', 1, 95000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 105, v_bid, 1, 'RESERVED', '2026-12-15T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=105 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-15T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0065', 1, 'CONFIRMED', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Quỳnh Như", "phone": "0837593846", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "484, Lê Văn Việt", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 33, 'Bàn Chải Tắm Massage Cao Su Cho Chó Mèo', NULL, 'Cái', 2, 65000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-004-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 33, v_bid, 2, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đề nghị hủy đơn để đổi sản phẩm khác', 'PENDING', NULL, NULL, NULL);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0066', 37, 'CONFIRMED', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Nguyễn Minh Anh", "phone": "0901234501", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "12 Nguyễn Văn Cừ", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 23250, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 31, 'Cát Gỗ Hữu Cơ Cat''s Best Original 5L', 'Túi 5L', 'Túi', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 31, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 1, 37, 'PRODUCT', 'RESERVED', 23250, '{"code": "PETDEC15", "kind": "PRODUCT_PERCENT", "value": 15}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 1, 31, 23250);

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đề nghị hủy đơn để đổi sản phẩm khác', 'PENDING', NULL, NULL, NULL);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0067', 38, 'CONFIRMED', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Trần Ngọc Mai", "phone": "0901234502", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "45 Lê Lợi", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 101, 'Cát Gỗ Cat''s Best Smart Pellets 5L', NULL, 'Túi', 1, 175000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 101, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 11, 'Súp Thưởng CIAO Churu Vị Cá Ngừ (4x14g)', NULL, 'Gói', 1, 48000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 11, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đề nghị hủy đơn để đổi sản phẩm khác', 'REJECTED', now(), v_uid_rec, 'Đơn hàng đang được chuẩn bị không thể hủy');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0068', 39, 'CONFIRMED', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Lê Hoàng Nam", "phone": "0901234503", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "88 Võ Văn Ngân", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 101, 'Cát Gỗ Cat''s Best Smart Pellets 5L', NULL, 'Túi', 1, 175000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 101, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đề nghị hủy đơn để đổi sản phẩm khác', 'REJECTED', now(), v_uid_rec, 'Đơn hàng đang được chuẩn bị không thể hủy');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0069', 40, 'CONFIRMED', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Phạm Thu Hà", "phone": "0901234504", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "210 Phan Xích Long", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 105, 'Versele-Laga Crispy Muesli Hamster 400g', NULL, 'Gói', 2, 95000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 105, v_bid, 2, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đề nghị hủy đơn để đổi sản phẩm khác', 'REJECTED', now(), v_uid_rec, 'Đơn hàng đang được chuẩn bị không thể hủy');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0070', 41, 'CONFIRMED', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'PICKUP', 'AT_CLINIC', 0, '{"recipientName": "Võ Thanh Trúc", "phone": "0901234505", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "15 Cách Mạng Tháng 8", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 106, 'Versele-Laga Cuni Complete Cho Thỏ 500g', NULL, 'Gói', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 106, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 98, 'Pedigree Dentastix Chó Vừa (180g - 7 thanh)', 'Chó vừa (180g)', 'Gói', 1, 58000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 98, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0071', 42, 'PENDING', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Đặng Quốc Huy", "phone": "0901234506", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "67 Nguyễn Thị Thập", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 107, 'Cỏ Khô Timothy Sấy Lạnh Cho Thỏ & Bọ Ú 500g', NULL, 'Gói', 1, 85000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 107, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0072', 43, 'PENDING', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Bùi Khánh Linh", "phone": "0901234507", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "104 Cộng Hòa", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 11, 'Súp Thưởng CIAO Churu Vị Cá Ngừ (4x14g)', NULL, 'Gói', 1, 48000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 11, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0073', 44, 'PENDING', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Hồ Gia Hân", "phone": "0901234508", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "29 Hai Bà Trưng", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 96, 'Súp Thưởng CIAO Churu Vị Gà & Sò Điệp (4x14g)', NULL, 'Gói', 2, 48000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 96, v_bid, 2, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 25, 'Vòng Cổ Mèo Vải Mềm Có Chuông', NULL, 'Cái', 1, 45000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-COL-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 25, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0074', 45, 'PENDING', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Ngô Quang Minh", "phone": "0901234509", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "320 Lý Thường Kiệt", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 10, 'Pedigree Dentastix Chó Nhỏ (75g - 5 thanh)', 'Chó nhỏ (75g)', 'Gói', 1, 38000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 10, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0075', 46, 'PENDING', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Đỗ Thùy Dương", "phone": "0901234510", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "56 Điện Biên Phủ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 98, 'Pedigree Dentastix Chó Vừa (180g - 7 thanh)', 'Chó vừa (180g)', 'Gói', 1, 58000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 98, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0076', 47, 'PENDING', '2026-12-16T10:15:00+07:00'::timestamptz, '2026-12-16T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Vũ Tuấn Kiệt", "phone": "0901234511", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "190 Trường Chinh", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 99, 'Bánh Thưởng SmartHeart Vị Thịt Xông Khói 100g', NULL, 'Gói', 1, 35000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 99, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 28, 'Đồ Chơi Cao Su KONG Classic Size S', 'Size S', 'Cái', 1, 195000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 28, v_bid, 1, 'RESERVED', '2026-12-16T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0077', 48, 'READY_SHIP', '2026-12-10T10:15:00+07:00'::timestamptz, '2026-12-10T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Lý Bảo Ngọc", "phone": "0901234512", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "78 Hoàng Văn Thụ", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0077', NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 26, 'Bát Ăn Inox Đế Cao Su Chống Trượt 500ml', NULL, 'Cái', 2, 75000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-BOWL-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 26, v_bid, 2, 'RESERVED', '2026-12-10T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=26 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-10T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='DELIVERY_FAILED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivery_fail', 'GHN-DEMO-0077');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0078', 49, 'READY_SHIP', '2026-12-10T10:15:00+07:00'::timestamptz, '2026-12-10T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Trương Gia Bảo", "phone": "0901234513", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "142 Kinh Dương Vương", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0078', NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 25, 'Vòng Cổ Mèo Vải Mềm Có Chuông', NULL, 'Cái', 1, 45000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-COL-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 25, v_bid, 1, 'RESERVED', '2026-12-10T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=25 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-10T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='DELIVERY_FAILED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivery_fail', 'GHN-DEMO-0078');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0079', 51, 'READY_SHIP', '2026-12-10T10:15:00+07:00'::timestamptz, '2026-12-10T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Phan Anh Tuấn", "phone": "0901234515", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "401 Xa Lộ Hà Nội", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, 'GHN', 'GHN-DEMO-0079', NULL, NULL, NULL, NULL, 'GHN_DEMO', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 24, 'Dây Dắt Kèm Yếm Thoáng Khí Size S', 'Size S', 'Bộ', 1, 115000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 24, v_bid, 1, 'RESERVED', '2026-12-10T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=24 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-10T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 37, 'Royal Canin Indoor 27 2kg', 'Gói 2kg', 'Gói', 1, 545000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 37, v_bid, 1, 'RESERVED', '2026-12-10T10:15:00+07:00'::timestamptz);

    UPDATE billing."orderStockReservations" SET status='CONSUMED' WHERE "orderID"=v_ord_id AND "productID"=37 AND "batchID"=v_bid;
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'SHOP_ORDER', v_ord_id, 'Xuất kho đơn hàng Shop DATA04', v_staff_rec, '2026-12-10T10:15:00+07:00'::timestamptz, 'SHOP-SALE-' || v_ord_id);

    UPDATE billing.orders SET status='DELIVERY_FAILED', "cancelReason"=NULL WHERE "orderID"=v_ord_id;

    INSERT INTO billing."shippingEvents" ("orderID", source, status, "trackingCode")
    VALUES (v_ord_id, 'GHN_DEMO', 'delivery_fail', 'GHN-DEMO-0079');

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0080', 58, 'PENDING', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'PICKUP', 'COD', 0, '{"recipientName": "Vương Thảo Vy", "phone": "0901234522", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "33 Nguyễn Đình Chiểu", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 104, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 'Size M', 'Bộ', 1, 135000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 104, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Khách hàng yêu cầu hủy đơn (mô phỏng)' WHERE "orderID"=v_ord_id;

    UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=v_ord_id AND status='RESERVED';

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0081', 1, 'PENDING', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'DELIVERY', 'COD', 25000, '{"recipientName": "Quỳnh Như", "phone": "0837593846", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "484, Lê Văn Việt", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, NULL, NULL, NULL, NULL, 'GHN_DEMO', 30000, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 28, 'Đồ Chơi Cao Su KONG Classic Size S', 'Size S', 'Cái', 2, 195000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-001-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 28, v_bid, 2, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."shopOrderVouchers" ("orderID", "voucherID", "ownerID", bucket, status, discount, snapshot)
    VALUES (v_ord_id, 2, 1, 'PRODUCT', 'RESERVED', 30000, '{"code": "PET30K", "kind": "PRODUCT_FIXED", "value": 30000}'::jsonb);

    INSERT INTO billing."shopOrderVoucherAllocations" ("orderID", "voucherID", "productID", discount)
    VALUES (v_ord_id, 2, 28, 30000);

    UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Khách hàng yêu cầu hủy đơn (mô phỏng)' WHERE "orderID"=v_ord_id;

    UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=v_ord_id AND status='RESERVED';

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0082', 37, 'PENDING', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'PICKUP', 'COD', 0, '{"recipientName": "Nguyễn Minh Anh", "phone": "0901234501", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "12 Nguyễn Văn Cừ", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'MANUAL', 0, 0, 'NONE')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 103, 'Đồ Chơi Cao Su KONG Classic Size M', 'Size M', 'Cái', 1, 255000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 103, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 92, 'Royal Canin Mother & Babycat 400g', NULL, 'Gói', 1, 165000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-005-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 92, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Khách hàng yêu cầu hủy đơn (mô phỏng)' WHERE "orderID"=v_ord_id;

    UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=v_ord_id AND status='RESERVED';

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0083', 38, 'PENDING', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Trần Ngọc Mai", "phone": "0901234502", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "45 Lê Lợi", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, '2026-12-12T10:15:00+07:00'::timestamptz, NULL, 180000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'NEED_REFUND')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 7, 'Royal Canin Indoor 27 400g', 'Gói 400g', 'Gói', 1, 155000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-001-L3';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 7, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Khách hàng yêu cầu hủy đơn (mô phỏng)' WHERE "orderID"=v_ord_id;

    UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=v_ord_id AND status='RESERVED';

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đặt nhầm muốn hủy đơn đã thanh toán', 'APPROVED', '2026-12-12T10:15:00+07:00'::timestamptz, v_uid_rec, 'Đã duyệt hủy đơn');

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0083', 180000, 180000, 'PAID', 880082, 'SP-D04-0083', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0084', 39, 'PENDING', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'PICKUP', 'SEPAY', 0, '{"recipientName": "Lê Hoàng Nam", "phone": "0901234503", "province": "Hồ Chí Minh", "ward": "Phường Dĩ An", "addressLine": "88 Võ Văn Ngân", "ghnProvinceId": 1000001, "ghnWardCode": "1003594"}'::jsonb, NULL, NULL, NULL, NULL, '2026-12-12T10:15:00+07:00'::timestamptz, NULL, 545000, 'TRANSFER', 'MANUAL', 0, 0, 'REFUNDED')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 37, 'Royal Canin Indoor 27 2kg', 'Gói 2kg', 'Gói', 1, 545000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-002-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 37, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Khách hàng yêu cầu hủy đơn (mô phỏng)' WHERE "orderID"=v_ord_id;

    UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=v_ord_id AND status='RESERVED';

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đặt nhầm muốn hủy đơn đã thanh toán', 'APPROVED', '2026-12-12T10:15:00+07:00'::timestamptz, v_uid_rec, 'Đã duyệt hủy đơn');

    INSERT INTO billing."orderRefunds" ("orderID", bank, account, holder, amount, ref, "outTxId", "bankReference", "observedAt")
    VALUES (v_ord_id, 'MBBank', '0901234501', 'Lê Hoàng Nam', 545000, 'RF-D04-ORD-D04-0084', 900183, 'FT-D04-83', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0084', 545000, 545000, 'PAID', 880083, 'SP-D04-0084', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing.orders ("orderCode", "ownerID", status, "createdAt", "updatedAt", "deliveryMethod", "paymentMethod", "shippingFee", "addressSnapshot", "handedAt", "handedBy", carrier, "trackingCode", "paidAt", "paidBy", "paidAmount", "paidVia", "shippingSource", "productVoucherDiscount", "shippingVoucherDiscount", "refundStatus")
    VALUES ('ORD-D04-0085', 40, 'PENDING', '2026-12-12T10:15:00+07:00'::timestamptz, '2026-12-12T10:15:00+07:00'::timestamptz, 'DELIVERY', 'SEPAY', 25000, '{"recipientName": "Phạm Thu Hà", "phone": "0901234504", "province": "Hồ Chí Minh", "ward": "Phường Tăng Nhơn Phú", "addressLine": "210 Phan Xích Long", "ghnProvinceId": 1000001, "ghnWardCode": "1003581"}'::jsonb, NULL, NULL, 'GHN', NULL, '2026-12-12T10:15:00+07:00'::timestamptz, NULL, 460000, 'TRANSFER', 'GHN_DEMO', 0, 0, 'REFUNDED')
    RETURNING "orderID" INTO v_ord_id;

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 12, 'Royal Canin Kitten 400g', 'Gói 400g', 'Gói', 2, 160000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 12, v_bid, 2, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."orderItems" ("orderID", "productID", "productName", "variantLabel", unit, quantity, "unitPrice")
    VALUES (v_ord_id, 94, 'Me-O Hạt Cho Mèo Trưởng Thành Vị Cá Ngừ 1.1kg', NULL, 'Gói', 1, 115000);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-008-L1';
    INSERT INTO billing."orderStockReservations" ("orderID", "productID", "batchID", quantity, status, "createdAt")
    VALUES (v_ord_id, 94, v_bid, 1, 'RESERVED', '2026-12-12T10:15:00+07:00'::timestamptz);

    UPDATE billing.orders SET status='CANCELLED', "cancelReason"='Khách hàng yêu cầu hủy đơn (mô phỏng)' WHERE "orderID"=v_ord_id;

    UPDATE billing."orderStockReservations" SET status='RELEASED' WHERE "orderID"=v_ord_id AND status='RESERVED';

    INSERT INTO billing."orderCancelRequests" ("orderID", reason, status, "resolvedAt", "resolvedBy", response)
    VALUES (v_ord_id, 'Khách đặt nhầm muốn hủy đơn đã thanh toán', 'APPROVED', '2026-12-12T10:15:00+07:00'::timestamptz, v_uid_rec, 'Đã duyệt hủy đơn');

    INSERT INTO billing."orderRefunds" ("orderID", bank, account, holder, amount, ref, "outTxId", "bankReference", "observedAt")
    VALUES (v_ord_id, 'MBBank', '0901234501', 'Phạm Thu Hà', 460000, 'RF-D04-ORD-D04-0085', 900184, 'FT-D04-84', '2026-12-12T10:15:00+07:00'::timestamptz);

    INSERT INTO billing."paymentTransactions" ("orderID", provider, "paymentRef", "expectedAmount", "paidAmount", status, "sepayTxId", "referenceCode", "paidAt")
    VALUES (v_ord_id, 'SEPAY', 'VM-ORD-D04-0085', 460000, 460000, 'PAID', 880084, 'SP-D04-0085', '2026-12-12T10:15:00+07:00'::timestamptz);

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0001';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'REFUNDED', 'Trả hàng theo chính sách 7 ngày', 'Sản phẩm còn nguyên bao bì muốn đổi loại khác', 'CLINIC', 'CASH', NULL, NULL, NULL, NULL,
            now(), v_uid_rec, 'Đã xử lý yêu cầu trả hàng', 'CUSTOMER_CHANGE_MIND', 165000,
            now(), v_staff_rec,
            now(), v_staff_rec,
            165000, 165000,
            'CASH', now(), v_staff_rec,
            True, 'DONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 6, 1, 1, 165000, 1, 0, 1);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-001-L2';
    INSERT INTO billing."shopReturnLotInspections" ("orderID", "productID", "batchID", "restockQty", note, "staffID")
    VALUES (v_ord_id, 6, v_bid, 1, 'Hàng nguyên vẹn nhập lại lô gốc', v_staff_rec);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey")
    VALUES (v_bid, 'RETURN', 1, 'SHOP_RETURN', v_ord_id, 'Nhập lại kho hàng trả nguyên vẹn DATA04', v_staff_rec, 'DATA04-SRET-' || v_ord_id);

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0002';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'REFUNDED', 'Trả hàng theo chính sách 7 ngày', 'Bao bì bị rách nhẹ trong quá trình vận chuyển', 'SHIP', 'BANK', '{"recipientName": "Nguy\u1ec5n Minh Anh", "phone": "0901234501", "province": "H\u1ed3 Ch\u00ed Minh", "ward": "Ph\u01b0\u1eddng D\u0129 An", "addressLine": "12 Nguy\u1ec5n V\u0103n C\u1eeb"}'::jsonb, 'MBBank', '0901234501', 'Nguyễn Minh Anh',
            now(), v_uid_rec, 'Đã xử lý yêu cầu trả hàng', 'CUSTOMER_CHANGE_MIND', 155000,
            now(), v_staff_rec,
            now(), v_staff_rec,
            155000, 155000,
            'BANK', now(), v_staff_rec,
            True, 'DONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 7, 1, 1, 155000, 0, 1, 1);

    INSERT INTO billing."shopReturnRefunds" ("orderID", bank, account, holder, amount, ref, "outTxId", "bankReference", "observedAt")
    VALUES (v_ord_id, 'MBBank', '0901234501', 'Nguyễn Minh Anh', 155000, 'SRF-D04-ORD-D04-0002', 910001, 'FT-SRF-1', now());

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0003';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'NEED_REFUND', 'Trả hàng theo chính sách 7 ngày', 'Khách mang trả hàng đúng hạn, chờ chuyển khoản hoàn', 'CLINIC', 'BANK', NULL, 'MBBank', '0901234501', 'Trần Ngọc Mai',
            now(), v_uid_rec, 'Đã xử lý yêu cầu trả hàng', 'CUSTOMER_CHANGE_MIND', 115000,
            now(), v_staff_rec,
            now(), v_staff_rec,
            115000, 115000,
            NULL, NULL, NULL,
            True, 'DONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 24, 1, 1, 115000, 1, 0, 1);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-001-L1';
    INSERT INTO billing."shopReturnLotInspections" ("orderID", "productID", "batchID", "restockQty", note, "staffID")
    VALUES (v_ord_id, 24, v_bid, 1, 'Hàng nguyên vẹn nhập lại lô gốc', v_staff_rec);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey")
    VALUES (v_bid, 'RETURN', 1, 'SHOP_RETURN', v_ord_id, 'Nhập lại kho hàng trả nguyên vẹn DATA04', v_staff_rec, 'DATA04-SRET-' || v_ord_id);

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0004';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'RECEIVED', 'Trả hàng theo chính sách 7 ngày', 'Lễ tân đã tiếp nhận hàng trả, chờ kiểm tra', 'CLINIC', 'CASH', NULL, NULL, NULL, NULL,
            now(), v_uid_rec, 'Đã xử lý yêu cầu trả hàng', 'CUSTOMER_CHANGE_MIND', 135000,
            now(), v_staff_rec,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL, NULL,
            False, 'NONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 104, 1, 1, 135000, 0, 0, 1);

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0005';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'APPROVED', 'Trả hàng theo chính sách 7 ngày', 'Đã duyệt trả hàng, chờ khách mang đến phòng khám', 'CLINIC', 'CASH', NULL, NULL, NULL, NULL,
            now(), v_uid_rec, 'Đã xử lý yêu cầu trả hàng', 'CUSTOMER_CHANGE_MIND', 195000,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL, NULL,
            False, 'NONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 28, 1, 1, 195000, 0, 0, NULL);

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0006';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'PENDING', 'Trả hàng theo chính sách 7 ngày', 'Yêu cầu trả hàng mới gửi chờ lễ tân xét duyệt (demo)', 'CLINIC', 'CASH', NULL, NULL, NULL, NULL,
            NULL, NULL, NULL, NULL, 255000,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL, NULL,
            False, 'NONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 103, 1, 1, 255000, 0, 0, NULL);

    SELECT "orderID" INTO v_ord_id FROM billing.orders WHERE "orderCode"='ORD-D04-0007';
    INSERT INTO billing."shopReturnRequests" ("orderID", status, reason, description, method, "refundMethod", address, bank, account, holder, "resolvedAt", "resolvedBy", response, cause, "estimatedRefund", "receivedAt", "receivedByStaffID", "inspectedAt", "inspectedByStaffID", "goodsRefundAmount", "finalRefundAmount", "actualRefundMethod", "refundedAt", "refundedByStaffID", "inventoryReconciled", "reconciliationStatus", "finalFeePayer")
    VALUES (v_ord_id, 'REJECTED', 'Trả hàng theo chính sách 7 ngày', 'Sản phẩm đã mở sử dụng quá lâu không đủ điều kiện', 'CLINIC', 'CASH', NULL, NULL, NULL, NULL,
            now(), v_uid_rec, 'Đã xử lý yêu cầu trả hàng', 'CUSTOMER_CHANGE_MIND', 155000,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL,
            NULL, NULL, NULL,
            False, 'NONE', 'CLINIC');

    INSERT INTO billing."shopReturnItems" ("orderID", "productID", quantity, "approvedQuantity", "unitPrice", "restockRefundQty", "refundNoRestockQty", "receivedQuantity")
    VALUES (v_ord_id, 7, 1, 0, 155000, 0, 0, NULL);
END $$;

-- C. HOA DON POS TAI QUAY (44), DIEU CHINH TRA HANG POS (5), DOI SOAT SEPAY (4)
DO $$
DECLARE
    v_inv_id bigint; v_ii_id bigint; v_bid bigint; v_staff_rec bigint; v_oid bigint; v_adj_id bigint;
BEGIN
    SELECT "staffID" INTO v_staff_rec FROM clinic."clinicStaff" WHERE "staffCode"='LT31';

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-16T15:10:00+07:00'::timestamptz, 'ISSUED', 150000, 'POS', 'Khách lẻ quầy #1', '0988001000', '2026-12-16T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 26, 'Bát Ăn Inox Đế Cao Su Chống Trượt 500ml', 2, 75000, 150000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-BOWL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-16T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 150000, 'SUCCESS', 'CASH', '2026-12-16T15:10:00+07:00'::timestamptz, v_staff_rec);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-BOWL-001-L1';
    INSERT INTO billing."invoiceAdjustments" ("invoiceID", "sourceKind", "returnStatus", "refundStatus", "adjustmentAmount", "refundAmount", reason, "createdByStaffID", "receivedByStaffID", "receivedAt", "inspectedByStaffID", "inspectedAt", "idempotencyKey")
    VALUES (v_inv_id, 'POS_RETURN', 'COMPLETED', 'REFUNDED', 75000, 75000, 'Khách trả 1 sản phẩm POS nguyên vẹn', v_staff_rec, v_staff_rec, now(), v_staff_rec, now(), 'DATA04-ADJ-POS-1')
    RETURNING "adjustmentID" INTO v_adj_id;
    INSERT INTO billing."invoiceAdjustmentItems" ("adjustmentID", "invoiceItemID", "productID", "batchID", "itemName", quantity, "unitPrice", amount, condition, "restockQty", "restockedAt")
    VALUES (v_adj_id, v_ii_id, 26, v_bid, 'Bát Ăn Inox Đế Cao Su Chống Trượt 500ml', 1, 75000, 75000, 'ELIGIBLE', 1, now());
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey")
    VALUES (v_bid, 'RETURN', 1, 'POS_RETURN', v_adj_id, 'Nhập lại kho hàng trả POS nguyên vẹn', v_staff_rec, 'DATA04-POSRET-' || v_adj_id);
    INSERT INTO billing."invoiceRefunds" ("adjustmentID", "invoiceID", method, status, amount, "refundedByStaffID", "refundedAt", note)
    VALUES (v_adj_id, v_inv_id, 'CASH', 'REFUNDED', 75000, v_staff_rec, now(), 'Đã hoàn tiền mặt tại quầy');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 2, v_staff_rec, '2026-12-15T15:10:00+07:00'::timestamptz, 'ISSUED', 135000, 'POS', NULL, NULL, '2026-12-15T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 104, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 1, 135000, 135000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-15T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 135000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-15T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0002', 135000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770001, v_inv_id, 135000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-15T15:10:00+07:00'::timestamptz);

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."invoiceAdjustments" ("invoiceID", "sourceKind", "returnStatus", "refundStatus", "adjustmentAmount", "refundAmount", reason, "createdByStaffID", "receivedByStaffID", "receivedAt", "inspectedByStaffID", "inspectedAt", "idempotencyKey")
    VALUES (v_inv_id, 'POS_RETURN', 'COMPLETED', 'NEED_REFUND', 135000, 135000, 'Khách trả hàng POS chờ chuyển khoản hoàn (demo)', v_staff_rec, v_staff_rec, now(), v_staff_rec, now(), 'DATA04-ADJ-POS-2')
    RETURNING "adjustmentID" INTO v_adj_id;
    INSERT INTO billing."invoiceAdjustmentItems" ("adjustmentID", "invoiceItemID", "productID", "batchID", "itemName", quantity, "unitPrice", amount, condition, "restockQty")
    VALUES (v_adj_id, v_ii_id, 104, v_bid, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 1, 135000, 135000, 'DAMAGED', 0);
    INSERT INTO billing."invoiceRefunds" ("adjustmentID", "invoiceID", method, status, amount, bank, account, holder, ref)
    VALUES (v_adj_id, v_inv_id, 'BANK_TRANSFER', 'PENDING', 135000, 'Vietcombank', '0123456789', 'Khách lẻ POS', 'POSRF-D04-0002');

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 3, v_staff_rec, '2026-12-14T15:10:00+07:00'::timestamptz, 'ISSUED', 155000, 'POS', NULL, NULL, '2026-12-14T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 7, 'Royal Canin Indoor 27 400g', 1, 155000, 155000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-001-L3';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-14T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 155000, 'SUCCESS', 'CASH', '2026-12-14T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."invoiceAdjustments" ("invoiceID", "sourceKind", "returnStatus", "refundStatus", "adjustmentAmount", "refundAmount", reason, "createdByStaffID", "idempotencyKey")
    VALUES (v_inv_id, 'POS_RETURN', 'REQUESTED', 'NONE', 155000, 0, 'Phiếu trả hàng POS mới tạo chờ kiểm tra (demo)', v_staff_rec, 'DATA04-ADJ-POS-3')
    RETURNING "adjustmentID" INTO v_adj_id;

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-13T15:10:00+07:00'::timestamptz, 'ISSUED', 565000, 'POS', 'Khách lẻ quầy #4', '0988001003', '2026-12-13T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 91, 'Royal Canin Kitten 2kg', 1, 565000, 565000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-004-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-13T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 565000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-13T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0004', 565000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770003, v_inv_id, 565000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-13T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 14, v_staff_rec, '2026-12-12T15:10:00+07:00'::timestamptz, 'ISSUED', 13000, 'POS', NULL, NULL, '2026-12-12T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 8, 'Whiskas Pate Cho Mèo Vị Cá Ngừ 80g', 1, 13000, 13000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-007-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-12T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 13000, 'SUCCESS', 'CASH', '2026-12-12T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 37, v_staff_rec, '2026-12-11T15:10:00+07:00'::timestamptz, 'ISSUED', 330000, 'POS', NULL, NULL, '2026-12-11T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 6, 'Royal Canin Mini Adult 800g', 2, 165000, 330000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-001-L3';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-11T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 330000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-11T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0006', 330000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770005, v_inv_id, 330000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-11T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-10T15:10:00+07:00'::timestamptz, 'ISSUED', 125000, 'POS', 'Khách lẻ quầy #7', '0988001006', '2026-12-10T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 9, 'Pedigree Adult Vị Bò & Rau Củ 1.5kg', 1, 125000, 125000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-10T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 125000, 'SUCCESS', 'CASH', '2026-12-10T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 39, v_staff_rec, '2026-12-09T15:10:00+07:00'::timestamptz, 'ISSUED', 118000, 'POS', NULL, NULL, '2026-12-09T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 13, 'SmartHeart Adult Vị Bò Nướng 1.5kg', 1, 118000, 118000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-007-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-09T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 118000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-09T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0008', 118000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770007, v_inv_id, 118000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-09T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 40, v_staff_rec, '2026-12-08T15:10:00+07:00'::timestamptz, 'ISSUED', 245000, 'POS', NULL, NULL, '2026-12-08T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 102, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 125ml', 1, 245000, 245000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-08T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 245000, 'SUCCESS', 'CASH', '2026-12-08T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-07T15:10:00+07:00'::timestamptz, 'ISSUED', 155000, 'POS', 'Khách lẻ quầy #10', '0988001009', '2026-12-07T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 31, 'Cát Gỗ Hữu Cơ Cat''s Best Original 5L', 1, 155000, 155000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-07T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 155000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-07T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0010', 155000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770009, v_inv_id, 155000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-07T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 42, v_staff_rec, '2026-12-06T15:10:00+07:00'::timestamptz, 'ISSUED', 190000, 'POS', NULL, NULL, '2026-12-06T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 105, 'Versele-Laga Crispy Muesli Hamster 400g', 2, 95000, 190000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-06T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 190000, 'SUCCESS', 'CASH', '2026-12-06T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 43, v_staff_rec, '2026-12-05T15:10:00+07:00'::timestamptz, 'ISSUED', 48000, 'POS', NULL, NULL, '2026-12-05T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 11, 'Súp Thưởng CIAO Churu Vị Cá Ngừ (4x14g)', 1, 48000, 48000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-05T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 48000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-05T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0012', 48000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770011, v_inv_id, 48000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-05T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-04T15:10:00+07:00'::timestamptz, 'ISSUED', 58000, 'POS', 'Khách lẻ quầy #13', '0988001012', '2026-12-04T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 98, 'Pedigree Dentastix Chó Vừa (180g - 7 thanh)', 1, 58000, 58000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-04T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 58000, 'SUCCESS', 'CASH', '2026-12-04T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 45, v_staff_rec, '2026-12-03T15:10:00+07:00'::timestamptz, 'ISSUED', 45000, 'POS', NULL, NULL, '2026-12-03T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 25, 'Vòng Cổ Mèo Vải Mềm Có Chuông', 1, 45000, 45000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-COL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-03T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 45000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-03T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0014', 45000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770013, v_inv_id, 45000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-03T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 46, v_staff_rec, '2026-12-02T15:10:00+07:00'::timestamptz, 'ISSUED', 195000, 'POS', NULL, NULL, '2026-12-02T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 28, 'Đồ Chơi Cao Su KONG Classic Size S', 1, 195000, 195000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-02T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 195000, 'SUCCESS', 'CASH', '2026-12-02T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-01T15:10:00+07:00'::timestamptz, 'ISSUED', 320000, 'POS', 'Khách lẻ quầy #16', '0988001015', '2026-12-01T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 12, 'Royal Canin Kitten 400g', 2, 160000, 320000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-01T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 320000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-01T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0016', 320000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770015, v_inv_id, 320000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-01T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 48, v_staff_rec, '2026-11-30T15:10:00+07:00'::timestamptz, 'ISSUED', 165000, 'POS', NULL, NULL, '2026-11-30T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 92, 'Royal Canin Mother & Babycat 400g', 1, 165000, 165000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-30T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 165000, 'SUCCESS', 'CASH', '2026-11-30T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 49, v_staff_rec, '2026-11-29T15:10:00+07:00'::timestamptz, 'ISSUED', 115000, 'POS', NULL, NULL, '2026-11-29T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 94, 'Me-O Hạt Cho Mèo Trưởng Thành Vị Cá Ngừ 1.1kg', 1, 115000, 115000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-008-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-29T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 115000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-29T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0018', 115000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770017, v_inv_id, 115000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-11-29T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-11-28T15:10:00+07:00'::timestamptz, 'ISSUED', 385000, 'POS', 'Khách lẻ quầy #19', '0988001018', '2026-11-28T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 85, 'Royal Canin Mini Adult 2kg', 1, 385000, 385000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-28T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 385000, 'SUCCESS', 'CASH', '2026-11-28T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 51, v_staff_rec, '2026-11-27T15:10:00+07:00'::timestamptz, 'ISSUED', 125000, 'POS', NULL, NULL, '2026-11-27T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 9, 'Pedigree Adult Vị Bò & Rau Củ 1.5kg', 1, 125000, 125000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-005-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-27T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 125000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-27T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0020', 125000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770019, v_inv_id, 125000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-11-27T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 52, v_staff_rec, '2026-11-26T15:10:00+07:00'::timestamptz, 'ISSUED', 256000, 'POS', NULL, NULL, '2026-11-26T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 89, 'SmartHeart Puppy Vị Bò & Sữa 1.5kg', 2, 128000, 256000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-008-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-26T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 256000, 'SUCCESS', 'CASH', '2026-11-26T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-11-25T15:10:00+07:00'::timestamptz, 'ISSUED', 18000, 'POS', 'Khách lẻ quầy #22', '0988001021', '2026-11-25T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 32, 'Túi Dọn Vệ Sinh Thú Cưng Tự Hủy (Cuộn 15 túi)', 1, 18000, 18000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-25T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 18000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-25T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0022', 18000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770021, v_inv_id, 18000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-11-25T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 54, v_staff_rec, '2026-11-24T15:10:00+07:00'::timestamptz, 'ISSUED', 175000, 'POS', NULL, NULL, '2026-11-24T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 101, 'Cát Gỗ Cat''s Best Smart Pellets 5L', 1, 175000, 175000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-24T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 175000, 'SUCCESS', 'CASH', '2026-11-24T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 55, v_staff_rec, '2026-11-23T15:10:00+07:00'::timestamptz, 'ISSUED', 155000, 'POS', NULL, NULL, '2026-11-23T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 106, 'Versele-Laga Cuni Complete Cho Thỏ 500g', 1, 155000, 155000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-23T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 155000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-23T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0024', 155000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770023, v_inv_id, 155000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-11-23T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-11-22T15:10:00+07:00'::timestamptz, 'ISSUED', 48000, 'POS', 'Khách lẻ quầy #25', '0988001024', '2026-11-22T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 96, 'Súp Thưởng CIAO Churu Vị Gà & Sò Điệp (4x14g)', 1, 48000, 48000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-CAT-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-22T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 48000, 'SUCCESS', 'CASH', '2026-11-22T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 57, v_staff_rec, '2026-12-16T15:10:00+07:00'::timestamptz, 'ISSUED', 70000, 'POS', NULL, NULL, '2026-12-16T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 99, 'Bánh Thưởng SmartHeart Vị Thịt Xông Khói 100g', 2, 35000, 70000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-16T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 70000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-16T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0026', 70000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770025, v_inv_id, 70000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-16T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 58, v_staff_rec, '2026-12-15T15:10:00+07:00'::timestamptz, 'ISSUED', 115000, 'POS', NULL, NULL, '2026-12-15T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 24, 'Dây Dắt Kèm Yếm Thoáng Khí Size S', 1, 115000, 115000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-15T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 115000, 'SUCCESS', 'CASH', '2026-12-15T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-14T15:10:00+07:00'::timestamptz, 'ISSUED', 255000, 'POS', 'Khách lẻ quầy #28', '0988001027', '2026-12-14T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 103, 'Đồ Chơi Cao Su KONG Classic Size M', 1, 255000, 255000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-TOY-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-14T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 255000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-14T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0028', 255000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770027, v_inv_id, 255000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-14T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 2, v_staff_rec, '2026-12-13T15:10:00+07:00'::timestamptz, 'ISSUED', 160000, 'POS', NULL, NULL, '2026-12-13T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 12, 'Royal Canin Kitten 400g', 1, 160000, 160000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-13T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 160000, 'SUCCESS', 'CASH', '2026-12-13T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 3, v_staff_rec, '2026-12-12T15:10:00+07:00'::timestamptz, 'ISSUED', 135000, 'POS', NULL, NULL, '2026-12-12T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 93, 'Whiskas Hạt Khô Vị Cá Biển 1.2kg', 1, 135000, 135000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-12T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 135000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-12T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0030', 135000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770029, v_inv_id, 135000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-12T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-11T15:10:00+07:00'::timestamptz, 'ISSUED', 250000, 'POS', 'Khách lẻ quầy #31', '0988001030', '2026-12-11T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 95, 'Me-O Kitten Vị Cá Biển 1.1kg', 2, 125000, 250000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-009-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-11T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 250000, 'SUCCESS', 'CASH', '2026-12-11T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 14, v_staff_rec, '2026-12-10T15:10:00+07:00'::timestamptz, 'ISSUED', 690000, 'POS', NULL, NULL, '2026-12-10T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 86, 'Royal Canin Medium Adult 4kg', 1, 690000, 690000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-10T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 690000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-10T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0032', 690000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770031, v_inv_id, 690000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-10T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 37, v_staff_rec, '2026-12-09T15:10:00+07:00'::timestamptz, 'ISSUED', 235000, 'POS', NULL, NULL, '2026-12-09T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 88, 'Pedigree Adult Vị Bò & Rau Củ 3kg', 1, 235000, 235000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-006-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-09T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 235000, 'SUCCESS', 'CASH', '2026-12-09T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-08T15:10:00+07:00'::timestamptz, 'ISSUED', 145000, 'POS', 'Khách lẻ quầy #34', '0988001033', '2026-12-08T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 30, 'Dung Dịch Vệ Sinh Tai Virbac Epi-Otic 60ml', 1, 145000, 145000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-08T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 145000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-08T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0034', 145000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770033, v_inv_id, 145000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-08T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 39, v_staff_rec, '2026-12-07T15:10:00+07:00'::timestamptz, 'ISSUED', 65000, 'POS', NULL, NULL, '2026-12-07T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 33, 'Bàn Chải Tắm Massage Cao Su Cho Chó Mèo', 1, 65000, 65000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CARE-004-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-07T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 65000, 'SUCCESS', 'CASH', '2026-12-07T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 40, v_staff_rec, '2026-12-06T15:10:00+07:00'::timestamptz, 'ISSUED', 350000, 'POS', NULL, NULL, '2026-12-06T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 101, 'Cát Gỗ Cat''s Best Smart Pellets 5L', 2, 175000, 350000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-HYG-CAT-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-06T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 350000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-06T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0036', 350000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770035, v_inv_id, 350000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-06T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-05T15:10:00+07:00'::timestamptz, 'ISSUED', 85000, 'POS', 'Khách lẻ quầy #37', '0988001036', '2026-12-05T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 107, 'Cỏ Khô Timothy Sấy Lạnh Cho Thỏ & Bọ Ú 500g', 1, 85000, 85000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-SM-FOOD-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-05T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 85000, 'SUCCESS', 'CASH', '2026-12-05T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 42, v_staff_rec, '2026-12-04T15:10:00+07:00'::timestamptz, 'ISSUED', 38000, 'POS', NULL, NULL, '2026-12-04T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 10, 'Pedigree Dentastix Chó Nhỏ (75g - 5 thanh)', 1, 38000, 38000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-TREAT-DOG-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-04T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 38000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-04T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0038', 38000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770037, v_inv_id, 38000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-04T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 43, v_staff_rec, '2026-12-03T15:10:00+07:00'::timestamptz, 'ISSUED', 75000, 'POS', NULL, NULL, '2026-12-03T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 26, 'Bát Ăn Inox Đế Cao Su Chống Trượt 500ml', 1, 75000, 75000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-BOWL-001-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-03T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 75000, 'SUCCESS', 'CASH', '2026-12-03T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-12-02T15:10:00+07:00'::timestamptz, 'ISSUED', 135000, 'POS', 'Khách lẻ quầy #40', '0988001039', '2026-12-02T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 104, 'Dây Dắt Kèm Yếm Thoáng Khí Size M', 1, 135000, 135000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-ACC-LEASH-002-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-02T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 135000, 'SUCCESS', 'BANK_TRANSFER', '2026-12-02T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0040', 135000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770039, v_inv_id, 135000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-12-02T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 45, v_staff_rec, '2026-12-01T15:10:00+07:00'::timestamptz, 'ISSUED', 320000, 'POS', NULL, NULL, '2026-12-01T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 12, 'Royal Canin Kitten 400g', 2, 160000, 320000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-003-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 2);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -2, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-12-01T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 320000, 'SUCCESS', 'CASH', '2026-12-01T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 46, v_staff_rec, '2026-11-30T15:10:00+07:00'::timestamptz, 'ISSUED', 565000, 'POS', NULL, NULL, '2026-11-30T15:10:00+07:00'::timestamptz)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 91, 'Royal Canin Kitten 2kg', 1, 565000, 565000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-004-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-30T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID")
    VALUES (v_inv_id, 565000, 'SUCCESS', 'BANK_TRANSFER', '2026-11-30T15:10:00+07:00'::timestamptz, v_staff_rec);

    INSERT INTO billing."posTransfers" ("invoiceID", "paymentRef", "expectedAmount", status)
    VALUES (v_inv_id, 'POS-D04-0042', 565000, 'PAID');
    INSERT INTO billing."posTransferEvents" ("sepayTxId", "invoiceID", amount, "rawPayload", "receivedAt")
    VALUES (770041, v_inv_id, 565000, '{"source":"SIMULATED_DATA04"}'::jsonb, '2026-11-30T15:10:00+07:00'::timestamptz);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, NULL, v_staff_rec, '2026-11-29T15:10:00+07:00'::timestamptz, 'DRAFT', 13000, 'POS', 'Khách lẻ quầy #43', '0988001042', NULL)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 8, 'Whiskas Pate Cho Mèo Vị Cá Ngừ 80g', 1, 13000, 13000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-CAT-007-L1';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-29T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing.invoices ("visitID", "ownerID", "createdByStaffID", "createdAt", status, total, "invoiceType", "customerName", "customerPhone", "issuedAt")
    VALUES (NULL, 48, v_staff_rec, '2026-11-28T15:10:00+07:00'::timestamptz, 'DRAFT', 385000, 'POS', NULL, NULL, NULL)
    RETURNING "invoiceID" INTO v_inv_id;
    INSERT INTO billing."invoiceItems" ("invoiceID", "sourceType", "sourceID", name, quantity, "unitPrice", amount)
    VALUES (v_inv_id, 'PRODUCT', 85, 'Royal Canin Mini Adult 2kg', 1, 385000, 385000)
    RETURNING "invoiceItemID" INTO v_ii_id;

    SELECT "batchID" INTO v_bid FROM inventory."productBatches" WHERE "lotNumber"='LOT-FOOD-DOG-002-L2';
    INSERT INTO billing."invoiceStockAllocations" ("invoiceItemID", "batchID", quantity) VALUES (v_ii_id, v_bid, 1);
    INSERT INTO inventory."inventoryTransactions" ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "createdAt", "operationKey")
    VALUES (v_bid, 'SALE', -1, 'POS_INVOICE', v_inv_id, 'Xuất kho bán hàng POS DATA04', v_staff_rec, '2026-11-28T15:10:00+07:00'::timestamptz, 'DATA04-POS-' || v_inv_id || '-' || 1);

    INSERT INTO billing."invoiceReconciliations" ("sepayTxId", "invoiceID", "paymentRef", "expectedAmount", "receivedAmount", "differenceAmount", reason, status, "resolutionNote", "rawPayload")
    SELECT 990001, (SELECT MIN("invoiceID") FROM billing.invoices WHERE "invoiceType"='POS' AND status='ISSUED'), 'RECON-D04-OVER', 165000, 200000, 35000, 'OVERPAID', 'PENDING', 'Khách chuyển dư 35.000 đ chờ đối soát (demo)', '{"sim":"OVERPAID"}'::jsonb;

    INSERT INTO billing."invoiceReconciliations" ("sepayTxId", "invoiceID", "paymentRef", "expectedAmount", "receivedAmount", "differenceAmount", reason, status, "resolutionNote", "resolvedByStaffID", "resolvedAt", "rawPayload")
    SELECT 990002, (SELECT MAX("invoiceID") FROM billing.invoices WHERE "invoiceType"='POS' AND status='ISSUED'), 'RECON-D04-DUP', 150000, 150000, 150000, 'PAID_CASH_THEN_BANK', 'REFUND_CREATED', 'Đã thu tiền mặt rồi khách vẫn chuyển khoản, đã tạo hoàn tiền', v_staff_rec, now(), '{"sim":"PAID_CASH_THEN_BANK"}'::jsonb;

    INSERT INTO billing."invoiceReconciliations" ("sepayTxId", "invoiceID", "paymentRef", "expectedAmount", "receivedAmount", "differenceAmount", reason, status, "resolutionNote", "resolvedByStaffID", "resolvedAt", "rawPayload")
    SELECT 990003, NULL, 'RECON-D04-CQR', 0, 120000, 120000, 'CANCELLED_QR', 'VERIFIED', 'Chuyển khoản vào mã QR đã hủy, đã xác minh chứng từ', v_staff_rec, now(), '{"sim":"CANCELLED_QR"}'::jsonb;

    INSERT INTO billing."invoiceReconciliations" ("sepayTxId", "invoiceID", "paymentRef", "expectedAmount", "receivedAmount", "differenceAmount", reason, status, "resolutionNote", "resolvedByStaffID", "resolvedAt", "rawPayload")
    SELECT 990004, NULL, 'RECON-D04-UND', 200000, 180000, -20000, 'UNDERPAID', 'ALLOCATED', 'Đã ghi nhận phần tiền thực nhận và đối soát phần thiếu', v_staff_rec, now(), '{"sim":"UNDERPAID"}'::jsonb;

END $$;

-- D. THONG BAO HAI CHIEU (notification.notifications)

INSERT INTO notification.notifications ("userID", type, title, content, "referenceType", "referenceID", "isRead", "readAt", "createdAt")
SELECT o."userID", 'APPOINTMENT_CONFIRMED', 'Lịch hẹn đã được xác nhận',
       'Lịch hẹn ' || a."appointmentCode" || ' đã được xác nhận.', 'APPOINTMENT', a."appointmentID",
       (a."scheduledDate" < DATE '2026-12-16'), CASE WHEN a."scheduledDate" < DATE '2026-12-16' THEN now() ELSE NULL END, now() - interval '1 hour'
FROM booking.appointments a
JOIN medical.pets p ON p."petID"=a."petID"
JOIN medical."ownerProfiles" o ON o."ownerID"=p."ownerID"
WHERE a."appointmentCode" LIKE 'APT-D04-%' AND a.status IN ('CONFIRMED','COMPLETED')
LIMIT 25;

INSERT INTO notification.notifications ("userID", type, title, content, "referenceType", "referenceID", "isRead", "readAt", "createdAt")
SELECT o."userID", 'ORDER_STATUS', 'Cập nhật đơn hàng Shop',
       'Đơn hàng ' || ord."orderCode" || ' hiện ở trạng thái ' || ord.status || '.', 'SHOP_ORDER', ord."orderID",
       (ord.status='COMPLETED'), CASE WHEN ord.status='COMPLETED' THEN now() ELSE NULL END, now() - interval '30 minutes'
FROM billing.orders ord
JOIN medical."ownerProfiles" o ON o."ownerID"=ord."ownerID"
WHERE ord."orderCode" LIKE 'ORD-D04-%'
LIMIT 25;

-- E. ASSERTIONS KIEM TRA TOAN VEN DATA04
DO $$
DECLARE m_old record; m_cur record; diff_cnt bigint; bad_cnt bigint;
        c_apts bigint; c_vis bigint; c_ords bigint; c_invs bigint; c_rx bigint; c_vac bigint; c_ret bigint;
BEGIN
    SELECT * INTO m_old FROM _d4_snap_meta;
    SELECT (SELECT COUNT(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema NOT IN ('pg_catalog','information_schema')) AS tbl_cnt,
           (SELECT COUNT(*) FROM pg_constraint WHERE contype='f' AND connamespace IN (SELECT oid FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast'))) AS fk_cnt,
           (SELECT COUNT(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog','information_schema')) AS trig_cnt INTO m_cur;
    IF m_cur IS DISTINCT FROM m_old THEN RAISE EXCEPTION 'ASSERT FAIL: Database metadata changed!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_0 EXCEPT ALL SELECT to_jsonb(t) FROM "auth"."users" t) UNION ALL (SELECT to_jsonb(t) FROM "auth"."users" t EXCEPT ALL SELECT row_j FROM _d4_snap_0)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table auth.users modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_1 EXCEPT ALL SELECT to_jsonb(t) FROM "auth"."roles" t) UNION ALL (SELECT to_jsonb(t) FROM "auth"."roles" t EXCEPT ALL SELECT row_j FROM _d4_snap_1)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table auth.roles modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_2 EXCEPT ALL SELECT to_jsonb(t) FROM "auth"."permissions" t) UNION ALL (SELECT to_jsonb(t) FROM "auth"."permissions" t EXCEPT ALL SELECT row_j FROM _d4_snap_2)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table auth.permissions modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_3 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."clinicStaff" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."clinicStaff" t EXCEPT ALL SELECT row_j FROM _d4_snap_3)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table clinic.clinicStaff modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_4 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."veterinarians" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."veterinarians" t EXCEPT ALL SELECT row_j FROM _d4_snap_4)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table clinic.veterinarians modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_5 EXCEPT ALL SELECT to_jsonb(t) FROM "inventory"."products" t) UNION ALL (SELECT to_jsonb(t) FROM "inventory"."products" t EXCEPT ALL SELECT row_j FROM _d4_snap_5)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table inventory.products modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_6 EXCEPT ALL SELECT to_jsonb(t) FROM "inventory"."medicineProfiles" t) UNION ALL (SELECT to_jsonb(t) FROM "inventory"."medicineProfiles" t EXCEPT ALL SELECT row_j FROM _d4_snap_6)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table inventory.medicineProfiles modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_7 EXCEPT ALL SELECT to_jsonb(t) FROM "inventory"."suppliers" t) UNION ALL (SELECT to_jsonb(t) FROM "inventory"."suppliers" t EXCEPT ALL SELECT row_j FROM _d4_snap_7)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table inventory.suppliers modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_8 EXCEPT ALL SELECT to_jsonb(t) FROM "medical"."vaccines" t) UNION ALL (SELECT to_jsonb(t) FROM "medical"."vaccines" t EXCEPT ALL SELECT row_j FROM _d4_snap_8)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table medical.vaccines modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_9 EXCEPT ALL SELECT to_jsonb(t) FROM "clinic"."services" t) UNION ALL (SELECT to_jsonb(t) FROM "clinic"."services" t EXCEPT ALL SELECT row_j FROM _d4_snap_9)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table clinic.services modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_10 EXCEPT ALL SELECT to_jsonb(t) FROM "billing"."shopVouchers" t) UNION ALL (SELECT to_jsonb(t) FROM "billing"."shopVouchers" t EXCEPT ALL SELECT row_j FROM _d4_snap_10)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table billing.shopVouchers modified!'; END IF;
    SELECT COUNT(*) INTO diff_cnt FROM ((SELECT row_j FROM _d4_snap_11 EXCEPT ALL SELECT to_jsonb(t) FROM "audit"."events" t) UNION ALL (SELECT to_jsonb(t) FROM "audit"."events" t EXCEPT ALL SELECT row_j FROM _d4_snap_11)) d;
    IF diff_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Preserved table audit.events modified!'; END IF;

    SELECT COUNT(*) INTO bad_cnt FROM (SELECT "batchID", SUM("quantityChange") AS book FROM inventory."inventoryTransactions" GROUP BY "batchID" HAVING SUM("quantityChange") < 0) q;
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co % lo ton kho am!', bad_cnt; END IF;

    SELECT COUNT(*) INTO bad_cnt FROM (
        SELECT b."batchID", COALESCE(SUM(t."quantityChange"),0) AS book,
               COALESCE((SELECT SUM(r.quantity) FROM billing."orderStockReservations" r WHERE r."batchID"=b."batchID" AND r.status='RESERVED'),0) AS held
        FROM inventory."productBatches" b LEFT JOIN inventory."inventoryTransactions" t USING ("batchID")
        GROUP BY b."batchID"
    ) x WHERE held > book;
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co % lo giu cho vuot ton kho!', bad_cnt; END IF;

    SELECT COUNT(*) INTO bad_cnt FROM booking.appointments a
    JOIN clinic.veterinarians v ON v."veterinarianID"=a."veterinarianID"
    JOIN clinic."staffLeaves" l ON l."staffID"=v."staffID" AND l.status='APPROVED'
    WHERE a.status NOT IN ('CANCELLED','NO_SHOW') AND a."scheduledDate" BETWEEN (l."startAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AND (l."endAt" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
    IF bad_cnt > 0 THEN RAISE EXCEPTION 'ASSERT FAIL: Co % lich hen trung ngay nghi APPROVED!', bad_cnt; END IF;

    SELECT (SELECT COUNT(*) FROM booking.appointments),
           (SELECT COUNT(*) FROM medical."medicalVisits"),
           (SELECT COUNT(*) FROM billing.orders),
           (SELECT COUNT(*) FROM billing.invoices),
           (SELECT COUNT(*) FROM medical.prescriptions),
           (SELECT COUNT(*) FROM medical."vaccinationRecords"),
           (SELECT COUNT(*) FROM billing."shopReturnRequests")
    INTO c_apts, c_vis, c_ords, c_invs, c_rx, c_vac, c_ret;

    RAISE NOTICE 'ALL DATA04 ASSERTIONS PASSED (appointments=%, visits=%, orders=%, invoices=%, prescriptions=%, vaccinations=%, shop_returns=%).',
        c_apts, c_vis, c_ords, c_invs, c_rx, c_vac, c_ret;
END $$;

-- MAC DINH ROLLBACK; CHI DOI THANH COMMIT; SAU KHI DUYET!
ROLLBACK;
-- COMMIT;
