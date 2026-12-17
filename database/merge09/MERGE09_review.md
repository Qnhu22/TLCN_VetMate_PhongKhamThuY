# MERGE09 — Review đối chiếu Schema, Vaccine và Tương thích

## 1. Đối chiếu Schema & ORM (`vetmate_integration` vs `integration/vetmate-release`)

- **Bảng mới còn thiếu:** `medical."vaccinationCourses"` (1 bảng).
- **Cột mới còn thiếu (9 cột):**
  - `medical.vaccines`: `speciesID`, `primaryDoseCount`, `primaryIntervals`, `boosterIntervalDays`.
  - `medical."vaccinationRecords"`: `courseID`, `doseNumber`, `nextDateReason`, `nextAppointmentID`.
  - `notification.notifications`: `emailDelivery`.
- **Phát hiện bổ sung khi dựng mới (`vetmate_merge09_fresh`):** Bảng `auth."customerActivationLinks"` đang được ORM (`app/models/customer_activation_link.py`) và DATA01–DATA03 sử dụng nhưng chưa có trong `database/schema/002_auth.sql` → đã bổ sung `CREATE TABLE IF NOT EXISTS auth."customerActivationLinks"` vào `database/schema/002_auth.sql` để bộ dựng mới tạo đủ **94 bảng** khớp 100% với database nâng cấp.
- **File local ignored `database/SHOP_25_test_products.sql`:** Chỉ là 4 dòng `UPDATE inventory.products` cho 2 sản phẩm test cũ (`Sản phẩm kiểm thử SePay`, `Bánh thưởng chó (Demo)`), đã được thay thế hoàn toàn bởi DATA02; không cần đưa vào repo.

## 2. Phương án đồng bộ 6 vaccine DATA02 (bảo toàn 100% ID & kho)

| Vaccine | Vaccine ID | Stock Product ID | Bản ghi tiêm tham chiếu | Hành động trong `MERGE09_upgrade.sql` |
|---|---:|---|---:|---|
| Vanguard Plus 5 | 1 | `117` (`VAC-DOG-001`) | 6 | Giữ nguyên ID, kho, 365 ngày; gán `speciesID = Chó` |
| Vanguard Plus 5/CV-L | 7 | `118` (`VAC-DOG-002`) | 3 | Giữ nguyên ID, kho, 365 ngày; gán `speciesID = Chó` |
| Nobivac DHPPi | 8 | `119` (`VAC-DOG-003`) | 3 | Giữ nguyên ID, kho, 365 ngày; gán `speciesID = Chó` |
| Felocell 4 | 9 | `120` (`VAC-CAT-001`) | 5 | Giữ nguyên ID, kho, 365 ngày; gán `speciesID = Mèo` |
| Purevax RCPCh | 10 | `121` (`VAC-CAT-002`) | 4 | Giữ nguyên ID, kho, 365 ngày; gán `speciesID = Mèo` |
| Rabisin | 11 | `122` (`VAC-ALL-001`) | 5 | Giữ nguyên ID, kho, 365 ngày; giữ `speciesID = NULL` (Chó & Mèo) |

- 3 vaccine mới trong `034_vaccine_catalog.sql` (`Nobivac L4`, `Nobivac Tricat Trio`, `Nobivac Ducat`): **chưa thêm** vào `vetmate_integration` vì chưa có SKU và tồn kho; đã xác nhận code `Vaccine` hỗ trợ `stockProductID = NULL` trên `vetmate_merge09_fresh`.
