# BÁO CÁO KIỂM THỬ THỰC TẾ – DATA04_FINAL

- **Thời gian kiểm thử:** 2026-12-16
- **Database nguồn (chỉ đọc / backup):** `vetmate_integration` (sau DATA03)
- **File backup nguồn:** `D:\Backups\VetMate\vetmate_integration_after_data03.dump` (`447,017` bytes, `pg_dump -Fc` thoát mã `0`)
- **Database kiểm thử biệt lập:** `vetmate_data04_test` (restore sạch từ bản dump bằng `pg_restore`, thoát mã `0`)
- **Cam kết an toàn:** Không ghi lên `vetmate_integration`. Không gọi SePay, GHN, SMTP, webhook hoặc scheduler.

---

## 1. Lỗi phát hiện khi chạy thử & cách khắc phục
1. **`bill_clinical_source` trên `billing.invoiceItems`:** Ban đầu gán `sourceID = v_vis_id` gây trùng `(sourceType, sourceID)`. Đã sửa dùng đúng `performedServiceID`, `prescriptionItemID`, `vaccinationID`.
2. **`ckVaccinationNextDate` trên `medical.vaccinationRecords`:** Trường hợp quá hạn nhắc tiêm sinh từ ngày tiêm gần `TODAY` khiến `nextDueDate < vaccinationDate`. Đã sửa tính `nextDueDate` theo `vaccinationDate + 7 ngày` với các mũi tiêm cũ.
3. **`billing.guard_reserved_stock` khi xuất kho Shop:** Cần `UPDATE orderStockReservations SET status='CONSUMED'` trước khi `INSERT inventoryTransactions ('SALE')` để tránh chạm khóa tồn đang giữ trong khi `check_consumed_sale` kiểm tra hoãn đến cuối transaction.

---

## 2. Kết quả kiểm thử chính thức trên `vetmate_data04_test`

| Bước | Nội dung kiểm thử | Kết quả thực tế |
|---|---|---|
| 1 | Backup `vetmate_integration` sau DATA03 (`pg_dump -Fc`) | **PASS** (`rc=0`, `447,017` bytes) |
| 2 | Restore sạch sang `vetmate_data04_test` (`pg_restore`) | **PASS** (`rc=0`) |
| 3 | Chạy [DATA04_audit.sql](file:///d:/VetMate/database/data04/DATA04_audit.sql) | **PASS** (`rc=0`) |
| 4 | Chạy thử [DATA04_seed.sql](file:///d:/VetMate/database/data04/DATA04_seed.sql) với `ROLLBACK` | **PASS** (`rc=0`, `NOTICE: ALL DATA04 ASSERTIONS PASSED (appointments=108, visits=72, orders=85, invoices=116, prescriptions=36, vaccinations=26, shop_returns=7).`) |
| 5 | Kiểm tra bảo toàn sau `ROLLBACK` (`appointments`, `orders`, `invoices`) | **PASS** (`(0, 0, 0)`) |
| 6 | Chạy `DATA04_seed.sql` với `COMMIT` trên `vetmate_data04_test` | **PASS** (`rc=0`, `ALL DATA04 ASSERTIONS PASSED ...`) |
| 7 | Chạy [DATA04_verify.sql](file:///d:/VetMate/database/data04/DATA04_verify.sql) | **PASS** (`rc=0`, **10/10** tiêu chí đạt `PASS`) |
| 8 | Kiểm tra chống chạy lặp (Idempotency) | **PASS** (`rc=3`, `ABORT: DATA04 da duoc ap dung truoc do!`) |

---

## 3. Kiểm thử runtime ứng dụng Flask trên `vetmate_data04_test`
- `app.manager.stock_overview.snapshot()`: `products=83`, `soon=5`, `low=3`, `empty=5`.
- `app.inventory.stock.plan()` (FEFO `FOOD-DOG-001` qty=`5`): Trả về `[(164, '1.000', '2027-01-05'), (165, '4.000', '2027-06-20')]` (đã trừ `6` ở đơn Shop và cộng lại `1` hàng trả nguyên vẹn về đúng lô `164`).
- `app.booking.scheduling.available_slots()` (`2026-12-17`, `vet 1`): `30` slot khả dụng.
- `app.shop.vouchers.cards()`: `8` voucher công khai đang hiệu lực.
- `Flask test_client`: `GET /` (`200`), `GET /shop` (`308`), `GET /shop/vouchers` (`200`).
