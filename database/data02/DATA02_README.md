# DATA02 – Hướng dẫn Thực thi Chuẩn hóa Danh mục VetMate

## 1. Chuẩn bị trước khi chạy SQL
1. **Backup:** Đảm bảo đã có bản backup mới nhất sau khi hoàn thành DATA01 (`pg_dump -Fc -f D:\Backups\VetMate\vetmate_integration_after_data01.dump vetmate_integration`). Không đưa file backup lên Git.
2. **Dừng ứng dụng ghi dữ liệu:** Tạm dừng Flask server, `flask expire-shop-payments` và Task Scheduler.
3. **Kiểm tra Excel trước:** Mở [DATA02_catalog.csv](file:///d:/VetMate/database/data02/DATA02_catalog.csv) để rà soát lại 68 SKU, giá bán mô phỏng, đơn vị tính và chính sách bán hàng.
4. **Hình ảnh sản phẩm (`DATA02_FINAL`):**
   - Không cần tải thêm ảnh thủ công. Các sản phẩm mới (`NO_IMAGE`) và sản phẩm đổi thương hiệu (`CLEAR_IMAGE`) đều dùng `imageUrl = NULL` trong DB để tự động hiển thị `static/images/shop-placeholder.svg` (chi tiết xem [DATA02_images_manifest.csv](file:///d:/VetMate/database/data02/DATA02_images_manifest.csv)). Các file ảnh cũ trong `app/static/uploads/products/` được giữ nguyên trên đĩa.

---

## 2. Thứ tự chạy SQL trong pgAdmin4 (trên `vetmate_integration`)

1. **Bước 1 – Chạy `DATA02_audit.sql` (Chỉ đọc):**
   - Mở `DATA02_audit.sql` → bấm **Execute (F5)** để xác nhận `orders = 0, invoices = 0, productBatches = 0, appointments = 0, users = 16, pets = 4`.
2. **Bước 2 – Chạy thử `DATA02_catalog.sql` ở chế độ `ROLLBACK` (Mặc định):**
   - Mở `DATA02_catalog.sql` → bấm **Execute (F5)**.
   - Kiểm tra tab **Messages**: phải hiện **`NOTICE: ALL DATA02 ASSERTIONS PASSED (68 ACTIVE SKUs, 15 Meds, 6 Vaccines, 22 Services, 10 Valid/Lifecycle Vouchers)!`** và kết thúc bằng `ROLLBACK`.
3. **Bước 3 – Chạy thật (`COMMIT`):**
   - Sau khi bản `ROLLBACK` đạt 100%, ở 2 dòng cuối của `DATA02_catalog.sql`:
     - Đổi `ROLLBACK;` thành `-- ROLLBACK;`
     - Đổi `-- COMMIT;` thành `COMMIT;`
   - Bấm **Execute (F5)** 1 lần duy nhất.
4. **Bước 4 – Chạy `DATA02_verify.sql` (Chỉ đọc):**
   - Mở `DATA02_verify.sql` → bấm **Execute (F5)**.
   - Bảng kết quả đầu tiên phải hiển thị **`PASS`** cho toàn bộ 10 tiêu chí `DATA02-A1` đến `DATA02-E1`, và 3 truy vấn tìm lỗi bên dưới đều trả về **0 dòng**.

---

## 3. Khôi phục khi gặp lỗi
Nếu có bất kỳ lỗi nào sau khi `COMMIT`, khôi phục lại từ bản backup sau DATA01:
```powershell
pg_restore -U postgres -h localhost -p 5432 -d vetmate_integration --clean --if-exists --no-owner "D:\Backups\VetMate\vetmate_integration_after_data01.dump"
```
