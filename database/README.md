# SQL của VetMate

## Mục lục

1. [Cấu trúc thư mục](#cấu-trúc-thư-mục)
2. [Database đang sử dụng](#database-đang-sử-dụng)
3. [Tham chiếu khi dựng database mới](#tham-chiếu-khi-dựng-database-mới)
4. [Danh sách file](#danh-sách-file)
5. [Dữ liệu kiểm thử](#dữ-liệu-kiểm-thử)
6. [Tra cứu tên cũ](#tra-cứu-tên-cũ)

## Cấu trúc thư mục

```text
database/
├── README.md
├── schema/          # 10 file: cấu trúc nền của các phân hệ
├── migrations/      # 15 file: bổ sung cấu trúc, ràng buộc và phân hệ vào nền có sẵn
├── permissions/     # 14 file: bổ sung permission và gán cho role
├── seeds/           #  3 file: role/quyền nền, danh mục và bootstrap hồ sơ quản lý
└── testing/         #  4 file: dữ liệu demo/kiểm thử, không phải khởi tạo bắt buộc
```

Đợt sắp xếp này **chỉ đổi vị trí**, giữ nguyên tên và toàn bộ nội dung của 46 file SQL. Không gộp SQL, đổi ID, sửa dữ liệu hoặc thực thi trên PostgreSQL. Các dấu “đã chạy” trong file cũng được giữ nguyên; chúng không thay thế việc kiểm tra database đang dùng.

Thư mục phân loại theo mục đích, **không phải thứ tự thực thi**. Một số file trong `migrations/` có cả DDL và backfill dữ liệu; xem nội dung từng file trước khi chạy. Các ghi chú cũ bên trong SQL vẫn có thể dùng đường dẫn trước khi sắp xếp: tìm đúng tên file trong danh sách bên dưới.

## Database đang sử dụng

- Không chạy lại toàn bộ chỉ vì file được chuyển thư mục. PostgreSQL không phụ thuộc vị trí lưu các file này.
- Chỉ đối chiếu và chạy phần còn thiếu theo nhu cầu chức năng. Người dùng tự chạy bằng pgAdmin hoặc công cụ PostgreSQL của mình.
- Không mặc định mọi script đều chạy lại an toàn. Chẳng hạn các file `11.1`, `11.2`, `12.1` có lệnh tạo bảng/cột/ràng buộc cần kiểm tra trước khi thực thi lại.
- `IF NOT EXISTS` trong một số file không có nghĩa là tự nâng cấp mọi phiên bản bảng đã tồn tại.
- Không chạy `testing/` như một bước cập nhật cấu trúc. Dữ liệu mẫu chỉ dành cho database kiểm thử.
- Không cần chạy bất kỳ SQL nào để áp dụng việc sắp xếp thư mục này.

## Tham chiếu khi dựng database mới

Đây là thứ tự phụ thuộc để **đối chiếu**, không phải lệnh chạy hàng loạt. Kiểm tra cấu trúc thực tế, yêu cầu đầu file và phiên bản source trước khi dựng một database mới.

| Bước | File theo thứ tự | Mục đích |
| --- | --- | --- |
| 1 | [schema/01_create_schemas.sql](schema/01_create_schemas.sql) | Namespace của PostgreSQL |
| 2 | [schema/02_auth.sql](schema/02_auth.sql) → [seeds/03_seed_auth.sql](seeds/03_seed_auth.sql) | Bảng xác thực, role và quyền nền |
| 3 | [schema/04_medical_pet.sql](schema/04_medical_pet.sql) → [seeds/05_seed_medical_catalog.sql](seeds/05_seed_medical_catalog.sql) | Chủ nuôi, thú cưng, loài và giống |
| 4 | [schema/06_booking.sql](schema/06_booking.sql) → [schema/07_clinic.sql](schema/07_clinic.sql) | Lịch hẹn, hàng đợi và cấu trúc phòng khám |
| 5 | [migrations/08_booking_clinic_fk.sql](migrations/08_booking_clinic_fk.sql) → [migrations/09_booking_workflow.sql](migrations/09_booking_workflow.sql) | FK và quy trình tiếp nhận |
| 6 | [schema/10_medical_visits.sql](schema/10_medical_visits.sql) → [schema/11_medical_diagnostics.sql](schema/11_medical_diagnostics.sql) → [schema/12_medical_vaccinations_followups.sql](schema/12_medical_vaccinations_followups.sql) | Ca khám, chỉ định, tiêm phòng và tái khám |
| 7 | [schema/13_medical_prescriptions.sql](schema/13_medical_prescriptions.sql) → [schema/21_inventory_medicine_catalog.sql](schema/21_inventory_medicine_catalog.sql) → [migrations/14_medical_prescription_inventory_fk.sql](migrations/14_medical_prescription_inventory_fk.sql) | Đơn thuốc, danh mục thuốc và FK đơn thuốc–sản phẩm |
| 8 | [migrations/10.1_booking_preferred_veterinarian.sql](migrations/10.1_booking_preferred_veterinarian.sql) → [migrations/11.1_booking_appointment_requests.sql](migrations/11.1_booking_appointment_requests.sql) → [migrations/11.2_booking_request_holds.sql](migrations/11.2_booking_request_holds.sql) | Bổ sung bác sĩ mong muốn và yêu cầu thay đổi lịch |
| 9 | [migrations/12.1_notification.sql](migrations/12.1_notification.sql) | Bảng thông báo |
| 10 | [migrations/QLPK_02_shared_audit.sql](migrations/QLPK_02_shared_audit.sql) | Audit dùng chung sau khi có auth và clinic |
| 11 | [migrations/QLPK_05_service_pricing.sql](migrations/QLPK_05_service_pricing.sql) | Lịch giá và snapshot, cần booking/ca khám/chỉ định |
| 12 | [migrations/QLPK_07_schedule_teams.sql](migrations/QLPK_07_schedule_teams.sql) → [migrations/QLPK_09_leave_policy.sql](migrations/QLPK_09_leave_policy.sql) → [migrations/QLPK_10_leave_impacts.sql](migrations/QLPK_10_leave_impacts.sql) | Nhóm lịch, chính sách nghỉ và tác động nghỉ phép |
| 13 | [migrations/QLPK_12_inventory_catalog.sql](migrations/QLPK_12_inventory_catalog.sql) → [migrations/QLPK_14_inventory_stock.sql](migrations/QLPK_14_inventory_stock.sql) | Mở rộng danh mục và nghiệp vụ kho; cần danh mục thuốc, FK đơn thuốc và audit ở trên |
| 14 | [migrations/QLPK_17_emergency_temporary_pets.sql](migrations/QLPK_17_emergency_temporary_pets.sql) | Hồ sơ thú cưng tạm cho tiếp nhận cấp cứu |
| 15 | Các file trong [permissions/](permissions/) | Quyền bác sĩ và quản lý, sau role/quyền nền; xem thứ tự số trong từng nhóm bác sĩ/QLPK |
| 16 | [seeds/QLPK_03_bootstrap_manager_staff.sql](seeds/QLPK_03_bootstrap_manager_staff.sql), nếu cần | Bổ sung hồ sơ cho tài khoản quản lý đã tồn tại và có role phù hợp |

**Chú ý:** danh mục thuốc `21_inventory_medicine_catalog.sql` phải có trước FK `14_medical_prescription_inventory_fk.sql`. Không chạy theo số tên file từ nhỏ đến lớn một cách máy móc.

## Danh sách file

### `schema/` — cấu trúc nền

| File | Nội dung |
| --- | --- |
| [01_create_schemas.sql](schema/01_create_schemas.sql) | Tạo các schema PostgreSQL |
| [02_auth.sql](schema/02_auth.sql) | User, role, permission, liên kết quyền và token xác minh |
| [04_medical_pet.sql](schema/04_medical_pet.sql) | Hồ sơ chủ nuôi, loài, giống và thú cưng |
| [06_booking.sql](schema/06_booking.sql) | Lịch hẹn và hàng đợi |
| [07_clinic.sql](schema/07_clinic.sql) | Nhân sự, bác sĩ, chuyên môn, dịch vụ, lịch làm và đơn nghỉ nền |
| [10_medical_visits.sql](schema/10_medical_visits.sql) | Ca khám, bác sĩ tham gia và lịch sử cân nặng |
| [11_medical_diagnostics.sql](schema/11_medical_diagnostics.sql) | Chỉ định và các mục kết quả |
| [12_medical_vaccinations_followups.sql](schema/12_medical_vaccinations_followups.sql) | Vaccine, ghi nhận tiêm và đề nghị tái khám |
| [13_medical_prescriptions.sql](schema/13_medical_prescriptions.sql) | Đơn thuốc và chi tiết |
| [21_inventory_medicine_catalog.sql](schema/21_inventory_medicine_catalog.sql) | Nhóm sản phẩm, sản phẩm và hồ sơ thuốc tối thiểu |

### `migrations/` — các bước bổ sung

| File | Nội dung |
| --- | --- |
| [08_booking_clinic_fk.sql](migrations/08_booking_clinic_fk.sql) | FK booking–clinic |
| [09_booking_workflow.sql](migrations/09_booking_workflow.sql) | Tiếp nhận trực tiếp, nguồn đặt và ràng buộc loại hẹn |
| [10.1_booking_preferred_veterinarian.sql](migrations/10.1_booking_preferred_veterinarian.sql) | Bác sĩ mong muốn |
| [11.1_booking_appointment_requests.sql](migrations/11.1_booking_appointment_requests.sql) | Yêu cầu điều chỉnh/hủy lịch hẹn |
| [11.2_booking_request_holds.sql](migrations/11.2_booking_request_holds.sql) | Thời hạn giữ chỗ cho yêu cầu |
| [12.1_notification.sql](migrations/12.1_notification.sql) | Bảng thông báo chung |
| [14_medical_prescription_inventory_fk.sql](migrations/14_medical_prescription_inventory_fk.sql) | FK chi tiết đơn thuốc sang sản phẩm |
| [QLPK_02_shared_audit.sql](migrations/QLPK_02_shared_audit.sql) | Nhật ký audit dùng chung |
| [QLPK_05_service_pricing.sql](migrations/QLPK_05_service_pricing.sql) | Lịch giá và dịch vụ đã thực hiện |
| [QLPK_07_schedule_teams.sql](migrations/QLPK_07_schedule_teams.sql) | Nhóm và quy tắc lịch luân phiên |
| [QLPK_09_leave_policy.sql](migrations/QLPK_09_leave_policy.sql) | Chính sách nghỉ 24 giờ, ngày nghỉ và phương án thay thế |
| [QLPK_10_leave_impacts.sql](migrations/QLPK_10_leave_impacts.sql) | Tác động cần điều phối khi duyệt nghỉ |
| [QLPK_12_inventory_catalog.sql](migrations/QLPK_12_inventory_catalog.sql) | Nhà cung cấp, lịch sử giá sản phẩm và phần mở rộng danh mục |
| [QLPK_14_inventory_stock.sql](migrations/QLPK_14_inventory_stock.sql) | Lô hàng, giao dịch kho và các ràng buộc liên quan |
| [QLPK_17_emergency_temporary_pets.sql](migrations/QLPK_17_emergency_temporary_pets.sql) | Bổ sung thông tin hồ sơ tạm vào pets |

### `permissions/` — phân quyền

Không tạo tài khoản đăng nhập bằng các file này. Tài khoản, role, trạng thái và hồ sơ nhân viên vẫn cần đáp ứng điều kiện của ứng dụng.

| File | Phân hệ |
| --- | --- |
| [15_seed_veterinarian_phase1_permissions.sql](permissions/15_seed_veterinarian_phase1_permissions.sql) | Tổng quan, lịch và nghỉ phép bác sĩ |
| [16_seed_veterinarian_phase2_permissions.sql](permissions/16_seed_veterinarian_phase2_permissions.sql) | Lịch khám, hàng đợi, bắt đầu và xem ca |
| [17_seed_veterinarian_phase3_permissions.sql](permissions/17_seed_veterinarian_phase3_permissions.sql) | Bệnh án và hoàn tất ca |
| [19_seed_veterinarian_phase4_permissions.sql](permissions/19_seed_veterinarian_phase4_permissions.sql) | Chỉ định và kết quả |
| [20_seed_veterinarian_phase5_permissions.sql](permissions/20_seed_veterinarian_phase5_permissions.sql) | Đơn thuốc |
| [22_seed_veterinarian_phase6_permissions.sql](permissions/22_seed_veterinarian_phase6_permissions.sql) | Tiêm phòng và tái khám |
| [QLPK_01_seed_manager_permissions.sql](permissions/QLPK_01_seed_manager_permissions.sql) | Tổng quan quản lý |
| [QLPK_04_seed_staff_permissions.sql](permissions/QLPK_04_seed_staff_permissions.sql) | Hồ sơ nhân sự/chuyên môn |
| [QLPK_06_seed_service_permissions.sql](permissions/QLPK_06_seed_service_permissions.sql) | Dịch vụ và lịch giá |
| [QLPK_08_seed_schedule_permissions.sql](permissions/QLPK_08_seed_schedule_permissions.sql) | Lịch bác sĩ |
| [QLPK_11_seed_leave_permissions.sql](permissions/QLPK_11_seed_leave_permissions.sql) | Duyệt nghỉ và điều phối |
| [QLPK_13_seed_inventory_permissions.sql](permissions/QLPK_13_seed_inventory_permissions.sql) | Danh mục thuốc/sản phẩm, nhà cung cấp |
| [QLPK_15_seed_stock_permissions.sql](permissions/QLPK_15_seed_stock_permissions.sql) | Kho và cấp phát |
| [QLPK_16_seed_report_permissions.sql](permissions/QLPK_16_seed_report_permissions.sql) | Báo cáo và xuất Excel |

### `seeds/` — khởi tạo, bổ sung hồ sơ

| File | Nội dung |
| --- | --- |
| [03_seed_auth.sql](seeds/03_seed_auth.sql) | Role, permission và mapping nền |
| [05_seed_medical_catalog.sql](seeds/05_seed_medical_catalog.sql) | Loài và giống thú cưng |
| [QLPK_03_bootstrap_manager_staff.sql](seeds/QLPK_03_bootstrap_manager_staff.sql) | Bổ sung hồ sơ nhân viên quản lý còn thiếu, dùng tài khoản đã có |

## Dữ liệu kiểm thử

| File trong `testing/` | Phạm vi |
| --- | --- |
| [10_seed_clinic_demo.sql](testing/10_seed_clinic_demo.sql) | Demo phòng khám/đặt lịch, có giả định tài khoản riêng trong nội dung; không phải bước dựng database bắt buộc |
| [18_seed_veterinarian_phase3_test_data.sql](testing/18_seed_veterinarian_phase3_test_data.sql) | Dữ liệu bác sĩ giai đoạn 3; file cục bộ đang được `.gitignore` loại trừ |
| [23_seed_veterinarian_all_phases_test_data.sql](testing/23_seed_veterinarian_all_phases_test_data.sql) | Dữ liệu kiểm thử nhiều giai đoạn bác sĩ; file cục bộ đang được `.gitignore` loại trừ |
| [QLPK_seed_vaccination_reminder_testing.sql](testing/QLPK_seed_vaccination_reminder_testing.sql) | Nhắc tiêm phòng, dùng tài khoản chủ nuôi/bác sĩ/lễ tân có sẵn theo cấu hình trong file |

Để chạy lại bài kiểm thử nhắc tiêm, mở file ở đường dẫn mới `database/testing/QLPK_seed_vaccination_reminder_testing.sql`. Việc chuyển thư mục không thay đổi ngày mẫu hoặc cơ chế chống trùng. Lệnh Flask `vaccination-reminders` không đổi.

Một số báo cáo cũ nhắc tới SQL khác không còn hiện diện trong workspace, ví dụ bộ dữ liệu `26_seed_full_system_web_testing.sql` hoặc các file sửa dữ liệu riêng lẻ. Đợt sắp xếp này không khôi phục, tạo bản thay thế hay xác nhận đã chạy những file đó.

## Tra cứu tên cũ

Tên có số của 46 file hiện tại được giữ nguyên. Với ghi chú lịch sử dùng tên QLPK chưa đánh số, tra cứu như sau:

| Tên được nhắc trong ghi chú cũ | Vị trí hiện tại |
| --- | --- |
| `QLPK_seed_manager_permissions.sql` | `permissions/QLPK_01_seed_manager_permissions.sql` |
| `QLPK_shared_audit.sql` | `migrations/QLPK_02_shared_audit.sql` |
| `QLPK_bootstrap_manager_staff.sql` | `seeds/QLPK_03_bootstrap_manager_staff.sql` |
| `QLPK_seed_staff_permissions.sql` | `permissions/QLPK_04_seed_staff_permissions.sql` |
| `QLPK_service_pricing.sql` | `migrations/QLPK_05_service_pricing.sql` |
| `QLPK_seed_service_permissions.sql` | `permissions/QLPK_06_seed_service_permissions.sql` |
| `QLPK_schedule_teams.sql` | `migrations/QLPK_07_schedule_teams.sql` |
| `QLPK_seed_schedule_permissions.sql` | `permissions/QLPK_08_seed_schedule_permissions.sql` |
| `QLPK_leave_policy.sql` | `migrations/QLPK_09_leave_policy.sql` |
| `QLPK_leave_impacts.sql` | `migrations/QLPK_10_leave_impacts.sql` |
| `QLPK_seed_leave_permissions.sql` | `permissions/QLPK_11_seed_leave_permissions.sql` |
| `QLPK_inventory_catalog.sql` | `migrations/QLPK_12_inventory_catalog.sql` |
| `QLPK_seed_inventory_permissions.sql` | `permissions/QLPK_13_seed_inventory_permissions.sql` |
| `QLPK_inventory_stock.sql` | `migrations/QLPK_14_inventory_stock.sql` |
| `QLPK_seed_stock_permissions.sql` | `permissions/QLPK_15_seed_stock_permissions.sql` |
| `QLPK_seed_report_permissions.sql` | `permissions/QLPK_16_seed_report_permissions.sql` |

Không tạo thêm bản SQL trùng để giữ đường dẫn cũ. Khi VS Code đang mở một file ở vị trí cũ, mở lại từ thư mục mới bằng `Ctrl+P` và tên file.
