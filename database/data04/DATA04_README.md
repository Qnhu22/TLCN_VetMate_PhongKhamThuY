# DATA04_README.md – HƯỚNG DẪN CHẠY DATA04 TRÊN `vetmate_integration`

## Thứ tự thực thi trong pgAdmin
1. **Backup trước khi chạy:** Giữ bản dump `D:\Backups\VetMate\vetmate_integration_after_data03.dump`.
2. **Audit đầu vào:** Chạy [DATA04_audit.sql](file:///d:/VetMate/database/data04/DATA04_audit.sql) trên `vetmate_integration` để xác nhận trạng thái DATA03 sạch (`appointments=0`, `orders=0`, `invoices=0`).
3. **Chạy thử `ROLLBACK`:** Chạy [DATA04_seed.sql](file:///d:/VetMate/database/data04/DATA04_seed.sql) (mặc định kết thúc bằng `ROLLBACK;`). Kết quả mong đợi ở tab Messages:
   `NOTICE: ALL DATA04 ASSERTIONS PASSED (appointments=108, visits=72, orders=85, invoices=116, prescriptions=36, vaccinations=26, shop_returns=7).`
4. **Chạy chính thức `COMMIT`:** Đổi `ROLLBACK;` ở cuối `DATA04_seed.sql` thành `COMMIT;` và chạy **một lần duy nhất**.
5. **Verify:** Chạy [DATA04_verify.sql](file:///d:/VetMate/database/data04/DATA04_verify.sql) (nếu pgAdmin chỉ hiển thị `COMMIT`, bôi đen riêng câu `SELECT ... FROM checks ORDER BY ord;` ở cuối để xem **10/10 `PASS`**).

## Khôi phục khi có lỗi
- Nếu có lỗi trong lúc chạy `DATA04_seed.sql`, transaction tự động rollback toàn bộ.
- Để khôi phục về trước DATA04, restore từ `D:\Backups\VetMate\vetmate_integration_after_data03.dump` bằng `pg_restore`.
