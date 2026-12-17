# Cơ sở dữ liệu VetMate

Các tệp SQL được gộp theo nhóm nghiệp vụ để giảm số file phải quản lý. Bộ triển khai gồm **32 file SQL thay cho 83 file trước**, giữ riêng `testing/`. Việc gộp không thực thi PostgreSQL, không tạo/xóa bảng hoặc thay đổi dữ liệu đang dùng.

Ngày 17/12/2026 bổ sung **033_vaccination_courses_reminders.sql** cho luồng vaccine; hiện có **33 file triển khai**. Đây là migration mới, không phải chỉ đổi tên. Database đã chạy bộ trước cần chạy thêm [033](migrations/033_vaccination_courses_reminders.sql) rồi khởi động lại Flask và bật lại Task Scheduler. Xem [hướng dẫn toàn luồng vaccine](../report/HUONG_DAN_LUONG_VACCINE.md).

Bổ sung seed tùy chọn [034_vaccine_catalog.sql](seeds/034_vaccine_catalog.sql): danh mục bốn vaccine MSD; hiện có **34 file triển khai**, trong đó năm file ở `seeds/`. File 034 đã được chạy trên database cục bộ theo yêu cầu người dùng ngày 17/12/2026, không tạo lô/tồn kho hoặc bản ghi tiêm. Đối chiếu [nguồn và ghi nhận thực thi](../report/NGUON_DU_LIEU_VACCINE.md) trước khi dùng ở môi trường khác.

## Quy ước đặt tên

Tên file triển khai theo mẫu **`NNN_ten_nghiep_vu.sql`**: ba chữ số là thứ tự cài đặt chung, phần mô tả viết thường theo `snake_case`. Dùng một dãy **001–034 xuyên suốt các thư mục**, không đánh số lại từ đầu trong mỗi thư mục. Ví dụ `017_schedules_leaves.sql`, `018_inventory_stock.sql` và `031_clinic_manager.sql`.

Khi dựng mới, theo cột Bước trong bảng triển khai, không chạy hết một thư mục rồi mới chuyển sang thư mục tiếp theo. Các bước 028–029 vẫn là bước bổ sung hồ sơ tùy chọn. `testing/` giữ tên dữ liệu cũ để tra cứu lịch sử kiểm thử; không nằm trong dãy triển khai.

Đổi tên file không làm đổi tên schema, bảng, cột, role, permission hoặc mã nghiệp vụ. Các comment `Chạy sau` và đường dẫn hỗ trợ trong source được cập nhật sang tên mới.

## Cấu trúc hiện tại

```text
database/
├── README.md
├── schema/               10 file cấu trúc nền, giữ riêng
├── migrations/           16 file, tính cả shop/ và billing/ (gồm 033_vaccination_courses_reminders.sql)
│   ├── shop/              5 file theo thứ tự 021 → 025
│   └── billing/           1 file 026_invoices_payments.sql
├── permissions/           3 file: bác sĩ, quản lý, lễ tân/chủ nuôi
├── seeds/                 5 file dữ liệu nền/bổ sung hồ sơ và vaccine (034_vaccine_catalog.sql tùy chọn)
├── data01/                4 file audit/cleanup/verify giai đoạn dọn dữ liệu mẫu (KHÔNG chạy khi nâng cấp)
├── data02/               14 file + images/ chuẩn hóa danh mục thực tế
├── data03/               16 file dữ liệu nền & tồn kho ban đầu
├── data04/               10 file dữ liệu nghiệp vụ liên kết
├── merge09/              Bộ SQL nâng cấp chính thức cho vetmate_integration (audit, upgrade, verify)
└── testing/               Dữ liệu kiểm thử cục bộ (ignored, nếu có)
```

Tám schema nghiệp vụ: `auth`, `clinic`, `booking`, `medical`, `inventory`, `billing`, `notification`, `audit`. SHOP và hóa đơn có cả ORM lẫn SQL tham số hóa; danh sách model không thay thế danh sách bảng vật lý.

## Database đã chạy các file cũ

