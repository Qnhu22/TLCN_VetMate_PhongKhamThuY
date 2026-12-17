# DATA01_FINAL – Báo cáo Rà soát, Bảo toàn Chứng từ & Hướng dẫn Thực thi (Phương án A)

## 1. Thống nhất số liệu chứng từ SePay (39 vs 45) & Đối chiếu JSON

- **Giải thích chênh lệch:** Trong báo cáo v3 trước đó, con số `45` là lỗi cộng nhầm ở phần diễn giải. Tổng số bản ghi chứng từ SePay/POS/Hoàn tiền/Đối soát thực tế trong `vetmate_integration` là **chính xác 39 bản ghi**:
  1. `billing.paymentTransactions` (`sepayTxId IS NOT NULL OR status = 'PAID'`): **11** *(trên tổng 20 dòng; 9 dòng còn lại là `EXPIRED`/`CANCELLED`/`PENDING` chưa từng nhận tiền)*.
  2. `billing.posTransfers`: **7** *(2 `PAID`, 5 `CANCELLED`)*.
  3. `billing.posTransferEvents`: **3** *(gồm `VP15` chuyển trùng sau tiền mặt `sepayTxId = 107634453`)*.
  4. `billing.cancelledInvoiceRefs`: **2** (`VP10`, `VP9224857867201`).
  5. `billing.sepayPaymentExceptions`: **0**.
  6. `billing.invoiceReconciliations`: **1** (`PAID_CASH_THEN_BANK`).
  7. `billing.orderRefunds`: **7** (`HOAN VM20..VM29`, đều có `outTxId`).
  8. `billing.shopReturnRefunds`: **4** (`TR VM15`, `TR VM31`, `TR VM33` có `outTxId`, và `TR VM30` test `outTxId = NULL`).
  9. `billing.invoiceRefunds`: **4** (1 chuyển khoản SePay `outTxId = 107633238`, 3 tiền mặt).
  - **Tổng:** `11 + 7 + 3 + 2 + 0 + 1 + 7 + 4 + 4 = 39` bản ghi.
- **Đối chiếu thực tế:** Đã xuất toàn bộ 39 bản ghi ra `D:\Backups\VetMate\sepay_evidence_before_data01.json` (ngoài repo Git) và đối chiếu từng dòng với `vetmate_integration` bằng Python: **`ALL JSON EVIDENCE EXACT MATCH: True`**.
- **Độ mới của backup:** Đã kiểm tra lại `vetmate_integration` tại thời điểm lập bản FINAL: `orders = 42`, `invoices = 15`, `audit.events = 87`, `notifications = 466` — **không có dữ liệu mới phát sinh** kể từ lúc tạo `D:\Backups\VetMate\vetmate_integration_before_data01.dump`.

---

## 2. Thống nhất phân loại toàn bộ 93 bảng (Phương án A – Giữ nguyên 93 bảng)

| Nhóm xử lý | Số bảng | Chi tiết |
|---|---:|---|
| **Giữ nguyên 100%** *(đối chiếu toàn dòng bằng `to_jsonb()`, cộng thêm 4 dòng `pets` 1–4 = 14 tập dữ liệu giữ)* | **13** | `auth.users` (16), `auth.roles` (5), `auth.permissions` (83), `auth.userRoles` (14), `auth.rolePermissions` (83), `auth.customerActivationLinks` (3), `clinic.clinicStaff` (7), `clinic.veterinarians` (5), `medical.ownerProfiles` (5), `medical.species` (6), `medical.breeds` (33), `billing.ownerAddresses` (2), `audit.events` (87) |
| **Xóa có chọn lọc** | **2** | `auth.verificationTokens` (xóa 14 token đã dùng/hết hạn), `medical.pets` (xóa 24 thú cưng `DEMO-PET-1..24`, giữ nguyên 4 thú cưng `petID` 1–4: `Mimi`, `Momo`, `Mumu`, `Mimu`) |
| **Giữ lại để chuẩn hóa ở DATA02** | **21** | `clinic` (10: `specialties`, `serviceCategories`, `services`, `servicePrices`, `serviceSpecialties`, `veterinarianServices`, `veterinarianSpecialties`, `scheduleTeams`, `scheduleTeamRules`, `workingSchedules`), `inventory` (7: `productGroups`, `productCategories`, `suppliers`, `products`, `medicineProfiles`, `productSpecies`, `productPriceChanges`), `medical.vaccines` (1), `billing` (3: `shopVouchers`, `shopVoucherCategories`, `shopVoucherProducts`) |
| **Xóa sạch về 0** | **57** | `notification.notifications` (1), `clinic` nghỉ phép (4), `booking` (3), `medical` khám/điều trị (10), `inventory` lô/giao dịch kho (2), `billing` đơn/hóa đơn/thanh toán/trả hàng/hoàn tiền/đối soát/giỏ hàng (37) |

