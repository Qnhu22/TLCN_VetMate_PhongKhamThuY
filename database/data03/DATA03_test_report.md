# BÁO CÁO KIỂM THỬ THỰC TẾ – DATA03_FINAL

- **Thời gian kiểm thử:** 2026-12-16
- **Database nguồn (chỉ đọc / backup):** `vetmate_integration` (sau DATA02)
- **File backup nguồn:** `D:\Backups\VetMate\vetmate_integration_after_data02.dump` (`431,494` bytes, `pg_dump -Fc` thoát mã `0`)
- **Database kiểm thử biệt lập:** `vetmate_data03_test` (restore sạch từ bản dump bằng `pg_restore`, thoát mã `0`)
- **Cam kết an toàn:** Tuyệt đối không ghi lên `vetmate_integration`. Không gọi SePay, GHN, SMTP, webhook hoặc scheduler.

---

## 1. Kết quả kiểm thử SQL trên `vetmate_data03_test`

| Bước | Nội dung kiểm thử | Kết quả thực tế |
|---|---|---|
| 1 | Backup `vetmate_integration` sau DATA02 (`pg_dump -Fc`) | **PASS** (`rc=0`, `431,494` bytes) |
| 2 | Restore sạch sang `vetmate_data03_test` (`pg_restore`) | **PASS** (`rc=0`) |
| 3 | Chạy [DATA03_audit.sql](file:///d:/VetMate/database/data03/DATA03_audit.sql) | **PASS** (`rc=0`, `93` bảng, `16` users, `5` owners, `4` pets, `68` active SKUs, `0` batches/orders/appts/visits) |
| 4 | Chạy thử [DATA03_seed.sql](file:///d:/VetMate/database/data03/DATA03_seed.sql) với `ROLLBACK` | **PASS** (`rc=0`, `NOTICE: ALL DATA03 ASSERTIONS PASSED (owners=27, pets=46, addresses=22, schedules=602, leaves=7, batches=124, inv_tx=126, owner_vouchers=41).`) |
| 5 | Kiểm tra bảo toàn sau `ROLLBACK` (`ownerProfiles`, `productBatches`) | **PASS** (`(5, 0)`) |
| 6 | Chạy `DATA03_seed.sql` với `COMMIT` trên `vetmate_data03_test` | **PASS** (`rc=0`, `ALL DATA03 ASSERTIONS PASSED ...`) |
| 7 | Chạy [DATA03_verify.sql](file:///d:/VetMate/database/data03/DATA03_verify.sql) | **PASS** (`rc=0`, **12/12** tiêu chí đạt `PASS`) |
| 8 | Kiểm tra chống chạy lặp (Idempotency re-run) | **PASS** (`rc=3`, `ABORT: DATA03 da duoc ap dung truoc do!`) |

---

## 2. Kiểm thử logic ứng dụng Flask trên `vetmate_data03_test`
Chạy trực tiếp các hàm nghiệp vụ trong app Flask trỏ tới `vetmate_data03_test` (tắt scheduler, không gọi API ngoài):
- **`app.manager.stock_overview.snapshot()`:** `total_products=83`, `soon_batches=7`, `expired_batches=0`, `low=4`, `empty=4`.
- **`app.inventory.stock.plan()` (FEFO xuất `10` đơn vị `FOOD-DOG-001`):** Tự động bỏ qua lô `INACTIVE` (`L1`), xuất `6.000` từ lô `L2` (hạn `2027-01-05`) và `4.000` từ lô `L3` (hạn `2027-06-20`).
- **`app.booking.scheduling.available_slots()` (`SVC-KHAM-01`, `2026-12-22`):** `vet 2` (đang nghỉ phép `APPROVED`) trả về `0` slot; `vet 1` (`AVAILABLE`) trả về `30` slot.

---

## 3. Phân biệt kiểm thử thực tế và kiểm tra tĩnh
- **Kiểm thử thực tế:** Toàn bộ 8 bước SQL trên `vetmate_data03_test` + chạy logic Python Flask (`stock_overview`, `stock.plan`, `available_slots`) trực tiếp trên dữ liệu `vetmate_data03_test`.
- **Kiểm tra tĩnh:** Đối chiếu file CSV và câu lệnh SQL sinh ra từ `gen_data03.py` khớp số lượng bản ghi.
