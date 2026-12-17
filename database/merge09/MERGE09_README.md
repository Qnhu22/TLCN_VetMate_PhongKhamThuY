# Hướng dẫn nâng cấp Database chính `vetmate_integration` (MERGE09)

Tài liệu này dành cho người dùng chạy trực tiếp trong **pgAdmin Query Tool** trên database chính `vetmate_integration`.

## Các bước thực hiện bắt buộc

1. **Tạm dừng dịch vụ đang ghi dữ liệu:**
   - Tạm dừng Flask server.
   - Tạm dừng Windows Task Scheduler / các job nhắc tiêm hoặc đồng bộ (nếu đang bật).
2. **Backup database chính ngay trước khi nâng cấp:**
   - Dùng `pg_dump -Fc` hoặc chức năng Backup trong pgAdmin lưu ra file riêng ngoài thư mục Git.
3. **Chạy kiểm tra đầu vào (`MERGE09_audit.sql`):**
   - Mở `database/merge09/MERGE09_audit.sql` trong pgAdmin Query Tool và Execute.
   - Kiểm tra đủ 6 loài, 6 vaccine (`1, 7, 8, 9, 10, 11`), và bảng điều kiện tiên quyết đều `true`.
4. **Chạy thử nâng cấp ở chế độ `ROLLBACK` (`MERGE09_upgrade.sql`):**
   - Mở `database/merge09/MERGE09_upgrade.sql` (mặc định dòng cuối là `ROLLBACK;`).
   - Execute và xác nhận hoàn thành không lỗi (`Query returned successfully`).
5. **Chạy nâng cấp chính thức (`COMMIT`):**
   - Đổi dòng cuối cùng của `MERGE09_upgrade.sql` từ `ROLLBACK;` thành `COMMIT;` (nhớ đổi lại `ROLLBACK;` sau khi chạy xong nếu lưu file).
   - Execute trên `vetmate_integration` và xác nhận thành công.
6. **Chạy kiểm tra sau nâng cấp (`MERGE09_verify.sql`):**
   - Mở `database/merge09/MERGE09_verify.sql` và Execute.
   - Xác nhận **10/10 dòng** trong bảng kết quả đều là **`PASS`**.
7. **Khởi động lại hệ thống:**
   - Chạy Flask trên nhánh `integration/vetmate-release` và bật lại Scheduler (nếu cần).

> [!CAUTION]
> **Không** chạy lại bộ `001_`–`032_`, **không** chạy lại `DATA01`–`DATA04`, và **không** chạy nguyên bản `034_vaccine_catalog.sql` lên `vetmate_integration`.
