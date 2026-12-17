# DATA03_README.md – HƯỚNG DẪN CHẠY DATA03 TRÊN `vetmate_integration`

## Thứ tự thực thi trong pgAdmin
1. **Sao lưu trước khi chạy** (nếu chưa có): dùng bản backup `D:\Backups\VetMate\vetmate_integration_after_data02.dump`.
2. **Audit đầu vào:** Mở [DATA03_audit.sql](file:///d:/VetMate/database/data03/DATA03_audit.sql) và chạy trên `vetmate_integration` để xác nhận trạng thái DATA02 sạch (`orders=0`, `productBatches=0`, `appointments=0`).
3. **Chạy thử `ROLLBACK`:** Mở [DATA03_seed.sql](file:///d:/VetMate/database/data03/DATA03_seed.sql) (mặc định kết thúc bằng `ROLLBACK;`) và chạy. Kết quả mong đợi ở tab Messages:
   `NOTICE: ALL DATA03 ASSERTIONS PASSED (owners=27, pets=46, addresses=22, schedules=602, leaves=7, batches=124, inv_tx=126, owner_vouchers=41).`
4. **Chạy chính thức `COMMIT`:** Đổi dòng `ROLLBACK;` ở cuối `DATA03_seed.sql` thành `COMMIT;` và chạy **một lần duy nhất**.
5. **Verify sau `COMMIT`:** Chạy [DATA03_verify.sql](file:///d:/VetMate/database/data03/DATA03_verify.sql) và kiểm tra tab Data Output có **12/12** dòng đạt `status = 'PASS'`.

## Khôi phục khi có lỗi
- Nếu có lỗi trong lúc chạy `DATA03_seed.sql`, transaction tự động rollback toàn bộ.
- Nếu cần đưa database về trạng thái trước DATA03, restore lại từ `D:\Backups\VetMate\vetmate_integration_after_data02.dump` bằng `pg_restore`.
