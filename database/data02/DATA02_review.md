# DATA02 – Báo cáo Rà soát & Phương án Chuẩn hóa Danh mục VetMate

## 1. Kiểm tra hiện trạng Database sau DATA01 (COUNT(*) thực tế)

- `inventory.productGroups`: **3** (`Hạt mèo trưởng thành (Demo)`, `Thức ăn kiểm thử`, `Test`)
- `inventory.productCategories`: **7** (`Demo - Thuốc`, `Demo - food`, ..., `Kiểm thử SePay`)
- `inventory.products`: **40** (`DEMO-SP-1..5`, `SHOPDEMO-01..30`, `SHOPDEMO-02-L`, `TEST-SEPAY-001`, `TEST-FOOD-500/1000`, `TEST-MED-001`)
- `inventory.medicineProfiles`: **12** | `inventory.productSpecies`: **52** | `inventory.productPriceChanges`: **40**
- `inventory.suppliers`: **3** (`DEMO-NCC`, `SHOPDEMO-SUP`, `TEST-SEPAY-NCC`)
- `medical.vaccines`: **1** (`Vaccine demo`, `stockProductID = NULL`)
- `clinic.specialties`: **2** | `clinic.serviceCategories`: **2** | `clinic.services`: **5** | `clinic.servicePrices`: **5**
- `clinic.serviceSpecialties`: **6** | `clinic.veterinarianServices`: **16** | `clinic.veterinarianSpecialties`: **5**
- `billing.shopVouchers`: **8** | `billing.shopVoucherCategories`: **0** | `billing.shopVoucherProducts`: **1**
- **Các bảng nghiệp vụ đã dọn ở DATA01 đều = `0`:** `orders`, `invoices`, `productBatches`, `inventoryTransactions`, `appointments`, `medicalVisits`.
- **Các bảng giữ nguyên cấu trúc lịch làm việc (chỉ đọc, không sửa ở DATA02):** `scheduleTeams` (1), `scheduleTeamRules` (56), `workingSchedules` (244).

---

## 2. Phân tích Source Code & Mapping Schema (18 bảng DATA02)

1. **Chính sách bán hàng (`inventory.products` + `app/shop/catalog.py`):**
   - `ckShopOnlineSalePolicy`: chỉ nhận 4 giá trị `DIRECT`, `CONSULTATION_REQUIRED`, `PRESCRIPTION_REQUIRED`, `NOT_AVAILABLE`.
   - `ckShopShippingPolicy`: nếu `isShippable = TRUE` thì `onlineSalePolicy <> 'NOT_AVAILABLE'`.
   - `catalog.present()`: sản phẩm có `medicineProfiles` và `onlineSalePolicy <> 'NOT_AVAILABLE'` sẽ tự động hiển thị là `PRESCRIPTION_REQUIRED` (nếu `requiresPrescription = TRUE`) hoặc `CONSULTATION_REQUIRED`, và không cho mua giao hàng trực tiếp (`direct_purchase_eligible = FALSE`).
   - Do đó, các thuốc kê đơn & vaccine đều thiết lập `isShippable = FALSE`, còn **Vaccine** và **Vật tư tiêu hao nội bộ** đặt `onlineSalePolicy = 'NOT_AVAILABLE', isPublished = FALSE, isSellable = FALSE`.