- **Không cần chạy lại SQL chỉ vì các file được gộp.** Cấu trúc và dữ liệu trong PostgreSQL không phụ thuộc tên tệp trên ổ đĩa.
- Không chạy toàn bộ file gộp lên database đang dùng để “cập nhật tên file”. Nhiều câu `CREATE TABLE`, `ADD COLUMN` và backfill trong bản cũ không được thiết kế để chạy lại tùy ý.
- Nếu mới chạy một phần nhóm: tra tên file cũ trong bảng cuối, chọn đúng khối dòng còn thiếu trong file mới và kiểm tra các phụ thuộc trước khi chạy. Giữ nguyên toàn bộ khối, gồm `BEGIN`/`COMMIT` nếu có. Không dựa vào số thứ tự tên file để đoán trạng thái database.
- Các giao dịch `BEGIN`/`COMMIT` và câu kiểm tra sau giao dịch được giữ như từng file gốc. **Một file gộp có thể có nhiều giao dịch**, không phải một giao dịch bao trùm cả nhóm. Nếu một khối lỗi thì các khối đã COMMIT trước đó vẫn có hiệu lực; dừng và đối chiếu trước khi tiếp tục. Trong pgAdmin nên chọn và chạy riêng từng khối khi cập nhật database đã tồn tại. Khi dùng `psql`, bật `ON_ERROR_STOP` để dừng ở lỗi đầu tiên.
- Gặp `current transaction is aborted` / `25P02`: giữ thông báo lỗi đầu tiên, `ROLLBACK` phần giao dịch lỗi rồi kiểm tra; không tiếp tục chạy cả nhóm.
- Các đường dẫn SQL trong source đã được đồng bộ. Nếu đang đọc tài liệu hoặc báo cáo cũ, dùng các bảng tra cứu dưới đây để tìm tên hiện tại.

## Phân tách 3 quy trình vận hành database

### A. Khởi tạo database mới (đã kiểm thử thực tế trên `vetmate_merge09_fresh`)

- Dành cho môi trường PostgreSQL trắng hoàn toàn.
- Chạy lần lượt đúng thứ tự `001` → `033` trong bảng **Thứ tự khi dựng database mới** bên dưới (kiểm tra điều kiện tiên quyết từng bước; `028`–`029` chỉ chạy khi đã có tài khoản nhân viên/bác sĩ; `034` tùy chọn cho 4 vaccine MSD).
- Bộ thứ tự `001`–`034` đã được chạy thử với `psql -v ON_ERROR_STOP=1` trên `vetmate_merge09_fresh`: `34/34` bước thành công (`0` lỗi), tạo đủ **94 bảng** khớp với database nâng cấp (đã bổ sung `auth."customerActivationLinks"` vào `schema/002_auth.sql`).

### B. Nâng cấp database hiện tại (`vetmate_integration`)

1. **Backup bắt buộc** bằng `pg_dump -Fc` trước khi thực thi bất kỳ DDL/DML nào.
2. **Không** chạy lại bộ `001`–`032` và **không** chạy lại `data01`–`data04`.
3. Xác định migration còn thiếu: chạy `database/migrations/033_vaccination_courses_reminders.sql` (thêm `medical."vaccinationCourses"`, các cột phác đồ vaccine, `nextAppointmentID`, và `notification.notifications."emailDelivery"`).
4. **Đồng bộ danh mục vaccine (không chạy nguyên bản `034_vaccine_catalog.sql`):** giữ nguyên 6 vaccine DATA02 (`vaccineID` 1, 7, 8, 9, 10, 11 và `stockProductID` 117–122) cùng 26 bản ghi tiêm DATA04; chỉ bổ sung `speciesID` phù hợp và rà soát chu kỳ theo xác nhận nghiệp vụ.
5. Chạy audit và verify sau nâng cấp (thực hiện và kiểm chứng trên database clone tại MERGE09 trước khi áp dụng lên `vetmate_integration`).

### C. Tạo dữ liệu demo (`DATA01`–`DATA04`)

- `data01/` → `data04/` là quy trình tạo dữ liệu demo riêng cho môi trường thử nghiệm/báo cáo, **không nằm trong quy trình nâng cấp thông thường**.
- **Cảnh báo:** `data01/DATA01_cleanup.sql` chứa thao tác dọn/xóa dữ liệu kiểm thử cũ — tuyệt đối **không** đưa vào quy trình cập nhật database đang vận hành hoặc đã có dữ liệu thật/demo hoàn chỉnh.

## Thứ tự khi dựng database mới (dự kiến)

Thứ tự dưới đây đã đối chiếu các phụ thuộc khai báo trong toàn bộ file gốc. Đây là hướng dẫn để người phụ trách chạy lần lượt, **không phải một script tự chạy hàng loạt**. Cần cấu hình kết nối và kiểm tra từng kết quả; chưa chạy thử bộ gộp này trên PostgreSQL.

