# VetMate — Hệ thống Quản lý Phòng khám Thú y & Cửa hàng Trực tuyến

Ứng dụng web quản lý phòng khám thú y (đặt lịch, tiếp nhận, cấp cứu, khám bệnh, kê đơn, phác đồ tiêm phòng, nhắc lịch tiêm/tái khám, quản lý kho FEFO, POS, hóa đơn) và cửa hàng thú cưng trực tuyến (giỏ hàng, voucher, GHN Sandbox, SePay QR).

---

## 1. Yêu cầu môi trường

- Python `3.11+`
- PostgreSQL `15+` (kèm `psql`, `pg_dump`, `pg_restore`)
- Git

## 2. Cài đặt dự án (Clone & Virtual Environment)

```powershell
git clone https://github.com/Qnhu22/TLCN_VetMate_PhongKhamThuY.git
cd TLCN_VetMate_PhongKhamThuY
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

Tạo file cấu hình `.env` từ file mẫu:

```powershell
Copy-Item .env.example .env
```

Sau đó điền `DATABASE_URL`, `SECRET_KEY`, cấu hình SMTP, GHN Sandbox và SePay phù hợp vào `.env` (**không** commit `.env` lên Git).

---

## 3. Khởi tạo & Quản lý Database (`database/`)

Thư mục `database/` phân tách rõ **3 quy trình riêng biệt** (chi tiết xem thêm tại [database/README.md](database/README.md)):

### Quy trình 1: Khởi tạo database mới từ đầu (môi trường trắng)

Tạo database PostgreSQL trống (ví dụ `vetmate_integration`), rồi chạy tuần tự 33 file từ `001` → `033` (tùy chọn `034_vaccine_catalog.sql`) theo bảng thứ tự trong [database/README.md](database/README.md).  
*(Không chạy `data01`–`data04` trong quy trình khởi tạo chuẩn).*

### Quy trình 2: Nâng cấp database đang sử dụng

1. Tạm dừng Flask và Windows Task Scheduler.
2. Backup database hiện tại bằng `pg_dump -Fc`.
3. Chạy bộ SQL nâng cấp trong `database/merge09/`:
   - `MERGE09_audit.sql` (kiểm tra đầu vào)
   - `MERGE09_upgrade.sql` (chạy thử `ROLLBACK`, sau đó đổi sang `COMMIT`)
   - `MERGE09_verify.sql` (xác nhận 10/10 `PASS`)
4. **Không** chạy lại `001_`–`032_` và **không** chạy `data01`–`data04`.

### Quy trình 3: Chuẩn bị dữ liệu demo tùy chọn (`DATA01`–`DATA04`)

- Dùng riêng cho môi trường demo/báo cáo (`database/data01/` → `database/data04/`).
- **Cảnh báo:** `database/data01/DATA01_cleanup.sql` thực hiện dọn dữ liệu kiểm thử cũ — tuyệt đối **không** chạy trên database đang có dữ liệu thật cần giữ.

---

## 4. Chạy ứng dụng Flask

```powershell
.\.venv\Scripts\Activate.ps1
flask --app run.py run --debug
```

Mở trình duyệt tại `http://127.0.0.1:5000`.

---

## 5. Cấu hình tích hợp & Nhắc tiêm tự động

- **GHN Sandbox:** Điền `GHN_API_BASE_URL`, `GHN_TOKEN`, `GHN_SHOP_ID` và địa chỉ phòng khám `VETMATE_CLINIC_*` trong `.env`.
- **SePay:** Điền `SEPAY_WEBHOOK_API_KEY`, `SEPAY_BANK_CODE`, `SEPAY_ACCOUNT_NUMBER`, `SEPAY_ACCOUNT_NAME` trong `.env` và trỏ webhook về `/webhooks/sepay`.
- **Email (SMTP):** Điền `MAIL_SERVER`, `MAIL_PORT`, `MAIL_USERNAME`, `MAIL_PASSWORD`, `MAIL_DEFAULT_SENDER`. *(Lưu ý: các tài khoản demo dùng miền `@example.com` không nên bật gửi email thật hàng loạt).*

### Chạy CLI nhắc tiêm thủ công

```powershell
# Kiểm tra thử (không ghi DB, không gửi email)
flask --app run.py vaccination-reminders

# Tạo thông báo trong hệ thống (chưa gửi email)
flask --app run.py vaccination-reminders --apply

# Tạo thông báo và gửi email nhắc tiêm (yêu cầu SMTP hợp lệ)
flask --app run.py vaccination-reminders --apply --send-email
```

### Cấu hình Windows Task Scheduler (tùy chọn)

1. Mở **Task Scheduler** → **Create Task...**
2. **Trigger:** Hằng ngày vào khung giờ cố định (ví dụ `08:00`).
3. **Action (Start a program):**
   - Program/script: `D:\VetMate\.venv\Scripts\flask.exe`
   - Add arguments: `--app run.py vaccination-reminders --apply --send-email`
   - Start in: `D:\VetMate`