2. **Biến thể sản phẩm (`productGroups` + `variantLabel`):**
   - `ckShopVariantLabel`: yêu cầu có `productGroupID` thì phải có `variantLabel` khác rỗng và ngược lại. Không có bảng `productVariants` riêng.
   - DATA02 chuẩn hóa **9 nhóm biến thể** (Royal Canin Mini Adult 800g/2kg, Pedigree Adult 1.5kg/3kg, Royal Canin Indoor 27 400g/2kg, Royal Canin Kitten 400g/2kg, Pedigree Dentastix Chó nhỏ/vừa, Cat's Best Original 5L/10L, Virbac Epi-Otic 60ml/125ml, KONG Classic S/M, Dây dắt kèm yếm S/M). Thuốc có hàm lượng khác nhau (`Synulox 50mg` vs `250mg`) tách thành SKU độc lập để tránh nhầm lẫn khi bác sĩ kê đơn.

3. **Hình ảnh sản phẩm (`app/shop/routes.py` `image_url()` – Cập nhật `DATA02_FINAL`):**
   - Hàm `image_url()` trả về `static/images/shop-placeholder.svg` (đã xác nhận tồn tại trên đĩa) khi `imageUrl` là `NULL`.
   - Vì toàn bộ `25` sản phẩm `UPDATE` đều được chuyển đổi sang tên thương mại/thương hiệu thực tế mới (Royal Canin, Whiskas, NexGard, KONG, Cat's Best...), các ảnh `shopdemo-*` cũ không còn khớp sản phẩm mới nên toàn bộ được **`CLEAR_IMAGE` (`imageUrl = NULL`)**, và `43` sản phẩm mới dùng **`NO_IMAGE` (`imageUrl = NULL`)** (`KEEP_IMAGE = 0`).
   - Không khai báo đường dẫn ảnh không tồn tại, không xóa file ảnh vật lý trong `app/static/uploads/products/`, và không còn yêu cầu tải ảnh thủ công hay coi thiếu ảnh là blocker. Toàn bộ chi tiết nằm trong `DATA02_images_manifest.csv`.

4. **Vaccine & Tính tiền tiêm phòng (`app/veterinarian/preventive_care.py` & `app/receptionist/billing.py`):**
   - `preventive_care.py` bắt buộc mỗi vaccine hoạt động phải có `stockProductID` trỏ đến 1 sản phẩm trong `inventory.products` (nếu `NULL` sẽ báo lỗi `Vaccine chưa liên kết sản phẩm kho`).
   - `billing.py` tính tiền **cả** dịch vụ thực hiện (`performedServices`) **và** lọ vaccine xuất kho (`VACCINATION`). Vì vậy các dịch vụ tiêm phòng được định giá là **phí thực hiện tiêm (60.000–80.000 đ)** để tránh thu trùng tiền vaccine hai lần.
   - Giới hạn schema: `medical.vaccines` chỉ có 1 cột `recommendedIntervalDays`; DATA02 đặt `365` (nhắc lại hằng năm) và ghi rõ phác đồ mũi cơ bản trong tên/mô tả sản phẩm kho liên kết.

5. **Dịch vụ & Cấp cứu (`clinic.services` + `clinic.servicePrices`):**
   - `ckEmergencyNotBookable`: dịch vụ cấp cứu (`isEmergency = TRUE`) bắt buộc `isBookable = FALSE`.
   - `defaultDurationMinutes`: bội số của `15` phút (`15`, `30`, `45`, `60`, `90`).

---

## 3. Kế hoạch xử lý từng nhóm (KEEP / UPDATE / REPLACE / DEACTIVATE / DELETE / INSERT)

| Bảng | Trước DATA02 | Sau DATA02 (dự kiến) | Hành động chính |
|---|---:|---:|---|
| `inventory.productGroups` | 3 | 9 | `UPDATE` 3 nhóm cũ (`1..3`) + `INSERT` 6 nhóm biến thể mới |
| `inventory.productCategories` | 7 | 7 | `UPDATE` toàn bộ 7 danh mục sang tên chuẩn tiếng Việt sạch chữ Demo/Test |
| `inventory.suppliers` | 3 | 6 | `UPDATE` 3 NCC cũ sang tên đối tác chuẩn + `INSERT` 3 NCC chuyên biệt mới |
| `inventory.products` | 40 | 83 *(68 ACTIVE + 15 INACTIVE)* | `UPDATE` 25 dòng `SHOPDEMO` thành sản phẩm thật; `DEACTIVATE` 15 dòng `DEMO-SP-*`, `TEST-*` và slot dư; `INSERT` 43 sản phẩm/thuốc/vaccine/vật tư mới |
| `inventory.medicineProfiles` | 12 | 15 | `UPDATE` 6 hồ sơ cũ (`productID` 14..19) + `DELETE` 6 hồ sơ gắn với sản phẩm đã ngừng hoạt động (`1..5, 41`) + `INSERT` 9 hồ sơ thuốc mới |
| `inventory.productSpecies` | 52 | ~95 | Cập nhật lại theo đúng 68 sản phẩm hoạt động (`DELETE` mapping của 15 mã `INACTIVE` + bổ sung mapping chuẩn) |
| `inventory.productPriceChanges` | 40 | ~108 | Giữ 40 lịch sử cũ (bảo toàn audit), ghi thêm `UPDATE` cho 25 mã cập nhật giá và `INITIAL` cho 43 mã mới |
| `medical.vaccines` | 1 | 6 | `UPDATE` `vaccineID = 1` (`Vaccine demo` → `Vanguard Plus 5`, gắn `stockProductID`) + `INSERT` 5 vaccine thật mới |
| `clinic.specialties` | 2 | 7 | `UPDATE` 2 chuyên khoa cũ + `INSERT` 5 chuyên khoa (`Ngoại khoa`, `Da liễu`, `Chẩn đoán và xét nghiệm`, `Y học dự phòng`, `Cấp cứu`) |
| `clinic.serviceCategories` | 2 | 7 | `UPDATE` 2 nhóm cũ + `INSERT` 5 nhóm mới |
| `clinic.services` | 5 | 22 | `UPDATE` 5 dịch vụ cũ (`SVC-KHAM-01..`, giữ `serviceID=5` là `Cấp cứu thú cưng`) + `INSERT` 17 dịch vụ mới |
| `clinic.servicePrices` | 5 | 22 | Khép/cập nhật giá hiện hành hợp lệ (`effectiveTo IS NULL, isCancelled = FALSE`) cho đúng 22 dịch vụ |
| `clinic.serviceSpecialties` | 6 | ~24 | Chuẩn hóa liên kết dịch vụ – chuyên khoa cho 22 dịch vụ |
| `clinic.veterinarianSpecialties` | 5 | 10 | Phân bổ hợp lý theo 5 bác sĩ hiện có (không gán toàn bộ cho tất cả) |
| `clinic.veterinarianServices` | 16 | ~45 | Phân công theo đúng chuyên khoa của từng bác sĩ |
| `billing.shopVouchers` | 8 | 13 *(8 ACTIVE trong hạn + 1 ACTIVE sắp mở + 1 ACTIVE hết hạn + 3 INACTIVE)* | `DEACTIVATE` 3 mã `TEST*`; `UPDATE` 5 mã tốt (gia hạn theo mốc `2026-12-16`); `INSERT` 5 mã mới đủ mọi trạng thái & loại giảm giá |
| `billing.shopVoucherCategories` | 0 | 2 | Gắn `CATCARE15` cho danh mục Thức ăn & Vệ sinh mèo |
| `billing.shopVoucherProducts` | 1 | 2 | Dọn mapping cũ của `TESTSCOPE20`, gắn `FOOD-DOG-001/002` hoặc sản phẩm đại diện |

---

## 4. Lưu ý về thời gian tham chiếu (`Asia/Ho_Chi_Minh`)

- Script sử dụng múi giờ `+07:00` quanh mốc **`2026-12-16`**:
  - Voucher đang hoạt động: `2026-12-16` → `2027-03-31` (bảo đảm còn hạn suốt giai đoạn bảo vệ).
  - Voucher chưa đến hạn (`UPCOMING_TET27`): `2027-01-20` → `2027-02-28`.
  - Voucher đã hết hạn (`EXPIRED_AUTUMN26`): `2026-10-01` → `2026-11-30`.
  - Voucher ngừng hoạt động (`isActive = FALSE`): 3 mã `PETTEST`, `TESTDK20`, `TESTSCOPE20`.