Hai file bổ sung hồ sơ tại bước 28–29 chỉ dùng khi đã có tài khoản và role tương ứng. Chúng không tạo tài khoản đăng nhập. Khi dựng database rỗng chưa có nhân viên, có thể bỏ qua hai bước này và để luồng admin tạo tài khoản/hồ sơ xử lý.

| Bước | File hiện tại | Mục đích |
| --- | --- | --- |
| 1 | [schema/001_create_schemas.sql](schema/001_create_schemas.sql) | Tạo tám schema nghiệp vụ. |
| 2 | [schema/002_auth.sql](schema/002_auth.sql) | Cấu trúc tài khoản, vai trò, quyền và token. |
| 3 | [seeds/003_auth_roles_permissions.sql](seeds/003_auth_roles_permissions.sql) | Vai trò, quyền và liên kết quyền nền. |
| 4 | [schema/004_pet_profiles.sql](schema/004_pet_profiles.sql) | Chủ nuôi, thú cưng, loài và giống. |
| 5 | [seeds/005_pet_catalog.sql](seeds/005_pet_catalog.sql) | Dữ liệu danh mục loài và giống. |
| 6 | [schema/006_booking.sql](schema/006_booking.sql) | Lịch hẹn và hàng đợi nền. |
| 7 | [schema/007_clinic.sql](schema/007_clinic.sql) | Nhân sự, bác sĩ, chuyên môn, dịch vụ và lịch nền. |
| 8 | [migrations/008_booking_workflow.sql](migrations/008_booking_workflow.sql) | Khóa ngoại lịch hẹn–phòng khám và quy trình tiếp nhận. |
| 9 | [schema/009_medical_visits.sql](schema/009_medical_visits.sql) | Ca khám, bác sĩ tham gia và lịch sử cân nặng. |
| 10 | [schema/010_diagnostics.sql](schema/010_diagnostics.sql) | Chỉ định và kết quả. |
| 11 | [schema/011_vaccinations_followups.sql](schema/011_vaccinations_followups.sql) | Vaccine, lần tiêm và đề nghị tái khám. |
| 12 | [schema/012_prescriptions.sql](schema/012_prescriptions.sql) | Đơn thuốc và chi tiết đơn. |
| 13 | [schema/013_product_catalog.sql](schema/013_product_catalog.sql) | Danh mục sản phẩm và hồ sơ thuốc nền. |
| 14 | [migrations/014_notifications.sql](migrations/014_notifications.sql) | Bảng thông báo chung. |
| 15 | [migrations/015_audit_log.sql](migrations/015_audit_log.sql) | Nhật ký nghiệp vụ dùng chung. |
| 16 | [migrations/016_service_pricing.sql](migrations/016_service_pricing.sql) | Lịch giá, giá áp dụng và dịch vụ đã thực hiện. |
| 17 | [migrations/017_schedules_leaves.sql](migrations/017_schedules_leaves.sql) | Nhóm luân phiên, chính sách nghỉ và tác động cần điều phối. |
| 18 | [migrations/018_inventory_stock.sql](migrations/018_inventory_stock.sql) | Mở rộng danh mục, FK đơn thuốc–sản phẩm, lô và giao dịch kho. |
| 19 | [migrations/019_booking_requests_intake.sql](migrations/019_booking_requests_intake.sql) | Bác sĩ mong muốn, yêu cầu đổi/hủy, giữ chỗ và kiểu tiếp nhận. |
| 20 | [migrations/020_emergency_pet_profiles.sql](migrations/020_emergency_pet_profiles.sql) | Hồ sơ thú cưng tạm trong tiếp nhận cấp cứu. |
| 21 | [migrations/shop/021_product_catalog.sql](migrations/shop/021_product_catalog.sql) | Thuộc tính bán hàng, nhóm và biến thể sản phẩm. |
| 22 | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | Giỏ hàng, đơn hàng, checkout, giữ tồn và trạng thái đơn. |
| 23 | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | Bàn giao, thanh toán, vận chuyển, kiểm tra hàng trả nền và hạn nhận hàng. |
| 24 | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | Yêu cầu trả hàng, xử lý/đối soát, phí, vận chuyển trả và kiện hàng. |
| 25 | [migrations/shop/025_vouchers.sql](migrations/shop/025_vouchers.sql) | Voucher và vòng đời sử dụng voucher. |
| 26 | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | Hóa đơn, thanh toán, trả/điều chỉnh/hoàn tiền và đối soát hóa đơn. |
| 27 | [migrations/027_clinic_stock_billing_integration.sql](migrations/027_clinic_stock_billing_integration.sql) | Tích hợp cấp cứu–hóa đơn và vaccine–kho–hóa đơn. |
| 28 | [seeds/028_manager_staff_profiles.sql](seeds/028_manager_staff_profiles.sql) | Tùy chọn: bổ sung hồ sơ quản lý ACTIVE còn thiếu, giữ mã QLPK. |
| 29 | [seeds/029_staff_veterinarian_profiles.sql](seeds/029_staff_veterinarian_profiles.sql) | Tùy chọn: bổ sung hồ sơ nhân viên/bác sĩ còn thiếu theo vai trò đã có. |
| 30 | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | Toàn bộ quyền bác sĩ của các giai đoạn cũ 1–6. |
| 31 | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | Toàn bộ quyền quản lý, gồm nhân sự, lịch, kho, báo cáo và voucher. |
| 32 | [permissions/032_receptionist_pet_owner.sql](permissions/032_receptionist_pet_owner.sql) | Quyền lễ tân và chủ nuôi. |
| 33 | [migrations/033_vaccination_courses_reminders.sql](migrations/033_vaccination_courses_reminders.sql) | Lịch vaccine nhiều mũi, đợt tiêm, liên kết lịch hẹn và trạng thái email để thử lại an toàn. |
| 34 | [seeds/034_vaccine_catalog.sql](seeds/034_vaccine_catalog.sql) | Tùy chọn: danh mục vaccine MSD có nguồn, không tạo kho hoặc lịch sử tiêm. |

