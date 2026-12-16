# DATA03_review.md – RÀ SOÁT SOURCE CODE, PHẠM VI BẢNG & THIẾT KẾ DỮ LIỆU NỀN

## 1. Kết quả Audit DATA02 trên `vetmate_integration` (READ ONLY)
- `DATA02_verify.sql`: **12/12 PASS**.
- Cấu trúc database: **93 bảng**, `PK=93`, `FK=196`, `CHECK=267`, `UNIQUE=57`, `Triggers=17`, `Sequences=2`.
- Dữ liệu hiện có trước DATA03:
  - `auth.users`: `16`, `clinic.clinicStaff`: `7`, `clinic.veterinarians`: `5`, `medical.ownerProfiles`: `5`, `medical.pets`: `4` (Mimi, Momo, Mumu, Mimu), `medical.species`: `6`, `medical.breeds`: `33`.
  - Danh mục DATA02: `68` SKU `ACTIVE`, `15` SKU `INACTIVE`, `15` `medicineProfiles`, `6` `vaccines`, `6` `suppliers`, `7` `specialties`, `22` `services`, `13` `shopVouchers`.
  - Nghiệp vụ DATA04: `0` `orders`, `0` `invoices`, `0` `appointments`, `0` `medicalVisits`, `0` `productBatches`, `0` `inventoryTransactions`.

## 2. Phân tích source code & quy tắc trigger/schema
- **`auth.users` & `medical.ownerProfiles`:**
  - Tài khoản mới dùng `werkzeug.security.generate_password_hash()` (không lưu plaintext, không xuất hash/mật khẩu ra CSV hoặc báo cáo).
  - Khách tại quầy (`PENDING_VERIFICATION`) có thêm bản ghi `auth.customerActivationLinks` với `tokenHash = encode(gen_random_bytes(32), 'hex')`.
- **`medical.pets` & `medical.petWeightHistory`:**
  - Trigger `trg_generate_pet_identifiers` tự sinh `petCode` (`PET` + 8 chữ số) và `publicToken` (64 hex chars).
  - `petWeightHistory` không bắt buộc FK tới `medicalVisits`, có `CHECK ("weightKg" > 0)`.
- **`billing.ownerAddresses`:**
  - `app/shop/ghn.py` gọi GHN API khi tra cứu mới; để không gọi GHN API và không bịa mã địa bàn, DATA03 tái sử dụng 2 mã địa bàn GHN v2 đã xác minh trong database (`ghnProvinceId=1000001`, `ghnWardCode='1003594'` Phường Dĩ An và `'1003581'` Phường Tăng Nhơn Phú).
- **`clinic.workingSchedules` & `clinic.staffLeaves`:**
  - `ckEmergencyLeadAvailable`: `isEmergencyLead = TRUE` bắt buộc `status = 'AVAILABLE'`, và `schedule_service.py` yêu cầu tối đa **1** bác sĩ `isEmergencyLead = TRUE` mỗi ngày.
  - Phủ lịch từ `2026-09-17` đến `2027-01-30` (quá khứ 90 ngày, hôm nay `2026-12-16`, tương lai 45 ngày), đồng thời khóa `UNAVAILABLE` cho ngày nghỉ `APPROVED` của BS (`2026-10-12..13` và `2026-12-22..23`).
- **`inventory.productBatches` & `inventory.inventoryTransactions`:**
  - Trigger `guard_inventory_transaction` chặn `IMPORT` nếu `b.status <> 'ACTIVE'` hoặc `b."expiryDate" < (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Ho_Chi_Minh')::date`.
  - Trigger `guard_product_batch` cho phép `UPDATE` cột `status` sau khi `IMPORT`. Do đó, các lô cần khóa không xuất bán (`LOT-FOOD-DOG-001-L1`, `LOT-FOOD-CAT-001-L1`) được `IMPORT` với `expiryDate = 2026-12-16` rồi chuyển `status = 'INACTIVE'`.

## 3. Phạm vi bảng & Số liệu trước / sau DATA03

| Bảng | Trước DATA03 | Sau DATA03 | Ghi chú |
|---|---:|---:|---|
| `auth.users` | 16 | 38 | +22 chủ nuôi mới (16 ACTIVE, 6 PENDING_VERIFICATION) |
| `auth.userRoles` | 14 | 36 | +22 role `PET_OWNER` |
| `auth.customerActivationLinks` | 3 | 9 | +6 link kích hoạt cho khách tại quầy |
| `medical.ownerProfiles` | 5 | 27 | Đạt mục tiêu 25–30 |
| `medical.pets` | 4 | 46 | Đạt mục tiêu 40–50 (Chó 20, Mèo 17, Thỏ 3, Chim 3, Hamster 2, Bò sát 1) |
| `medical.petWeightHistory` | 0 | 63 | 1–3 mốc cân nặng hợp lý cho 42 thú cưng mới |
| `billing.ownerAddresses` | 2 | 22 | Đạt mục tiêu 20–30 địa chỉ GHN hợp lệ |
| `clinic.workingSchedules` | 244 | 602 | Phủ `2026-09-17` đến `2027-01-30`, đúng 1 BS cấp cứu/ngày |
| `clinic.staffLeaves` | 0 | 7 | Gồm `APPROVED` (quá khứ & tương lai), `REJECTED`, `CANCELLED`, `PENDING` |
| `clinic.staffLeaveDays` | 0 | 11 | Khớp từng ngày của 7 đơn nghỉ |
| `inventory.productBatches` | 0 | 124 | Trên 66 SKU ACTIVE (2 SKU chưa từng nhập, 0 lô SKU INACTIVE) |
| `inventory.inventoryTransactions` | 0 | 126 | 124 `IMPORT` + 2 `ADJUSTMENT` (hết tồn) |
| `billing.ownerVouchers` | 0 | 41 | Đạt mục tiêu 30–50 liên kết, 0 `shopOrderVouchers` |

## 4. Giới hạn còn tồn tại
- Không gọi GHN API nên 20 địa chỉ mới tái sử dụng 2 mã phường GHN v2 đã xác minh trong `vetmate_integration`.
- Do trigger `guard_inventory_transaction` chặn `IMPORT` khi `expiryDate < CURRENT_DATE`, không tạo giao dịch `IMPORT` cho ngày hết hạn trong quá khứ; thay vào đó dùng lô hết hạn hôm nay (`2026-12-16`) chuyển `INACTIVE` để kiểm thử loại trừ FEFO, và 7 lô sắp hết hạn trong 18–30 ngày tới (`soon`).
