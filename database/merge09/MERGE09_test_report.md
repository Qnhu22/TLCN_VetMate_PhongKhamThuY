# MERGE09 — Báo cáo kết quả kiểm thử trên `vetmate_merge09_test` & `vetmate_merge09_fresh`

## 1. Kiểm thử bộ SQL `database/merge09/` trên `vetmate_merge09_test`

| Bước kiểm thử | Kết quả | Chi tiết xác thực |
|---|---|---|
| **A. `MERGE09_audit.sql`** | **PASS** | Đọc 93 bảng, 6 loài, 6 vaccine (`1,7,8,9,10,11`), 26 `vaccinationRecords` |
| **B. `MERGE09_upgrade.sql` (ROLLBACK)** | **PASS** | `rb_unchanged = true`: checksum `to_jsonb` toàn bộ 93 bảng trước và sau ROLLBACK khớp 100% |
| **F. Precondition không hợp lệ** | **PASS** | Chạy `MERGE09_upgrade.sql` trên `vetmate_merge09_fresh` (khi rỗng) bị chặn ngay: `Precondition failed: current_database()=vetmate_merge09_fresh khong thuoc pham vi nang cap MERGE09.` |
| **C. `MERGE09_upgrade.sql` (COMMIT)** | **PASS** | Thêm `medical.vaccinationCourses` (94 bảng); chỉ 3 bảng đổi schema/dữ liệu dự kiến (`vaccines`, `vaccinationRecords`, `notifications`), 90 bảng còn lại giữ nguyên SHA-256 `100%`; tổng tồn kho (`2351.000`), giao dịch kho (`2101.000`), hóa đơn (`35004000.00`), hoàn tiền (`441500.00`) không đổi |
| **D. `MERGE09_verify.sql`** | **PASS** | **10/10** dòng `PASS` (`DB_NAME`, `TBL_COURSES`, `COLS_VACCINES`, `COLS_VR`, `COL_NOTIF`, `CONSTRAINTS_IDX`, `DATA02_VACCINES`, `HIST_RECORDS`, `INVENTORY_OK`, `ORPHANS_OK`) |
| **E. Chạy lại `MERGE09_upgrade.sql`** | **PASS** | Idempotent: chạy lại lần 2 không lỗi, `MERGE09_verify.sql` vẫn 10/10 `PASS` |

- **SHA-256 bộ SQL cuối cùng:**
  - `MERGE09_audit.sql`: `bcb0755bd12f1d2a40208c743c323b181bab24e8511a777ecff380a761beb1f8`
  - `MERGE09_upgrade.sql`: `61870fd83d8d7830477bceae463229a3d571deb2950831a02a480c3cdd182e3a`
  - `MERGE09_verify.sql`: `9111ef22828cc3d9a357a7ae609196705ed2b8636ac52c2df333b6e109bd2ba0`

## 2. Kiểm thử dựng mới (`vetmate_merge09_fresh`) & Runtime (`vetmate_merge09_test`)

- **Dựng mới `001`–`034`:** `34/34` file chạy thành công với `psql -v ON_ERROR_STOP=1`, cộng bổ sung `auth."customerActivationLinks"` vào `002_auth.sql` → đạt **94 bảng** khớp `100%` với `vetmate_merge09_test` (`table_diff = []`). Flask `create_app()` khởi động và render `/` (`200`), `/shop` (`308`) trên DB mới.
- **5 vai trò & Remember Login:** `SYSTEM_ADMIN` (`/admin` `200`, `remember_token` cookie set & cleared on logout), `CLINIC_MANAGER` (`/manager/inventory/vaccines` `200`, hiển thị đủ 6 vaccine DATA02), `RECEPTIONIST` (`/receptionist/billing/pos` `200`, có `pos-cat-tabs`, `pos-step-btn`, `pos-only-sellable`), `VETERINARIAN` (`/veterinarian/` `200`), `PET_OWNER` (`/shop/vouchers` `200`, có nút `Voucher` trên navbar).
- **Phác đồ vaccine & Nhắc tiêm (Mock Email):** Đọc 26 `vaccinationRecords` cũ (`courseID=NULL`) không lỗi; tạo mới `VaccinationCourse` (`courseID=2`) + `VaccinationRecord` (`vaccinationID=59`); `reminders.run_reminders`: `dry_run` (`eligible=20, created=0`), `run_1` (`created=19, email_sent=19, email_failed=0`), `run_2_dedup` (`created=0, existing=20, email_sent=0`).