## Các điểm cần giữ riêng

- `schema/` giữ các cấu trúc nền để đối chiếu theo phân hệ; không trộn chung toàn bộ schema, dữ liệu và quyền vào một file lớn.
- `seeds/003_auth_roles_permissions.sql` cần có sau bảng auth và trước các bước dùng role/quyền nền.
- `seeds/028_manager_staff_profiles.sql` chỉ bổ sung hồ sơ quản lý ACTIVE, có cách đặt mã và kiểm tra riêng. `seeds/029_staff_veterinarian_profiles.sql` bổ sung nhân viên/bác sĩ theo role hiện có. Hai file không thay thế nhau, vì vậy giữ riêng để chọn đúng mục đích.
- `testing/` chứa dữ liệu và thao tác dành cho kiểm thử; không gộp vào file tạo cấu trúc hoặc quyền.

File [testing/seed_appointment_coordination.sql](testing/seed_appointment_coordination.sql) chuẩn bị 11 lịch hẹn để thử đổi giờ, đổi bác sĩ, hủy và các trạng thái bị chặn. Dùng lại quản lý `QLPK22`, lễ tân `LT9`, ba bác sĩ `VET000002`/`BS12`/`BS13` và chủ nuôi ownerID `2`/`7`. Ngày kiểm thử được chọn theo dữ liệu lúc chạy; file không thay đổi dữ liệu cũ và không tự đặt lại kết quả đã thử khi chạy lại. Xem [hướng dẫn thao tác trên web](../report/testing/Huong_dan_kiem_thu_dieu_phoi_lich_hen.md). Người dùng tự chạy file này; không nằm trong 32 bước triển khai.

File [testing/seed_vaccine_products_stock.sql](testing/seed_vaccine_products_stock.sql) bổ sung bốn sản phẩm vaccine và tám lô/tồn mô phỏng, dùng quản lý `QLPK22`, chạy sau 018/033/034. Đã thực hiện trên database cục bộ theo yêu cầu người dùng ngày 17/12/2026; không cần chạy lại. Có khóa chống nhập lặp và không đặt lại tồn đã sử dụng. Xem [dữ liệu, giá và kết quả đối chiếu](../report/NGUON_DU_LIEU_VACCINE.md). File này là dữ liệu kiểm thử, không nằm trong dãy 001–034.
- `migrations/018_inventory_stock.sql` giữ thứ tự: danh mục mở rộng → khóa ngoại đơn thuốc–sản phẩm → lô/sổ kho. Schema sản phẩm nền phải có trước nhóm này.
- `migrations/027_clinic_stock_billing_integration.sql` chạy sau kho, tiêm phòng, hóa đơn và hồ sơ cấp cứu tạm; không chuyển lên trước các phân hệ đó.
- Bảng vai trò, quyền, dữ liệu danh mục và các điều kiện kiểm tra được giữ nguyên. Không tự cấp quyền mới hoặc đổi role khi gộp file.

