# BÁO CÁO KIỂM THỬ THỰC TẾ – DATA02_FINAL

- **Thời gian kiểm thử:** 2026-12-16
- **Database nguồn (chỉ đọc / backup):** `vetmate_integration` (sau DATA01)
- **File backup nguồn:** `D:\Backups\VetMate\vetmate_integration_after_data01.dump` (`420,468` bytes, `pg_dump -Fc` thoát mã `0`)
- **Database kiểm thử biệt lập:** `vetmate_data02_test` (restore sạch từ bản dump bằng `pg_restore`, thoát mã `0`)
- **Cam kết an toàn:** Không có bất kỳ thao tác ghi (`INSERT`/`UPDATE`/`DELETE`/`ALTER`/`DROP`) nào được thực thi lên `vetmate_integration`. Không gọi SePay, GHN, SMTP, webhook hoặc scheduler.

---

## 1. Lỗi phát hiện trong quá trình kiểm thử & cách khắc phục

- **Run 1 (`COMMIT` trên `vetmate_data02_test`):**
  - Dry-run `ROLLBACK` thành công, nhưng khi chạy `COMMIT` tiếp theo trên cùng database test, bước `UPDATE clinic.services SET "categoryID"=4` gặp lỗi `services_categoryID_fkey` (`rc=3`).
  - **Nguyên nhân:** Trong PostgreSQL, `ROLLBACK` không hoàn tác bộ đếm `SEQUENCE` của bảng `clinic."serviceCategories"`, khiến lượt `INSERT` ở lần `COMMIT` tiếp theo sinh ra `categoryID` mới (`8..12`) thay vì `3..7`.
  - **Khắc phục:** Đã sửa `DATA02_catalog.sql` để tra cứu `"categoryID"` động theo nghiệp vụ (`WHERE name = 'Tiêm phòng'` và `WHERE name = 'Cấp cứu'`) thay vì hard-code ID `4` và `7`.

---

## 2. Kết quả kiểm thử chính thức (Run 2 – Sau khi sửa lỗi)

| Bước | Nội dung kiểm thử | Kết quả thực tế |
|---|---|---|
| 1 | Backup `vetmate_integration` sau DATA01 (`pg_dump -Fc`) | **PASS** (`rc=0`, kích thước `420,468` bytes) |
| 2 | Restore sạch sang `vetmate_data02_test` (`pg_restore`) | **PASS** (`rc=0`) |
| 3 | Chạy `DATA02_audit.sql` (READ ONLY) | **PASS** (`rc=0`) |
| 4 | Chạy thử `DATA02_catalog.sql` với `ROLLBACK` | **PASS** (`rc=0`, `NOTICE: ALL DATA02 ASSERTIONS PASSED (active_skus=68, active_meds=15, active_vaccines=6, active_services=22, total_vouchers=13).`) |
| 5 | Kiểm tra bảo toàn dữ liệu sau `ROLLBACK` (`inventory.products`) | **PASS** (`products = 40`, không bị ghi dữ liệu) |
| 6 | Chạy `DATA02_catalog.sql` với `COMMIT` trên `vetmate_data02_test` | **PASS** (`rc=0`, `NOTICE: ALL DATA02 ASSERTIONS PASSED (active_skus=68, active_meds=15, active_vaccines=6, active_services=22, total_vouchers=13).`) |
| 7 | Chạy `DATA02_verify.sql` trên `vetmate_data02_test` | **PASS** (`rc=0`, 12/12 tiêu chí đạt `PASS`) |
| 8 | Kiểm tra chống chạy lặp (Idempotency re-run `DATA02_catalog.sql`) | **PASS** (`rc=3`, chặn thành công với lỗi: `ABORT: DATA02 da duoc ap dung truoc do (da ton tai FOOD-DOG-001)!`) |

---

## 3. Chi tiết kết quả `DATA02_verify.sql`

### Thống kê tổng hợp sau `COMMIT`
- `active_skus`: `68`
- `inactive_skus`: `15`
- `medicine_profiles`: `15`
- `active_vaccines`: `6`
- `active_suppliers`: `6`
- `active_specialties`: `7`
- `active_services`: `22`
- `total_vouchers`: `13` (`valid_active_vouchers`: `8`)
- Sản phẩm còn chữ `Demo`/`Test`/`SHOPDEMO`: `0` rows
- Vaccine thiếu `stockProductID`: `0` rows
- Dịch vụ thiếu giá / chồng lấn giá: `0` rows

### Bảng tiêu chí `PASS` / `FAIL` (12/12 `PASS`)

| Tiêu chí (`criterion`) | Giá trị thực tế | Kỳ vọng | Trạng thái |
|---|---:|---:|---|
| `DATA02-A1: Cau truc 93 bang khong doi` | 93 | 93 | **PASS** |
| `DATA02-A2: Bao toan 16 users, 5 vets, 4 pets, 0 orders/batches` | 25 | 25 | **PASS** |
| `DATA02-B1: Tong so SKU ACTIVE (60-80)` | 68 | 68 | **PASS** |
| `DATA02-B2: So san pham ACTIVE con chu Demo/Test/SHOPDEMO (=0)` | 0 | 0 | **PASS** |
| `DATA02-B2b: So san pham ACTIVE con anh demo cu / duong dan sai (=0)` | 0 | 0 | **PASS** |
| `DATA02-B3: Thuoc/Vaccine ACTIVE ban truc tuyen tu do DIRECT (=0)` | 0 | 0 | **PASS** |
| `DATA02-C1: So thuoc ACTIVE co medicineProfiles (15-20)` | 15 | 15 | **PASS** |
| `DATA02-C2: So vaccine ACTIVE thieu stockProductID (=0)` | 0 | 0 | **PASS** |
| `DATA02-D1: Dich vu ACTIVE thieu gia hien hanh (=0)` | 0 | 0 | **PASS** |
| `DATA02-D1b: Cap gia dich vu chong lan hieu luc (=0)` | 0 | 0 | **PASS** |
| `DATA02-D2: Dich vu dat lich can bac si nhung thieu bac si (=0)` | 0 | 0 | **PASS** |
| `DATA02-E1: Voucher hop le, khong phat sinh luot dung gia (=0)` | 0 | 0 | **PASS** |

---

## 4. Hướng dẫn áp dụng trên `vetmate_integration` (dành cho người dùng trong pgAdmin)

1. Đảm bảo đã có bản backup mới nhất (`D:\Backups\VetMate\vetmate_integration_after_data01.dump`).
2. Mở pgAdmin kết nối tới database `vetmate_integration`.
3. Chạy [DATA02_audit.sql](file:///d:/VetMate/database/data02/DATA02_audit.sql) để kiểm tra dữ liệu đầu vào.
4. Chạy [DATA02_catalog.sql](file:///d:/VetMate/database/data02/DATA02_catalog.sql) (mặc định kết thúc bằng `ROLLBACK;`) để chạy thử và xác nhận xuất hiện `NOTICE: ALL DATA02 ASSERTIONS PASSED (...)`.
5. Khi đã sẵn sàng ghi dữ liệu thật, đổi dòng `ROLLBACK;` ở cuối `DATA02_catalog.sql` thành `COMMIT;` và chạy lại một lần duy nhất.
6. Chạy [DATA02_verify.sql](file:///d:/VetMate/database/data02/DATA02_verify.sql) để xác nhận toàn bộ 12/12 tiêu chí trả về `PASS`.