*(Tổng cộng: `13 + 2 + 21 + 57 = 93` bảng — khớp 100% thiết kế đồ án, không phát sinh thêm bảng nào).*
*(Xác nhận `orderID = 30`, `TR VM30`, `217.500 đ`: đã được bạn xác nhận là dữ liệu kiểm thử tiền mặt mô phỏng, xóa cùng dữ liệu test, không hoàn tiền thật).*

---

## 3. Làm rõ bản SQL đã chạy thử trên `vetmate_restore_test`

- Tệp bàn giao [DATA01_cleanup.sql](file:///d:/VetMate/database/data01/DATA01_cleanup.sql) kiểm tra nghiêm ngặt `current_database() <> 'vetmate_integration'` và kết thúc mặc định bằng **`ROLLBACK;`**.
- Để kiểm thử thực tế không đụng vào database chính, chúng tôi tạo bản chạy thử tạm trên `vetmate_restore_test` (chỉ đổi `vetmate_integration` → `vetmate_restore_test` và đổi `ROLLBACK;` → `COMMIT;` trên riêng `vetmate_restore_test`), sau đó chạy [DATA01_verify.sql](file:///d:/VetMate/database/data01/DATA01_verify.sql) để kiểm tra kết quả sau `COMMIT`.

---

## 4. Hướng dẫn chạy từng bước trong pgAdmin4 (cho `vetmate_integration`)

1. **Dừng toàn bộ tiến trình ghi dữ liệu:**
   - Tắt Flask server (`run.py` / `flask run`), tắt `flask expire-shop-payments`, tắt Task Scheduler và **chưa kết nối lại webhook SePay / GHN** (`ngrok` / `cloudflared`) cho đến khi hoàn tất xác nhận an toàn.
2. **Chạy `DATA01_audit.sql` (chỉ đọc):**
   - Mở Query Tool trên đúng database **`vetmate_integration`** → mở file `DATA01_audit.sql` → bấm **Execute (F5)** để kiểm tra lại hiện trạng trước khi dọn.
3. **Chạy thử `DATA01_cleanup.sql` ở chế độ `ROLLBACK` (mặc định):**
   - Mở file `DATA01_cleanup.sql` trong Query Tool trên **`vetmate_integration`** → bấm **Execute (F5)**.
   - Kiểm tra tab **Messages**: phải thấy thông báo **`NOTICE: ALL DATA01_FINAL ASSERTIONS PASSED (tables=93, pk=93, fk=196, chk=859, uq=57, trig=17, seq=65).`** và lệnh cuối là `ROLLBACK`.
4. **Chạy thật (`COMMIT`):**
   - Sau khi bản `ROLLBACK` báo `ALL DATA01_FINAL ASSERTIONS PASSED`, ở 2 dòng cuối của `DATA01_cleanup.sql`:
     - Đổi `ROLLBACK;` thành `-- ROLLBACK;`
     - Đổi `-- COMMIT;` thành `COMMIT;`
   - Bấm **Execute (F5)** 1 lần duy nhất.
5. **Chạy `DATA01_verify.sql` kiểm tra sau dọn:**
   - Mở `DATA01_verify.sql` → bấm **Execute (F5)** để xác nhận 93 bảng, 14 bảng giữ nguyên đủ số lượng, 57 bảng test = `0`, 17 trigger = `'O'` và `0` bản ghi mồ côi.
6. **Chưa bật lại webhook SePay / GHN** cho đến khi hoàn tất DATA02/DATA03 và xác nhận không còn webhook cũ/chuyển muộn nào bắn vào.