## Tra cứu tên trước khi chuẩn hóa

| Tên trước khi đổi | Tên hiện tại |
| --- | --- |
| `schema/01_create_schemas.sql` | [schema/001_create_schemas.sql](schema/001_create_schemas.sql) |
| `schema/02_auth.sql` | [schema/002_auth.sql](schema/002_auth.sql) |
| `seeds/03_seed_auth.sql` | [seeds/003_auth_roles_permissions.sql](seeds/003_auth_roles_permissions.sql) |
| `schema/04_medical_pet.sql` | [schema/004_pet_profiles.sql](schema/004_pet_profiles.sql) |
| `seeds/05_seed_medical_catalog.sql` | [seeds/005_pet_catalog.sql](seeds/005_pet_catalog.sql) |
| `schema/06_booking.sql` | [schema/006_booking.sql](schema/006_booking.sql) |
| `schema/07_clinic.sql` | [schema/007_clinic.sql](schema/007_clinic.sql) |
| `migrations/08_booking_clinic_workflow.sql` | [migrations/008_booking_workflow.sql](migrations/008_booking_workflow.sql) |
| `schema/10_medical_visits.sql` | [schema/009_medical_visits.sql](schema/009_medical_visits.sql) |
| `schema/11_medical_diagnostics.sql` | [schema/010_diagnostics.sql](schema/010_diagnostics.sql) |
| `schema/12_medical_vaccinations_followups.sql` | [schema/011_vaccinations_followups.sql](schema/011_vaccinations_followups.sql) |
| `schema/13_medical_prescriptions.sql` | [schema/012_prescriptions.sql](schema/012_prescriptions.sql) |
| `schema/21_inventory_medicine_catalog.sql` | [schema/013_product_catalog.sql](schema/013_product_catalog.sql) |
| `migrations/12.1_notification.sql` | [migrations/014_notifications.sql](migrations/014_notifications.sql) |
| `migrations/QLPK_02_shared_audit.sql` | [migrations/015_audit_log.sql](migrations/015_audit_log.sql) |
| `migrations/QLPK_05_service_pricing.sql` | [migrations/016_service_pricing.sql](migrations/016_service_pricing.sql) |
| `migrations/QLPK_07_schedules_and_leaves.sql` | [migrations/017_schedules_leaves.sql](migrations/017_schedules_leaves.sql) |
| `migrations/QLPK_12_inventory.sql` | [migrations/018_inventory_stock.sql](migrations/018_inventory_stock.sql) |
| `migrations/10_booking_requests_and_intake.sql` | [migrations/019_booking_requests_intake.sql](migrations/019_booking_requests_intake.sql) |
| `migrations/QLPK_17_emergency_temporary_pets.sql` | [migrations/020_emergency_pet_profiles.sql](migrations/020_emergency_pet_profiles.sql) |
| `migrations/shop/SHOP_01_catalog.sql` | [migrations/shop/021_product_catalog.sql](migrations/shop/021_product_catalog.sql) |
| `migrations/shop/SHOP_02_cart_orders.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) |
| `migrations/shop/SHOP_03_fulfillment_payments.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) |
| `migrations/shop/SHOP_04_returns.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) |
| `migrations/shop/SHOP_05_vouchers.sql` | [migrations/shop/025_vouchers.sql](migrations/shop/025_vouchers.sql) |
| `migrations/billing/BILL_all.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) |
| `migrations/MERGE04_clinic_billing_stock.sql` | [migrations/027_clinic_stock_billing_integration.sql](migrations/027_clinic_stock_billing_integration.sql) |
| `seeds/QLPK_03_bootstrap_manager_staff.sql` | [seeds/028_manager_staff_profiles.sql](seeds/028_manager_staff_profiles.sql) |
| `seeds/ADMIN01_staff_roles.sql` | [seeds/029_staff_veterinarian_profiles.sql](seeds/029_staff_veterinarian_profiles.sql) |
| `permissions/15_seed_veterinarian_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) |
| `permissions/QLPK_01_seed_manager_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) |
| `permissions/ADMIN07_seed_reception_owner_permissions.sql` | [permissions/032_receptionist_pet_owner.sql](permissions/032_receptionist_pet_owner.sql) |

## Tra cứu file cũ và phần tương ứng trong file mới

Các dòng bên dưới trỏ đến **nội dung SQL của file cũ** trong file hiện tại. Với file đã gộp, từng khối nằm nối tiếp theo đúng thứ tự trong bảng. Dòng `Chạy sau` ở đầu file mới thể hiện các phụ thuộc nằm ngoài nhóm; những phụ thuộc giữa các file đã gộp được đáp ứng bằng thứ tự các khối.

| File cũ | File hiện tại | Dòng bắt đầu–kết thúc |
| --- | --- | --- |
| `schema/01_create_schemas.sql` | [schema/001_create_schemas.sql](schema/001_create_schemas.sql) | 1–8 |
| `schema/02_auth.sql` | [schema/002_auth.sql](schema/002_auth.sql) | 1–186 |
| `seeds/03_seed_auth.sql` | [seeds/003_auth_roles_permissions.sql](seeds/003_auth_roles_permissions.sql) | 1–154 |
| `schema/04_medical_pet.sql` | [schema/004_pet_profiles.sql](schema/004_pet_profiles.sql) | 1–195 |
| `seeds/05_seed_medical_catalog.sql` | [seeds/005_pet_catalog.sql](seeds/005_pet_catalog.sql) | 1–70 |
| `schema/06_booking.sql` | [schema/006_booking.sql](schema/006_booking.sql) | 1–73 |
| `schema/07_clinic.sql` | [schema/007_clinic.sql](schema/007_clinic.sql) | 1–103 |
| `migrations/08_booking_clinic_fk.sql` | [migrations/008_booking_workflow.sql](migrations/008_booking_workflow.sql) | 3–16 |
| `migrations/09_booking_workflow.sql` | [migrations/008_booking_workflow.sql](migrations/008_booking_workflow.sql) | 18–55 |
| `schema/10_medical_visits.sql` | [schema/009_medical_visits.sql](schema/009_medical_visits.sql) | 1–77 |
| `schema/11_medical_diagnostics.sql` | [schema/010_diagnostics.sql](schema/010_diagnostics.sql) | 1–48 |
| `schema/12_medical_vaccinations_followups.sql` | [schema/011_vaccinations_followups.sql](schema/011_vaccinations_followups.sql) | 1–48 |
| `schema/13_medical_prescriptions.sql` | [schema/012_prescriptions.sql](schema/012_prescriptions.sql) | 1–30 |
| `schema/21_inventory_medicine_catalog.sql` | [schema/013_product_catalog.sql](schema/013_product_catalog.sql) | 1–53 |
| `migrations/12.1_notification.sql` | [migrations/014_notifications.sql](migrations/014_notifications.sql) | 1–20 |
| `migrations/QLPK_02_shared_audit.sql` | [migrations/015_audit_log.sql](migrations/015_audit_log.sql) | 1–27 |
| `migrations/QLPK_05_service_pricing.sql` | [migrations/016_service_pricing.sql](migrations/016_service_pricing.sql) | 1–75 |
| `migrations/QLPK_07_schedule_teams.sql` | [migrations/017_schedules_leaves.sql](migrations/017_schedules_leaves.sql) | 3–39 |
| `migrations/QLPK_09_leave_policy.sql` | [migrations/017_schedules_leaves.sql](migrations/017_schedules_leaves.sql) | 41–108 |
| `migrations/QLPK_10_leave_impacts.sql` | [migrations/017_schedules_leaves.sql](migrations/017_schedules_leaves.sql) | 110–162 |
| `migrations/QLPK_12_inventory_catalog.sql` | [migrations/018_inventory_stock.sql](migrations/018_inventory_stock.sql) | 3–53 |
| `migrations/14_medical_prescription_inventory_fk.sql` | [migrations/018_inventory_stock.sql](migrations/018_inventory_stock.sql) | 55–72 |
| `migrations/QLPK_14_inventory_stock.sql` | [migrations/018_inventory_stock.sql](migrations/018_inventory_stock.sql) | 74–302 |
| `migrations/10.1_booking_preferred_veterinarian.sql` | [migrations/019_booking_requests_intake.sql](migrations/019_booking_requests_intake.sql) | 3–26 |
| `migrations/11.1_booking_appointment_requests.sql` | [migrations/019_booking_requests_intake.sql](migrations/019_booking_requests_intake.sql) | 28–84 |
| `migrations/11.2_booking_request_holds.sql` | [migrations/019_booking_requests_intake.sql](migrations/019_booking_requests_intake.sql) | 86–113 |
| `migrations/BOOK01_intake_mode.sql` | [migrations/019_booking_requests_intake.sql](migrations/019_booking_requests_intake.sql) | 115–117 |
| `migrations/QLPK_17_emergency_temporary_pets.sql` | [migrations/020_emergency_pet_profiles.sql](migrations/020_emergency_pet_profiles.sql) | 1–21 |
| `migrations/shop/SHOP_01_product_catalog.sql` | [migrations/shop/021_product_catalog.sql](migrations/shop/021_product_catalog.sql) | 3–48 |
| `migrations/shop/SHOP_02_product_variants.sql` | [migrations/shop/021_product_catalog.sql](migrations/shop/021_product_catalog.sql) | 50–63 |
| `migrations/shop/SHOP_03_cart.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 3–20 |
| `migrations/shop/SHOP_04_cart_merge_receipts.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 22–27 |
| `migrations/shop/SHOP_05_orders.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 29–54 |
| `migrations/shop/SHOP_06_storefront.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 56–64 |
| `migrations/shop/SHOP_07_order_checkout.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 66–79 |
| `migrations/shop/SHOP_08_order_placement.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 81–140 |
| `migrations/shop/SHOP_09_order_workflow.sql` | [migrations/shop/022_cart_orders.sql](migrations/shop/022_cart_orders.sql) | 142–160 |
| `migrations/shop/SHOP_10_fulfillment.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 3–47 |
| `migrations/shop/SHOP_11_sepay_payment.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 49–87 |
| `migrations/shop/SHOP_12_ghn_and_online_delivery.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 89–148 |
| `migrations/shop/SHOP_13_ghn_simulator.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 150–160 |
| `migrations/shop/SHOP_14_return_inspection.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 162–170 |
| `migrations/shop/SHOP_15_pickup_deadline.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 172–185 |
| `migrations/shop/SHOP_16_refunds.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 187–195 |
| `migrations/shop/SHOP_17_ghn_tracking_history.sql` | [migrations/shop/023_fulfillment_payments.sql](migrations/shop/023_fulfillment_payments.sql) | 197–200 |
| `migrations/shop/SHOP_18_return_requests.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 3–26 |
| `migrations/shop/SHOP_19_return_processing.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 28–152 |
| `migrations/shop/SHOP_20_return_inspection_reconciliation.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 154–219 |
| `migrations/shop/SHOP_21_return_reconciliation_fix.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 221–246 |
| `migrations/shop/SHOP_22_return_shipping.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 248–252 |
| `migrations/shop/SHOP_23_return_fees.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 254–259 |
| `migrations/shop/SHOP_24_return_shipping_lifecycle.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 261–264 |
| `migrations/shop/SHOP_25_parcel_dimensions.sql` | [migrations/shop/024_returns.sql](migrations/shop/024_returns.sql) | 266–272 |
| `migrations/shop/SHOP_26_vouchers.sql` | [migrations/shop/025_vouchers.sql](migrations/shop/025_vouchers.sql) | 3–41 |
| `migrations/shop/SHOP_27_voucher_lifecycle.sql` | [migrations/shop/025_vouchers.sql](migrations/shop/025_vouchers.sql) | 43–53 |
| `migrations/billing/BILL01_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 3–23 |
| `migrations/billing/BILL02_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 25–48 |
| `migrations/billing/BILL02_v2_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 50–55 |
| `migrations/billing/BILL03_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 57–64 |
| `migrations/billing/BILL04_online_invoice.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 66–69 |
| `migrations/billing/BILL04_sepay_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 71–76 |
| `migrations/billing/BILL06_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 78–218 |
| `migrations/billing/BILL06_v2_migration.sql` | [migrations/billing/026_invoices_payments.sql](migrations/billing/026_invoices_payments.sql) | 220–236 |
| `migrations/MERGE04A_emergency_billing.sql` | [migrations/027_clinic_stock_billing_integration.sql](migrations/027_clinic_stock_billing_integration.sql) | 3–10 |
| `migrations/MERGE04B_vaccination_stock.sql` | [migrations/027_clinic_stock_billing_integration.sql](migrations/027_clinic_stock_billing_integration.sql) | 12–85 |
| `seeds/QLPK_03_bootstrap_manager_staff.sql` | [seeds/028_manager_staff_profiles.sql](seeds/028_manager_staff_profiles.sql) | 1–70 |
| `seeds/ADMIN01_staff_roles.sql` | [seeds/029_staff_veterinarian_profiles.sql](seeds/029_staff_veterinarian_profiles.sql) | 1–15 |
| `permissions/15_seed_veterinarian_phase1_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | 3–24 |
| `permissions/16_seed_veterinarian_phase2_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | 26–44 |
| `permissions/17_seed_veterinarian_phase3_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | 46–63 |
| `permissions/19_seed_veterinarian_phase4_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | 65–83 |
| `permissions/20_seed_veterinarian_phase5_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | 85–103 |
| `permissions/22_seed_veterinarian_phase6_permissions.sql` | [permissions/030_veterinarian.sql](permissions/030_veterinarian.sql) | 105–124 |
| `permissions/QLPK_01_seed_manager_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 3–27 |
| `permissions/QLPK_04_seed_staff_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 29–51 |
| `permissions/QLPK_06_seed_service_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 53–71 |
| `permissions/QLPK_08_seed_schedule_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 73–91 |
| `permissions/QLPK_11_seed_leave_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 93–116 |
| `permissions/QLPK_13_seed_inventory_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 118–136 |
| `permissions/QLPK_15_seed_stock_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 138–156 |
| `permissions/QLPK_16_seed_report_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 158–174 |
| `permissions/QLPK_SHOP04_permissions.sql` | [permissions/031_clinic_manager.sql](permissions/031_clinic_manager.sql) | 176–192 |
| `permissions/ADMIN07_seed_reception_owner_permissions.sql` | [permissions/032_receptionist_pet_owner.sql](permissions/032_receptionist_pet_owner.sql) | 1–37 |

## Kiểm tra sau khi gộp

Đã đối chiếu chuỗi token SQL của từng nhóm mới với các file nguồn theo đúng thứ tự, bỏ qua comment và khoảng trắng khi so sánh. Toàn bộ câu lệnh, literal chuỗi, thân hàm/trigger và ranh giới giao dịch được bảo toàn. Các comment phụ thuộc được cập nhật về tên file mới; không sửa nội dung điều kiện, DDL/DML hoặc gộp các giao dịch.

Đã kiểm tra không có chu kỳ giữa các nhóm, mọi file phụ thuộc đều tồn tại trong bộ mới, dữ liệu `testing/` giữ nguyên. Source chỉ cập nhật đường dẫn/tên SQL trong thông báo, docstring và kiểm thử đọc file; logic nghiệp vụ không thay đổi. Kiểm tra này xác nhận việc đóng gói file; **không thay thế chạy thử DDL/DML trên PostgreSQL**. Không chạy migration hoặc truy vấn thay đổi database trong đợt gộp này.

Các báo cáo Word và tài liệu đã lập trước thời điểm gộp có thể thể hiện số lượng/tên file cũ. Bảng tra cứu trong README này là nơi đối chiếu vị trí SQL hiện tại.

Kiểm thử đường dẫn hỗ trợ: ba test trong `test_manager_phase1.py` chưa thực hiện được phần assertion vì fixture SQLite dừng ở lỗi `unknown database billing` khi dựng bảng. Chưa sửa fixture trong đợt đổi tên; kết quả đối chiếu tệp, phụ thuộc và nội dung SQL ở trên là kiểm tra tĩnh.
File `testing/seed_vaccination_owner_doctor.sql` dùng sau 033/034 và `testing/seed_vaccine_products_stock.sql`: thêm ba hồ sơ mẫu vào chủ nuôi hiện có, hai đợt tiêm lịch sử ngoài phòng khám và một ca đang khám cho bác sĩ thử ghi tiêm. Đã chạy trên `vetmate` cục bộ ngày 17/12/2026; không cần chạy lại. Không đổi tài khoản, mật khẩu, RBAC hoặc tồn kho. Tác vụ nhắc hẹn hiện có có thể gửi email cho các bản ghi đến hạn. Chi tiết thao tác ở [hướng dẫn vaccine](../report/HUONG_DAN_LUONG_VACCINE.md).

