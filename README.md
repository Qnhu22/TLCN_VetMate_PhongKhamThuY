# VetMate — Tài liệu hệ thống và bản đồ mã nguồn

**Phiên bản website đã tích hợp — cập nhật ngày 15/12/2026.** Workspace: `D:\TLCN\TLCN_VetMate_PhongKhamThuY`.

VetMate kết nối nghiệp vụ phòng khám thú y với cửa hàng, kho và thanh toán trên cùng website. Tài liệu này hướng dẫn thành viên hiểu chức năng, lần theo luồng dữ liệu, tìm file để bảo trì và chuẩn bị môi trường chạy. Đây là mô tả phiên bản mã nguồn hiện tại, không còn là kế hoạch triển khai theo giai đoạn.

Các chức năng được mô tả theo phần đã hiện thực trong mã nguồn. Mức “đã tích hợp” không thay thế kiểm thử toàn hệ thống hoặc xác nhận giao dịch với nhà cung cấp bên ngoài. SePay, GHN, SMTP và các tác vụ nền còn phụ thuộc cấu hình môi trường. Tài liệu không chứa giá trị bí mật trong `.env`.

**Bằng chứng đã kiểm tra trong phiên làm việc ngày cập nhật:** khởi tạo ứng dụng và đọc URL map; áp dụng và đối chiếu 14 script còn lại của nhóm quyền, BOOK, BILL, ADMIN, MERGE trên database cục bộ `vetmate`; kiểm tra các bảng/cột, quyền và trigger liên quan; kiểm tra render trang liên hệ và giới thiệu. Không suy rộng các kiểm tra này thành kết quả đạt cho toàn bộ ca khám, mua hàng, thanh toán, hoàn tiền hoặc vận chuyển. Bản [readme1.md](readme1.md) giữ vai trò tài liệu lịch sử, không dùng thay cho hướng dẫn hiện tại.

## Mục lục

1. [Tổng quan và công nghệ](#s1)
2. [Cấu trúc workspace](#s2)
3. [Khởi tạo ứng dụng, Blueprint và request](#s3)
4. [Chức năng theo vai trò](#s4)
5. [Tài khoản, nhiều vai trò và RBAC](#s5)
6. [Đặt lịch, tiếp nhận và cấp cứu](#s6)
7. [Bệnh án, thuốc, vaccine và tái khám](#s7)
8. [Nhân sự, dịch vụ, lịch làm và nghỉ phép](#s8)
9. [Danh mục sản phẩm và kho](#s9)
10. [Cửa hàng, voucher, giao hàng và trả hàng](#s10)
11. [Hóa đơn, thanh toán và báo cáo](#s11)
12. [Thông báo, email và tác vụ nền](#s12)
13. [Dữ liệu, ID và các liên kết chính](#s13)
14. [Frontend và giao diện công khai](#s14)
15. [Cấu hình, khởi động và thứ tự SQL](#s15)
16. [Kiểm tra vận hành và cách lần lỗi](#s16)
17. [Danh mục file Python](#s17)
18. [Danh mục model và trường dữ liệu](#s18)
19. [Danh mục endpoint đang đăng ký](#s19)
20. [Danh mục template](#s20)
21. [Danh mục JavaScript và CSS](#s21)
22. [Danh mục SQL theo vị trí mới](#s22)
23. [Kiểm thử, công cụ và tài liệu](#s23)

<a id="s1"></a>
## 1. Tổng quan và công nghệ

Hệ thống phục vụ năm vai trò nghiệp vụ: chủ nuôi, lễ tân, bác sĩ thú y, quản lý phòng khám và quản trị viên hệ thống. Các nhóm chức năng đã được ghép vào cùng ứng dụng gồm tài khoản/RBAC, thú cưng, lịch hẹn, tiếp nhận/cấp cứu, hồ sơ khám, chỉ định, kê và cấp thuốc, tiêm phòng/tái khám, nhân sự, dịch vụ/giá, lịch làm/nghỉ phép, kho, cửa hàng, voucher, hóa đơn, thanh toán, trả hàng/hoàn tiền, báo cáo và thông báo.

VetMate là **ứng dụng Flask nguyên khối chia Blueprint**, render HTML bằng Jinja2. JavaScript hỗ trợ biểu mẫu và các yêu cầu bất đồng bộ; đây không phải frontend React hoặc SPA. Truy cập PostgreSQL kết hợp ORM với SQL tham số hóa. Đặc biệt, nhiều bảng hóa đơn/cửa hàng được xử lý bằng SQL trong service, không có một lớp ORM riêng cho mọi bảng.

| Thành phần | Vai trò |
| --- | --- |
| Flask 3.1.3, Werkzeug, Jinja2 | HTTP, Blueprint, template, tiện ích bảo mật và request/response |
| Flask-SQLAlchemy 3.1.1, SQLAlchemy 2.0.52, psycopg 3.3.5 | ORM, truy vấn tham số hóa, giao dịch và kết nối PostgreSQL |
| Flask-Login | Đăng nhập và danh tính trong request |
| Flask-Mail | Email xác minh và nhắc chăm sóc qua SMTP |
| Flask-Limiter | Giới hạn tần suất ở các endpoint được cấu hình |
| Pillow | Kiểm tra và xử lý ảnh tải lên |
| itsdangerous | Token ký cho biểu mẫu, phiên bản và một số thao tác xác nhận |
| APScheduler | Kiểm tra hạn thanh toán, nhận hàng và xử lý trả hàng của SHOP khi bật scheduler |
| ReportLab | Xuất PDF hóa đơn/chứng từ theo các module đã tích hợp |
| Thư viện chuẩn `zipfile`, `xml.etree` | Tạo một số file Excel `.xlsx` |
| SePay, GHN | Tích hợp thanh toán và vận chuyển; kết quả thực tế phụ thuộc cấu hình và phản hồi dịch vụ |

Phiên bản dependency đầy đủ nằm trong [requirements.txt](../requirements.txt). Có Alembic trong requirements không đồng nghĩa dự án đang áp dụng migration bằng Alembic; cơ sở dữ liệu hiện được cập nhật bằng các file SQL.

Thống kê tại thời điểm cập nhật: **162 file Python trong `app/`, 225 template HTML, 49 file JavaScript, 39 file CSS, 88 file SQL và 293 quy tắc URL không tính static**. Một endpoint có thể có nhiều URL; số URL không phải số use case hay số chức năng đã kiểm thử.

<a id="s2"></a>
## 2. Cấu trúc workspace

```text
TLCN_VetMate_PhongKhamThuY/
├── run.py                         # Chạy Flask ở môi trường phát triển
├── requirements.txt               # Thư viện Python
├── .env                           # Cấu hình riêng; không đưa lên Git
├── .gitignore
├── app/
│   ├── __init__.py                # create_app(), đăng ký 13 Blueprint và CLI
│   ├── extensions.py              # db, login_manager, mail, limiter
│   ├── audit.py                   # Nhật ký nghiệp vụ dùng chung
│   ├── pricing.py                 # Giá dịch vụ và snapshot
│   ├── service_catalog.py         # Điều kiện dịch vụ/năng lực bác sĩ
│   ├── leave_rules.py             # Quy tắc nghỉ và khả dụng theo lịch
│   ├── main/                      # Trang chủ, dịch vụ, bác sĩ, giới thiệu, liên hệ
│   ├── auth/ account/ admin/      # Tài khoản, phiên, vai trò, hồ sơ và hóa đơn của chủ nuôi
│   ├── pets/ booking/             # Thú cưng, lịch hẹn, yêu cầu đổi/hủy và tái khám
│   ├── receptionist/              # Tiếp nhận, cấp cứu, đơn SHOP và hóa đơn/thanh toán
│   ├── veterinarian/             # Lịch cá nhân, bệnh án và chăm sóc
│   ├── manager/                  # Nhân sự, dịch vụ, lịch, kho, voucher và báo cáo
│   ├── inventory/                # Service kho; không đăng ký Blueprint riêng
│   ├── shop/                     # Danh mục, giỏ, đơn, voucher, trả hàng, SePay/GHN
│   ├── notifications/            # Thông báo và nhắc chăm sóc
│   ├── models/                   # ORM
│   ├── templates/                # Layout, màn hình và partial
│   └── static/                   # CSS, JavaScript và hình ảnh
├── database/
│   ├── README.md                  # Mục đích SQL và thứ tự phụ thuộc chi tiết
│   ├── schema/                    # 10 SQL nền
│   ├── migrations/                # 53 SQL, tính cả shop/ và billing/
│   │   ├── shop/                  # SHOP_01 → SHOP_27
│   │   ├── billing/               # 8 file BILL
│   │   └── ...                    # BOOK, MERGE và các migration trước
│   ├── permissions/               # 16 SQL quyền
│   ├── seeds/                     # 4 SQL dữ liệu nền/bổ sung hồ sơ
│   └── testing/                   # 5 SQL mẫu và backups/ cục bộ
├── scripts/                       # Công cụ hỗ trợ; đọc trước khi chạy vì có thể ghi DB
├── tests/                         # Kiểm thử cục bộ, không mặc định được push
├── report/                        # Báo cáo, kế hoạch lịch sử và README này
├── instance/                      # Dữ liệu riêng khi chạy
└── .venv/                         # Môi trường Python cục bộ
```

`report/`, `tests/`, `penpot/`, `database/testing/`, môi trường ảo, cache, `.env` và upload được loại trừ theo `.gitignore`. File có trong máy không đồng nghĩa có trên repository của thành viên khác. Không xóa thư mục cục bộ chỉ vì Git không hiển thị nó.

<a id="s3"></a>
## 3. Khởi tạo ứng dụng, Blueprint và request

1. [run.py](../run.py) gọi `create_app()` trong [app/__init__.py](../app/__init__.py).
2. Factory nạp cấu hình, khởi tạo extension, đăng ký bộ lọc số lượng, Blueprint, kiểm tra vai trò đang làm việc và lệnh CLI.
3. [app/extensions.py](../app/extensions.py) cung cấp extension dùng chung. Không tạo một ứng dụng Flask riêng cho từng role.
4. Request đi đến route; decorator kiểm tra phiên/quyền; service kiểm tra trạng thái, phiên bản dữ liệu và phạm vi sở hữu; ORM hoặc SQL tham số hóa truy cập PostgreSQL.
5. Kết quả trả về là HTML, JSON, redirect hoặc file PDF/Excel. Các bước ghi có kiểm tra lại điều kiện và giao dịch tương ứng.

```mermaid
flowchart LR
    A[Trình duyệt] --> B[Flask và Blueprint]
    B --> C[Phiên đăng nhập và RBAC]
    C --> D[Route và kiểm tra biểu mẫu]
    D --> E[Service nghiệp vụ]
    E --> F[SQLAlchemy hoặc SQL tham số hóa]
    F --> G[PostgreSQL]
    G --> E
    E --> H[Jinja HTML hoặc JSON hoặc file]
    H --> A
```

Danh sách 13 Blueprint và URL prefix được đối chiếu ở phần endpoint. `app/inventory/` vẫn là service kho. Hai Blueprint webhook của SePay/GHN nhận phản hồi dịch vụ, không phải hai vai trò người dùng bổ sung.

Các file `phase2_routes.py` đến `phase6_routes.py` là cách chia lịch sử phát triển của module bác sĩ. Chúng hiện cùng tham gia Blueprint `veterinarian`, không phải những ứng dụng phải chạy riêng.

<a id="s4"></a>
## 4. Chức năng theo vai trò

| Vai trò | Nhóm màn hình/nghiệp vụ | Module chính |
| --- | --- | --- |
| Khách chưa đăng nhập | Trang chủ, giới thiệu, liên hệ, dịch vụ/bác sĩ, danh mục sản phẩm công khai và voucher công khai | `main`, `shop` |
| Chủ nuôi — PET_OWNER | Hồ sơ tài khoản/thú cưng; đặt, xem và yêu cầu đổi/hủy lịch; lịch sử chăm sóc, tái khám, thông báo; giỏ, địa chỉ, đơn, voucher, trả hàng và hóa đơn của mình | `account`, `pets`, `booking`, `shop`, `notifications` |
| Lễ tân — RECEPTIONIST | Khách hàng/thú cưng, lịch hẹn, check-in/hàng đợi; tiếp nhận và bàn giao cấp cứu; xử lý đơn SHOP; hóa đơn khám/POS/online, thu tiền, trả hàng/hoàn tiền và đối soát | `receptionist` |
| Bác sĩ — VETERINARIAN | Tổng quan, lịch làm/lịch khám, chờ khám, ca đang mở/lịch sử, bệnh án, chỉ định/kết quả, đơn thuốc, tiêm phòng, đề nghị tái khám, nghỉ phép và thông báo | `veterinarian` |
| Quản lý — CLINIC_MANAGER | Nhân sự/chuyên môn, dịch vụ/giá, phân công, nghỉ phép/điều phối, sản phẩm/thuốc/nhà cung cấp, kho/cấp phát, voucher, xem đơn SHOP và báo cáo | `manager` |
| Quản trị — SYSTEM_ADMIN | Tài khoản, trạng thái, role/permission và thiết lập truy cập | `admin` |

Đây là phạm vi đã có route/service trong phiên bản tích hợp, không phải bảng chứng nhận mọi nhánh ngoại lệ đã được kiểm thử. Mỗi thao tác vẫn phụ thuộc quyền, trạng thái và dữ liệu cần thiết; nhìn thấy menu không thay thế quyền thực hiện.

<a id="s5"></a>
## 5. Tài khoản, nhiều vai trò và RBAC

- [app/auth/routes.py](../app/auth/routes.py): đăng nhập, đăng ký chủ nuôi, OTP xác minh/đặt lại mật khẩu, kích hoạt khách hàng, đăng xuất và chọn vai trò làm việc.
- [app/models/user.py](../app/models/user.py): `assigned_role_codes()`, `working_role()`, `_effective_roles()`, `has_role()` và `has_permission()`.
- [app/auth/decorators.py](../app/auth/decorators.py): các decorator kiểm soát role/permission.
- [app/admin/staff_identity.py](../app/admin/staff_identity.py): phối hợp danh tính tài khoản với hồ sơ nhân viên.

Một tài khoản có thể được gán nhiều role. Khi tài khoản hiện tại có nhiều role hoạt động, luồng đăng nhập yêu cầu chọn vai trò làm việc; phiên lưu `working_role`. Permission hiệu lực của người đang đăng nhập được xét theo role đang chọn, không tự cộng mọi quyền của toàn bộ role vào cùng một màn hình. `enforce_working_role()` trong factory kiểm tra lại trước khi vào phân hệ.

Tài khoản và hồ sơ nhân sự tách biệt: `auth.users` → `clinic.clinicStaff` → `clinic.veterinarians` khi là bác sĩ. `ClinicStaff.has_job_role()` đối chiếu role hoạt động của tài khoản để hỗ trợ nhân viên có nhiều role; không chỉ dựa vào một giá trị `staffType`. Bác sĩ vẫn cần hồ sơ bác sĩ ACTIVE, quản lý/lễ tân cần hồ sơ nhân viên hoạt động theo policy của phân hệ.

`User` lưu `passwordHash`; `VerificationToken` lưu `tokenHash`, thời hạn và `failedAttempts`. Không ghi mật khẩu hoặc OTP thật vào README, SQL mẫu công khai hay log. `customerActivationLinks` phục vụ kích hoạt khách hàng theo luồng riêng; không đồng nhất với OTP đăng ký và không tự coi bảng này là dư thừa.

Cookie phiên được cấu hình HttpOnly, SameSite=Lax; Secure cần đặt phù hợp với HTTPS khi triển khai. CSRF được kiểm tra theo module tại các thao tác ghi. Các endpoint callback dịch vụ cần cơ chế xác thực webhook của chính dịch vụ; chúng không dùng phiên người dùng như biểu mẫu website.

<a id="s6"></a>
## 6. Đặt lịch, tiếp nhận và cấp cứu

### Khám thông thường

```text
Chủ nuôi chọn thú cưng/dịch vụ/ngày giờ
    → PENDING
Lễ tân kiểm tra và xác nhận
    → CONFIRMED
Khách đến, lễ tân tiếp nhận
    → CHECKED_IN + hàng đợi
Bác sĩ bắt đầu
    → IN_PROGRESS + MedicalVisit DRAFT
Bác sĩ hoàn tất
    → MedicalVisit COMPLETED + Appointment COMPLETED + QueueEntry DONE
```

[app/booking/services.py](../app/booking/services.py), [scheduling.py](../app/booking/scheduling.py) và [app/service_catalog.py](../app/service_catalog.py) phối hợp kiểm tra dịch vụ, thời lượng, giá, bác sĩ mong muốn/phân công, năng lực, lịch và nghỉ. Lựa chọn bác sĩ mong muốn không tự bảo đảm đã được phòng khám phân công bác sĩ đó.

Lịch PENDING có thao tác thay đổi/hủy theo điều kiện; lịch CONFIRMED dùng yêu cầu đổi/hủy và đề xuất xử lý qua `appointmentRequests`. Các quy tắc thời hạn, giữ chỗ và kết quả chấp thuận được xử lý trong [appointment_request_service.py](../app/booking/appointment_request_service.py) cùng các route chủ nuôi/lễ tân. Không tự thay lịch hiệu lực chỉ vì có yêu cầu chưa được duyệt.

[app/booking/reception_service.py](../app/booking/reception_service.py) xử lý lựa chọn tiếp nhận/check-in; `BOOK01_intake_mode.sql` bổ sung `intakeMode`. Lễ tân là người ghi nhận khách đã đến. Lịch khám là danh sách Appointment, chờ khám là QueueEntry, còn ca khám là MedicalVisit; ba đối tượng có liên kết nhưng khác nhiệm vụ.

### Cấp cứu trong giờ hoạt động

[app/receptionist/emergency.py](../app/receptionist/emergency.py) ghi nhận lượt cấp cứu mà không yêu cầu chủ nuôi đặt trước hoặc nhập OTP. Chọn hồ sơ có sẵn sẽ tự điền nhận diện/liên hệ; nếu chưa xác định có thể dùng hồ sơ tạm trên `medical.pets`.

Lượt cấp cứu có loại EMERGENCY, nguồn RECEPTION, ưu tiên URGENT và CHECKED_IN. Có thể lưu khi chưa có bác sĩ, hiển thị chờ phân công và thông báo điều phối. Bác sĩ trực chính đang bận không tự bị ngắt ca; việc chọn người nhận phải kiểm tra năng lực, lịch, nghỉ và ca đang mở qua [app/veterinarian/emergency.py](../app/veterinarian/emergency.py).

Giao diện tách cấp cứu khỏi khám thường, hiển thị tên người nhận và lượt tồn ngày trước. Nhãn “chờ phân công”, “đã phân công — chờ bác sĩ” là nhãn bàn giao suy ra từ trạng thái hiện có. Cảnh báo chờ phân công được ẩn khi sự kiện đã giải quyết; không xóa bản ghi chỉ để giảm số trên chuông.

Hồ sơ tạm có ba cách xử lý riêng: bổ sung nhưng giữ tạm; hoàn thiện với chủ nuôi; liên kết sang hồ sơ thú cưng thật đã đối chiếu. `merge_pet()` không tự gộp theo tên/điện thoại và chặn trường hợp còn ca nháp/đang khám cùng các điều kiện liên quan. Lượt ngày trước không tự chuyển ngày hay tự kết thúc; cần xử lý theo tình trạng khách và ca thực tế.

<a id="s7"></a>
## 7. Bệnh án, thuốc, vaccine và tái khám

| Nghiệp vụ | File để bắt đầu đọc | Điểm liên kết |
| --- | --- | --- |
| Nhận ca và danh sách ca | [visits.py](../app/veterinarian/visits.py), [phase3_routes.py](../app/veterinarian/phase3_routes.py) | Appointment, QueueEntry, MedicalVisit |
| Ghi và hoàn tất bệnh án | [medical_records.py](../app/veterinarian/medical_records.py) | Quyền bác sĩ chính, revision và giao dịch kết thúc |
| Chỉ định/kết quả | [diagnostics.py](../app/veterinarian/diagnostics.py), [diagnostic_files.py](../app/veterinarian/diagnostic_files.py) | Ca, người thực hiện và tệp có kiểm soát truy cập |
| Kê đơn/tra cứu thuốc | [prescriptions.py](../app/veterinarian/prescriptions.py), [medicine_catalog.py](../app/veterinarian/medicine_catalog.py), [phase5_routes.py](../app/veterinarian/phase5_routes.py) | Sản phẩm có hồ sơ thuốc và chi tiết đơn |
| Tiêm phòng/tái khám | [preventive_care.py](../app/veterinarian/preventive_care.py), [phase6_routes.py](../app/veterinarian/phase6_routes.py) | Vaccine, lần tiêm, lô và FollowUp |
| Khép vòng tái khám | [app/booking/follow_ups.py](../app/booking/follow_ups.py) | Đề nghị từ ca nguồn → lịch liên kết → lần khám tiếp theo |

`VisitVeterinarian` lưu PRIMARY, ASSISTING, CONSULTING và PROCEDURE. Quyền tham gia và quyền thao tác được xét riêng. Bác sĩ có ngữ cảnh ca được phép truy cập có thể xem các lần khám trước đã hoàn tất của cùng thú cưng, kể cả do bác sĩ khác thực hiện; quyền xem lịch sử không cho phép sửa bệnh án cũ.

MedicalVisit DRAFT là hồ sơ chưa hoàn tất. Ca không tự hoàn tất vì qua ngày; nhóm ca chưa hoàn tất và thông báo giúp bác sĩ theo dõi tồn từ trước. `save_record()` kiểm tra dữ liệu bắt buộc/công việc liên quan và cập nhật ca–lịch–hàng đợi khi hoàn tất.

Kê đơn không đồng nghĩa xuất kho. Bác sĩ ghi nội dung điều trị; người có quyền kho cấp theo dòng đơn và lô. Hóa đơn khám lấy lượng thuốc đã cấp và kiểm tra chênh lệch với lượng kê, không xem toàn bộ thuốc kê là đã giao.

### Vaccine có liên kết kho ở phiên bản tích hợp

`MERGE04B_vaccination_stock.sql` bổ sung `Vaccine.stockProductID` và `VaccinationRecord.stockBatchID`, `stockQuantity`, `stockUnitPrice`, `stockName`. `vaccination_batches()` chọn lô khả dụng; `save_vaccination()` kiểm tra quyền, phiên bản ca và điều kiện kho. Giao dịch VACCINATION có liên kết lần tiêm và ràng buộc chống ghi trùng. Chi tiết hóa đơn lấy tên, lượng và giá đã lưu theo lần tiêm, không lấy lại giá hiện tại để thay lịch sử.

Vaccine vẫn có `recommendedIntervalDays`; lần tiêm có `vaccinationDate`, `dose` và `nextDueDate`. AUTO tính ngày tiếp theo theo khoảng cách ngày khi được cấu hình; MANUAL cho chọn ngày; NONE không đặt nhắc. `dose` là liều dùng, không phải số thứ tự mũi. Mã nguồn hiện chưa biểu diễn đầy đủ một phác đồ nhiều giai đoạn với tổng số mũi cho mọi vaccine.

### Tái khám

Bác sĩ lập FollowUp gắn ca nguồn. Khi ca nguồn hoàn tất, chủ nuôi nhận đề nghị và đặt lịch theo ngữ cảnh đó; Appointment được liên kết bằng `appointmentID`. Không tự tạo lịch đã xác nhận chỉ từ ngày bác sĩ đề nghị. `visit_completed()` chuyển đề nghị sang COMPLETED khi ca tái khám liên kết được hoàn tất và đáp ứng kiểm tra. Nhắc hẹn phân biệt chưa đặt, đang chờ xác nhận, đã xác nhận và quá ngày.

<a id="s8"></a>
## 8. Nhân sự, dịch vụ, lịch làm và nghỉ phép

[app/manager/staff_routes.py](../app/manager/staff_routes.py) và [staff_service.py](../app/manager/staff_service.py) quản lý hồ sơ nhân sự; khi chọn loại bác sĩ sẽ hiện thông tin chuyên môn. Admin quản lý tài khoản/role; quản lý phòng khám quản lý hồ sơ và vận hành. Hồ sơ nhân viên, role và hồ sơ bác sĩ phải khớp điều kiện truy cập.

[service_routes.py](../app/manager/service_routes.py), [service_service.py](../app/manager/service_service.py), [app/pricing.py](../app/pricing.py) quản lý nhóm dịch vụ, dịch vụ, giá có hiệu lực và dữ liệu giá tại lần thực hiện. Danh mục chuyên môn và năng lực nối dịch vụ với bác sĩ đủ điều kiện. Không đổi cấu hình để ngầm chuyển những lịch hẹn cũ đã tồn tại.

[schedule_service.py](../app/manager/schedule_service.py) phục vụ lịch ngày/tuần, buổi làm, sao chép tuần và nhóm luân phiên; có kiểm tra phiên bản và ảnh hưởng khi thay đổi. Cảnh báo bố trí phản ánh lịch/năng lực đã cấu hình, không phải lời cam kết còn giờ trống hoặc đủ số lượng nhân sự tối thiểu chưa được thiết lập.

Nghỉ thông thường gửi trước ca đầu tiên bị ảnh hưởng ít nhất 24 giờ; xét theo các ngày AVAILABLE thực tế. Chỉ nghỉ APPROVED có hiệu lực; PENDING không làm mất lịch. Đơn hết hạn được xác định theo thời điểm bắt đầu kỳ nghỉ. Quản lý không tự duyệt đơn mình và cần lý do từ chối; nghỉ đột xuất có nhánh riêng nhưng không bỏ kiểm tra khách đã check-in và ca đang thực hiện.

[leave_service.py](../app/manager/leave_service.py), [leave_coverage.py](../app/manager/leave_coverage.py), [app/leave_rules.py](../app/leave_rules.py) và [app/booking/leave_policy.py](../app/booking/leave_policy.py) phối hợp ảnh hưởng, người thay và khả dụng. Lưu phương án thay không tự chuyển hẹn hoặc giữ chỗ. Lịch gốc giữ để truy vết; hiển thị/khả năng nhận khách xét thêm khoảng nghỉ đã duyệt.

<a id="s9"></a>
## 9. Danh mục sản phẩm và kho

[app/models/inventory.py](../app/models/inventory.py), [inventory_service.py](../app/manager/inventory_service.py) và [inventory_routes.py](../app/manager/inventory_routes.py) quản lý nhóm sản phẩm, sản phẩm, hồ sơ thuốc, nhà cung cấp, giá, thuộc tính cửa hàng và ảnh. Các tên thuốc/sản phẩm không tự tạo ra tồn kho.

[app/models/stock.py](../app/models/stock.py) và [app/inventory/stock.py](../app/inventory/stock.py) lưu lô và sổ giao dịch. Tồn sổ là tổng `quantityChange`, không cộng `initialQuantity` lần nữa. Sau tích hợp SHOP, lượng khả dụng còn xét giữ chỗ/reservation, cùng trạng thái lô/sản phẩm và hạn dùng. Số tồn sổ, số khả dụng và mức tối thiểu là ba khái niệm khác nhau.

Nhập, xuất nội bộ, cấp đơn và điều chỉnh dùng luồng xem trước–xác nhận. Khóa quản lý/lô và `operationKey` hỗ trợ chống ghi trùng hoặc xuất vượt điều kiện. Cấp đơn tham chiếu `prescriptionItemID`; vaccine có nguồn VACCINATION; bán hàng/đơn SHOP có luồng phân bổ và xuất tương ứng. Hủy/hoàn hàng chỉ thay đổi tồn qua nghiệp vụ được phép, không sửa/xóa giao dịch đã ghi như sửa một dòng danh mục.

Giá trị loại giao dịch trong DB không đồng nghĩa mọi loại có nút độc lập. Đọc [stock_routes.py](../app/manager/stock_routes.py), [app/shop/fulfillment.py](../app/shop/fulfillment.py) và [app/receptionist/billing.py](../app/receptionist/billing.py) để tìm điểm phát sinh tương ứng.

<a id="s10"></a>
## 10. Cửa hàng, voucher, giao hàng và trả hàng

| Nhóm | File chính | Vai trò |
| --- | --- | --- |
| Danh mục/chi tiết/tư vấn | [catalog.py](../app/shop/catalog.py), [routes.py](../app/shop/routes.py), [consultation.py](../app/shop/consultation.py) | Lọc sản phẩm, điều kiện bán; đưa sản phẩm cần tư vấn sang liên hệ/đặt lịch |
| Giỏ và địa chỉ | [cart.py](../app/shop/cart.py), [checkout.py](../app/shop/checkout.py) | Giỏ cá nhân/khách và thông tin checkout theo luồng hiện có |
| Đơn và bàn giao | [workflow.py](../app/shop/workflow.py), [fulfillment.py](../app/shop/fulfillment.py), [pickup.py](../app/shop/pickup.py) | Trạng thái, giữ/phân bổ tồn, nhận tại quầy và hạn nhận |
| Voucher | [vouchers.py](../app/shop/vouchers.py), [voucher_rules.py](../app/shop/voucher_rules.py), [voucher_checkout.py](../app/shop/voucher_checkout.py) | Thu thập, điều kiện, mức giảm và giữ/sử dụng voucher |
| Thanh toán | [sepay.py](../app/shop/sepay.py) | QR, xác minh webhook và đối chiếu giao dịch |
| Vận chuyển | [ghn.py](../app/shop/ghn.py), [parcel.py](../app/shop/parcel.py) | GHN, thông tin kiện và sự kiện vận chuyển |
| Trả hàng | [return_requests.py](../app/shop/return_requests.py), [return_processing.py](../app/shop/return_processing.py), [returns.py](../app/shop/returns.py) | Yêu cầu, minh chứng, kiểm tra hàng/lô và xử lý |
| Đối soát, phí và hoàn tiền | [return_fee_policy.py](../app/shop/return_fee_policy.py), [refunds.py](../app/shop/refunds.py), [invoice_refunds.py](../app/shop/invoice_refunds.py) | Phân biệt nguyên nhân, bên chịu phí, khoản hoàn và liên kết hóa đơn |

Các nhãn trạng thái đơn nằm trong `workflow.LABELS`: PENDING, CONFIRMED, READY_PICKUP, READY_SHIP, SHIPPING, DELIVERY_FAILED, COMPLETED, CANCELLED. Đây không phải một chuỗi thẳng mà mọi đơn đều đi qua; nhận tại quầy, giao hàng, hủy và thất bại là các nhánh khác nhau.

Voucher tách định nghĩa (`shopVouchers`), phạm vi sản phẩm/nhóm, việc chủ nuôi lưu (`ownerVouchers`), trạng thái sử dụng/giữ (`shopOrderVouchers`) và phân bổ giảm giá. Trigger SHOP_27 cập nhật RESERVED sang USED hoặc RELEASED theo các trạng thái đơn được khai báo. Quản lý thao tác voucher trong [app/manager/voucher_routes.py](../app/manager/voucher_routes.py).

Thuốc có chính sách PRESCRIPTION_REQUIRED/CONSULTATION_REQUIRED hoặc sản phẩm không bán trực tuyến được xử lý theo điều kiện danh mục, không mặc định mua như sản phẩm DIRECT. `consultation_product()` giữ ngữ cảnh sản phẩm khi đi sang `/contact` hoặc đặt lịch.

GHN mặc định dùng địa chỉ API Sandbox trong mã nguồn. Chế độ demo/hybrid có cấu hình riêng; kết quả mô phỏng không chứng minh đã giao hàng thật. Hệ thống có kiểm tra phí, hạn nhận, trả hàng, đối soát số lượng và hoàn tiền theo từng nhánh; cần dùng các kịch bản riêng để xác nhận toàn bộ quy trình.

<a id="s11"></a>
## 11. Hóa đơn, thanh toán và báo cáo

Phiên bản hiện tại **đã có module hóa đơn/thanh toán**, không còn chỉ là schema billing chờ tích hợp. Các nhóm bảng và script nằm trong [database/migrations/billing/](../database/migrations/billing/).

- CLINIC: [app/receptionist/billing.py](../app/receptionist/billing.py) lập hóa đơn theo ca đã hoàn tất, dịch vụ đã chốt, thuốc đã cấp và vaccine có nguồn kho. Lượng kê và lượng cấp không khớp được cảnh báo/kiểm tra.
- POS: bán tại quầy, chi tiết hàng/lô, chuyển khoản và bàn giao theo các endpoint cùng module.
- ONLINE: [online_invoice.py](../app/receptionist/online_invoice.py) và [app/shop/invoice_refunds.py](../app/shop/invoice_refunds.py) phối hợp hóa đơn với đơn SHOP/hoàn tiền.
- Trả hàng và chứng từ điều chỉnh: [billing_returns.py](../app/receptionist/billing_returns.py); đối soát: [billing_reconciliations.py](../app/receptionist/billing_reconciliations.py).
- Xuất chứng từ: [billing_pdf.py](../app/receptionist/billing_pdf.py), [billing_excel.py](../app/receptionist/billing_excel.py); chủ nuôi xem hóa đơn của mình trong [app/account/invoices.py](../app/account/invoices.py).

`MERGE04A_emergency_billing.sql` cho phép hóa đơn CLINIC gắn ca cấp cứu chưa xác định chủ nuôi và mở rộng điện thoại khách. Không bắt buộc tạo tài khoản giả chỉ để lập hóa đơn cho một ca cấp cứu thuộc nhánh này.

Các trạng thái hóa đơn, thanh toán và đơn hàng được quản lý riêng. QR xuất hiện không đồng nghĩa tiền đã được xác nhận; việc hoàn tiền cần chứng từ và bước ghi nhận/đối soát theo đúng nhánh. Không suy ra tiền thu thực tế từ giá dịch vụ hiện hành hoặc số đơn tạo mới.

Quản lý xem báo cáo tại [report_routes.py](../app/manager/report_routes.py); các nguồn xử lý nằm trong [reporting.py](../app/manager/reporting.py), [billing_reporting.py](../app/manager/billing_reporting.py) và [shop_reporting.py](../app/manager/shop_reporting.py). Có báo cáo nghiệp vụ phòng khám/kho, doanh thu và các dữ liệu SHOP/billing được tích hợp. [report_excel.py](../app/manager/report_excel.py) xuất `.xlsx`; giao diện sử dụng bảng và biểu đồ thanh theo màn hình hiện có. Cần đọc đúng nguồn và trạng thái tính của từng báo cáo trước khi đối chiếu số liệu.

<a id="s12"></a>
## 12. Thông báo, email và tác vụ nền

### Thông báo trong website

[app/models/notification.py](../app/models/notification.py) ánh xạ bảng chung `notification.notifications`; [services.py](../app/notifications/services.py) phát sự kiện; [routes.py](../app/notifications/routes.py) lọc theo người nhận/quyền/vai trò và trạng thái nghiệp vụ. Các nguồn gồm lịch hẹn, chăm sóc, nghỉ phép, cấp cứu, đơn SHOP và các sự kiện được tích hợp. Thông báo không tự chuyển trạng thái nghiệp vụ chỉ vì được đánh dấu đã đọc.

### Nhắc tiêm phòng và tái khám

[app/notifications/reminders.py](../app/notifications/reminders.py) cung cấp CLI `vaccination-reminders`. Nhắc tiêm dựa trên lần tiêm của ca hoàn tất và `nextDueDate`, một sự kiện trước hạn trong khoảng 7 ngày và một sự kiện ngày đến hạn; tái khám phân biệt đề nghị chưa đặt, lịch đã xác nhận và quá ngày. Lời nhắc chưa có lịch phải nói rõ chưa xác nhận hẹn.

Chống trùng dựa trên người nhận/loại/tham chiếu, kết hợp advisory lock PostgreSQL. Thông báo được commit trước SMTP; email lỗi hiện không có hàng đợi tự gửi lại hoặc cột theo dõi delivery riêng. Bản HTML email ở [reminder_email.html](../app/templates/notifications/reminder_email.html). Lệnh này cần được gọi thủ công hoặc bởi bộ lập lịch ngoài; scheduler SHOP bên dưới không tự gọi nhắc tiêm.

### Scheduler SHOP và các lệnh CLI khác

[app/shop/scheduler.py](../app/shop/scheduler.py) có APScheduler chạy mỗi 60 giây: hết hạn thanh toán chưa trả, hết hạn nhận hàng và hạn xử lý trả hàng. Điều kiện khởi động gồm `SHOP_SCHEDULER_ENABLED=true`, chạy qua Flask CLI có lệnh `run`, và kiểm tra tiến trình reloader. Vì vậy `python run.py` có thể mở website nhưng **không khởi động scheduler SHOP này**.

| Lệnh | Mục đích và tác động |
| --- | --- |
| `flask --app run.py vaccination-reminders` | Chỉ kiểm tra nhắc chăm sóc, chưa ghi/gửi |
| `flask --app run.py vaccination-reminders --apply --send-email` | Tạo thông báo và gửi email khi cấu hình hợp lệ |
| `flask --app run.py expire-shop-payments` | Vòng lặp mỗi phút xử lý hạn SHOP, có ghi DB |
| `flask --app run.py expire-returns` | Xử lý hạn trả hàng một lần, có ghi DB |

Khi đã có scheduler chạy trong Flask CLI, không tự bật thêm nhiều worker xử lý cùng việc nếu chưa có phương án vận hành. Dừng Flask hoặc tắt máy sẽ dừng scheduler trong tiến trình đó; VS Code không phải dịch vụ gửi email hay máy chủ PostgreSQL.

<a id="s13"></a>
## 13. Dữ liệu, ID và các liên kết chính

| Schema | Nhóm dữ liệu |
| --- | --- |
| auth | Tài khoản, role, permission, liên kết quyền, token và kích hoạt |
| clinic | Nhân sự, bác sĩ, chuyên môn, dịch vụ, giá, lịch và nghỉ |
| booking | Lịch hẹn, hàng đợi, yêu cầu đổi/hủy và giữ chỗ |
| medical | Chủ nuôi, thú cưng, ca khám, chỉ định, thuốc, vaccine, tái khám |
| inventory | Danh mục, nhà cung cấp, lô, sổ kho và thuộc tính sản phẩm SHOP |
| billing | Giỏ/đơn/voucher, thanh toán, giao/nhận/trả hàng, hóa đơn, điều chỉnh và hoàn tiền |
| notification | Thông báo theo tài khoản |
| audit | Nhật ký thao tác dùng chung |

Các bảng ID khai báo identity/sequence để PostgreSQL cấp giá trị. Không giả định ID luôn liên tiếp hoặc trùng mã hiển thị. Một số liên kết dùng khóa chính ghép, ví dụ dòng đơn hàng theo orderID/productID. Đọc DDL để biết ràng buộc vật lý; chỉ nhìn model không đủ vì nhiều bảng tích hợp dùng SQL trực tiếp.

```text
User → OwnerProfile → Pet → Appointment → MedicalVisit
User → ClinicStaff → Veterinarian → VisitVeterinarian → MedicalVisit
MedicalVisit → Prescription → PrescriptionItem → InventoryTransaction
MedicalVisit → VaccinationRecord → ProductBatch → InventoryTransaction
MedicalVisit → FollowUp → Appointment của lần tái khám
Product → ProductBatch → InventoryTransaction
OwnerProfile → Cart / Order → OrderItem → Reservation / giao dịch kho
Order ↔ Voucher / thanh toán / vận chuyển / trả hàng
MedicalVisit hoặc giao dịch POS/ONLINE → Invoice → InvoiceItem / Payment
```

[AuditEvent](../app/models/audit_event.py) dùng chung cho các phân hệ đã gắn sự kiện; không tạo audit riêng cho mỗi role. Nhật ký sử dụng danh sách trường cho phép, không dùng làm bản sao đầy đủ của bệnh án hoặc dữ liệu xác thực. Không mặc định mọi GET hoặc mọi biến động đều đã được ghi audit chỉ vì bảng tồn tại.

<a id="s14"></a>
## 14. Frontend và giao diện công khai

Các layout ở `app/templates/layouts/`; màn hình theo module nằm trong các thư mục con. CSS/JS ở `app/static/css/` và `app/static/js/`. Các partial như menu bệnh án, bảng lịch, phân trang và bộ chọn được tái sử dụng. Chủ đề, sidebar và trạng thái nút được điều khiển bằng layout/CSS/JS của hệ thống.

Trang chủ có dịch vụ, bác sĩ, sản phẩm và voucher theo dữ liệu hiện hành. `/about` dùng [main/info.html](../app/templates/main/info.html). `/contact` dùng [main/contact.html](../app/templates/main/contact.html) kế thừa `info.html`, giữ khung sản phẩm qua block `contact_context` khi đi từ cửa hàng. `public_clinic_details()` trong [app/main/routes.py](../app/main/routes.py) cung cấp email `contact.vetmate@gmail.com`, địa chỉ 01 Võ Văn Ngân, mốc trường Đại học Công nghệ Kỹ thuật TP. Hồ Chí Minh, giờ tiếp nhận và Google Maps.

Không thay trang liên hệ trở lại thông tin “đang cập nhật” chỉ để thêm tư vấn sản phẩm. Nội dung chung lấy từ context processor; phần sản phẩm là ngữ cảnh bổ sung. Thay template không yêu cầu SQL.

Định dạng số lượng dùng `format_quantity()` và `quantity_input()` trong factory: phân biệt hiển thị với giá trị cho ô nhập, tránh nhầm `6.000` trong dữ liệu số thập phân thành 6000 đơn vị. Giá, lượng và đơn vị tại hóa đơn/lần tiêm có snapshot theo luồng, không tự ghi đè lịch sử bằng định dạng hiển thị.

<a id="s15"></a>
## 15. Cấu hình, khởi động và thứ tự SQL

### Chuẩn bị môi trường

Với máy mới, chuẩn bị Python và PostgreSQL, tạo môi trường ảo và cài dependency từ requirements. Máy đã có `.venv` không cần tạo lại chỉ vì kéo code mới. Các lệnh dưới đây là hướng dẫn, không phải thao tác tự chạy bởi README:

```powershell
# Chỉ thực hiện khi cần tạo môi trường mới
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r requirements.txt

# Chạy development server qua Flask CLI để dùng cơ chế scheduler SHOP hiện có
.venv\Scripts\python.exe -m flask --app run.py run --debug
```

Địa chỉ cục bộ mặc định: `http://127.0.0.1:5000`. Debug server phục vụ phát triển; khi triển khai công khai cần cấu hình máy chủ, HTTPS, khóa bí mật và dịch vụ nền phù hợp.

### Biến môi trường

| Nhóm | Tên biến quan trọng |
| --- | --- |
| Ứng dụng/DB | DATABASE_URL, SECRET_KEY, SESSION_COOKIE_SECURE, SERVICE_PRICING_ENABLED |
| SMTP | MAIL_SERVER, MAIL_PORT, MAIL_USE_TLS, MAIL_USERNAME, MAIL_PASSWORD, MAIL_DEFAULT_SENDER |
| SHOP scheduler | SHOP_SCHEDULER_ENABLED |
| SePay | SEPAY_BANK_CODE, SEPAY_BANK_ACCOUNT, SEPAY_ACCOUNT_NAME, SEPAY_WEBHOOK_API_KEY, SEPAY_API_TOKEN |
| GHN | GHN_API_BASE, GHN_TOKEN, GHN_SHOP_ID, GHN_FROM_DISTRICT_ID, GHN_FROM_WARD_CODE, GHN_WEBHOOK_TOKEN |
| GHN mô phỏng/hybrid | GHN_DEMO_ENABLED, GHN_HYBRID_ENABLED và các địa giới nguồn được module yêu cầu |
| Chứng từ/QR | VETMATE_CLINIC_ADDRESS, VETMATE_CLINIC_PHONE, VIETQR_CLIENT_ID, VIETQR_API_KEY |

Chỉ ghi tên biến và mục đích vào tài liệu. Cấu hình giá trị thật tại máy triển khai; không commit `.env`. URL webhook, khóa xác minh và endpoint công khai phải khớp dịch vụ đang tích hợp. Hiển thị QR hoặc dữ liệu demo không đủ để xác nhận tiền/vận đơn thực.

### Cơ sở dữ liệu

Hướng dẫn đầy đủ, 88 SQL và thứ tự phụ thuộc ở [database/README.md](../database/README.md). Tóm tắt nhóm: nền auth/medical/booking/clinic → ca khám/chăm sóc/thuốc/kho và phần quản lý → SHOP_01–27 → QLPK_SHOP04 → BOOK01 → BILL theo thứ tự (gồm `_v2`) → ADMIN01 → ADMIN07 → MERGE04A → MERGE04B.

Trình tự này dùng khi đối chiếu/dựng môi trường, **không phải lệnh chạy lại toàn bộ trên DB đã sử dụng**. Không bỏ qua BILL02 gốc chỉ vì có BILL02_v2; hai file BILL04 có mục đích khác nhau. Dữ liệu voucher mẫu nằm ở `database/testing/SHOP_26_vouchers_seed.sql`, không phải migration bắt buộc.

Lần làm việc ngày 15/12/2026 đã áp dụng 14 file còn lại vào DB cục bộ và kiểm tra các đối tượng liên quan. Bản sao lưu và nhật ký ở `database/testing/backups/` chỉ phục vụ máy hiện tại; chúng không chứng minh DB của mọi thành viên đã cùng phiên bản. Việc chuyển 40 file sang thư mục mới giữ nguyên checksum SQL và không yêu cầu chạy lại.

<a id="s16"></a>
## 16. Kiểm tra vận hành và cách lần lỗi

Sau khi kéo/gộp code, kiểm tra từng lớp thay vì coi merge không conflict là hệ thống đã chạy đúng:

1. Cài đặt thư viện còn thiếu theo requirements trên môi trường của máy; không tự đổi phiên bản toàn bộ khi chưa cần.
2. Đối chiếu DB đang kết nối, các migration mới và role/profile. Không chạy lại DDL hàng loạt.
3. Kiểm tra trang chủ, liên hệ/giới thiệu, đăng ký/đăng nhập và chuyển vai trò.
4. Chạy luồng hẹn → xác nhận → check-in → khám → thuốc/chỉ định/vaccine → hoàn tất → hóa đơn.
5. Thử cấp cứu có hồ sơ thật/tạm, có/chưa có bác sĩ, ca tồn và hoàn thiện/liên kết hồ sơ.
6. Thử kho, giữ tồn SHOP, cấp đơn và xuất vaccine; đối chiếu lượng/giá và chống gửi lặp.
7. Thử đơn nhận tại quầy/giao hàng, voucher, thanh toán, hủy, trả hàng, điều chỉnh và hoàn tiền.
8. Kiểm tra thông báo/email, scheduler, báo cáo và file xuất. Với dịch vụ ngoài phải phân biệt demo/Sandbox và kết quả thật.

| Hiện tượng | Điểm cần kiểm tra |
| --- | --- |
| UndefinedTable, ví dụ shopVouchers | Có đang kết nối đúng DB và đã áp dụng migration tạo bảng chưa; Git không tự cập nhật PostgreSQL |
| UndefinedColumn | Model/query mới hơn cấu trúc DB; xác định cột và file SQL trước khi bổ sung |
| SQL state 25P02 | Giao dịch đã lỗi từ câu trước; lưu ERROR đầu tiên, ROLLBACK đúng session và xử lý lỗi gốc |
| 403 ở bác sĩ/quản lý/lễ tân | Tài khoản ACTIVE, role đang làm việc, permission và hồ sơ nhân sự/bác sĩ |
| 409 hoặc lỗi biểu mẫu cũ | Trạng thái, revision, giữ chỗ/tồn hoặc lịch đã thay đổi; tải lại và đối chiếu |
| Thiếu dữ liệu thuốc/vaccine | Phân biệt danh mục, hồ sơ thuốc, stockProductID, lô còn hạn, giữ tồn và quyền |
| Trang chủ hỏng khi chưa đăng nhập | Trang chủ vẫn đọc SHOP/voucher; các bảng tích hợp vẫn phải có |
| Không thấy sản phẩm trong trang liên hệ | Chỉ hiện ngữ cảnh sản phẩm đủ điều kiện tư vấn; ID lỗi hiển thị thông báo phù hợp |
| Không chạy deadline SHOP | Xem lệnh khởi động Flask CLI, biến SHOP_SCHEDULER_ENABLED và tiến trình đang chạy |
| Không có email nhắc hoặc email lỗi không gửi lại | Phân biệt lệnh nhắc chăm sóc với scheduler SHOP; xem ngày đủ điều kiện, chống trùng, SMTP và giới hạn retry hiện tại |

Phạm vi kiểm tra đã có trong phiên cập nhật không bao gồm chạy lại toàn bộ suite kiểm thử, toàn bộ URL hay giao dịch thật của SePay/GHN. Các kế hoạch/review cũ trong `report/` là lịch sử, có thể dùng tên file SQL trước khi sắp xếp. Ưu tiên đường dẫn hiện tại và danh mục bên dưới khi bảo trì.

<a id="s17"></a>
## 17. Danh mục file Python

Danh mục lấy từ các file `.py` hiện có trong `app/`. Hàm/lớp dưới đây là điểm tra cứu tên trong source, không có nghĩa mỗi hàm là một chức năng giao diện độc lập. Các file `__init__.py` thường đăng ký Blueprint/import các route; model import tương thích không tạo bảng mới.

### Dùng chung

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/__init__.py](../app/__init__.py) | Application factory, cấu hình, 13 Blueprint, vai trò làm việc và CLI. | `_quantity_text()`, `format_quantity()`, `quantity_input()`, `create_app()` |
| [app/audit.py](../app/audit.py) | Ghi nhật ký nghiệp vụ dùng chung theo danh sách trường cho phép. | `_snapshot()`, `record_event()`, `record_auth_event()` |
| [app/extensions.py](../app/extensions.py) | Các extension dùng chung: SQLAlchemy, LoginManager, Mail và Limiter. | Import/khai báo module; xem nội dung file. |
| [app/leave_rules.py](../app/leave_rules.py) | Quy tắc nghỉ 24 giờ, trạng thái hiệu lực và lịch khả dụng. | `now()`, `aware()`, `require_schema()`, `deadline()`, `effective_status()`, `status_expression()`, `days()`, `ranges()`, `overlaps_leave()`, `build_days()`, `validate_snapshots()`, `ensure_no_overlap()`, `add_days()`, `lock_dates()`, `guard_schedule_change()`, `approved_leave_windows()`, `leave_overlaps_windows()`, `schedule_display_status()` |
| [app/pricing.py](../app/pricing.py) | Xác định giá dịch vụ có hiệu lực và lưu giá theo nghiệp vụ. | `enabled()`, `now()`, `aware()`, `require_prices()`, `money()`, `price_at()`, `quoted_price()`, `capture()` |
| [app/service_catalog.py](../app/service_catalog.py) | Danh mục dịch vụ và điều kiện năng lực bác sĩ dùng chung. | `eligible_doctor_ids()`, `can_perform()`, `duration_minutes()`, `service_option()`, `bookable_services()`, `doctor_options()` |

### account

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/account/__init__.py](../app/account/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/account/invoices.py](../app/account/invoices.py) | Read-only, owner-scoped issued invoices. | `owner_id()`, `rows()`, `linked_invoice()`, `invoices()`, `invoice_data()`, `invoice_detail()`, `invoice_adjustment_pdf()`, `invoice_pdf()`, `private_invoice_pages()` |
| [app/account/routes.py](../app/account/routes.py) | Endpoint và điều phối request của account. | `get_owner_profile()`, `profile()`, `update_profile()`, `change_password()` |

### admin

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/admin/__init__.py](../app/admin/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/admin/routes.py](../app/admin/routes.py) | Endpoint và điều phối request của admin. | `delete_old_uploaded_avatar()`, `allowed_avatar_file()`, `validate_avatar_image()`, `process_avatar_image()`, `get_admin_sidebar_stats()`, `get_safe_per_page()`, `dashboard()`, `users()`, `access_overview()`, `roles()`, `role_detail()`, `permissions()`, `permission_detail()`, `create_user()`, `user_detail()`, `update_user_roles()`, `update_user_status()`, `update_user_password()`, `update_user_avatar()`, `audit_page()`, `user_activity()`, `system_audit()` |
| [app/admin/staff_identity.py](../app/admin/staff_identity.py) | Đồng bộ hồ sơ nhân viên/bác sĩ với tài khoản và role. | `create_staff_identity()`, `sync_staff_identity()` |

### auth

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/auth/__init__.py](../app/auth/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/auth/activation_service.py](../app/auth/activation_service.py) | Quy tắc và giao dịch nghiệp vụ: activation service. | `utc_now()`, `aware_utc()`, `hash_activation_token()`, `create_activation_link()`, `find_activation_link()`, `consume_activation_link()` |
| [app/auth/csrf.py](../app/auth/csrf.py) | Tạo/xác minh CSRF cho biểu mẫu của module. | `get_activation_csrf_token()`, `validate_activation_csrf()` |
| [app/auth/decorators.py](../app/auth/decorators.py) | Xác thực, role làm việc và kiểm soát truy cập. Nhóm decorators. | `role_required()`, `permission_required()`, `permission_if_authenticated()` |
| [app/auth/email_service.py](../app/auth/email_service.py) | Quy tắc và giao dịch nghiệp vụ: email service. | `send_verification_otp()`, `send_password_reset_otp()`, `send_customer_activation_otp()`, `send_customer_already_active_email()` |
| [app/auth/otp_service.py](../app/auth/otp_service.py) | Quy tắc và giao dịch nghiệp vụ: otp service. | `generate_otp()`, `create_otp_token()`, `get_active_token()`, `verify_otp()`, `mark_token_used()`, `verify_customer_activation_otp()`, `can_resend_customer_activation()` |
| [app/auth/routes.py](../app/auth/routes.py) | Endpoint và điều phối request của auth. | `get_default_route()`, `choose_working_role()`, `get_login_route()`, `get_password_reset_user()`, `clear_password_reset_session()`, `is_valid_email()`, `login()`, `forgot_password()`, `register()`, `verify_email()`, `resend_verification()`, `register_success()`, `verify_reset_otp()`, `resend_reset_otp()`, `reset_password()`, `reset_password_success()`, `logout()`, `customer_activation()`, `resend_customer_activation()`, `customer_activation_expired()`, `request_new_activation_link()` |

### booking

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/booking/__init__.py](../app/booking/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/booking/appointment_policy.py](../app/booking/appointment_policy.py) | Điều kiện truy cập hoặc quy tắc nghiệp vụ của module. | `local_now()`, `normalize_now()`, `appointment_start_at()`, `appointment_end_at()`, `has_appointment_started()`, `has_appointment_ended()`, `get_appointment_group()`, `get_attention_label()`, `get_attention_reason()`, `can_owner_edit()`, `can_owner_cancel()`, `is_valid_online_start()`, `can_receptionist_confirm()`, `can_receptionist_mark_no_show()`, `get_appointment_policy()` |
| [app/booking/appointment_request_policy.py](../app/booking/appointment_request_policy.py) | Điều kiện truy cập hoặc quy tắc nghiệp vụ của module. | `RequestTiming`, `local()`, `current_work_session()`, `next_work_session()`, `calculate_request_timing()`, `response_deadline()`, `can_request_cancel()`, `is_effectively_pending()`, `is_active_hold()` |
| [app/booking/appointment_request_service.py](../app/booking/appointment_request_service.py) | Quy tắc và giao dịch nghiệp vụ: appointment request service. | `RequestError`, `database_now()`, `clean_note()`, `pending_request()`, `has_pending_change_request()`, `lock_appointment()`, `owner_user_id()`, `require_actor()`, `notify()`, `notify_reception()`, `close_request()`, `expire_pending_request()`, `ensure_no_pending_request()`, `enforce_owner_reschedule_limit()`, `create_cancel_request()`, `resolve_cancel_request()`, `proposal_eligible()`, `proposal_options()`, `create_change_proposal()`, `proposal_display()`, `resolve_change_proposal()`, `reschedule_eligible()`, `reschedule_options()`, `create_reschedule_request()`, `locked_reschedule()`, `resolve_reschedule()`, `withdraw_change_request()`, `expire_for_appointment()` |
| [app/booking/follow_ups.py](../app/booking/follow_ups.py) | Đề nghị được công bố, đặt/liên kết lịch và hoàn tất vòng tái khám. | `ready()`, `published_query()`, `booking_context()`, `linked_recommendation()`, `validate_linked_edit()`, `can_book()`, `attach()`, `lock_completion_followups()`, `visit_completed()`, `display_status()`, `pet_recommendations()`, `status_filter()` |
| [app/booking/leave_policy.py](../app/booking/leave_policy.py) | Điều kiện truy cập hoặc quy tắc nghiệp vụ của module. | `aware()`, `appointment_span()`, `overlaps()`, `staff_on_leave()`, `appointment_leave_issue()`, `worker_leave_issue()` |
| [app/booking/reception_service.py](../app/booking/reception_service.py) | Điều kiện và lựa chọn check-in/tiếp nhận theo lịch. | `reception_options()`, `check_in()` |
| [app/booking/request_display.py](../app/booking/request_display.py) | Lịch hẹn, khả dụng, tiếp nhận, yêu cầu thay đổi và tái khám. Nhóm request display. | `pending_cancel_expression()`, `pending_proposal_expression()`, `pending_reschedule_expression()`, `display_policy()`, `request_history()` |
| [app/booking/routes.py](../app/booking/routes.py) | Endpoint và điều phối request của booking. | `follow_up_can_book()`, `follow_up_display_status()`, `_owned_appointment()`, `my_appointments()`, `_require_pet_owner()`, `_format_booking_datetime()`, `_booking_csrf_token()`, `_valid_booking_csrf()`, `_online_bookable_services()`, `_parse_booking_id()`, `_online_booking_date_valid()`, `_booking_json()`, `_duplicate_booking_message()`, `appointment_availability()`, `create_appointment()`, `edit_appointment()`, `_appointment_form()`, `appointment_detail()`, `cancel_appointment()`, `_save_inline_edit()`, `submit_cancel_request()`, `withdraw_cancel_request()`, `_owner_cancel_request_action()`, `respond_change_proposal()`, `owner_reschedule_options()`, `submit_reschedule_request()`, `withdraw_reschedule()`, `price_quote()` |
| [app/booking/scheduling.py](../app/booking/scheduling.py) | Shared scheduling queries for receptionist and future owner booking. | `available_doctors()`, `available_slots()`, `available_veterinarians()`, `available_service_slots()`, `lock_booking_day()`, `lock_booking_days()`, `find_duplicate_service_appointment()` |
| [app/booking/services.py](../app/booking/services.py) | Quy tắc và giao dịch nghiệp vụ: services. | `online_choices()`, `create_online()` |

### inventory

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/inventory/__init__.py](../app/inventory/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/inventory/stock.py](../app/inventory/stock.py) | Kho dùng chung: lượng tồn, giữ chỗ, xem trước và xác nhận. Nhóm stock. | `now()`, `today()`, `packed()`, `digest()`, `ready()`, `require_schema()`, `prescription_mutation_allowed()`, `product_used()`, `balance_query()`, `balances()`, `reserved_quantities()`, `positive_quantity()`, `active_product()`, `lock_products()`, `lock_batches()`, `lock_rx()`, `dispensed()`, `normalize()`, `plan()`, `signer()`, `preview()`, `adjustment_revision()`, `insert_transactions()`, `confirm()` |

### main

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/main/__init__.py](../app/main/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/main/routes.py](../app/main/routes.py) | Endpoint và điều phối request của main. | `public_clinic_details()`, `home()`, `catalog()`, `doctor_catalog()`, `services()`, `doctors()`, `about()`, `contact()` |

### manager

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/manager/__init__.py](../app/manager/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/manager/audit.py](../app/manager/audit.py) | Manager adapter; all roles write into the same shared audit stream. | `append_event()` |
| [app/manager/billing_reporting.py](../app/manager/billing_reporting.py) | Nguồn báo cáo doanh thu và đối soát billing. | `revenue()`, `reconciliation()` |
| [app/manager/csrf.py](../app/manager/csrf.py) | Tạo/xác minh CSRF cho biểu mẫu của module. | `csrf_token()`, `validate_csrf()` |
| [app/manager/inventory_routes.py](../app/manager/inventory_routes.py) | Endpoint và điều phối request của manager. | `inventory_required()`, `failure()`, `inventory_categories()`, `inventory_products()`, `product_stock()`, `inventory_product_detail()`, `inventory_product_prices()`, `inventory_product_edit()`, `inventory_category_edit()`, `inventory_suppliers()`, `inventory_supplier_detail()`, `inventory_supplier_edit()`, `inventory_vaccine_links()` |
| [app/manager/inventory_service.py](../app/manager/inventory_service.py) | Quy tắc và giao dịch nghiệp vụ: inventory service. | `require_schema()`, `get()`, `profile()`, `revision()`, `verify()`, `text()`, `code()`, `status()`, `flag()`, `duplicate()`, `stock_decimal()`, `has_prescriptions()`, `ensure_identity_mutable()`, `save_category()`, `shop_context()`, `shop_values()`, `save_product()`, `save_supplier()` |
| [app/manager/leave_coverage.py](../app/manager/leave_coverage.py) | A coverage plan is checked before approval; it does not reserve/move bookings. | `candidate_ok()`, `requirements()`, `validate_and_save()` |
| [app/manager/leave_routes.py](../app/manager/leave_routes.py) | Endpoint và điều phối request của manager. | `leave_required()`, `failure()`, `filter_range()`, `leaves()`, `leave_detail()`, `emergency_leave_create()`, `leave_review()`, `leave_impacts()`, `impact_update()`, `manager_appointments()`, `manager_appointment_detail()` |
| [app/manager/leave_service.py](../app/manager/leave_service.py) | Quy tắc và giao dịch nghiệp vụ: leave service. | `now()`, `require_schema()`, `token()`, `verify()`, `get_leave()`, `vet_for_leave()`, `appointment_affected()`, `schedule_affected()`, `affected()`, `record_impact()`, `review_leave()`, `emergency_leave()`, `impact_is_active()`, `settle_impact()`, `update_impact()`, `refresh_appointment_impacts()`, `appointment_snapshot()`, `coordinate()` |
| [app/manager/policies.py](../app/manager/policies.py) | Điều kiện truy cập hoặc quy tắc nghiệp vụ của module. | `manager_required()` |
| [app/manager/product_images.py](../app/manager/product_images.py) | Nghiệp vụ quản lý phòng khám và báo cáo. Nhóm product images. | `prepare_image()` |
| [app/manager/queries.py](../app/manager/queries.py) | Truy vấn và kiểm tra cấu trúc dữ liệu của module. | `table_ready()`, `dashboard_summary()`, `audit_ready()` |
| [app/manager/report_excel.py](../app/manager/report_excel.py) | Xuất dữ liệu Excel theo nghiệp vụ tương ứng. | `column()`, `text_cell()`, `cell()`, `_compute_col_widths()`, `export()` |
| [app/manager/report_routes.py](../app/manager/report_routes.py) | Endpoint và điều phối request của manager. | `parsed()`, `read()`, `filter_text()`, `reports()`, `report_detail()`, `report_export()`, `report_value()` |
| [app/manager/reporting.py](../app/manager/reporting.py) | UC57–61 read-only queries over existing tables. No schema creation or writes. | `SourceUnavailable`, `today()`, `filters()`, `require()`, `bucket()`, `rows()`, `result()`, `appointments()`, `service_events()`, `services()`, `visits()`, `clinic_revenue()`, `revenue()`, `stock()`, `run()`, `choices()` |
| [app/manager/routes.py](../app/manager/routes.py) | Endpoint và điều phối request của manager. | `template_context()`, `dashboard()`, `logout()`, `manager_error()` |
| [app/manager/schedule_routes.py](../app/manager/schedule_routes.py) | Endpoint và điều phối request của manager. | `schedule_required()`, `failure()`, `schedules()`, `schedule_edit()`, `schedule_copy()`, `schedule_apply()`, `schedule_teams()`, `schedule_team_edit()`, `schedule_team_rule()`, `schedule_team_preview()` |
| [app/manager/schedule_service.py](../app/manager/schedule_service.py) | Quy tắc và giao dịch nghiệp vụ: schedule service. | `require_schema()`, `parse_day()`, `positive_id()`, `doctor_choices()`, `active_doctor()`, `times()`, `snapshot()`, `digest()`, `serializer()`, `revision()`, `verify_revision()`, `get_schedule()`, `lock_appointments()`, `leave_overlaps()`, `schedule_data()`, `structural_change()`, `validate_schedule()`, `write_schedule()`, `save_schedule()`, `team_revision()`, `verify_team()`, `team_token()`, `get_team()`, `save_team()`, `change_rule()`, `pack()`, `unpack()`, `make_preview()`, `apply_preview()`, `coverage()` |
| [app/manager/service_routes.py](../app/manager/service_routes.py) | Endpoint và điều phối request của manager. | `catalog_required()`, `failure()`, `services()`, `render_service_list()`, `service_categories()`, `render_category_list()`, `category_edit()`, `service_edit()`, `service_detail()`, `service_doctors()`, `prices()`, `service_prices()`, `price_write()` |
| [app/manager/service_service.py](../app/manager/service_service.py) | Quy tắc và giao dịch nghiệp vụ: service service. | `require_schema()`, `event()`, `get_service()`, `revision()`, `check_revision()`, `service_impact()`, `reject_impact()`, `lock_days()`, `reason_from()`, `save_category()`, `selected_ids()`, `save_service()`, `save_capability()`, `price_change()` |
| [app/manager/shop_order_routes.py](../app/manager/shop_order_routes.py) | Quản lý xem đơn cửa hàng và xuất dữ liệu. | `read()`, `money()`, `stamp()`, `amounts()`, `filters()`, `shop_order_list()`, `shop_order_detail()`, `shop_order_export()` |
| [app/manager/shop_reporting.py](../app/manager/shop_reporting.py) | Nguồn báo cáo cửa hàng. | `run()` |
| [app/manager/staff_routes.py](../app/manager/staff_routes.py) | Endpoint và điều phối request của manager. | `staff_required()`, `pagination()`, `failure()`, `profile_destination()`, `staff_list()`, `veterinarians()`, `render_roster()`, `render_profile_form()`, `staff_create()`, `staff_edit()`, `staff_detail()`, `staff_status()`, `veterinarian_status()`, `change_staff_status()`, `veterinarian_specialties()`, `specialties()`, `specialty_edit()`, `specialty_status()` |
| [app/manager/staff_service.py](../app/manager/staff_service.py) | Quy tắc và giao dịch nghiệp vụ: staff service. | `today()`, `lock_management()`, `require_schema()`, `profile()`, `revision()`, `check_revision()`, `active_role()`, `validate_profile()`, `_audit()`, `_staff_snapshot()`, `_vet_snapshot()`, `save_profile()`, `impact()`, `lock_days()`, `reject_impact()`, `set_status()`, `save_specialty()`, `set_specialty_status()`, `save_assignments()` |
| [app/manager/stock_overview.py](../app/manager/stock_overview.py) | Tổng hợp kho có dữ liệu liên quan SHOP. | `snapshot()` |
| [app/manager/stock_routes.py](../app/manager/stock_routes.py) | Endpoint và điều phối request của manager. | `stock_required()`, `fail()`, `choices()`, `batch_query()`, `stock_index()`, `document_form()`, `stock_receipt_create()`, `stock_issue_create()`, `stock_prescriptions()`, `stock_dispense()`, `filter_choices()`, `document_filter()`, `stock_documents()`, `stock_document_detail()`, `stock_transactions()`, `stock_count_create()`, `stock_counts()`, `stock_batch_status()`, `stock_batch_revision()` |
| [app/manager/voucher_routes.py](../app/manager/voucher_routes.py) | Danh sách, chi tiết và biểu mẫu quản lý voucher. | `sql()`, `rows()`, `state()`, `get()`, `targets()`, `catalog()`, `parse()`, `audit()`, `voucher_list()`, `voucher_detail()`, `voucher_edit()`, `change_status()` |

### models

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/models/__init__.py](../app/models/__init__.py) | Tập hợp và export các model của ứng dụng. | Import/khai báo module; xem nội dung file. |
| [app/models/appointment.py](../app/models/appointment.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm appointment. | `Appointment` |
| [app/models/appointment_request.py](../app/models/appointment_request.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm appointment request. | `AppointmentRequest` |
| [app/models/audit_event.py](../app/models/audit_event.py) | One shared business event stream; schema changes are applied manually. | `AuditEvent` |
| [app/models/breed.py](../app/models/breed.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm breed. | `Breed` |
| [app/models/cart.py](../app/models/cart.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm cart. | `Cart`, `CartItem` |
| [app/models/clinic.py](../app/models/clinic.py) | Shared ORM mappings for the existing database/schema/07_clinic.sql tables. | `ClinicStaff`, `Veterinarian`, `Specialty`, `VeterinarianSpecialty`, `ServiceCategory`, `Service`, `ServiceSpecialty`, `VeterinarianService`, `WorkingSchedule`, `StaffLeave` |
| [app/models/clinic_staff.py](../app/models/clinic_staff.py) | Import tương thích ClinicStaff từ clinic.py; không tạo bảng thứ hai. | Import/khai báo module; xem nội dung file. |
| [app/models/customer_activation_link.py](../app/models/customer_activation_link.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm customer activation link. | `CustomerActivationLink` |
| [app/models/diagnostic.py](../app/models/diagnostic.py) | Mappings for database/schema/11_medical_diagnostics.sql. | `DiagnosticOrder`, `DiagnosticResultItem` |
| [app/models/inventory.py](../app/models/inventory.py) | Catalog mapping matches SQL 21. Suppliers/history use phase-6 DDL. | `ProductCategory`, `ProductGroup`, `Product`, `MedicineProfile`, `ProductSpecies`, `Supplier`, `ProductPriceChange` |
| [app/models/leave_day.py](../app/models/leave_day.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm leave day. | `StaffLeaveDay`, `LeaveCoverage` |
| [app/models/leave_impact.py](../app/models/leave_impact.py) | Durable work queue for approved leave; not an appointment status. | `LeaveImpact` |
| [app/models/manager_audit.py](../app/models/manager_audit.py) | Lớp tương thích với nhật ký quản lý cũ; đối chiếu audit dùng chung. | Import/khai báo module; xem nội dung file. |
| [app/models/medical_visit.py](../app/models/medical_visit.py) | Mappings for database/schema/10_medical_visits.sql; no automatic schema creation. | `MedicalVisit`, `VisitVeterinarian`, `PetWeightHistory` |
| [app/models/notification.py](../app/models/notification.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm notification. | `Notification` |
| [app/models/owner_profile.py](../app/models/owner_profile.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm owner profile. | `OwnerProfile` |
| [app/models/permission.py](../app/models/permission.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm permission. | `Permission` |
| [app/models/pet.py](../app/models/pet.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm pet. | `Pet` |
| [app/models/prescription.py](../app/models/prescription.py) | Medical prescription mappings from SQL 13; inventory FK is applied by SQL 14. | `Prescription`, `PrescriptionItem` |
| [app/models/preventive_care.py](../app/models/preventive_care.py) | Mappings for database/schema/12_medical_vaccinations_followups.sql. | `Vaccine`, `VaccinationRecord`, `FollowUp` |
| [app/models/pricing.py](../app/models/pricing.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm pricing. | `ServicePrice`, `PerformedService` |
| [app/models/queue_entry.py](../app/models/queue_entry.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm queue entry. | `QueueEntry` |
| [app/models/role.py](../app/models/role.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm role. | `Role` |
| [app/models/role_permission.py](../app/models/role_permission.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm role permission. | `RolePermission` |
| [app/models/schedule_team.py](../app/models/schedule_team.py) | Rotation templates only; actual availability remains WorkingSchedule. | `ScheduleTeam`, `ScheduleTeamRule` |
| [app/models/service.py](../app/models/service.py) | Quy tắc và giao dịch nghiệp vụ: service. | Import/khai báo module; xem nội dung file. |
| [app/models/species.py](../app/models/species.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm species. | `Species` |
| [app/models/stock.py](../app/models/stock.py) | Inventory tables from the report, with the two approved transaction fields. | `ProductBatch`, `InventoryTransaction` |
| [app/models/user.py](../app/models/user.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm user. | `User` |
| [app/models/user_role.py](../app/models/user_role.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm user role. | `UserRole` |
| [app/models/verification_token.py](../app/models/verification_token.py) | Ánh xạ dữ liệu hoặc import tương thích của model. Nhóm verification token. | `VerificationToken` |
| [app/models/veterinarian.py](../app/models/veterinarian.py) | Compatibility import: use the shared clinic mapping without duplicate tables. | Import/khai báo module; xem nội dung file. |

### notifications

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/notifications/__init__.py](../app/notifications/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/notifications/reminders.py](../app/notifications/reminders.py) | CLI nhắc vaccine/tái khám, chống trùng, SMTP và giới hạn gửi lại. | `reminder_lock()`, `candidates()`, `emit_reminder()`, `follow_up_candidates()`, `follow_up_reminders()`, `run_reminders()`, `vaccination_reminders()` |
| [app/notifications/routes.py](../app/notifications/routes.py) | Endpoint và điều phối request của notifications. | `role()`, `owned()`, `target()`, `notification_item()`, `response()`, `index()`, `mark_read()` |
| [app/notifications/services.py](../app/notifications/services.py) | Quy tắc và giao dịch nghiệp vụ: services. | `require_ready()`, `active_staff_users()`, `publish()`, `doctor_users()`, `manager_users()`, `unfinished_visits()`, `leave_submitted()`, `leave_reviewed()`, `leave_impact_opened()`, `schedule_changed()`, `appointment_coordinated()`, `diagnostic_assigned()`, `follow_up_recommended()`, `emergency_assigned()`, `emergency_waiting()`, `emergency_cancelled()` |

### pets

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/pets/__init__.py](../app/pets/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/pets/csrf.py](../app/pets/csrf.py) | Tạo/xác minh CSRF cho biểu mẫu của module. | `pet_csrf_token()`, `validate_pet_csrf()` |
| [app/pets/image_utils.py](../app/pets/image_utils.py) | Hồ sơ thú cưng và phạm vi sở hữu. Nhóm image utils. | `PetImageError`, `pet_image_directory()`, `save_pet_image()`, `delete_pet_image()` |
| [app/pets/routes.py](../app/pets/routes.py) | Endpoint và điều phối request của pets. | `require_pet_owner()`, `get_owner()`, `index()`, `create()`, `detail()`, `edit()`, `change_status()`, `health()`, `health_visit()` |
| [app/pets/validation.py](../app/pets/validation.py) | Hồ sơ thú cưng và phạm vi sở hữu. Nhóm validation. | `PetValidationError`, `validate_pet_form()` |

### receptionist

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/receptionist/__init__.py](../app/receptionist/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/receptionist/billing.py](../app/receptionist/billing.py) | Hóa đơn khám/POS, hàng và lô, thu tiền và bàn giao. | `rows()`, `items()`, `billing_index()`, `clinic_orders()`, `billing_visit()`, `pos_stock()`, `billing_pos()`, `billing_pos_detail()`, `billing_pos_handover()`, `billing_pos_pdf()`, `billing_pos_excel()`, `billing_pos_cancel_transfer()`, `billing_pos_resume()`, `billing_pos_transfer_status()`, `billing_clinic_cash_finish()`, `billing_clinic_transfer_status()` |
| [app/receptionist/billing_excel.py](../app/receptionist/billing_excel.py) | Xuất dữ liệu Excel theo nghiệp vụ tương ứng. | `_col()`, `_text()`, `_num()`, `make_excel()` |
| [app/receptionist/billing_pdf.py](../app/receptionist/billing_pdf.py) | Dựng chứng từ PDF theo nghiệp vụ tương ứng. | `make_pdf()`, `make_adjustment_pdf()` |
| [app/receptionist/billing_reconciliations.py](../app/receptionist/billing_reconciliations.py) | Đối soát giao dịch thanh toán hóa đơn. | `billing_reconciliation_detail()`, `billing_reconciliation_resolve()` |
| [app/receptionist/billing_returns.py](../app/receptionist/billing_returns.py) | Chứng từ trả hàng/điều chỉnh, hoàn tiền và đồng bộ SHOP. | `bill06_schema_ready()`, `_rows()`, `staff_id()`, `_log_event()`, `invoice_adjustment_summary()`, `within_pos_return_window()`, `eligible_return_lines()`, `default_refund_method()`, `billing_return_create()`, `billing_return_detail()`, `billing_return_receive()`, `billing_return_reject()`, `billing_return_refund()`, `billing_return_pdf()`, `sync_shop_refund_to_invoice()`, `billing_return_refund_status()` |
| [app/receptionist/csrf.py](../app/receptionist/csrf.py) | Tạo/xác minh CSRF cho biểu mẫu của module. | `get_customer_csrf_token()`, `validate_customer_csrf()` |
| [app/receptionist/emergency.py](../app/receptionist/emergency.py) | Tiếp nhận/bàn giao cấp cứu, hồ sơ tạm và đối chiếu/liên kết. | `emergency_handoff()`, `emergency_access()`, `emergency_ready()`, `layout()`, `emergency_manager_context()`, `positive()`, `phone_matches()`, `lookup_pets()`, `pet_identity()`, `intake_token()`, `intake_code()`, `emergency_service()`, `services_query()`, `doctor_choices()`, `assign_doctor()`, `appointment_snapshot()`, `admit()`, `emergency_index()`, `emergency_create()`, `emergency_detail()`, `emergency_complete_pet()`, `merge_pet()`, `link_emergency_invoices()`, `publish_care_recommendations()`, `emergency_escalate()` |
| [app/receptionist/online_invoice.py](../app/receptionist/online_invoice.py) | Tiếp nhận, cấp cứu, SHOP, hóa đơn và thanh toán. Nhóm online invoice. | `billing_online_issue()`, `data()`, `billing_online_detail()`, `online_pdf()` |
| [app/receptionist/overview.py](../app/receptionist/overview.py) | Read-only reception overview; no clinical or booking mutations. | `require_reception()`, `vet_rows()`, `service_rows()`, `overview_data()` |
| [app/receptionist/routes.py](../app/receptionist/routes.py) | Endpoint và điều phối request của receptionist. | `dashboard()`, `overview_fragment()`, `reference_vets()`, `reference_services()`, `customers()`, `customer_detail()`, `customer_create()`, `pets()`, `pet_detail()`, `pet_create_select_owner()`, `customer_pet_create()`, `pet_edit()`, `appointments()`, `appointment_create_select_owner()`, `appointment_create_select_pet()`, `appointment_create_form()`, `_booking_active_pet()`, `_reception_booking_day_valid()`, `_reception_duplicate_message()`, `appointment_create_availability()`, `_appointment_confirmation_options()`, `appointment_detail()`, `appointment_check_in()`, `appointment_queue()`, `appointment_confirm()`, `appointment_reject()`, `appointment_no_show()`, `appointment_resolve_cancel_request()`, `appointment_proposal_options()`, `appointment_change_proposal()`, `appointment_resolve_reschedule()`, `withdraw_proposal()` |
| [app/receptionist/shop_orders.py](../app/receptionist/shop_orders.py) | Tiếp nhận, cấp cứu, SHOP, hóa đơn và thanh toán. Nhóm shop orders. | `linked_invoice()`, `guard_invoice()`, `shop_orders()`, `shop_order_detail()`, `shop_order_confirm()`, `shop_order_workflow()`, `_validate_shop_ajax_csrf()`, `shop_order_sepay_cancel()`, `shop_order_sepay_qr()`, `shop_order_payment_status()`, `shop_order_sepay_sync()`, `shop_order_ghn_sync()`, `shop_order_refund_done()`, `ghn_simulator()`, `shop_order_refund_status()` |

### shop

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/shop/__init__.py](../app/shop/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/shop/cart.py](../app/shop/cart.py) | Guest cart preview and owner cart mutations. No reservation or checkout. | `owner()`, `quantities()`, `snapshot()`, `locked_cart()`, `read_items()`, `cart_page()`, `checkout()`, `cart_api()`, `cart_context()` |
| [app/shop/catalog.py](../app/shop/catalog.py) | Public catalog queries. No stock reservation, checkout or medicine dispensing. | `require_schema()`, `positive_id()`, `price()`, `base_query()`, `present()`, `list_products()`, `get_product()`, `group_cards()` |
| [app/shop/checkout.py](../app/shop/checkout.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm checkout. | `authorized()`, `rows()`, `public_rows()`, `payload()`, `addresses()`, `address_api()`, `validated()`, `signer()`, `fingerprint()`, `checkout_preview()`, `place_order()`, `order_success()`, `shipping_events()`, `order_items()`, `order_total()`, `orders()`, `reorder()`, `order_detail()`, `customer_order_payment_status()`, `customer_order_sepay_sync()`, `customer_switch_cod()`, `ghn_provinces()`, `ghn_wards()`, `cancel_order()`, `pickup_extension_request()`, `refund_account()`, `refund_lookup()` |
| [app/shop/consultation.py](../app/shop/consultation.py) | Ngữ cảnh tư vấn sản phẩm cho liên hệ và đặt lịch. | `consultation_product()`, `consultation_reason()` |
| [app/shop/fulfillment.py](../app/shop/fulfillment.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm fulfillment. | `fulfill()` |
| [app/shop/ghn.py](../app/shop/ghn.py) | Tích hợp GHN Sandbox, mô phỏng/hybrid và webhook vận chuyển. | `ghn_config()`, `demo_enabled()`, `hybrid_enabled()`, `is_hybrid_order()`, `record_shipping_event()`, `is_ghn_configured()`, `ghn_request()`, `get_provinces()`, `get_wards()`, `destination_payload()`, `calculate_shipping_fee()`, `create_ghn_order()`, `apply_ghn_status_update()`, `sync_ghn_order_status()`, `cancel_shipping_order()`, `_verify_ghn_webhook_token()`, `ghn_webhook()` |
| [app/shop/invoice_refunds.py](../app/shop/invoice_refunds.py) | Observe outgoing transfers; beneficiary verification remains a staff action. | `observe_invoice_outgoing()` |
| [app/shop/pagination.py](../app/shop/pagination.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm pagination. | `page_info()` |
| [app/shop/parcel.py](../app/shop/parcel.py) | Shared single-parcel estimate. All dimensions in cm, mass in grams. | `product_spec()`, `spec()`, `validate()`, `quantity()`, `parcel()`, `order_parcel()`, `override()`, `display_parcel()` |
| [app/shop/pickup.py](../app/shop/pickup.py) | Pickup deadlines; all mutations share the inventory/payment advisory lock. | `execute()`, `extension()`, `both()`, `expire_pickups()`, `change_extension()` |
| [app/shop/refunds.py](../app/shop/refunds.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm refunds. | `failed_refund()`, `return_checked()`, `refund_ready()`, `refund_info()`, `save_refund()`, `observe_outgoing()` |
| [app/shop/return_fee_policy.py](../app/shop/return_fee_policy.py) | Điều kiện truy cập hoặc quy tắc nghiệp vụ của module. | `fee_policy()` |
| [app/shop/return_ghn.py](../app/shop/return_ghn.py) | Reverse shipment Sandbox adapter. Never call the production gateway. | `payload()`, `quote()`, `normalize_phone()`, `create()`, `cancel()` |
| [app/shop/return_processing.py](../app/shop/return_processing.py) | SHOP17.2: Clinic return receiving, inspection, inventory reconciliation, and refund processing. | `_sql()`, `record_return_event()`, `return_events()`, `return_refund_info()`, `process_return_deadlines()`, `consumed_lots_for_order()`, `active_products_with_batches()`, `recent_adjustments_for_batches()`, `batch_book_stock()`, `_lock_batches()`, `lot_inspections_for_order()`, `reconciliations_for_order()`, `_parse_nonneg_int()`, `receive_return()`, `calculate_return_refund()`, `_build_auto_inspection_note()`, `_check_order_refund_conflicts()`, `_finalize_inspection_refund()`, `_validate_prior_tx()`, `_actual_stock_delta()`, `_require_sellable_batch()`, `verify_clinic_shortage()`, `inspect_return_request()`, `resolve_pending_reconciliation()`, `switch_return_refund_method()`, `confirm_return_refund()`, `observe_return_outgoing()`, `sync_return_sepay_outgoing()` |
| [app/shop/return_requests.py](../app/shop/return_requests.py) | Post-completion pickup order return requests; no stock or payment mutation. | `sql()`, `order_row()`, `eligible()`, `info()`, `lock()`, `integer()`, `context()`, `_owner_return_quote()`, `owner_return_fee()`, `return_request()`, `return_review()`, `evidence_file()`, `return_evidence()`, `return_evidence_staff()`, `_active_reception_staff_id()`, `_validate_ajax_staff_csrf()`, `return_receive()`, `return_verify_shortage()`, `return_inspect()`, `return_reconcile_resolve()`, `return_switch_refund()`, `return_refund_confirm()`, `return_refund_status()`, `return_refund_sync()`, `return_refund_lookup_staff()`, `return_fee()`, `return_shipping()` |
| [app/shop/return_voucher.py](../app/shop/return_voucher.py) | Refund allocation from immutable checkout snapshots; never current voucher rules. | `net_value()`, `refund_lines()`, `net_shipping()` |
| [app/shop/returns.py](../app/shop/returns.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm returns. | `return_rows()`, `inspect_return()` |
| [app/shop/routes.py](../app/shop/routes.py) | Endpoint và điều phối request của shop. | `image_url()`, `money()`, `helpers()`, `index()`, `detail()`, `wishlist_owner()`, `wishlist_helpers()`, `wishlist()`, `wishlist_toggle()` |
| [app/shop/scheduler.py](../app/shop/scheduler.py) | Scheduler SHOP 60 giây, điều kiện Flask CLI/reloader và dừng tiến trình. | `start_shop_scheduler()` |
| [app/shop/sepay.py](../app/shop/sepay.py) | SePay/VietQR, webhook, đồng bộ giao dịch và hết hạn thanh toán. | `sepay_config()`, `is_sepay_configured()`, `build_qr_url()`, `_serialize_payment()`, `latest_payment_for_order()`, `get_or_create_sepay_payment()`, `verify_sepay_webhook_auth()`, `extract_payment_refs()`, `_parse_amount()`, `_normalize_transaction()`, `payment_review_required()`, `expire_unpaid_sepay_orders()`, `process_sepay_transaction()`, `sync_sepay_transactions_for_order()`, `sepay_webhook()` |
| [app/shop/voucher_checkout.py](../app/shop/voucher_checkout.py) | Read-only checkout voucher eligibility and discount simulation. | `checkout_vouchers()` |
| [app/shop/voucher_rules.py](../app/shop/voucher_rules.py) | Pure voucher rules. Inputs must come from trusted server-side cart/DB data. | `evaluate()`, `collect_status()` |
| [app/shop/vouchers.py](../app/shop/vouchers.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm vouchers. | `cards()`, `viewer()`, `vouchers()`, `my_vouchers()`, `collect_voucher()` |
| [app/shop/workflow.py](../app/shop/workflow.py) | Danh mục, giỏ/đơn, thanh toán, vận chuyển và xử lý sau bán. Nhóm workflow. | `latest_cancel()`, `notify_order()` |

### veterinarian

| File | Nhiệm vụ | Hàm/lớp cấp module |
| --- | --- | --- |
| [app/veterinarian/__init__.py](../app/veterinarian/__init__.py) | Khai báo Blueprint/nhóm import; xem các route được nạp trong file. | Import/khai báo module; xem nội dung file. |
| [app/veterinarian/care_handoff.py](../app/veterinarian/care_handoff.py) | Internal allowlisted data for owner/notification integration. | `care_summary()` |
| [app/veterinarian/csrf.py](../app/veterinarian/csrf.py) | Tạo/xác minh CSRF cho biểu mẫu của module. | `csrf_token()`, `validate_csrf()` |
| [app/veterinarian/diagnostic_files.py](../app/veterinarian/diagnostic_files.py) | Private, normalized image attachments. No original filename becomes a path. | `directory()`, `private_path()`, `delete_attachment()`, `save_attachment()` |
| [app/veterinarian/diagnostics.py](../app/veterinarian/diagnostics.py) | Lịch cá nhân, ca khám, hồ sơ y tế và chăm sóc. Nhóm diagnostics. | `performers()`, `available_services()`, `result_items()`, `order_revision()`, `result_revision_token()`, `check_result_revision()`, `submitted_items()`, `validate_results()`, `create_order()`, `lock_order()`, `save_results()`, `start_diagnostic()`, `cancel_order()` |
| [app/veterinarian/emergency.py](../app/veterinarian/emergency.py) | Emergency admission policy using existing clinic/booking tables only. | `utc_now()`, `aware()`, `clinic_open()`, `lock_start_capacity()`, `emergency_issue()`, `coordination_candidates()` |
| [app/veterinarian/medical_records.py](../app/veterinarian/medical_records.py) | Bệnh án, revision, khóa ca và hoàn tất đồng bộ trạng thái. | `validate_record()`, `form_values()`, `revision_digest()`, `revision_token()`, `validate_revision()`, `lock_record()`, `ensure_diagnostics_resolved()`, `save_record()` |
| [app/veterinarian/medicine_catalog.py](../app/veterinarian/medicine_catalog.py) | Read-only SQL-21 catalog; manager product/category writers share row locks. | `inventory_catalog_ready()`, `inventory_fk_ready()`, `catalog_query()`, `medicine_options()`, `product_labels()`, `lock_medicines()`, `medicine_context()` |
| [app/veterinarian/phase2_routes.py](../app/veterinarian/phase2_routes.py) | Endpoint và điều phối request của veterinarian. | `phase2_ready()`, `selected_day()`, `selected_type()`, `paginate()`, `service_names()`, `phase2_context()`, `appointments()`, `appointment_detail()`, `queue()`, `appointment_start()`, `visits()`, `visit_detail()` |
| [app/veterinarian/phase3_routes.py](../app/veterinarian/phase3_routes.py) | Endpoint và điều phối request của veterinarian. | `phase3_page()`, `accessible_visit()`, `primary_editable()`, `editor()`, `after_save()`, `history_doctors()`, `visit_edit()`, `visit_complete()`, `pet_history()`, `pet_history_detail()` |
| [app/veterinarian/phase4_routes.py](../app/veterinarian/phase4_routes.py) | Endpoint và điều phối request của veterinarian. | `diagnostics_ready()`, `diagnostic_context()`, `visible_order()`, `diagnostic_redirect()`, `diagnostic_start()`, `diagnostic_orders()`, `diagnostic_create()`, `detail_page()`, `diagnostic_detail()`, `diagnostic_results()`, `diagnostic_cancel()`, `attachment_response()`, `diagnostic_file()`, `history_visit()`, `historical_diagnostic()`, `historical_diagnostic_file()` |
| [app/veterinarian/phase5_routes.py](../app/veterinarian/phase5_routes.py) | Endpoint và điều phối request của veterinarian. | `prescriptions_ready()`, `visible_prescription()`, `rx_target()`, `prescription_list()`, `rx_editor()`, `prescription_create()`, `rx_detail()`, `prescription_detail()`, `prescription_edit()`, `prescription_cancel()`, `historical_prescription()`, `medicine_lookup()`, `medicine_search()` |
| [app/veterinarian/phase6_routes.py](../app/veterinarian/phase6_routes.py) | Endpoint và điều phối request của veterinarian. | `care_ready()`, `preventive_context()`, `primary()`, `care_doctors()`, `vaccination_history_query()`, `vaccinations()`, `vaccination_create()`, `follow_ups()`, `follow_editor()`, `follow_up_create()`, `follow_up_edit()` |
| [app/veterinarian/policies.py](../app/veterinarian/policies.py) | Điều kiện truy cập hoặc quy tắc nghiệp vụ của module. | `veterinarian_required()` |
| [app/veterinarian/prescription_handoff.py](../app/veterinarian/prescription_handoff.py) | Internal integration query. Caller MUST authorize the visit before using it. | `active_prescription_items()` |
| [app/veterinarian/prescriptions.py](../app/veterinarian/prescriptions.py) | Lịch cá nhân, ca khám, hồ sơ y tế và chăm sóc. Nhóm prescriptions. | `submitted_items()`, `validate_prescription()`, `prescription_items()`, `digest()`, `prescription_token()`, `check_revision()`, `require_inventory_fk()`, `mutation_guard()`, `lock_prescription()`, `save_prescription()`, `cancel_prescription()` |
| [app/veterinarian/preventive_care.py](../app/veterinarian/preventive_care.py) | Ghi tiêm có liên kết kho và đề nghị tái khám. | `form_day()`, `form_id()`, `active_doctors_query()`, `procedure_allowed()`, `vaccination_batches()`, `save_vaccination()`, `follow_values()`, `follow_token()`, `validate_follow_token()`, `validate_follow_form()`, `link_appointment()`, `save_follow_up()` |
| [app/veterinarian/queries.py](../app/veterinarian/queries.py) | Truy vấn và kiểm tra cấu trúc dữ liệu của module. | `completed_diagnostic_services()`, `schedules()`, `specialties()`, `daily_stats()` |
| [app/veterinarian/routes.py](../app/veterinarian/routes.py) | Endpoint và điều phối request của veterinarian. | `vet_local()`, `vet_qty()`, `template_context()`, `schedule_context()`, `dashboard()`, `working_schedules()`, `leaves()`, `leave_create()`, `leave_cancel()` |
| [app/veterinarian/services.py](../app/veterinarian/services.py) | Quy tắc và giao dịch nghiệp vụ: services. | `create_leave()`, `cancel_leave()` |
| [app/veterinarian/validation.py](../app/veterinarian/validation.py) | Lịch cá nhân, ca khám, hồ sơ y tế và chăm sóc. Nhóm validation. | `today()`, `schedule_range()`, `validate_leave()` |
| [app/veterinarian/visits.py](../app/veterinarian/visits.py) | Phase 2 queries and transactional admission; treatment editing belongs to phase 3. | `appointment_scope()`, `visit_scope()`, `appointment_query()`, `start_visit()` |

<a id="s18"></a>
## 18. Danh mục model và trường dữ liệu

Các bảng dưới đây được trích từ lớp có `__tablename__` trong `app/models/`. Đây là **danh mục ORM**, không phải toàn bộ bảng vật lý PostgreSQL. Các bảng SHOP/billing khai báo bằng SQL cần đối chiếu phần 22 và service xử lý; không thêm model chỉ để khớp số lượng bảng. Kiểu, khóa và ràng buộc đầy đủ vẫn nằm ở model và SQL.

### Appointment — booking.appointments

Nguồn: [app/models/appointment.py](../app/models/appointment.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `appointmentID` | `BigInteger` | PK |
| `appointmentCode` | `String(30)` | NOT NULL; UNIQUE |
| `petID` | `BigInteger` | NOT NULL; FK → medical.pets.petID |
| `serviceID` | `BigInteger` | NOT NULL; FK → clinic.services.serviceID |
| `veterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `preferredVeterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `appointmentType` | `String(20)` | NOT NULL |
| `intakeMode` | `String(20)` | NOT NULL |
| `bookingSource` | `String(20)` | Xem điều kiện trong model/SQL |
| `priority` | `String(20)` | NOT NULL |
| `scheduledDate` | `Date` | NOT NULL |
| `startTime` | `Time` | NOT NULL |
| `endTime` | `Time` | Xem điều kiện trong model/SQL |
| `reason` | `Text` | NOT NULL |
| `ownerNote` | `Text` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |
| `confirmedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `confirmedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `cancelledAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `cancelReason` | `Text` | Xem điều kiện trong model/SQL |
| `checkedInAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdByUserID` | `BigInteger` | NOT NULL; FK → auth.users.userID |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### AppointmentRequest — booking.appointmentRequests

Nguồn: [app/models/appointment_request.py](../app/models/appointment_request.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `requestID` | `BigInteger` | PK |
| `appointmentID` | `BigInteger` | NOT NULL; FK → booking.appointments.appointmentID |
| `requestType` | `String(30)` | NOT NULL |
| `requestedByUserID` | `BigInteger` | NOT NULL; FK → auth.users.userID |
| `requestedByRole` | `String(30)` | NOT NULL |
| `reason` | `Text` | NOT NULL |
| `status` | `String(20)` | NOT NULL |
| `originalStatus` | `String(20)` | NOT NULL |
| `originalUpdatedAt` | `DateTime(timezone=True)` | NOT NULL |
| `originalPetID` | `BigInteger` | NOT NULL; FK → medical.pets.petID |
| `originalServiceID` | `BigInteger` | NOT NULL; FK → clinic.services.serviceID |
| `originalVeterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `originalPreferredVeterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `originalDate` | `Date` | NOT NULL |
| `originalStartTime` | `Time` | NOT NULL |
| `originalEndTime` | `Time` | NOT NULL |
| `proposedVeterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `proposedPreferredVeterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `proposedDate` | `Date` | Xem điều kiện trong model/SQL |
| `proposedStartTime` | `Time` | Xem điều kiện trong model/SQL |
| `proposedEndTime` | `Time` | Xem điều kiện trong model/SQL |
| `parentRequestID` | `BigInteger` | Xem điều kiện trong model/SQL |
| `respondedByUserID` | `BigInteger` | FK → auth.users.userID |
| `responseNote` | `Text` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `expiresAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `holdUntil` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `respondedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### AuditEvent — audit.events

Nguồn: [app/models/audit_event.py](../app/models/audit_event.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `eventID` | `BigInteger` | PK |
| `actorUserID` | `BigInteger` | NOT NULL; FK → auth.users.userID |
| `actorStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `actorRoleCode` | `String(50)` | NOT NULL |
| `module` | `String(30)` | NOT NULL |
| `action` | `String(50)` | NOT NULL |
| `entityType` | `String(50)` | NOT NULL |
| `entityID` | `BigInteger` | NOT NULL |
| `beforeData` | `JSON().with_variant(JSONB(), 'postgresql')` | Xem điều kiện trong model/SQL |
| `afterData` | `JSON().with_variant(JSONB(), 'postgresql')` | Xem điều kiện trong model/SQL |
| `reason` | `String(500)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |

### Breed — medical.breeds

Nguồn: [app/models/breed.py](../app/models/breed.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `breedID` | `BigInteger` | PK |
| `speciesID` | `BigInteger` | NOT NULL; FK → medical.species.speciesID |
| `name` | `String(120)` | NOT NULL |
| `isActive` | `Boolean` | NOT NULL |

### Cart — billing.carts

Nguồn: [app/models/cart.py](../app/models/cart.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `cartID` | `BigInteger` | PK |
| `ownerID` | `BigInteger` | UNIQUE; NOT NULL; FK → medical.ownerProfiles.ownerID |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |

### CartItem — billing.cartItems

Nguồn: [app/models/cart.py](../app/models/cart.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `cartID` | `BigInteger` | PK; FK → billing.carts.cartID |
| `productID` | `BigInteger` | PK; FK → inventory.products.productID |
| `quantity` | `Integer` | NOT NULL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### ClinicStaff — clinic.clinicStaff

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `staffID` | `BigInteger` | PK |
| `userID` | `BigInteger` | NOT NULL; UNIQUE; FK → auth.users.userID |
| `staffCode` | `String(30)` | NOT NULL; UNIQUE |
| `staffType` | `String(30)` | NOT NULL |
| `hireDate` | `Date` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### Veterinarian — clinic.veterinarians

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `veterinarianID` | `BigInteger` | PK |
| `staffID` | `BigInteger` | NOT NULL; UNIQUE; FK → clinic.clinicStaff.staffID |
| `licenseNumber` | `String(100)` | Xem điều kiện trong model/SQL |
| `bio` | `Text` | Xem điều kiện trong model/SQL |
| `yearsExperience` | `Integer` | Xem điều kiện trong model/SQL |
| `consultationNote` | `Text` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |

### Specialty — clinic.specialties

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `specialtyID` | `BigInteger` | PK |
| `name` | `String(150)` | NOT NULL; UNIQUE |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `isActive` | `Boolean` | NOT NULL |

### VeterinarianSpecialty — clinic.veterinarianSpecialties

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `veterinarianID` | `BigInteger` | PK; FK → clinic.veterinarians.veterinarianID |
| `specialtyID` | `BigInteger` | PK; FK → clinic.specialties.specialtyID |
| `isPrimary` | `Boolean` | NOT NULL |

### ServiceCategory — clinic.serviceCategories

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `categoryID` | `BigInteger` | PK |
| `name` | `String(150)` | NOT NULL; UNIQUE |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `isActive` | `Boolean` | NOT NULL |

### Service — clinic.services

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `serviceID` | `BigInteger` | PK |
| `categoryID` | `BigInteger` | NOT NULL; FK → clinic.serviceCategories.categoryID |
| `serviceCode` | `String(30)` | NOT NULL; UNIQUE |
| `name` | `String(200)` | NOT NULL |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `price` | `Numeric(14, 2)` | NOT NULL |
| `defaultDurationMinutes` | `Integer` | NOT NULL |
| `requiresVeterinarian` | `Boolean` | NOT NULL |
| `isBookable` | `Boolean` | NOT NULL |
| `isEmergency` | `Boolean` | NOT NULL |
| `status` | `String(20)` | NOT NULL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### ServiceSpecialty — clinic.serviceSpecialties

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `serviceID` | `BigInteger` | PK; FK → clinic.services.serviceID |
| `specialtyID` | `BigInteger` | PK; FK → clinic.specialties.specialtyID |

### VeterinarianService — clinic.veterinarianServices

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `veterinarianID` | `BigInteger` | PK; FK → clinic.veterinarians.veterinarianID |
| `serviceID` | `BigInteger` | PK; FK → clinic.services.serviceID |
| `customDurationMinutes` | `Integer` | Xem điều kiện trong model/SQL |
| `isActive` | `Boolean` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |

### WorkingSchedule — clinic.workingSchedules

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `scheduleID` | `BigInteger` | PK |
| `veterinarianID` | `BigInteger` | NOT NULL; FK → clinic.veterinarians.veterinarianID |
| `workDate` | `Date` | NOT NULL |
| `morningStartTime` | `Time` | NOT NULL |
| `morningEndTime` | `Time` | NOT NULL |
| `afternoonStartTime` | `Time` | NOT NULL |
| `afternoonEndTime` | `Time` | NOT NULL |
| `status` | `String(20)` | NOT NULL |
| `isEmergencyLead` | `Boolean` | NOT NULL |
| `assignedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `note` | `Text` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### StaffLeave — clinic.staffLeaves

Nguồn: [app/models/clinic.py](../app/models/clinic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `leaveID` | `BigInteger` | PK |
| `staffID` | `BigInteger` | NOT NULL; FK → clinic.clinicStaff.staffID |
| `startAt` | `DateTime(timezone=True)` | NOT NULL |
| `endAt` | `DateTime(timezone=True)` | NOT NULL |
| `reason` | `Text` | NOT NULL |
| `status` | `String(25)` | NOT NULL |
| `reviewedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `reviewedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `reviewNote` | `Text` | Xem điều kiện trong model/SQL |
| `leaveType` | `String(20)` | NOT NULL |
| `policyVersion` | `Integer` | NOT NULL |
| `recordedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `deadlineAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `requestedStartDate` | `Date` | Xem điều kiện trong model/SQL |
| `requestedEndDate` | `Date` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### CustomerActivationLink — auth.customerActivationLinks

Nguồn: [app/models/customer_activation_link.py](../app/models/customer_activation_link.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `activationLinkID` | `BigInteger` | PK |
| `userID` | `BigInteger` | NOT NULL; FK → auth.users.userID |
| `tokenHash` | `String(64)` | NOT NULL; UNIQUE |
| `expiresAt` | `DateTime(timezone=True)` | NOT NULL |
| `usedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |

### DiagnosticOrder — medical.diagnosticOrders

Nguồn: [app/models/diagnostic.py](../app/models/diagnostic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `diagnosticOrderID` | `BigInteger` | PK |
| `visitID` | `BigInteger` | NOT NULL; FK → medical.medicalVisits.visitID |
| `serviceID` | `BigInteger` | NOT NULL; FK → clinic.services.serviceID |
| `orderedByVeterinarianID` | `BigInteger` | NOT NULL; FK → clinic.veterinarians.veterinarianID |
| `performedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `status` | `String(20)` | NOT NULL |
| `orderedAt` | `DateTime(timezone=True)` | NOT NULL |
| `performedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `resultSummary` | `Text` | Xem điều kiện trong model/SQL |
| `conclusion` | `Text` | Xem điều kiện trong model/SQL |
| `fileUrl` | `Text` | Xem điều kiện trong model/SQL |
| `note` | `Text` | Xem điều kiện trong model/SQL |

### DiagnosticResultItem — medical.diagnosticResultItems

Nguồn: [app/models/diagnostic.py](../app/models/diagnostic.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `resultItemID` | `BigInteger` | PK |
| `diagnosticOrderID` | `BigInteger` | NOT NULL; FK → medical.diagnosticOrders.diagnosticOrderID |
| `parameterName` | `String(150)` | NOT NULL |
| `valueText` | `Text` | Xem điều kiện trong model/SQL |
| `valueNumeric` | `Numeric(18, 6)` | Xem điều kiện trong model/SQL |
| `unit` | `String(50)` | Xem điều kiện trong model/SQL |
| `referenceRange` | `String(150)` | Xem điều kiện trong model/SQL |
| `abnormalFlag` | `String(30)` | Xem điều kiện trong model/SQL |
| `note` | `Text` | Xem điều kiện trong model/SQL |

### ProductCategory — inventory.productCategories

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `productCategoryID` | `BigInteger` | PK |
| `name` | `String(150)` | NOT NULL |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `isActive` | `Boolean` | NOT NULL |

### ProductGroup — inventory.productGroups

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `productGroupID` | `BigInteger` | PK |
| `name` | `String(200)` | NOT NULL |

### Product — inventory.products

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `productID` | `BigInteger` | PK |
| `categoryID` | `BigInteger` | NOT NULL; FK → inventory.productCategories.productCategoryID |
| `productCode` | `String(50)` | NOT NULL; UNIQUE |
| `name` | `String(200)` | NOT NULL |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `unit` | `String(50)` | NOT NULL |
| `salePrice` | `Numeric(14, 2)` | NOT NULL |
| `minimumStock` | `Numeric(12, 3)` | NOT NULL |
| `isSellable` | `Boolean` | NOT NULL |
| `status` | `String(20)` | NOT NULL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |
| `productGroupID` | `BigInteger` | FK → inventory.productGroups.productGroupID |
| `variantLabel` | `String(200)` | Xem điều kiện trong model/SQL |
| `brand` | `String(150)` | Xem điều kiện trong model/SQL |
| `manufacturer` | `String(200)` | Xem điều kiện trong model/SQL |
| `countryOfOrigin` | `String(100)` | Xem điều kiện trong model/SQL |
| `imageUrl` | `String(500)` | Xem điều kiện trong model/SQL |
| `packageSize` | `String(150)` | Xem điều kiện trong model/SQL |
| `usageInstructions` | `Text` | Xem điều kiện trong model/SQL |
| `storageInstructions` | `Text` | Xem điều kiện trong model/SQL |
| `isFeatured` | `Boolean` | NOT NULL |
| `isPublished` | `Boolean` | NOT NULL |
| `onlineSalePolicy` | `String(30)` | NOT NULL |
| `isShippable` | `Boolean` | NOT NULL |

### MedicineProfile — inventory.medicineProfiles

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `medicineProfileID` | `BigInteger` | PK |
| `productID` | `BigInteger` | NOT NULL; UNIQUE; FK → inventory.products.productID |
| `activeIngredient` | `String(255)` | NOT NULL |
| `strength` | `String(150)` | NOT NULL |
| `dosageForm` | `String(100)` | NOT NULL |
| `requiresPrescription` | `Boolean` | NOT NULL |
| `indications` | `Text` | Xem điều kiện trong model/SQL |
| `contraindications` | `Text` | Xem điều kiện trong model/SQL |
| `sideEffects` | `Text` | Xem điều kiện trong model/SQL |
| `drugInteractions` | `Text` | Xem điều kiện trong model/SQL |
| `precautions` | `Text` | Xem điều kiện trong model/SQL |
| `dosageInstructions` | `Text` | Xem điều kiện trong model/SQL |
| `administrationRoute` | `String(100)` | Xem điều kiện trong model/SQL |
| `registrationNumber` | `String(100)` | Xem điều kiện trong model/SQL |
| `referenceSource` | `Text` | Xem điều kiện trong model/SQL |

### ProductSpecies — inventory.productSpecies

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `productID` | `BigInteger` | PK; FK → inventory.products.productID |
| `speciesID` | `BigInteger` | PK; FK → medical.species.speciesID |

### Supplier — inventory.suppliers

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `supplierID` | `BigInteger` | PK |
| `supplierCode` | `String(50)` | NOT NULL; UNIQUE |
| `name` | `String(200)` | NOT NULL |
| `phone` | `String(20)` | Xem điều kiện trong model/SQL |
| `email` | `String(255)` | Xem điều kiện trong model/SQL |
| `address` | `String(500)` | Xem điều kiện trong model/SQL |
| `taxCode` | `String(30)` | Xem điều kiện trong model/SQL |
| `contactPerson` | `String(150)` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### ProductPriceChange — inventory.productPriceChanges

Nguồn: [app/models/inventory.py](../app/models/inventory.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `priceChangeID` | `BigInteger` | PK |
| `productID` | `BigInteger` | NOT NULL; FK → inventory.products.productID |
| `oldPrice` | `Numeric(14, 2)` | Xem điều kiện trong model/SQL |
| `oldUnit` | `String(50)` | Xem điều kiện trong model/SQL |
| `newPrice` | `Numeric(14, 2)` | NOT NULL |
| `unit` | `String(50)` | NOT NULL |
| `changeType` | `String(20)` | NOT NULL |
| `changedAt` | `DateTime(timezone=True)` | NOT NULL |
| `changedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `reason` | `String(500)` | NOT NULL |

### StaffLeaveDay — clinic.staffLeaveDays

Nguồn: [app/models/leave_day.py](../app/models/leave_day.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `leaveDayID` | `BigInteger` | PK |
| `leaveID` | `BigInteger` | NOT NULL; FK → clinic.staffLeaves.leaveID |
| `scheduleID` | `BigInteger` | FK → clinic.workingSchedules.scheduleID |
| `workDate` | `Date` | NOT NULL |
| `startAt` | `DateTime(timezone=True)` | NOT NULL |
| `endAt` | `DateTime(timezone=True)` | NOT NULL |
| `morningStartTime` | `Time` | Xem điều kiện trong model/SQL |
| `morningEndTime` | `Time` | Xem điều kiện trong model/SQL |
| `afternoonStartTime` | `Time` | Xem điều kiện trong model/SQL |
| `afternoonEndTime` | `Time` | Xem điều kiện trong model/SQL |

### LeaveCoverage — clinic.leaveCoveragePlans

Nguồn: [app/models/leave_day.py](../app/models/leave_day.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `coverageID` | `BigInteger` | PK |
| `leaveDayID` | `BigInteger` | NOT NULL; FK → clinic.staffLeaveDays.leaveDayID |
| `requirementKey` | `String(50)` | NOT NULL |
| `serviceID` | `BigInteger` | FK → clinic.services.serviceID |
| `veterinarianID` | `BigInteger` | NOT NULL; FK → clinic.veterinarians.veterinarianID |
| `recordedByStaffID` | `BigInteger` | NOT NULL; FK → clinic.clinicStaff.staffID |
| `recordedAt` | `DateTime(timezone=True)` | NOT NULL |

### LeaveImpact — clinic.leaveImpacts

Nguồn: [app/models/leave_impact.py](../app/models/leave_impact.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `impactID` | `BigInteger` | PK |
| `leaveID` | `BigInteger` | NOT NULL; FK → clinic.staffLeaves.leaveID |
| `impactType` | `String(30)` | NOT NULL |
| `appointmentID` | `BigInteger` | FK → booking.appointments.appointmentID |
| `scheduleID` | `BigInteger` | FK → clinic.workingSchedules.scheduleID |
| `status` | `String(20)` | NOT NULL |
| `handledByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `resolutionNote` | `String(500)` | Xem điều kiện trong model/SQL |
| `resolvedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |

### MedicalVisit — medical.medicalVisits

Nguồn: [app/models/medical_visit.py](../app/models/medical_visit.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `visitID` | `BigInteger` | PK |
| `appointmentID` | `BigInteger` | UNIQUE; FK → booking.appointments.appointmentID |
| `petID` | `BigInteger` | NOT NULL; FK → medical.pets.petID |
| `visitDate` | `Date` | NOT NULL |
| `visitCode` | `String(30)` | NOT NULL; UNIQUE |
| `chiefComplaint` | `Text` | NOT NULL |
| `symptoms` | `Text` | Xem điều kiện trong model/SQL |
| `weightKg` | `Numeric(8, 3)` | Xem điều kiện trong model/SQL |
| `temperatureC` | `Numeric(5, 2)` | Xem điều kiện trong model/SQL |
| `heartRate` | `Integer` | Xem điều kiện trong model/SQL |
| `respiratoryRate` | `Integer` | Xem điều kiện trong model/SQL |
| `clinicalExamination` | `Text` | Xem điều kiện trong model/SQL |
| `preliminaryDiagnosis` | `Text` | Xem điều kiện trong model/SQL |
| `finalDiagnosis` | `Text` | Xem điều kiện trong model/SQL |
| `treatmentPlan` | `Text` | Xem điều kiện trong model/SQL |
| `careInstructions` | `Text` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |
| `startedAt` | `DateTime(timezone=True)` | NOT NULL |
| `completedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### VisitVeterinarian — medical.visitVeterinarians

Nguồn: [app/models/medical_visit.py](../app/models/medical_visit.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `visitID` | `BigInteger` | PK; FK → medical.medicalVisits.visitID |
| `veterinarianID` | `BigInteger` | PK; FK → clinic.veterinarians.veterinarianID |
| `participationRole` | `String(20)` | NOT NULL |
| `assignedAt` | `DateTime(timezone=True)` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |

### PetWeightHistory — medical.petWeightHistory

Nguồn: [app/models/medical_visit.py](../app/models/medical_visit.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `weightID` | `BigInteger` | PK |
| `petID` | `BigInteger` | NOT NULL; FK → medical.pets.petID |
| `weightKg` | `Numeric(8, 3)` | NOT NULL |
| `measuredAt` | `DateTime(timezone=True)` | NOT NULL |
| `recordedByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `note` | `Text` | Xem điều kiện trong model/SQL |

### Notification — notification.notifications

Nguồn: [app/models/notification.py](../app/models/notification.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `notificationID` | `BigInteger` | PK |
| `userID` | `BigInteger` | NOT NULL; FK → auth.users.userID |
| `type` | `String(50)` | NOT NULL |
| `title` | `String(200)` | NOT NULL |
| `content` | `Text` | NOT NULL |
| `referenceType` | `String(50)` | Xem điều kiện trong model/SQL |
| `referenceID` | `BigInteger` | Xem điều kiện trong model/SQL |
| `isRead` | `Boolean` | NOT NULL |
| `readAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |

### OwnerProfile — medical.ownerProfiles

Nguồn: [app/models/owner_profile.py](../app/models/owner_profile.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `ownerID` | `BigInteger` | PK |
| `userID` | `BigInteger` | NOT NULL; UNIQUE; FK → auth.users.userID |
| `address` | `Text` | Xem điều kiện trong model/SQL |
| `emergencyPhone` | `String(20)` | Xem điều kiện trong model/SQL |
| `allowPublicPhone` | `Boolean` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |

### Permission — auth.permissions

Nguồn: [app/models/permission.py](../app/models/permission.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `permissionID` | `BigInteger` | PK |
| `permissionCode` | `String(100)` | NOT NULL; UNIQUE |
| `name` | `String(150)` | NOT NULL |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `module` | `String(50)` | NOT NULL |
| `isActive` | `Boolean` | NOT NULL |

### Pet — medical.pets

Nguồn: [app/models/pet.py](../app/models/pet.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `petID` | `BigInteger` | PK |
| `ownerID` | `BigInteger` | FK → medical.ownerProfiles.ownerID |
| `speciesID` | `BigInteger` | FK → medical.species.speciesID |
| `breedID` | `BigInteger` | Xem điều kiện trong model/SQL |
| `isTemporary` | `Boolean` | NOT NULL |
| `temporaryContactName` | `String(150)` | Xem điều kiện trong model/SQL |
| `temporaryContactPhone` | `String(30)` | Xem điều kiện trong model/SQL |
| `name` | `String(150)` | NOT NULL |
| `petCode` | `String(30)` | NOT NULL; UNIQUE |
| `sex` | `String(10)` | NOT NULL |
| `dateOfBirth` | `Date` | Xem điều kiện trong model/SQL |
| `color` | `String(100)` | Xem điều kiện trong model/SQL |
| `sterilized` | `Boolean` | Xem điều kiện trong model/SQL |
| `microchipNumber` | `String(100)` | UNIQUE |
| `photoUrl` | `Text` | Xem điều kiện trong model/SQL |
| `allergies` | `Text` | Xem điều kiện trong model/SQL |
| `chronicConditions` | `Text` | Xem điều kiện trong model/SQL |
| `publicToken` | `String(128)` | NOT NULL; UNIQUE |
| `status` | `String(20)` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### Prescription — medical.prescriptions

Nguồn: [app/models/prescription.py](../app/models/prescription.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `prescriptionID` | `BigInteger` | PK |
| `visitID` | `BigInteger` | NOT NULL; FK → medical.medicalVisits.visitID |
| `veterinarianID` | `BigInteger` | NOT NULL; FK → clinic.veterinarians.veterinarianID |
| `prescriptionNumber` | `String(30)` | NOT NULL; UNIQUE |
| `prescribedAt` | `DateTime(timezone=True)` | NOT NULL |
| `generalInstruction` | `Text` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |

### PrescriptionItem — medical.prescriptionItems

Nguồn: [app/models/prescription.py](../app/models/prescription.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `prescriptionItemID` | `BigInteger` | PK |
| `prescriptionID` | `BigInteger` | NOT NULL; FK → medical.prescriptions.prescriptionID |
| `productID` | `BigInteger` | NOT NULL |
| `quantity` | `Numeric(12, 3)` | NOT NULL |
| `dose` | `String(150)` | NOT NULL |
| `frequency` | `String(150)` | NOT NULL |
| `durationDays` | `Integer` | NOT NULL |
| `route` | `String(100)` | NOT NULL |
| `instruction` | `Text` | Xem điều kiện trong model/SQL |

### Vaccine — medical.vaccines

Nguồn: [app/models/preventive_care.py](../app/models/preventive_care.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `vaccineID` | `BigInteger` | PK |
| `stockProductID` | `BigInteger` | FK → inventory.products.productID |
| `name` | `String(200)` | NOT NULL |
| `manufacturer` | `String(200)` | Xem điều kiện trong model/SQL |
| `targetDisease` | `Text` | NOT NULL |
| `recommendedIntervalDays` | `Integer` | Xem điều kiện trong model/SQL |
| `isActive` | `Boolean` | NOT NULL |

### VaccinationRecord — medical.vaccinationRecords

Nguồn: [app/models/preventive_care.py](../app/models/preventive_care.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `vaccinationID` | `BigInteger` | PK |
| `petID` | `BigInteger` | NOT NULL; FK → medical.pets.petID |
| `visitID` | `BigInteger` | FK → medical.medicalVisits.visitID |
| `vaccineID` | `BigInteger` | NOT NULL; FK → medical.vaccines.vaccineID |
| `veterinarianID` | `BigInteger` | NOT NULL; FK → clinic.veterinarians.veterinarianID |
| `vaccinationDate` | `Date` | NOT NULL |
| `dose` | `String(150)` | NOT NULL |
| `lotNumber` | `String(100)` | Xem điều kiện trong model/SQL |
| `nextDueDate` | `Date` | Xem điều kiện trong model/SQL |
| `reaction` | `Text` | Xem điều kiện trong model/SQL |
| `note` | `Text` | Xem điều kiện trong model/SQL |
| `stockBatchID` | `BigInteger` | FK → inventory.productBatches.batchID |
| `stockQuantity` | `Numeric(12, 3)` | Xem điều kiện trong model/SQL |
| `stockUnitPrice` | `Numeric(14, 2)` | Xem điều kiện trong model/SQL |
| `stockName` | `String(200)` | Xem điều kiện trong model/SQL |

### FollowUp — medical.followUps

Nguồn: [app/models/preventive_care.py](../app/models/preventive_care.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `followUpID` | `BigInteger` | PK |
| `visitID` | `BigInteger` | NOT NULL; FK → medical.medicalVisits.visitID |
| `petID` | `BigInteger` | NOT NULL; FK → medical.pets.petID |
| `veterinarianID` | `BigInteger` | FK → clinic.veterinarians.veterinarianID |
| `scheduledDate` | `Date` | NOT NULL |
| `reason` | `Text` | NOT NULL |
| `note` | `Text` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |
| `appointmentID` | `BigInteger` | FK → booking.appointments.appointmentID |

### ServicePrice — clinic.servicePrices

Nguồn: [app/models/pricing.py](../app/models/pricing.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `servicePriceID` | `BigInteger` | PK |
| `serviceID` | `BigInteger` | NOT NULL; FK → clinic.services.serviceID |
| `price` | `Numeric(14, 2)` | NOT NULL |
| `effectiveFrom` | `DateTime(timezone=True)` | NOT NULL |
| `effectiveTo` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `isCancelled` | `Boolean` | NOT NULL |
| `createdByStaffID` | `BigInteger` | FK → clinic.clinicStaff.staffID |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `reason` | `String(500)` | NOT NULL |

### PerformedService — medical.performedServices

Nguồn: [app/models/pricing.py](../app/models/pricing.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `performedServiceID` | `BigInteger` | PK |
| `visitID` | `BigInteger` | NOT NULL; FK → medical.medicalVisits.visitID |
| `serviceID` | `BigInteger` | NOT NULL; FK → clinic.services.serviceID |
| `diagnosticOrderID` | `BigInteger` | UNIQUE; FK → medical.diagnosticOrders.diagnosticOrderID |
| `sourceType` | `String(20)` | NOT NULL |
| `sourceID` | `BigInteger` | NOT NULL |
| `performedAt` | `DateTime(timezone=True)` | NOT NULL |
| `servicePriceID` | `BigInteger` | NOT NULL; FK → clinic.servicePrices.servicePriceID |
| `unitPriceSnapshot` | `Numeric(14, 2)` | NOT NULL |
| `quantity` | `Integer` | NOT NULL |
| `performedByStaffID` | `BigInteger` | NOT NULL; FK → clinic.clinicStaff.staffID |

### QueueEntry — booking.queueEntries

Nguồn: [app/models/queue_entry.py](../app/models/queue_entry.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `queueEntryID` | `BigInteger` | PK |
| `appointmentID` | `BigInteger` | NOT NULL; UNIQUE; FK → booking.appointments.appointmentID |
| `queueDate` | `Date` | NOT NULL |
| `queueNumber` | `Integer` | NOT NULL |
| `checkedInAt` | `DateTime(timezone=True)` | NOT NULL |
| `calledAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `startedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `completedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `status` | `String(20)` | NOT NULL |

### Role — auth.roles

Nguồn: [app/models/role.py](../app/models/role.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `roleID` | `BigInteger` | PK |
| `roleCode` | `String(50)` | NOT NULL; UNIQUE |
| `name` | `String(100)` | NOT NULL |
| `description` | `Text` | Xem điều kiện trong model/SQL |
| `isActive` | `Boolean` | NOT NULL |

### RolePermission — auth.rolePermissions

Nguồn: [app/models/role_permission.py](../app/models/role_permission.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `roleID` | `BigInteger` | PK; FK → auth.roles.roleID |
| `permissionID` | `BigInteger` | PK; FK → auth.permissions.permissionID |

### ScheduleTeam — clinic.scheduleTeams

Nguồn: [app/models/schedule_team.py](../app/models/schedule_team.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `teamID` | `BigInteger` | PK |
| `name` | `String(150)` | NOT NULL; UNIQUE |
| `anchorMonday` | `Date` | NOT NULL |
| `morningStartTime` | `Time` | NOT NULL |
| `morningEndTime` | `Time` | NOT NULL |
| `afternoonStartTime` | `Time` | NOT NULL |
| `afternoonEndTime` | `Time` | NOT NULL |
| `isActive` | `Boolean` | NOT NULL |
| `note` | `String(2000)` | Xem điều kiện trong model/SQL |

### ScheduleTeamRule — clinic.scheduleTeamRules

Nguồn: [app/models/schedule_team.py](../app/models/schedule_team.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `ruleID` | `BigInteger` | PK |
| `teamID` | `BigInteger` | NOT NULL; FK → clinic.scheduleTeams.teamID |
| `veterinarianID` | `BigInteger` | NOT NULL; FK → clinic.veterinarians.veterinarianID |
| `weekParity` | `Integer` | NOT NULL |
| `weekday` | `Integer` | NOT NULL |
| `isEmergencyLead` | `Boolean` | NOT NULL |

### Species — medical.species

Nguồn: [app/models/species.py](../app/models/species.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `speciesID` | `BigInteger` | PK |
| `name` | `String(100)` | NOT NULL; UNIQUE |
| `isActive` | `Boolean` | NOT NULL |

### ProductBatch — inventory.productBatches

Nguồn: [app/models/stock.py](../app/models/stock.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `batchID` | `BigInteger` | PK |
| `productID` | `BigInteger` | NOT NULL; FK → inventory.products.productID |
| `supplierID` | `BigInteger` | NOT NULL; FK → inventory.suppliers.supplierID |
| `lotNumber` | `String(100)` | NOT NULL |
| `manufacturedDate` | `Date` | NOT NULL |
| `expiryDate` | `Date` | Xem điều kiện trong model/SQL |
| `purchasePrice` | `Numeric(14, 2)` | NOT NULL |
| `initialQuantity` | `Numeric(12, 3)` | NOT NULL |
| `receivedAt` | `DateTime(timezone=True)` | NOT NULL |
| `status` | `String(20)` | NOT NULL |

### InventoryTransaction — inventory.inventoryTransactions

Nguồn: [app/models/stock.py](../app/models/stock.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `transactionID` | `BigInteger` | PK |
| `batchID` | `BigInteger` | NOT NULL; FK → inventory.productBatches.batchID |
| `transactionType` | `String(30)` | NOT NULL |
| `quantityChange` | `Numeric(12, 3)` | NOT NULL |
| `referenceType` | `String(50)` | NOT NULL |
| `referenceID` | `BigInteger` | Xem điều kiện trong model/SQL |
| `reason` | `Text` | Xem điều kiện trong model/SQL |
| `performedByStaffID` | `BigInteger` | NOT NULL; FK → clinic.clinicStaff.staffID |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `operationKey` | `String(64)` | NOT NULL |
| `prescriptionItemID` | `BigInteger` | FK → medical.prescriptionItems.prescriptionItemID |

### User — auth.users

Nguồn: [app/models/user.py](../app/models/user.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `userID` | `BigInteger` | PK |
| `email` | `String(255)` | NOT NULL; UNIQUE |
| `passwordHash` | `String(255)` | NOT NULL |
| `fullName` | `String(150)` | NOT NULL |
| `phone` | `String(20)` | Xem điều kiện trong model/SQL |
| `avatarUrl` | `Text` | Xem điều kiện trong model/SQL |
| `status` | `String(30)` | NOT NULL |
| `lastLoginAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `updatedAt` | `DateTime(timezone=True)` | NOT NULL |

### UserRole — auth.userRoles

Nguồn: [app/models/user_role.py](../app/models/user_role.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `userID` | `BigInteger` | PK; FK → auth.users.userID |
| `roleID` | `BigInteger` | PK; FK → auth.roles.roleID |
| `assignedAt` | `DateTime(timezone=True)` | NOT NULL |

### VerificationToken — auth.verificationTokens

Nguồn: [app/models/verification_token.py](../app/models/verification_token.py).

| Thuộc tính | Kiểu khai báo | Khóa/điều kiện chính |
| --- | --- | --- |
| `verificationTokenID` | `BigInteger` | PK |
| `userID` | `BigInteger` | NOT NULL; FK → auth.users.userID |
| `purpose` | `String(30)` | NOT NULL |
| `tokenHash` | `String(255)` | NOT NULL |
| `expiresAt` | `DateTime(timezone=True)` | NOT NULL |
| `usedAt` | `DateTime(timezone=True)` | Xem điều kiện trong model/SQL |
| `createdAt` | `DateTime(timezone=True)` | NOT NULL |
| `failedAttempts` | `Integer` | NOT NULL |

Số lớp ORM có tên bảng được đối chiếu: **54**. Các thuộc tính relationship, hybrid property và kiểm tra service không được liệt kê như cột vật lý.

<a id="s19"></a>
## 19. Danh mục endpoint đang đăng ký

Danh mục được đọc từ `app.url_map` sau `create_app()` với scheduler tắt, không gửi request ghi dữ liệu và không gọi webhook thật. Không liệt kê HEAD/OPTIONS tự động hoặc route static. Decorator là khai báo trực tiếp trên hàm; route còn có kiểm tra bên trong hoặc service nên ô không có decorator quyền không được hiểu là luôn công khai.

| Blueprint | URL prefix |
| --- | --- |
| `main` | `(khai báo trên từng route)` |
| `auth` | `/auth` |
| `admin` | `/admin` |
| `account` | `/account` |
| `pets` | `/pets` |
| `receptionist` | `/receptionist` |
| `veterinarian` | `/veterinarian` |
| `booking` | `/booking` |
| `notifications` | `/notifications` |
| `manager` | `/manager` |
| `shop` | `/shop` |
| `sepay_webhook` | `(khai báo trên từng route)` |
| `ghn_webhook` | `(khai báo trên từng route)` |

### account — 5 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/account/invoices` | `account.invoices` | [app/account/invoices.py :: invoices()](../app/account/invoices.py) | `role_required('PET_OWNER')`; `permission_required('OWNER_INVOICE_VIEW')` |
| `GET` | `/account/invoices/<int:invoice_id>` | `account.invoice_detail` | [app/account/invoices.py :: invoice_detail()](../app/account/invoices.py) | `role_required('PET_OWNER')`; `permission_required('OWNER_INVOICE_VIEW')` |
| `GET` | `/account/invoices/<int:invoice_id>/adjustments/<int:adjustment_id>/pdf` | `account.invoice_adjustment_pdf` | [app/account/invoices.py :: invoice_adjustment_pdf()](../app/account/invoices.py) | `role_required('PET_OWNER')`; `permission_required('OWNER_INVOICE_VIEW')` |
| `GET` | `/account/invoices/<int:invoice_id>/pdf` | `account.invoice_pdf` | [app/account/invoices.py :: invoice_pdf()](../app/account/invoices.py) | `role_required('PET_OWNER')`; `permission_required('OWNER_INVOICE_VIEW')` |
| `GET,POST` | `/account/profile` | `account.profile` | [app/account/routes.py :: profile()](../app/account/routes.py) | `login_required` |

### admin — 15 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/admin/` | `admin.dashboard` | [app/admin/routes.py :: dashboard()](../app/admin/routes.py) | `role_required('SYSTEM_ADMIN')` |
| `GET` | `/admin/access-overview` | `admin.access_overview` | [app/admin/routes.py :: access_overview()](../app/admin/routes.py) | `permission_required('ROLE_VIEW', 'PERMISSION_VIEW')` |
| `GET` | `/admin/audit` | `admin.system_audit` | [app/admin/routes.py :: system_audit()](../app/admin/routes.py) | `role_required('SYSTEM_ADMIN')` |
| `GET` | `/admin/permissions` | `admin.permissions` | [app/admin/routes.py :: permissions()](../app/admin/routes.py) | `permission_required('PERMISSION_VIEW')` |
| `GET` | `/admin/permissions/<int:permission_id>` | `admin.permission_detail` | [app/admin/routes.py :: permission_detail()](../app/admin/routes.py) | `permission_required('PERMISSION_VIEW')` |
| `GET` | `/admin/roles` | `admin.roles` | [app/admin/routes.py :: roles()](../app/admin/routes.py) | `permission_required('ROLE_VIEW')` |
| `GET` | `/admin/roles/<int:role_id>` | `admin.role_detail` | [app/admin/routes.py :: role_detail()](../app/admin/routes.py) | `permission_required('ROLE_VIEW')` |
| `GET` | `/admin/users` | `admin.users` | [app/admin/routes.py :: users()](../app/admin/routes.py) | `permission_required('USER_VIEW')` |
| `GET,POST` | `/admin/users/<int:user_id>` | `admin.user_detail` | [app/admin/routes.py :: user_detail()](../app/admin/routes.py) | `login_required` |
| `GET` | `/admin/users/<int:user_id>/activity` | `admin.user_activity` | [app/admin/routes.py :: user_activity()](../app/admin/routes.py) | `permission_required('USER_VIEW')` |
| `POST` | `/admin/users/<int:user_id>/avatar` | `admin.update_user_avatar` | [app/admin/routes.py :: update_user_avatar()](../app/admin/routes.py) | `permission_required('USER_UPDATE')` |
| `POST` | `/admin/users/<int:user_id>/password` | `admin.update_user_password` | [app/admin/routes.py :: update_user_password()](../app/admin/routes.py) | `login_required`; `role_required('SYSTEM_ADMIN')` |
| `POST` | `/admin/users/<int:user_id>/roles` | `admin.update_user_roles` | [app/admin/routes.py :: update_user_roles()](../app/admin/routes.py) | `permission_required('USER_ROLE_ASSIGN')` |
| `POST` | `/admin/users/<int:user_id>/status` | `admin.update_user_status` | [app/admin/routes.py :: update_user_status()](../app/admin/routes.py) | `permission_required('USER_STATUS_UPDATE')` |
| `GET,POST` | `/admin/users/create` | `admin.create_user` | [app/admin/routes.py :: create_user()](../app/admin/routes.py) | `permission_required('USER_CREATE')` |

### auth — 16 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET,POST` | `/auth/customer-activation` | `auth.customer_activation` | [app/auth/routes.py :: customer_activation()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/auth/customer-activation/expired` | `auth.customer_activation_expired` | [app/auth/routes.py :: customer_activation_expired()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `POST` | `/auth/customer-activation/new-link` | `auth.request_new_activation_link` | [app/auth/routes.py :: request_new_activation_link()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `POST` | `/auth/customer-activation/resend` | `auth.resend_customer_activation` | [app/auth/routes.py :: resend_customer_activation()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/forgot-password` | `auth.forgot_password` | [app/auth/routes.py :: forgot_password()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `POST` | `/auth/forgot-password/resend` | `auth.resend_reset_otp` | [app/auth/routes.py :: resend_reset_otp()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/forgot-password/verify` | `auth.verify_reset_otp` | [app/auth/routes.py :: verify_reset_otp()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/login` | `auth.login` | [app/auth/routes.py :: login()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `POST` | `/auth/logout` | `auth.logout` | [app/auth/routes.py :: logout()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/register` | `auth.register` | [app/auth/routes.py :: register()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/auth/register-success` | `auth.register_success` | [app/auth/routes.py :: register_success()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `POST` | `/auth/resend-verification` | `auth.resend_verification` | [app/auth/routes.py :: resend_verification()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/reset-password` | `auth.reset_password` | [app/auth/routes.py :: reset_password()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/auth/reset-password/success` | `auth.reset_password_success` | [app/auth/routes.py :: reset_password_success()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/verify-email` | `auth.verify_email` | [app/auth/routes.py :: verify_email()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/auth/working-role` | `auth.choose_working_role` | [app/auth/routes.py :: choose_working_role()](../app/auth/routes.py) | Kiểm tra thêm trong route/service |

### booking — 13 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/booking/appointments` | `booking.my_appointments` | [app/booking/routes.py :: my_appointments()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `GET` | `/booking/appointments/<int:appointment_id>` | `booking.appointment_detail` | [app/booking/routes.py :: appointment_detail()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `POST` | `/booking/appointments/<int:appointment_id>/cancel` | `booking.cancel_appointment` | [app/booking/routes.py :: cancel_appointment()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `POST` | `/booking/appointments/<int:appointment_id>/cancel-request` | `booking.submit_cancel_request` | [app/booking/routes.py :: submit_cancel_request()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `POST` | `/booking/appointments/<int:appointment_id>/cancel-request/withdraw` | `booking.withdraw_cancel_request` | [app/booking/routes.py :: withdraw_cancel_request()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `GET,POST` | `/booking/appointments/<int:appointment_id>/edit` | `booking.edit_appointment` | [app/booking/routes.py :: edit_appointment()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `POST` | `/booking/appointments/<int:appointment_id>/proposal/<int:request_id>/respond/<action>` | `booking.respond_change_proposal` | [app/booking/routes.py :: respond_change_proposal()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `POST` | `/booking/appointments/<int:appointment_id>/requests/<int:request_id>/withdraw` | `booking.withdraw_reschedule` | [app/booking/routes.py :: withdraw_reschedule()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `GET` | `/booking/appointments/<int:appointment_id>/reschedule-options` | `booking.owner_reschedule_options` | [app/booking/routes.py :: owner_reschedule_options()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `POST` | `/booking/appointments/<int:appointment_id>/reschedule-request` | `booking.submit_reschedule_request` | [app/booking/routes.py :: submit_reschedule_request()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `GET` | `/booking/appointments/availability` | `booking.appointment_availability` | [app/booking/routes.py :: appointment_availability()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `GET,POST` | `/booking/appointments/create` | `booking.create_appointment` | [app/booking/routes.py :: create_appointment()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |
| `GET` | `/booking/appointments/price-quote` | `booking.price_quote` | [app/booking/routes.py :: price_quote()](../app/booking/routes.py) | `login_required`; `permission_required('OWNER_APPOINTMENT_MANAGE')` |

### ghn_webhook — 1 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `POST` | `/webhooks/ghn` | `ghn_webhook.ghn_webhook` | [app/shop/ghn.py :: ghn_webhook()](../app/shop/ghn.py) | Kiểm tra thêm trong route/service |

### main — 5 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/` | `main.home` | [app/main/routes.py :: home()](../app/main/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/about` | `main.about` | [app/main/routes.py :: about()](../app/main/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/contact` | `main.contact` | [app/main/routes.py :: contact()](../app/main/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/doctors` | `main.doctors` | [app/main/routes.py :: doctors()](../app/main/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/services` | `main.services` | [app/main/routes.py :: services()](../app/main/routes.py) | Kiểm tra thêm trong route/service |

### manager — 80 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/manager/` | `manager.dashboard` | [app/manager/routes.py :: dashboard()](../app/manager/routes.py) | `manager_required('QLPK_DASHBOARD_VIEW')` |
| `GET` | `/manager/appointments` | `manager.manager_appointments` | [app/manager/leave_routes.py :: manager_appointments()](../app/manager/leave_routes.py) | `leave_required('QLPK_APPOINTMENT_VIEW')` |
| `GET,POST` | `/manager/appointments/<int:appointment_id>` | `manager.manager_appointment_detail` | [app/manager/leave_routes.py :: manager_appointment_detail()](../app/manager/leave_routes.py) | `leave_required('QLPK_APPOINTMENT_VIEW')` |
| `GET` | `/manager/dashboard` | `manager.dashboard` | [app/manager/routes.py :: dashboard()](../app/manager/routes.py) | `manager_required('QLPK_DASHBOARD_VIEW')` |
| `GET` | `/manager/inventory/categories` | `manager.inventory_categories` | [app/manager/inventory_routes.py :: inventory_categories()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_INVENTORY_VIEW')` |
| `GET,POST` | `/manager/inventory/categories/<int:category_id>/edit` | `manager.inventory_category_edit` | [app/manager/inventory_routes.py :: inventory_category_edit()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_PRODUCT_MANAGE')` |
| `GET,POST` | `/manager/inventory/categories/create` | `manager.inventory_category_edit` | [app/manager/inventory_routes.py :: inventory_category_edit()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_PRODUCT_MANAGE')` |
| `GET` | `/manager/inventory/products` | `manager.inventory_products` | [app/manager/inventory_routes.py :: inventory_products()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_INVENTORY_VIEW')` |
| `GET` | `/manager/inventory/products/<int:product_id>` | `manager.inventory_product_detail` | [app/manager/inventory_routes.py :: inventory_product_detail()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_INVENTORY_VIEW')` |
| `GET,POST` | `/manager/inventory/products/<int:product_id>/edit` | `manager.inventory_product_edit` | [app/manager/inventory_routes.py :: inventory_product_edit()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_PRODUCT_MANAGE')` |
| `GET` | `/manager/inventory/products/<int:product_id>/prices` | `manager.inventory_product_prices` | [app/manager/inventory_routes.py :: inventory_product_prices()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_INVENTORY_VIEW')` |
| `GET,POST` | `/manager/inventory/products/create` | `manager.inventory_product_edit` | [app/manager/inventory_routes.py :: inventory_product_edit()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_PRODUCT_MANAGE')` |
| `GET` | `/manager/inventory/suppliers` | `manager.inventory_suppliers` | [app/manager/inventory_routes.py :: inventory_suppliers()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_INVENTORY_VIEW')` |
| `GET` | `/manager/inventory/suppliers/<int:supplier_id>` | `manager.inventory_supplier_detail` | [app/manager/inventory_routes.py :: inventory_supplier_detail()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_INVENTORY_VIEW')` |
| `GET,POST` | `/manager/inventory/suppliers/<int:supplier_id>/edit` | `manager.inventory_supplier_edit` | [app/manager/inventory_routes.py :: inventory_supplier_edit()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_SUPPLIER_MANAGE')` |
| `GET,POST` | `/manager/inventory/suppliers/create` | `manager.inventory_supplier_edit` | [app/manager/inventory_routes.py :: inventory_supplier_edit()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_SUPPLIER_MANAGE')` |
| `GET,POST` | `/manager/inventory/vaccine-links` | `manager.inventory_vaccine_links` | [app/manager/inventory_routes.py :: inventory_vaccine_links()](../app/manager/inventory_routes.py) | `inventory_required('QLPK_PRODUCT_MANAGE')` |
| `GET` | `/manager/leave-impacts` | `manager.leave_impacts` | [app/manager/leave_routes.py :: leave_impacts()](../app/manager/leave_routes.py) | `leave_required('QLPK_LEAVE_VIEW')` |
| `POST` | `/manager/leave-impacts/<int:impact_id>` | `manager.impact_update` | [app/manager/leave_routes.py :: impact_update()](../app/manager/leave_routes.py) | `leave_required('QLPK_LEAVE_REVIEW')` |
| `GET` | `/manager/leaves` | `manager.leaves` | [app/manager/leave_routes.py :: leaves()](../app/manager/leave_routes.py) | `leave_required('QLPK_LEAVE_VIEW')` |
| `GET` | `/manager/leaves/<int:leave_id>` | `manager.leave_detail` | [app/manager/leave_routes.py :: leave_detail()](../app/manager/leave_routes.py) | `leave_required('QLPK_LEAVE_VIEW')` |
| `POST` | `/manager/leaves/<int:leave_id>/review` | `manager.leave_review` | [app/manager/leave_routes.py :: leave_review()](../app/manager/leave_routes.py) | `leave_required('QLPK_LEAVE_REVIEW')` |
| `GET,POST` | `/manager/leaves/emergency` | `manager.emergency_leave_create` | [app/manager/leave_routes.py :: emergency_leave_create()](../app/manager/leave_routes.py) | `leave_required('QLPK_LEAVE_EMERGENCY')` |
| `POST` | `/manager/logout` | `manager.logout` | [app/manager/routes.py :: logout()](../app/manager/routes.py) | `login_required` |
| `GET` | `/manager/prices` | `manager.prices` | [app/manager/service_routes.py :: prices()](../app/manager/service_routes.py) | `catalog_required('QLPK_PRICE_MANAGE')` |
| `GET` | `/manager/reports` | `manager.reports` | [app/manager/report_routes.py :: reports()](../app/manager/report_routes.py) | `manager_required('QLPK_REPORT_VIEW')` |
| `GET` | `/manager/reports/<kind>` | `manager.report_detail` | [app/manager/report_routes.py :: report_detail()](../app/manager/report_routes.py) | `manager_required('QLPK_REPORT_VIEW')` |
| `GET` | `/manager/reports/<kind>/export` | `manager.report_export` | [app/manager/report_routes.py :: report_export()](../app/manager/report_routes.py) | `manager_required('QLPK_REPORT_VIEW')` |
| `GET` | `/manager/schedule-teams` | `manager.schedule_teams` | [app/manager/schedule_routes.py :: schedule_teams()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_TEAM_MANAGE', teams=True)` |
| `GET,POST` | `/manager/schedule-teams/<int:team_id>/edit` | `manager.schedule_team_edit` | [app/manager/schedule_routes.py :: schedule_team_edit()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_TEAM_MANAGE', teams=True)` |
| `POST` | `/manager/schedule-teams/<int:team_id>/preview` | `manager.schedule_team_preview` | [app/manager/schedule_routes.py :: schedule_team_preview()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_TEAM_MANAGE', teams=True)` |
| `POST` | `/manager/schedule-teams/<int:team_id>/rules` | `manager.schedule_team_rule` | [app/manager/schedule_routes.py :: schedule_team_rule()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_TEAM_MANAGE', teams=True)` |
| `POST` | `/manager/schedule-teams/<int:team_id>/rules/<int:rule_id>/remove` | `manager.schedule_team_rule` | [app/manager/schedule_routes.py :: schedule_team_rule()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_TEAM_MANAGE', teams=True)` |
| `GET,POST` | `/manager/schedule-teams/create` | `manager.schedule_team_edit` | [app/manager/schedule_routes.py :: schedule_team_edit()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_TEAM_MANAGE', teams=True)` |
| `GET` | `/manager/schedules` | `manager.schedules` | [app/manager/schedule_routes.py :: schedules()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_SCHEDULE_VIEW')` |
| `POST` | `/manager/schedules/apply` | `manager.schedule_apply` | [app/manager/schedule_routes.py :: schedule_apply()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_SCHEDULE_MANAGE')` |
| `GET,POST` | `/manager/schedules/copy` | `manager.schedule_copy` | [app/manager/schedule_routes.py :: schedule_copy()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_SCHEDULE_MANAGE')` |
| `GET,POST` | `/manager/schedules/edit` | `manager.schedule_edit` | [app/manager/schedule_routes.py :: schedule_edit()](../app/manager/schedule_routes.py) | `schedule_required('QLPK_SCHEDULE_MANAGE')` |
| `GET` | `/manager/service-categories` | `manager.service_categories` | [app/manager/service_routes.py :: service_categories()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_VIEW')` |
| `GET,POST` | `/manager/service-categories/<int:category_id>/edit` | `manager.category_edit` | [app/manager/service_routes.py :: category_edit()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_MANAGE')` |
| `GET,POST` | `/manager/service-categories/create` | `manager.category_edit` | [app/manager/service_routes.py :: category_edit()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_MANAGE')` |
| `GET` | `/manager/services` | `manager.services` | [app/manager/service_routes.py :: services()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_VIEW')` |
| `GET` | `/manager/services/<int:service_id>` | `manager.service_detail` | [app/manager/service_routes.py :: service_detail()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_VIEW')` |
| `POST` | `/manager/services/<int:service_id>/doctors` | `manager.service_doctors` | [app/manager/service_routes.py :: service_doctors()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_MANAGE')` |
| `GET,POST` | `/manager/services/<int:service_id>/edit` | `manager.service_edit` | [app/manager/service_routes.py :: service_edit()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_MANAGE')` |
| `POST` | `/manager/services/<int:service_id>/prices` | `manager.price_create` | [app/manager/service_routes.py :: price_write()](../app/manager/service_routes.py) | `catalog_required('QLPK_PRICE_MANAGE')` |
| `GET` | `/manager/services/<int:service_id>/prices` | `manager.service_prices` | [app/manager/service_routes.py :: service_prices()](../app/manager/service_routes.py) | `catalog_required('QLPK_PRICE_MANAGE')` |
| `POST` | `/manager/services/<int:service_id>/prices/<int:price_id>/cancel` | `manager.price_cancel` | [app/manager/service_routes.py :: price_write()](../app/manager/service_routes.py) | `catalog_required('QLPK_PRICE_MANAGE')` |
| `POST` | `/manager/services/<int:service_id>/prices/<int:price_id>/edit` | `manager.price_update` | [app/manager/service_routes.py :: price_write()](../app/manager/service_routes.py) | `catalog_required('QLPK_PRICE_MANAGE')` |
| `GET,POST` | `/manager/services/create` | `manager.service_edit` | [app/manager/service_routes.py :: service_edit()](../app/manager/service_routes.py) | `catalog_required('QLPK_SERVICE_MANAGE')` |
| `GET` | `/manager/shop-orders` | `manager.shop_order_list` | [app/manager/shop_order_routes.py :: shop_order_list()](../app/manager/shop_order_routes.py) | `manager_required('QLPK_REPORT_VIEW')` |
| `GET` | `/manager/shop-orders/<int:oid>` | `manager.shop_order_detail` | [app/manager/shop_order_routes.py :: shop_order_detail()](../app/manager/shop_order_routes.py) | `manager_required('QLPK_REPORT_VIEW')` |
| `GET` | `/manager/shop-orders/export` | `manager.shop_order_export` | [app/manager/shop_order_routes.py :: shop_order_export()](../app/manager/shop_order_routes.py) | `manager_required('QLPK_REPORT_VIEW')` |
| `GET` | `/manager/specialties` | `manager.specialties` | [app/manager/staff_routes.py :: specialties()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_VIEW')` |
| `GET,POST` | `/manager/specialties/<int:specialty_id>/edit` | `manager.specialty_edit` | [app/manager/staff_routes.py :: specialty_edit()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `POST` | `/manager/specialties/<int:specialty_id>/status` | `manager.specialty_status` | [app/manager/staff_routes.py :: specialty_status()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `GET,POST` | `/manager/specialties/create` | `manager.specialty_edit` | [app/manager/staff_routes.py :: specialty_edit()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `GET` | `/manager/staff` | `manager.staff_list` | [app/manager/staff_routes.py :: staff_list()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_VIEW')` |
| `GET` | `/manager/staff/<int:staff_id>` | `manager.staff_detail` | [app/manager/staff_routes.py :: staff_detail()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_VIEW')` |
| `GET,POST` | `/manager/staff/<int:staff_id>/edit` | `manager.staff_edit` | [app/manager/staff_routes.py :: staff_edit()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `POST` | `/manager/staff/<int:staff_id>/specialties` | `manager.veterinarian_specialties` | [app/manager/staff_routes.py :: veterinarian_specialties()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `POST` | `/manager/staff/<int:staff_id>/status` | `manager.staff_status` | [app/manager/staff_routes.py :: staff_status()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `POST` | `/manager/staff/<int:staff_id>/veterinarian-status` | `manager.veterinarian_status` | [app/manager/staff_routes.py :: veterinarian_status()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `GET,POST` | `/manager/staff/create` | `manager.staff_create` | [app/manager/staff_routes.py :: staff_create()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_MANAGE')` |
| `GET` | `/manager/stock` | `manager.stock_index` | [app/manager/stock_routes.py :: stock_index()](../app/manager/stock_routes.py) | `stock_required()` |
| `POST` | `/manager/stock/batches/<int:batch_id>/status` | `manager.stock_batch_status` | [app/manager/stock_routes.py :: stock_batch_status()](../app/manager/stock_routes.py) | `stock_required('QLPK_STOCK_ADJUST')` |
| `GET` | `/manager/stock/counts` | `manager.stock_counts` | [app/manager/stock_routes.py :: stock_counts()](../app/manager/stock_routes.py) | `stock_required()` |
| `GET,POST` | `/manager/stock/counts/create` | `manager.stock_count_create` | [app/manager/stock_routes.py :: stock_count_create()](../app/manager/stock_routes.py) | `stock_required('QLPK_STOCK_ADJUST')` |
| `GET` | `/manager/stock/documents` | `manager.stock_documents` | [app/manager/stock_routes.py :: stock_documents()](../app/manager/stock_routes.py) | `stock_required()` |
| `GET` | `/manager/stock/documents/<int:document_id>` | `manager.stock_document_detail` | [app/manager/stock_routes.py :: stock_document_detail()](../app/manager/stock_routes.py) | `stock_required()` |
| `GET,POST` | `/manager/stock/issues/create` | `manager.stock_issue_create` | [app/manager/stock_routes.py :: stock_issue_create()](../app/manager/stock_routes.py) | `stock_required('QLPK_STOCK_EXPORT')` |
| `GET` | `/manager/stock/prescriptions` | `manager.stock_prescriptions` | [app/manager/stock_routes.py :: stock_prescriptions()](../app/manager/stock_routes.py) | `stock_required('QLPK_STOCK_EXPORT')` |
| `GET,POST` | `/manager/stock/prescriptions/<int:rx_id>/dispense` | `manager.stock_dispense` | [app/manager/stock_routes.py :: stock_dispense()](../app/manager/stock_routes.py) | `stock_required('QLPK_STOCK_EXPORT')` |
| `GET,POST` | `/manager/stock/receipts/create` | `manager.stock_receipt_create` | [app/manager/stock_routes.py :: stock_receipt_create()](../app/manager/stock_routes.py) | `stock_required('QLPK_STOCK_IMPORT')` |
| `GET` | `/manager/stock/transactions` | `manager.stock_transactions` | [app/manager/stock_routes.py :: stock_transactions()](../app/manager/stock_routes.py) | `stock_required()` |
| `GET` | `/manager/veterinarians` | `manager.veterinarians` | [app/manager/staff_routes.py :: veterinarians()](../app/manager/staff_routes.py) | `staff_required('QLPK_STAFF_VIEW')` |
| `GET` | `/manager/vouchers` | `manager.voucher_list` | [app/manager/voucher_routes.py :: voucher_list()](../app/manager/voucher_routes.py) | `manager_required('QLPK_VOUCHER_VIEW')` |
| `GET` | `/manager/vouchers/<int:vid>` | `manager.voucher_detail` | [app/manager/voucher_routes.py :: voucher_detail()](../app/manager/voucher_routes.py) | `manager_required('QLPK_VOUCHER_VIEW')` |
| `GET,POST` | `/manager/vouchers/<int:vid>/edit` | `manager.voucher_edit` | [app/manager/voucher_routes.py :: voucher_edit()](../app/manager/voucher_routes.py) | `manager_required('QLPK_VOUCHER_MANAGE')` |
| `GET,POST` | `/manager/vouchers/new` | `manager.voucher_edit` | [app/manager/voucher_routes.py :: voucher_edit()](../app/manager/voucher_routes.py) | `manager_required('QLPK_VOUCHER_MANAGE')` |

### notifications — 2 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/notifications` | `notifications.index` | [app/notifications/routes.py :: index()](../app/notifications/routes.py) | `login_required` |
| `POST` | `/notifications/read` | `notifications.mark_read` | [app/notifications/routes.py :: mark_read()](../app/notifications/routes.py) | `login_required` |

### pets — 7 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/pets/` | `pets.index` | [app/pets/routes.py :: index()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_MANAGE')` |
| `GET` | `/pets/<int:pet_id>` | `pets.detail` | [app/pets/routes.py :: detail()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_MANAGE')` |
| `GET,POST` | `/pets/<int:pet_id>/edit` | `pets.edit` | [app/pets/routes.py :: edit()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_MANAGE')` |
| `GET` | `/pets/<int:pet_id>/health` | `pets.health` | [app/pets/routes.py :: health()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_HEALTH_VIEW')` |
| `GET` | `/pets/<int:pet_id>/health/<int:visit_id>` | `pets.health_visit` | [app/pets/routes.py :: health_visit()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_HEALTH_VIEW')` |
| `POST` | `/pets/<int:pet_id>/status` | `pets.change_status` | [app/pets/routes.py :: change_status()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_MANAGE')` |
| `GET,POST` | `/pets/create` | `pets.create` | [app/pets/routes.py :: create()](../app/pets/routes.py) | `login_required`; `permission_required('OWNER_PET_MANAGE')` |

### receptionist — 81 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/receptionist/` | `receptionist.dashboard` | [app/receptionist/routes.py :: dashboard()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_DASHBOARD_VIEW')` |
| `GET` | `/receptionist/appointments` | `receptionist.appointments` | [app/receptionist/routes.py :: appointments()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_VIEW')` |
| `GET` | `/receptionist/appointments/<int:appointment_id>` | `receptionist.appointment_detail` | [app/receptionist/routes.py :: appointment_detail()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_VIEW')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/cancel-request/<int:request_id>/resolve` | `receptionist.appointment_resolve_cancel_request` | [app/receptionist/routes.py :: appointment_resolve_cancel_request()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/change-proposal` | `receptionist.appointment_change_proposal` | [app/receptionist/routes.py :: appointment_change_proposal()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/check-in` | `receptionist.appointment_check_in` | [app/receptionist/routes.py :: appointment_check_in()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/confirm` | `receptionist.appointment_confirm` | [app/receptionist/routes.py :: appointment_confirm()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/no-show` | `receptionist.appointment_no_show` | [app/receptionist/routes.py :: appointment_no_show()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `GET` | `/receptionist/appointments/<int:appointment_id>/proposal-options` | `receptionist.appointment_proposal_options` | [app/receptionist/routes.py :: appointment_proposal_options()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/reject` | `receptionist.appointment_reject` | [app/receptionist/routes.py :: appointment_reject()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/requests/<int:request_id>/withdraw` | `receptionist.withdraw_proposal` | [app/receptionist/routes.py :: withdraw_proposal()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `POST` | `/receptionist/appointments/<int:appointment_id>/reschedule/<int:request_id>/resolve` | `receptionist.appointment_resolve_reschedule` | [app/receptionist/routes.py :: appointment_resolve_reschedule()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `GET` | `/receptionist/appointments/create` | `receptionist.appointment_create_select_owner` | [app/receptionist/routes.py :: appointment_create_select_owner()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `GET` | `/receptionist/appointments/create/owners/<int:owner_id>/pets` | `receptionist.appointment_create_select_pet` | [app/receptionist/routes.py :: appointment_create_select_pet()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `GET,POST` | `/receptionist/appointments/create/pets/<int:pet_id>` | `receptionist.appointment_create_form` | [app/receptionist/routes.py :: appointment_create_form()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `GET` | `/receptionist/appointments/create/pets/<int:pet_id>/availability` | `receptionist.appointment_create_availability` | [app/receptionist/routes.py :: appointment_create_availability()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_MANAGE')` |
| `GET` | `/receptionist/appointments/queue` | `receptionist.appointment_queue` | [app/receptionist/routes.py :: appointment_queue()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_APPOINTMENT_VIEW')` |
| `GET` | `/receptionist/billing` | `receptionist.billing_index` | [app/receptionist/billing.py :: billing_index()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/billing/online/<int:invoice_id>` | `receptionist.billing_online_detail` | [app/receptionist/online_invoice.py :: billing_online_detail()](../app/receptionist/online_invoice.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `POST` | `/receptionist/billing/online/order/<int:order_id>` | `receptionist.billing_online_issue` | [app/receptionist/online_invoice.py :: billing_online_issue()](../app/receptionist/online_invoice.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET,POST` | `/receptionist/billing/pos` | `receptionist.billing_pos` | [app/receptionist/billing.py :: billing_pos()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/billing/pos/<int:invoice_id>` | `receptionist.billing_pos_detail` | [app/receptionist/billing.py :: billing_pos_detail()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `POST` | `/receptionist/billing/pos/<int:invoice_id>/cancel-transfer` | `receptionist.billing_pos_cancel_transfer` | [app/receptionist/billing.py :: billing_pos_cancel_transfer()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/billing/pos/<int:invoice_id>/excel` | `receptionist.billing_pos_excel` | [app/receptionist/billing.py :: billing_pos_excel()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `POST` | `/receptionist/billing/pos/<int:invoice_id>/handover` | `receptionist.billing_pos_handover` | [app/receptionist/billing.py :: billing_pos_handover()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/billing/pos/<int:invoice_id>/pdf` | `receptionist.billing_pos_pdf` | [app/receptionist/billing.py :: billing_pos_pdf()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `POST` | `/receptionist/billing/pos/<int:invoice_id>/resume` | `receptionist.billing_pos_resume` | [app/receptionist/billing.py :: billing_pos_resume()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET,POST` | `/receptionist/billing/pos/<int:invoice_id>/return` | `receptionist.billing_return_create` | [app/receptionist/billing_returns.py :: billing_return_create()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `GET` | `/receptionist/billing/pos/<int:invoice_id>/transfer-status` | `receptionist.billing_pos_transfer_status` | [app/receptionist/billing.py :: billing_pos_transfer_status()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/billing/reconciliations/<int:recon_id>` | `receptionist.billing_reconciliation_detail` | [app/receptionist/billing_reconciliations.py :: billing_reconciliation_detail()](../app/receptionist/billing_reconciliations.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RECONCILE')` |
| `POST` | `/receptionist/billing/reconciliations/<int:recon_id>/resolve` | `receptionist.billing_reconciliation_resolve` | [app/receptionist/billing_reconciliations.py :: billing_reconciliation_resolve()](../app/receptionist/billing_reconciliations.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RECONCILE')` |
| `GET` | `/receptionist/billing/returns/<int:adjustment_id>` | `receptionist.billing_return_detail` | [app/receptionist/billing_returns.py :: billing_return_detail()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `GET` | `/receptionist/billing/returns/<int:adjustment_id>/pdf` | `receptionist.billing_return_pdf` | [app/receptionist/billing_returns.py :: billing_return_pdf()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `POST` | `/receptionist/billing/returns/<int:adjustment_id>/receive` | `receptionist.billing_return_receive` | [app/receptionist/billing_returns.py :: billing_return_receive()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `POST` | `/receptionist/billing/returns/<int:adjustment_id>/refund` | `receptionist.billing_return_refund` | [app/receptionist/billing_returns.py :: billing_return_refund()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `GET` | `/receptionist/billing/returns/<int:adjustment_id>/refund-status` | `receptionist.billing_return_refund_status` | [app/receptionist/billing_returns.py :: billing_return_refund_status()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `POST` | `/receptionist/billing/returns/<int:adjustment_id>/reject` | `receptionist.billing_return_reject` | [app/receptionist/billing_returns.py :: billing_return_reject()](../app/receptionist/billing_returns.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_RETURN_MANAGE')` |
| `GET,POST` | `/receptionist/billing/visit/<int:visit_id>` | `receptionist.billing_visit` | [app/receptionist/billing.py :: billing_visit()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `POST` | `/receptionist/billing/visit/<int:visit_id>/cash-finish` | `receptionist.billing_clinic_cash_finish` | [app/receptionist/billing.py :: billing_clinic_cash_finish()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/billing/visit/<int:visit_id>/transfer-status` | `receptionist.billing_clinic_transfer_status` | [app/receptionist/billing.py :: billing_clinic_transfer_status()](../app/receptionist/billing.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_BILLING_MANAGE')` |
| `GET` | `/receptionist/customers` | `receptionist.customers` | [app/receptionist/routes.py :: customers()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_CUSTOMER_VIEW')` |
| `GET` | `/receptionist/customers/<int:owner_id>` | `receptionist.customer_detail` | [app/receptionist/routes.py :: customer_detail()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_CUSTOMER_VIEW')` |
| `GET,POST` | `/receptionist/customers/<int:owner_id>/pets/create` | `receptionist.customer_pet_create` | [app/receptionist/routes.py :: customer_pet_create()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_PET_MANAGE')` |
| `GET,POST` | `/receptionist/customers/create` | `receptionist.customer_create` | [app/receptionist/routes.py :: customer_create()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_CUSTOMER_MANAGE')` |
| `GET` | `/receptionist/emergencies` | `receptionist.emergency_index` | [app/receptionist/emergency.py :: emergency_index()](../app/receptionist/emergency.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/receptionist/emergencies/<int:appointment_id>` | `receptionist.emergency_detail` | [app/receptionist/emergency.py :: emergency_detail()](../app/receptionist/emergency.py) | Kiểm tra thêm trong route/service |
| `POST` | `/receptionist/emergencies/<int:appointment_id>/escalate` | `receptionist.emergency_escalate` | [app/receptionist/emergency.py :: emergency_escalate()](../app/receptionist/emergency.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/receptionist/emergencies/create` | `receptionist.emergency_create` | [app/receptionist/emergency.py :: emergency_create()](../app/receptionist/emergency.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/receptionist/emergencies/pets/<int:pet_id>/complete` | `receptionist.emergency_complete_pet` | [app/receptionist/emergency.py :: emergency_complete_pet()](../app/receptionist/emergency.py) | Kiểm tra thêm trong route/service |
| `GET,POST` | `/receptionist/ghn-simulator` | `receptionist.ghn_simulator` | [app/receptionist/shop_orders.py :: ghn_simulator()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `GET` | `/receptionist/overview/fragment` | `receptionist.overview_fragment` | [app/receptionist/routes.py :: overview_fragment()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_DASHBOARD_VIEW')` |
| `GET` | `/receptionist/pets` | `receptionist.pets` | [app/receptionist/routes.py :: pets()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_PET_VIEW')` |
| `GET` | `/receptionist/pets/<int:pet_id>` | `receptionist.pet_detail` | [app/receptionist/routes.py :: pet_detail()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_PET_VIEW')` |
| `GET,POST` | `/receptionist/pets/<int:pet_id>/edit` | `receptionist.pet_edit` | [app/receptionist/routes.py :: pet_edit()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_PET_MANAGE')` |
| `GET` | `/receptionist/pets/create` | `receptionist.pet_create_select_owner` | [app/receptionist/routes.py :: pet_create_select_owner()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_PET_MANAGE')` |
| `GET` | `/receptionist/reference/services` | `receptionist.reference_services` | [app/receptionist/routes.py :: reference_services()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_DASHBOARD_VIEW')` |
| `GET` | `/receptionist/reference/veterinarians` | `receptionist.reference_vets` | [app/receptionist/routes.py :: reference_vets()](../app/receptionist/routes.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_DASHBOARD_VIEW')` |
| `GET` | `/receptionist/shop-orders` | `receptionist.shop_orders` | [app/receptionist/shop_orders.py :: shop_orders()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `GET,POST` | `/receptionist/shop-orders/<int:oid>/return` | `receptionist.return_review` | [app/shop/return_requests.py :: return_review()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `GET` | `/receptionist/shop-orders/<int:oid>/return/evidence/<int:eid>` | `receptionist.return_evidence_staff` | [app/shop/return_requests.py :: return_evidence_staff()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/fee` | `receptionist.return_fee` | [app/shop/return_requests.py :: return_fee()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/inspect` | `receptionist.return_inspect` | [app/shop/return_requests.py :: return_inspect()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/receive` | `receptionist.return_receive` | [app/shop/return_requests.py :: return_receive()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/reconcile/<int:rid>` | `receptionist.return_reconcile_resolve` | [app/shop/return_requests.py :: return_reconcile_resolve()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/refund-confirm` | `receptionist.return_refund_confirm` | [app/shop/return_requests.py :: return_refund_confirm()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/refund-lookup` | `receptionist.return_refund_lookup_staff` | [app/shop/return_requests.py :: return_refund_lookup_staff()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `GET` | `/receptionist/shop-orders/<int:oid>/return/refund-status` | `receptionist.return_refund_status` | [app/shop/return_requests.py :: return_refund_status()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/refund-sync` | `receptionist.return_refund_sync` | [app/shop/return_requests.py :: return_refund_sync()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/shipping` | `receptionist.return_shipping` | [app/shop/return_requests.py :: return_shipping()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/switch-refund` | `receptionist.return_switch_refund` | [app/shop/return_requests.py :: return_switch_refund()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:oid>/return/verify-shortage` | `receptionist.return_verify_shortage` | [app/shop/return_requests.py :: return_verify_shortage()](../app/shop/return_requests.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_RETURN_MANAGE')` |
| `GET` | `/receptionist/shop-orders/<int:order_id>` | `receptionist.shop_order_detail` | [app/receptionist/shop_orders.py :: shop_order_detail()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/confirm` | `receptionist.shop_order_confirm` | [app/receptionist/shop_orders.py :: shop_order_confirm()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/ghn-sync` | `receptionist.shop_order_ghn_sync` | [app/receptionist/shop_orders.py :: shop_order_ghn_sync()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `GET` | `/receptionist/shop-orders/<int:order_id>/payment-status` | `receptionist.shop_order_payment_status` | [app/receptionist/shop_orders.py :: shop_order_payment_status()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/refund-done` | `receptionist.shop_order_refund_done` | [app/receptionist/shop_orders.py :: shop_order_refund_done()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `GET` | `/receptionist/shop-orders/<int:order_id>/refund-status` | `receptionist.shop_order_refund_status` | [app/receptionist/shop_orders.py :: shop_order_refund_status()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/sepay-cancel` | `receptionist.shop_order_sepay_cancel` | [app/receptionist/shop_orders.py :: shop_order_sepay_cancel()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/sepay-qr` | `receptionist.shop_order_sepay_qr` | [app/receptionist/shop_orders.py :: shop_order_sepay_qr()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/sepay-sync` | `receptionist.shop_order_sepay_sync` | [app/receptionist/shop_orders.py :: shop_order_sepay_sync()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |
| `POST` | `/receptionist/shop-orders/<int:order_id>/workflow` | `receptionist.shop_order_workflow` | [app/receptionist/shop_orders.py :: shop_order_workflow()](../app/receptionist/shop_orders.py) | `role_required('RECEPTIONIST')`; `permission_required('REC_SHOP_ORDER_MANAGE')` |

### sepay_webhook — 1 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `POST` | `/webhooks/sepay` | `sepay_webhook.sepay_webhook` | [app/shop/sepay.py :: sepay_webhook()](../app/shop/sepay.py) | Kiểm tra thêm trong route/service |

### shop — 30 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/shop/` | `shop.index` | [app/shop/routes.py :: index()](../app/shop/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/shop/<int:product_id>` | `shop.detail` | [app/shop/routes.py :: detail()](../app/shop/routes.py) | Kiểm tra thêm trong route/service |
| `GET` | `/shop/addresses` | `shop.addresses` | [app/shop/checkout.py :: addresses()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ADDRESS_MANAGE')` |
| `GET,POST` | `/shop/addresses/api` | `shop.address_api` | [app/shop/checkout.py :: address_api()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ADDRESS_MANAGE')` |
| `GET` | `/shop/cart` | `shop.cart_page` | [app/shop/cart.py :: cart_page()](../app/shop/cart.py) | Kiểm tra thêm trong route/service |
| `POST` | `/shop/cart/api` | `shop.cart_api` | [app/shop/cart.py :: cart_api()](../app/shop/cart.py) | `permission_if_authenticated('OWNER_SHOP_CART_MANAGE')` |
| `GET` | `/shop/checkout` | `shop.checkout` | [app/shop/cart.py :: checkout()](../app/shop/cart.py) | `permission_if_authenticated('OWNER_SHOP_CART_MANAGE')` |
| `POST` | `/shop/checkout/place` | `shop.place_order` | [app/shop/checkout.py :: place_order()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/checkout/preview` | `shop.checkout_preview` | [app/shop/checkout.py :: checkout_preview()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `GET` | `/shop/ghn/provinces` | `shop.ghn_provinces` | [app/shop/checkout.py :: ghn_provinces()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ADDRESS_MANAGE')` |
| `GET` | `/shop/ghn/wards` | `shop.ghn_wards` | [app/shop/checkout.py :: ghn_wards()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ADDRESS_MANAGE')` |
| `GET` | `/shop/orders` | `shop.orders` | [app/shop/checkout.py :: orders()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `GET,POST` | `/shop/orders/<int:oid>/return` | `shop.return_request` | [app/shop/return_requests.py :: return_request()](../app/shop/return_requests.py) | `permission_if_authenticated('OWNER_SHOP_RETURN_MANAGE')` |
| `GET` | `/shop/orders/<int:oid>/return/evidence/<int:eid>` | `shop.return_evidence` | [app/shop/return_requests.py :: return_evidence()](../app/shop/return_requests.py) | `permission_if_authenticated('OWNER_SHOP_RETURN_MANAGE')` |
| `POST` | `/shop/orders/<int:oid>/return/fee` | `shop.owner_return_fee` | [app/shop/return_requests.py :: owner_return_fee()](../app/shop/return_requests.py) | `permission_if_authenticated('OWNER_SHOP_RETURN_MANAGE')` |
| `GET` | `/shop/orders/<int:order_id>` | `shop.order_detail` | [app/shop/checkout.py :: order_detail()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/cancel` | `shop.cancel_order` | [app/shop/checkout.py :: cancel_order()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `GET` | `/shop/orders/<int:order_id>/payment-status` | `shop.customer_order_payment_status` | [app/shop/checkout.py :: customer_order_payment_status()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/pickup-extension` | `shop.pickup_extension_request` | [app/shop/checkout.py :: pickup_extension_request()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/refund-account` | `shop.refund_account` | [app/shop/checkout.py :: refund_account()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/refund-lookup` | `shop.refund_lookup` | [app/shop/checkout.py :: refund_lookup()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/reorder` | `shop.reorder` | [app/shop/checkout.py :: reorder()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/sepay-sync` | `shop.customer_order_sepay_sync` | [app/shop/checkout.py :: customer_order_sepay_sync()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `GET` | `/shop/orders/<int:order_id>/success` | `shop.order_success` | [app/shop/checkout.py :: order_success()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `POST` | `/shop/orders/<int:order_id>/switch-cod` | `shop.customer_switch_cod` | [app/shop/checkout.py :: customer_switch_cod()](../app/shop/checkout.py) | `permission_if_authenticated('OWNER_SHOP_ORDER_MANAGE')` |
| `GET` | `/shop/vouchers` | `shop.vouchers` | [app/shop/vouchers.py :: vouchers()](../app/shop/vouchers.py) | Kiểm tra thêm trong route/service |
| `POST` | `/shop/vouchers/<int:vid>/collect` | `shop.collect_voucher` | [app/shop/vouchers.py :: collect_voucher()](../app/shop/vouchers.py) | `login_required`; `permission_required('OWNER_SHOP_VOUCHER_MANAGE')` |
| `GET` | `/shop/vouchers/mine` | `shop.my_vouchers` | [app/shop/vouchers.py :: my_vouchers()](../app/shop/vouchers.py) | `login_required`; `permission_required('OWNER_SHOP_VOUCHER_MANAGE')` |
| `GET` | `/shop/wishlist` | `shop.wishlist` | [app/shop/routes.py :: wishlist()](../app/shop/routes.py) | `permission_if_authenticated('OWNER_SHOP_WISHLIST_MANAGE')` |
| `POST` | `/shop/wishlist/<int:product_id>` | `shop.wishlist_toggle` | [app/shop/routes.py :: wishlist_toggle()](../app/shop/routes.py) | `permission_if_authenticated('OWNER_SHOP_WISHLIST_MANAGE')` |

### veterinarian — 37 quy tắc URL

| HTTP | URL | Endpoint | Nguồn | Decorator trực tiếp |
| --- | --- | --- | --- | --- |
| `GET` | `/veterinarian/` | `veterinarian.dashboard` | [app/veterinarian/routes.py :: dashboard()](../app/veterinarian/routes.py) | `veterinarian_required('VET_DASHBOARD_VIEW')` |
| `GET` | `/veterinarian/appointments` | `veterinarian.appointments` | [app/veterinarian/phase2_routes.py :: appointments()](../app/veterinarian/phase2_routes.py) | `veterinarian_required('APPOINTMENT_VIEW_ASSIGNED')` |
| `GET` | `/veterinarian/appointments/<int:appointment_id>` | `veterinarian.appointment_detail` | [app/veterinarian/phase2_routes.py :: appointment_detail()](../app/veterinarian/phase2_routes.py) | `veterinarian_required('APPOINTMENT_VIEW_ASSIGNED')` |
| `POST` | `/veterinarian/appointments/<int:appointment_id>/start` | `veterinarian.appointment_start` | [app/veterinarian/phase2_routes.py :: appointment_start()](../app/veterinarian/phase2_routes.py) | `veterinarian_required('VISIT_START')` |
| `GET` | `/veterinarian/diagnostics/<int:order_id>` | `veterinarian.diagnostic_detail` | [app/veterinarian/phase4_routes.py :: diagnostic_detail()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_VIEW')` |
| `POST` | `/veterinarian/diagnostics/<int:order_id>/cancel` | `veterinarian.diagnostic_cancel` | [app/veterinarian/phase4_routes.py :: diagnostic_cancel()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_CANCEL')` |
| `GET` | `/veterinarian/diagnostics/<int:order_id>/file` | `veterinarian.diagnostic_file` | [app/veterinarian/phase4_routes.py :: diagnostic_file()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_VIEW')` |
| `GET,POST` | `/veterinarian/diagnostics/<int:order_id>/results` | `veterinarian.diagnostic_results` | [app/veterinarian/phase4_routes.py :: diagnostic_results()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_RESULT_UPDATE')` |
| `POST` | `/veterinarian/diagnostics/<int:order_id>/start` | `veterinarian.diagnostic_start` | [app/veterinarian/phase4_routes.py :: diagnostic_start()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_RESULT_UPDATE')` |
| `GET,POST` | `/veterinarian/follow-ups/<int:follow_id>/edit` | `veterinarian.follow_up_edit` | [app/veterinarian/phase6_routes.py :: follow_up_edit()](../app/veterinarian/phase6_routes.py) | `veterinarian_required('FOLLOW_UP_UPDATE')` |
| `GET` | `/veterinarian/leaves` | `veterinarian.leaves` | [app/veterinarian/routes.py :: leaves()](../app/veterinarian/routes.py) | `veterinarian_required('VET_LEAVE_VIEW_SELF')` |
| `POST` | `/veterinarian/leaves/<int:leave_id>/cancel` | `veterinarian.leave_cancel` | [app/veterinarian/routes.py :: leave_cancel()](../app/veterinarian/routes.py) | `veterinarian_required('VET_LEAVE_CANCEL_SELF')` |
| `GET,POST` | `/veterinarian/leaves/create` | `veterinarian.leave_create` | [app/veterinarian/routes.py :: leave_create()](../app/veterinarian/routes.py) | `veterinarian_required('VET_LEAVE_CREATE_SELF')` |
| `GET` | `/veterinarian/medicine-lookup` | `veterinarian.medicine_lookup` | [app/veterinarian/phase5_routes.py :: medicine_lookup()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_VIEW')` |
| `GET` | `/veterinarian/prescriptions/<int:rx_id>` | `veterinarian.prescription_detail` | [app/veterinarian/phase5_routes.py :: prescription_detail()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_VIEW')` |
| `POST` | `/veterinarian/prescriptions/<int:rx_id>/cancel` | `veterinarian.prescription_cancel` | [app/veterinarian/phase5_routes.py :: prescription_cancel()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_CANCEL')` |
| `GET,POST` | `/veterinarian/prescriptions/<int:rx_id>/edit` | `veterinarian.prescription_edit` | [app/veterinarian/phase5_routes.py :: prescription_edit()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_UPDATE')` |
| `GET` | `/veterinarian/queue` | `veterinarian.queue` | [app/veterinarian/phase2_routes.py :: queue()](../app/veterinarian/phase2_routes.py) | `veterinarian_required('QUEUE_VIEW_ASSIGNED')` |
| `GET` | `/veterinarian/schedules` | `veterinarian.working_schedules` | [app/veterinarian/routes.py :: working_schedules()](../app/veterinarian/routes.py) | `veterinarian_required('VET_SCHEDULE_VIEW_SELF')` |
| `GET` | `/veterinarian/visits` | `veterinarian.visits` | [app/veterinarian/phase2_routes.py :: visits()](../app/veterinarian/phase2_routes.py) | `veterinarian_required('VISIT_VIEW_ASSIGNED')` |
| `GET` | `/veterinarian/visits/<int:visit_id>` | `veterinarian.visit_detail` | [app/veterinarian/phase2_routes.py :: visit_detail()](../app/veterinarian/phase2_routes.py) | `veterinarian_required('VISIT_VIEW_ASSIGNED')` |
| `POST` | `/veterinarian/visits/<int:visit_id>/complete` | `veterinarian.visit_complete` | [app/veterinarian/phase3_routes.py :: visit_complete()](../app/veterinarian/phase3_routes.py) | `veterinarian_required('VISIT_COMPLETE')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/diagnostics` | `veterinarian.diagnostic_orders` | [app/veterinarian/phase4_routes.py :: diagnostic_orders()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_VIEW')` |
| `GET,POST` | `/veterinarian/visits/<int:visit_id>/diagnostics/create` | `veterinarian.diagnostic_create` | [app/veterinarian/phase4_routes.py :: diagnostic_create()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_CREATE')` |
| `GET,POST` | `/veterinarian/visits/<int:visit_id>/edit` | `veterinarian.visit_edit` | [app/veterinarian/phase3_routes.py :: visit_edit()](../app/veterinarian/phase3_routes.py) | `veterinarian_required('VISIT_UPDATE_ASSIGNED')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/follow-ups` | `veterinarian.follow_ups` | [app/veterinarian/phase6_routes.py :: follow_ups()](../app/veterinarian/phase6_routes.py) | `veterinarian_required('FOLLOW_UP_VIEW')` |
| `GET,POST` | `/veterinarian/visits/<int:visit_id>/follow-ups/create` | `veterinarian.follow_up_create` | [app/veterinarian/phase6_routes.py :: follow_up_create()](../app/veterinarian/phase6_routes.py) | `veterinarian_required('FOLLOW_UP_CREATE')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/history` | `veterinarian.pet_history` | [app/veterinarian/phase3_routes.py :: pet_history()](../app/veterinarian/phase3_routes.py) | `veterinarian_required('PET_HISTORY_VIEW_FOR_CARE')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/history/<int:history_id>` | `veterinarian.pet_history_detail` | [app/veterinarian/phase3_routes.py :: pet_history_detail()](../app/veterinarian/phase3_routes.py) | `veterinarian_required('PET_HISTORY_VIEW_FOR_CARE')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/history/<int:history_id>/diagnostics/<int:order_id>` | `veterinarian.historical_diagnostic` | [app/veterinarian/phase4_routes.py :: historical_diagnostic()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_VIEW')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/history/<int:history_id>/diagnostics/<int:order_id>/file` | `veterinarian.historical_diagnostic_file` | [app/veterinarian/phase4_routes.py :: historical_diagnostic_file()](../app/veterinarian/phase4_routes.py) | `veterinarian_required('DIAGNOSTIC_ORDER_VIEW')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/history/<int:history_id>/prescriptions/<int:rx_id>` | `veterinarian.historical_prescription` | [app/veterinarian/phase5_routes.py :: historical_prescription()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_VIEW')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/medicine-search` | `veterinarian.medicine_search` | [app/veterinarian/phase5_routes.py :: medicine_search()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_CREATE')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/prescriptions` | `veterinarian.prescription_list` | [app/veterinarian/phase5_routes.py :: prescription_list()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_VIEW')` |
| `GET,POST` | `/veterinarian/visits/<int:visit_id>/prescriptions/create` | `veterinarian.prescription_create` | [app/veterinarian/phase5_routes.py :: prescription_create()](../app/veterinarian/phase5_routes.py) | `veterinarian_required('PRESCRIPTION_CREATE')` |
| `GET` | `/veterinarian/visits/<int:visit_id>/vaccinations` | `veterinarian.vaccinations` | [app/veterinarian/phase6_routes.py :: vaccinations()](../app/veterinarian/phase6_routes.py) | `veterinarian_required('VACCINATION_RECORD_VIEW')` |
| `GET,POST` | `/veterinarian/visits/<int:visit_id>/vaccinations/create` | `veterinarian.vaccination_create` | [app/veterinarian/phase6_routes.py :: vaccination_create()](../app/veterinarian/phase6_routes.py) | `veterinarian_required('VACCINATION_RECORD_CREATE')` |

<a id="s20"></a>
## 20. Danh mục template

Template chia theo module. Tệp bắt đầu bằng `_` thường là partial; layout cung cấp khung chung. `contact.html` kế thừa `main/info.html`, còn `info.html` tiếp tục kế thừa layout công khai. Khi cần sửa màn hình, đối chiếu endpoint rồi tìm `render_template()` trong file nguồn.

### Gốc

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [base.html](../app/templates/base.html) | Màn hình/thành phần base. | Không khai báo template cha/include tĩnh. |

### account

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [account/invoice_detail.html](../app/templates/account/invoice_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/public.html](../app/templates/layouts/public.html) |
| [account/invoices.html](../app/templates/account/invoices.html) | Màn hình/thành phần invoices. | [layouts/public.html](../app/templates/layouts/public.html) |
| [account/profile.html](../app/templates/account/profile.html) | Màn hình/thành phần profile. | [layouts/public.html](../app/templates/layouts/public.html) |

### admin

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [admin/access/overview.html](../app/templates/admin/access/overview.html) | Tổng quan hoặc thành phần tổng hợp. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/access/permission-detail.html](../app/templates/admin/access/permission-detail.html) | Trang chi tiết nghiệp vụ. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/access/permissions.html](../app/templates/admin/access/permissions.html) | Màn hình/thành phần permissions. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/access/role-detail.html](../app/templates/admin/access/role-detail.html) | Trang chi tiết nghiệp vụ. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/access/roles.html](../app/templates/admin/access/roles.html) | Màn hình/thành phần roles. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/dashboard.html](../app/templates/admin/dashboard.html) | Tổng quan hoặc thành phần tổng hợp. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [admin/users/activity.html](../app/templates/admin/users/activity.html) | Màn hình/thành phần activity. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/users/create.html](../app/templates/admin/users/create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/users/detail.html](../app/templates/admin/users/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |
| [admin/users/index.html](../app/templates/admin/users/index.html) | Màn hình/thành phần index. | [layouts/dashboard.html](../app/templates/layouts/dashboard.html) |

### auth

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [auth/customer_activation.html](../app/templates/auth/customer_activation.html) | Màn hình/thành phần customer activation. | Không khai báo template cha/include tĩnh. |
| [auth/customer_activation_expired.html](../app/templates/auth/customer_activation_expired.html) | Màn hình/thành phần customer activation expired. | Không khai báo template cha/include tĩnh. |
| [auth/forgot_password.html](../app/templates/auth/forgot_password.html) | Màn hình/thành phần forgot password. | [base.html](../app/templates/base.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/forgot_password_otp.html](../app/templates/auth/forgot_password_otp.html) | Màn hình/thành phần forgot password otp. | [base.html](../app/templates/base.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/login.html](../app/templates/auth/login.html) | Màn hình/thành phần login. | [layouts/auth.html](../app/templates/layouts/auth.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/register.html](../app/templates/auth/register.html) | Màn hình/thành phần register. | [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/register_success.html](../app/templates/auth/register_success.html) | Màn hình/thành phần register success. | [base.html](../app/templates/base.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/reset_password.html](../app/templates/auth/reset_password.html) | Màn hình/thành phần reset password. | [base.html](../app/templates/base.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/reset_password_success.html](../app/templates/auth/reset_password_success.html) | Màn hình/thành phần reset password success. | [base.html](../app/templates/base.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/verify_email.html](../app/templates/auth/verify_email.html) | Nội dung email HTML. | [base.html](../app/templates/base.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [auth/working_role.html](../app/templates/auth/working_role.html) | Màn hình/thành phần working role. | [layouts/auth.html](../app/templates/layouts/auth.html) |

### booking

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [booking/create.html](../app/templates/booking/create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/public.html](../app/templates/layouts/public.html) |
| [booking/detail.html](../app/templates/booking/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/public.html](../app/templates/layouts/public.html), [notifications/proposal_summary.html](../app/templates/notifications/proposal_summary.html), [notifications/history.html](../app/templates/notifications/history.html) |
| [booking/index.html](../app/templates/booking/index.html) | Màn hình/thành phần index. | [layouts/public.html](../app/templates/layouts/public.html) |

### components

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [components/seasonal_decor.html](../app/templates/components/seasonal_decor.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [components/vetmate_brand_mark.html](../app/templates/components/vetmate_brand_mark.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |

### layouts

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [layouts/auth.html](../app/templates/layouts/auth.html) | Layout/khung màn hình. | [base.html](../app/templates/base.html) |
| [layouts/dashboard.html](../app/templates/layouts/dashboard.html) | Layout/khung màn hình. | Không khai báo template cha/include tĩnh. |
| [layouts/manager.html](../app/templates/layouts/manager.html) | Layout/khung màn hình. | [notifications/bell.html](../app/templates/notifications/bell.html) |
| [layouts/public.html](../app/templates/layouts/public.html) | Layout/khung màn hình. | [base.html](../app/templates/base.html), [components/seasonal_decor.html](../app/templates/components/seasonal_decor.html), [notifications/bell.html](../app/templates/notifications/bell.html), [components/vetmate_brand_mark.html](../app/templates/components/vetmate_brand_mark.html), [shop/_cart_widget.html](../app/templates/shop/_cart_widget.html) |
| [layouts/receptionist.html](../app/templates/layouts/receptionist.html) | Layout/khung màn hình. | [notifications/bell.html](../app/templates/notifications/bell.html) |
| [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) | Layout/khung màn hình. | [notifications/bell.html](../app/templates/notifications/bell.html), [veterinarian/_record_care_menu.html](../app/templates/veterinarian/_record_care_menu.html) |

### main

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [main/catalog.html](../app/templates/main/catalog.html) | Màn hình/thành phần catalog. | [layouts/public.html](../app/templates/layouts/public.html) |
| [main/contact.html](../app/templates/main/contact.html) | Màn hình/thành phần contact. | [main/info.html](../app/templates/main/info.html) |
| [main/home.html](../app/templates/main/home.html) | Màn hình/thành phần home. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_voucher_section.html](../app/templates/shop/_voucher_section.html), [components/vetmate_mascot.html](../app/templates/components/vetmate_mascot.html) |
| [main/info.html](../app/templates/main/info.html) | Màn hình/thành phần info. | [layouts/public.html](../app/templates/layouts/public.html) |

### manager

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [manager/_leave_coverage.html](../app/templates/manager/_leave_coverage.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_report_period.html](../app/templates/manager/_report_period.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_schedule_fields.html](../app/templates/manager/_schedule_fields.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_service_impact.html](../app/templates/manager/_service_impact.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_stock_alerts.html](../app/templates/manager/_stock_alerts.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_stock_filters.html](../app/templates/manager/_stock_filters.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/_stock_pager.html](../app/templates/manager/_stock_pager.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [manager/access_error.html](../app/templates/manager/access_error.html) | Màn hình/thành phần access error. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/appointment_coordinate.html](../app/templates/manager/appointment_coordinate.html) | Màn hình/thành phần appointment coordinate. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/appointments.html](../app/templates/manager/appointments.html) | Màn hình/thành phần appointments. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/category_form.html](../app/templates/manager/category_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/dashboard.html](../app/templates/manager/dashboard.html) | Tổng quan hoặc thành phần tổng hợp. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_stock_alerts.html](../app/templates/manager/_stock_alerts.html), [manager/_report_period.html](../app/templates/manager/_report_period.html) |
| [manager/inventory_categories.html](../app/templates/manager/inventory_categories.html) | Màn hình/thành phần inventory categories. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_category_form.html](../app/templates/manager/inventory_category_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_prices.html](../app/templates/manager/inventory_prices.html) | Màn hình/thành phần inventory prices. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_product_detail.html](../app/templates/manager/inventory_product_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_product_form.html](../app/templates/manager/inventory_product_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_products.html](../app/templates/manager/inventory_products.html) | Màn hình/thành phần inventory products. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_supplier_detail.html](../app/templates/manager/inventory_supplier_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_supplier_form.html](../app/templates/manager/inventory_supplier_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_suppliers.html](../app/templates/manager/inventory_suppliers.html) | Màn hình/thành phần inventory suppliers. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/inventory_vaccine_links.html](../app/templates/manager/inventory_vaccine_links.html) | Màn hình/thành phần inventory vaccine links. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/leave_detail.html](../app/templates/manager/leave_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_leave_coverage.html](../app/templates/manager/_leave_coverage.html) |
| [manager/leave_emergency.html](../app/templates/manager/leave_emergency.html) | Màn hình/thành phần leave emergency. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_leave_coverage.html](../app/templates/manager/_leave_coverage.html) |
| [manager/leave_impacts.html](../app/templates/manager/leave_impacts.html) | Màn hình/thành phần leave impacts. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/leaves.html](../app/templates/manager/leaves.html) | Màn hình/thành phần leaves. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/prices_index.html](../app/templates/manager/prices_index.html) | Màn hình/thành phần prices index. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/report_detail.html](../app/templates/manager/report_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_report_period.html](../app/templates/manager/_report_period.html) |
| [manager/reports.html](../app/templates/manager/reports.html) | Màn hình/thành phần reports. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/schedule_copy.html](../app/templates/manager/schedule_copy.html) | Màn hình/thành phần schedule copy. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/schedule_form.html](../app/templates/manager/schedule_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_schedule_fields.html](../app/templates/manager/_schedule_fields.html) |
| [manager/schedule_preview.html](../app/templates/manager/schedule_preview.html) | Màn hình/thành phần schedule preview. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/schedule_team_form.html](../app/templates/manager/schedule_team_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_schedule_fields.html](../app/templates/manager/_schedule_fields.html) |
| [manager/schedule_teams.html](../app/templates/manager/schedule_teams.html) | Màn hình/thành phần schedule teams. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/schedules.html](../app/templates/manager/schedules.html) | Màn hình/thành phần schedules. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/service_categories.html](../app/templates/manager/service_categories.html) | Màn hình/thành phần service categories. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/service_detail.html](../app/templates/manager/service_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_service_impact.html](../app/templates/manager/_service_impact.html) |
| [manager/service_form.html](../app/templates/manager/service_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/service_prices.html](../app/templates/manager/service_prices.html) | Màn hình/thành phần service prices. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/services.html](../app/templates/manager/services.html) | Màn hình/thành phần services. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/shop_order_base.html](../app/templates/manager/shop_order_base.html) | Màn hình/thành phần shop order base. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/shop_order_detail.html](../app/templates/manager/shop_order_detail.html) | Trang chi tiết nghiệp vụ. | [manager/shop_order_base.html](../app/templates/manager/shop_order_base.html) |
| [manager/shop_order_list.html](../app/templates/manager/shop_order_list.html) | Màn hình/thành phần shop order list. | [manager/shop_order_base.html](../app/templates/manager/shop_order_base.html) |
| [manager/specialties.html](../app/templates/manager/specialties.html) | Màn hình/thành phần specialties. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/specialty_form.html](../app/templates/manager/specialty_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/staff_detail.html](../app/templates/manager/staff_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/staff_form.html](../app/templates/manager/staff_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/staff_list.html](../app/templates/manager/staff_list.html) | Màn hình/thành phần staff list. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html) |
| [manager/stock_count_create.html](../app/templates/manager/stock_count_create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html) |
| [manager/stock_document_detail.html](../app/templates/manager/stock_document_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/stock_documents.html](../app/templates/manager/stock_documents.html) | Màn hình/thành phần stock documents. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_stock_pager.html](../app/templates/manager/_stock_pager.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html), [manager/_stock_filters.html](../app/templates/manager/_stock_filters.html) |
| [manager/stock_form.html](../app/templates/manager/stock_form.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html) |
| [manager/stock_index.html](../app/templates/manager/stock_index.html) | Màn hình/thành phần stock index. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_stock_pager.html](../app/templates/manager/_stock_pager.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html), [manager/_stock_alerts.html](../app/templates/manager/_stock_alerts.html) |
| [manager/stock_prescriptions.html](../app/templates/manager/stock_prescriptions.html) | Màn hình/thành phần stock prescriptions. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html) |
| [manager/stock_preview.html](../app/templates/manager/stock_preview.html) | Màn hình/thành phần stock preview. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_staff_macros.html](../app/templates/manager/_staff_macros.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html) |
| [manager/stock_transactions.html](../app/templates/manager/stock_transactions.html) | Màn hình/thành phần stock transactions. | [layouts/manager.html](../app/templates/layouts/manager.html), [manager/_stock_pager.html](../app/templates/manager/_stock_pager.html), [manager/_stock_nav.html](../app/templates/manager/_stock_nav.html), [manager/_stock_filters.html](../app/templates/manager/_stock_filters.html) |
| [manager/voucher_base.html](../app/templates/manager/voucher_base.html) | Màn hình/thành phần voucher base. | [layouts/manager.html](../app/templates/layouts/manager.html) |
| [manager/voucher_detail.html](../app/templates/manager/voucher_detail.html) | Trang chi tiết nghiệp vụ. | [manager/voucher_base.html](../app/templates/manager/voucher_base.html) |
| [manager/voucher_edit.html](../app/templates/manager/voucher_edit.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [manager/voucher_base.html](../app/templates/manager/voucher_base.html) |
| [manager/voucher_list.html](../app/templates/manager/voucher_list.html) | Màn hình/thành phần voucher list. | [manager/voucher_base.html](../app/templates/manager/voucher_base.html) |
| [manager/voucher_release.html](../app/templates/manager/voucher_release.html) | Màn hình/thành phần voucher release. | [manager/voucher_base.html](../app/templates/manager/voucher_base.html) |

### notifications

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [notifications/bell.html](../app/templates/notifications/bell.html) | Màn hình/thành phần bell. | Không khai báo template cha/include tĩnh. |
| [notifications/history.html](../app/templates/notifications/history.html) | Màn hình/thành phần history. | Không khai báo template cha/include tĩnh. |
| [notifications/proposal_summary.html](../app/templates/notifications/proposal_summary.html) | Màn hình/thành phần proposal summary. | Không khai báo template cha/include tĩnh. |
| [notifications/reminder_email.html](../app/templates/notifications/reminder_email.html) | Nội dung email HTML. | Không khai báo template cha/include tĩnh. |

### pets

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [pets/_health_nav.html](../app/templates/pets/_health_nav.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [pets/_health_records.html](../app/templates/pets/_health_records.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [pets/create.html](../app/templates/pets/create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/public.html](../app/templates/layouts/public.html) |
| [pets/detail.html](../app/templates/pets/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/public.html](../app/templates/layouts/public.html), [pets/_health_nav.html](../app/templates/pets/_health_nav.html) |
| [pets/edit.html](../app/templates/pets/edit.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/public.html](../app/templates/layouts/public.html) |
| [pets/health.html](../app/templates/pets/health.html) | Màn hình/thành phần health. | [layouts/public.html](../app/templates/layouts/public.html), [pets/_health_records.html](../app/templates/pets/_health_records.html), [pets/_health_nav.html](../app/templates/pets/_health_nav.html) |
| [pets/health_visit.html](../app/templates/pets/health_visit.html) | Màn hình/thành phần health visit. | [layouts/public.html](../app/templates/layouts/public.html), [pets/_health_records.html](../app/templates/pets/_health_records.html), [pets/_health_nav.html](../app/templates/pets/_health_nav.html) |
| [pets/index.html](../app/templates/pets/index.html) | Màn hình/thành phần index. | [layouts/public.html](../app/templates/layouts/public.html) |

### receptionist

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [receptionist/_overview.html](../app/templates/receptionist/_overview.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/appointments/create.html](../app/templates/receptionist/appointments/create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/appointments/detail.html](../app/templates/receptionist/appointments/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [notifications/proposal_summary.html](../app/templates/notifications/proposal_summary.html), [notifications/history.html](../app/templates/notifications/history.html) |
| [receptionist/appointments/index.html](../app/templates/receptionist/appointments/index.html) | Màn hình/thành phần index. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/appointments/queue.html](../app/templates/receptionist/appointments/queue.html) | Màn hình/thành phần queue. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/appointments/select_owner.html](../app/templates/receptionist/appointments/select_owner.html) | Màn hình/thành phần select owner. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/appointments/select_pet.html](../app/templates/receptionist/appointments/select_pet.html) | Màn hình/thành phần select pet. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/billing/_adjustment_panel.html](../app/templates/receptionist/billing/_adjustment_panel.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/billing/detail.html](../app/templates/receptionist/billing/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [receptionist/billing/_adjustment_panel.html](../app/templates/receptionist/billing/_adjustment_panel.html) |
| [receptionist/billing/index.html](../app/templates/receptionist/billing/index.html) | Màn hình/thành phần index. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/billing/online_detail.html](../app/templates/receptionist/billing/online_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [receptionist/billing/_adjustment_panel.html](../app/templates/receptionist/billing/_adjustment_panel.html) |
| [receptionist/billing/pos.html](../app/templates/receptionist/billing/pos.html) | Màn hình/thành phần pos. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/billing/pos_detail.html](../app/templates/receptionist/billing/pos_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [receptionist/billing/_adjustment_panel.html](../app/templates/receptionist/billing/_adjustment_panel.html) |
| [receptionist/billing/reconciliation_detail.html](../app/templates/receptionist/billing/reconciliation_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/billing/return_create.html](../app/templates/receptionist/billing/return_create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/billing/return_detail.html](../app/templates/receptionist/billing/return_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/customers/create.html](../app/templates/receptionist/customers/create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/customers/detail.html](../app/templates/receptionist/customers/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/customers/index.html](../app/templates/receptionist/customers/index.html) | Màn hình/thành phần index. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/dashboard.html](../app/templates/receptionist/dashboard.html) | Tổng quan hoặc thành phần tổng hợp. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [receptionist/_overview.html](../app/templates/receptionist/_overview.html) |
| [receptionist/emergency_base.html](../app/templates/receptionist/emergency_base.html) | Màn hình/thành phần emergency base. | Không khai báo template cha/include tĩnh. |
| [receptionist/emergency_create.html](../app/templates/receptionist/emergency_create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [receptionist/emergency_base.html](../app/templates/receptionist/emergency_base.html) |
| [receptionist/emergency_detail.html](../app/templates/receptionist/emergency_detail.html) | Trang chi tiết nghiệp vụ. | [receptionist/emergency_base.html](../app/templates/receptionist/emergency_base.html) |
| [receptionist/emergency_index.html](../app/templates/receptionist/emergency_index.html) | Màn hình/thành phần emergency index. | [receptionist/emergency_base.html](../app/templates/receptionist/emergency_base.html) |
| [receptionist/emergency_pet.html](../app/templates/receptionist/emergency_pet.html) | Màn hình/thành phần emergency pet. | [receptionist/emergency_base.html](../app/templates/receptionist/emergency_base.html) |
| [receptionist/pets/create.html](../app/templates/receptionist/pets/create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/pets/detail.html](../app/templates/receptionist/pets/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/pets/edit.html](../app/templates/receptionist/pets/edit.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/pets/index.html](../app/templates/receptionist/pets/index.html) | Màn hình/thành phần index. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/pets/select_owner.html](../app/templates/receptionist/pets/select_owner.html) | Màn hình/thành phần select owner. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/reference.html](../app/templates/receptionist/reference.html) | Màn hình/thành phần reference. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html) |
| [receptionist/shop_orders/_journey.html](../app/templates/receptionist/shop_orders/_journey.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/_journey_readonly.html](../app/templates/receptionist/shop_orders/_journey_readonly.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/_parcel_fields.html](../app/templates/receptionist/shop_orders/_parcel_fields.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/_pickup_deadline.html](../app/templates/receptionist/shop_orders/_pickup_deadline.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/_refund.html](../app/templates/receptionist/shop_orders/_refund.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/_return_inspection.html](../app/templates/receptionist/shop_orders/_return_inspection.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/_return_refund.html](../app/templates/receptionist/shop_orders/_return_refund.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [receptionist/shop_orders/detail.html](../app/templates/receptionist/shop_orders/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [receptionist/shop_orders/_return_inspection.html](../app/templates/receptionist/shop_orders/_return_inspection.html), [receptionist/shop_orders/_pickup_deadline.html](../app/templates/receptionist/shop_orders/_pickup_deadline.html), [receptionist/shop_orders/_parcel_fields.html](../app/templates/receptionist/shop_orders/_parcel_fields.html), [receptionist/shop_orders/_journey_readonly.html](../app/templates/receptionist/shop_orders/_journey_readonly.html), [receptionist/shop_orders/_refund.html](../app/templates/receptionist/shop_orders/_refund.html) |
| [receptionist/shop_orders/index.html](../app/templates/receptionist/shop_orders/index.html) | Màn hình/thành phần index. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [shared/shop_pager.html](../app/templates/shared/shop_pager.html) |
| [receptionist/shop_orders/return_review.html](../app/templates/receptionist/shop_orders/return_review.html) | Màn hình/thành phần return review. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [shop/_return_request_summary.html](../app/templates/shop/_return_request_summary.html), [receptionist/shop_orders/_return_refund.html](../app/templates/receptionist/shop_orders/_return_refund.html) |
| [receptionist/shop_orders/simulator.html](../app/templates/receptionist/shop_orders/simulator.html) | Màn hình/thành phần simulator. | [layouts/receptionist.html](../app/templates/layouts/receptionist.html), [receptionist/shop_orders/_journey.html](../app/templates/receptionist/shop_orders/_journey.html) |

### shared

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [shared/shop_pager.html](../app/templates/shared/shop_pager.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |

### shop

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [shop/_addresses.html](../app/templates/shop/_addresses.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_cart_widget.html](../app/templates/shop/_cart_widget.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_failed_refund_account.html](../app/templates/shop/_failed_refund_account.html) | Thành phần dùng lại/partial. | [shop/_refund_fields.html](../app/templates/shop/_refund_fields.html) |
| [shop/_order_info.html](../app/templates/shop/_order_info.html) | Thành phần dùng lại/partial. | [shop/_order_product.html](../app/templates/shop/_order_product.html), [shop/_pickup_deadline.html](../app/templates/shop/_pickup_deadline.html) |
| [shop/_order_product.html](../app/templates/shop/_order_product.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_pickup_deadline.html](../app/templates/shop/_pickup_deadline.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_product_card.html](../app/templates/shop/_product_card.html) | Thành phần dùng lại/partial. | [shop/_status.html](../app/templates/shop/_status.html) |
| [shop/_progress.html](../app/templates/shop/_progress.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_refund_fields.html](../app/templates/shop/_refund_fields.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_refund_summary.html](../app/templates/shop/_refund_summary.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_return_request_summary.html](../app/templates/shop/_return_request_summary.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_sepay_customer.html](../app/templates/shop/_sepay_customer.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_status.html](../app/templates/shop/_status.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_voucher_cards.html](../app/templates/shop/_voucher_cards.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [shop/_voucher_section.html](../app/templates/shop/_voucher_section.html) | Thành phần dùng lại/partial. | [shop/_voucher_cards.html](../app/templates/shop/_voucher_cards.html) |
| [shop/addresses.html](../app/templates/shop/addresses.html) | Màn hình/thành phần addresses. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_addresses.html](../app/templates/shop/_addresses.html) |
| [shop/cart.html](../app/templates/shop/cart.html) | Màn hình/thành phần cart. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_progress.html](../app/templates/shop/_progress.html), [shop/_addresses.html](../app/templates/shop/_addresses.html) |
| [shop/checkout.html](../app/templates/shop/checkout.html) | Màn hình/thành phần checkout. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_progress.html](../app/templates/shop/_progress.html) |
| [shop/detail.html](../app/templates/shop/detail.html) | Trang chi tiết nghiệp vụ. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_status.html](../app/templates/shop/_status.html), [shop/_product_card.html](../app/templates/shop/_product_card.html) |
| [shop/index.html](../app/templates/shop/index.html) | Màn hình/thành phần index. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_product_card.html](../app/templates/shop/_product_card.html) |
| [shop/order_detail.html](../app/templates/shop/order_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_sepay_customer.html](../app/templates/shop/_sepay_customer.html), [shop/_order_info.html](../app/templates/shop/_order_info.html), [shop/_refund_fields.html](../app/templates/shop/_refund_fields.html), [shop/_failed_refund_account.html](../app/templates/shop/_failed_refund_account.html), [shop/_refund_summary.html](../app/templates/shop/_refund_summary.html) |
| [shop/order_success.html](../app/templates/shop/order_success.html) | Màn hình/thành phần order success. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_progress.html](../app/templates/shop/_progress.html), [shop/_sepay_customer.html](../app/templates/shop/_sepay_customer.html), [shop/_order_info.html](../app/templates/shop/_order_info.html) |
| [shop/orders.html](../app/templates/shop/orders.html) | Màn hình/thành phần orders. | [layouts/public.html](../app/templates/layouts/public.html), [shared/shop_pager.html](../app/templates/shared/shop_pager.html), [shop/_order_product.html](../app/templates/shop/_order_product.html) |
| [shop/return_request.html](../app/templates/shop/return_request.html) | Màn hình/thành phần return request. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_return_request_summary.html](../app/templates/shop/_return_request_summary.html) |
| [shop/vouchers.html](../app/templates/shop/vouchers.html) | Màn hình/thành phần vouchers. | [layouts/public.html](../app/templates/layouts/public.html), [shop/_voucher_cards.html](../app/templates/shop/_voucher_cards.html), [shop/_voucher_section.html](../app/templates/shop/_voucher_section.html) |
| [shop/wishlist.html](../app/templates/shop/wishlist.html) | Màn hình/thành phần wishlist. | [layouts/public.html](../app/templates/layouts/public.html), [shared/shop_pager.html](../app/templates/shared/shop_pager.html), [shop/_product_card.html](../app/templates/shop/_product_card.html) |

### veterinarian

| Template | Vai trò | Kế thừa/thành phần tĩnh |
| --- | --- | --- |
| [veterinarian/_appointment_table.html](../app/templates/veterinarian/_appointment_table.html) | Thành phần dùng lại/partial. | [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |
| [veterinarian/_care_history.html](../app/templates/veterinarian/_care_history.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_diagnostic_edit_row.html](../app/templates/veterinarian/_diagnostic_edit_row.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_diagnostic_items.html](../app/templates/veterinarian/_diagnostic_items.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_emergency_visit.html](../app/templates/veterinarian/_emergency_visit.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_record_care_menu.html](../app/templates/veterinarian/_record_care_menu.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_record_summary.html](../app/templates/veterinarian/_record_summary.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_schedule_table.html](../app/templates/veterinarian/_schedule_table.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/_type_filter.html](../app/templates/veterinarian/_type_filter.html) | Thành phần dùng lại/partial. | Không khai báo template cha/include tĩnh. |
| [veterinarian/appointment_detail.html](../app/templates/veterinarian/appointment_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html) |
| [veterinarian/appointments.html](../app/templates/veterinarian/appointments.html) | Màn hình/thành phần appointments. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_type_filter.html](../app/templates/veterinarian/_type_filter.html), [veterinarian/_appointment_table.html](../app/templates/veterinarian/_appointment_table.html) |
| [veterinarian/care_setup.html](../app/templates/veterinarian/care_setup.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/dashboard.html](../app/templates/veterinarian/dashboard.html) | Tổng quan hoặc thành phần tổng hợp. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_schedule_table.html](../app/templates/veterinarian/_schedule_table.html) |
| [veterinarian/diagnostic_create.html](../app/templates/veterinarian/diagnostic_create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/diagnostic_detail.html](../app/templates/veterinarian/diagnostic_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_diagnostic_items.html](../app/templates/veterinarian/_diagnostic_items.html) |
| [veterinarian/diagnostic_orders.html](../app/templates/veterinarian/diagnostic_orders.html) | Màn hình/thành phần diagnostic orders. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |
| [veterinarian/diagnostic_results.html](../app/templates/veterinarian/diagnostic_results.html) | Màn hình/thành phần diagnostic results. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_diagnostic_edit_row.html](../app/templates/veterinarian/_diagnostic_edit_row.html) |
| [veterinarian/diagnostic_setup.html](../app/templates/veterinarian/diagnostic_setup.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/follow_up_edit.html](../app/templates/veterinarian/follow_up_edit.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/follow_ups.html](../app/templates/veterinarian/follow_ups.html) | Màn hình/thành phần follow ups. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |
| [veterinarian/history_detail.html](../app/templates/veterinarian/history_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html), [veterinarian/_record_summary.html](../app/templates/veterinarian/_record_summary.html), [veterinarian/_care_history.html](../app/templates/veterinarian/_care_history.html) |
| [veterinarian/leave_create.html](../app/templates/veterinarian/leave_create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/leaves.html](../app/templates/veterinarian/leaves.html) | Màn hình/thành phần leaves. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/medicine_lookup.html](../app/templates/veterinarian/medicine_lookup.html) | Màn hình/thành phần medicine lookup. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/pet_history.html](../app/templates/veterinarian/pet_history.html) | Màn hình/thành phần pet history. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |
| [veterinarian/prescription_detail.html](../app/templates/veterinarian/prescription_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/prescription_edit.html](../app/templates/veterinarian/prescription_edit.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html) |
| [veterinarian/prescription_list.html](../app/templates/veterinarian/prescription_list.html) | Màn hình/thành phần prescription list. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |
| [veterinarian/prescription_setup.html](../app/templates/veterinarian/prescription_setup.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/queue.html](../app/templates/veterinarian/queue.html) | Màn hình/thành phần queue. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_type_filter.html](../app/templates/veterinarian/_type_filter.html), [veterinarian/_appointment_table.html](../app/templates/veterinarian/_appointment_table.html) |
| [veterinarian/record_error.html](../app/templates/veterinarian/record_error.html) | Màn hình/thành phần record error. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/schedules.html](../app/templates/veterinarian/schedules.html) | Màn hình/thành phần schedules. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_schedule_table.html](../app/templates/veterinarian/_schedule_table.html) |
| [veterinarian/setup_required.html](../app/templates/veterinarian/setup_required.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html) |
| [veterinarian/vaccination_create.html](../app/templates/veterinarian/vaccination_create.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html) |
| [veterinarian/vaccinations.html](../app/templates/veterinarian/vaccinations.html) | Màn hình/thành phần vaccinations. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |
| [veterinarian/visit_detail.html](../app/templates/veterinarian/visit_detail.html) | Trang chi tiết nghiệp vụ. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_emergency_visit.html](../app/templates/veterinarian/_emergency_visit.html), [veterinarian/_record_care_menu.html](../app/templates/veterinarian/_record_care_menu.html), [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html), [veterinarian/_record_summary.html](../app/templates/veterinarian/_record_summary.html) |
| [veterinarian/visit_edit.html](../app/templates/veterinarian/visit_edit.html) | Biểu mẫu hoặc màn hình chuẩn bị cấu hình. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pet_information.html](../app/templates/veterinarian/_pet_information.html), [veterinarian/_record_care_menu.html](../app/templates/veterinarian/_record_care_menu.html) |
| [veterinarian/visits.html](../app/templates/veterinarian/visits.html) | Màn hình/thành phần visits. | [layouts/veterinarian.html](../app/templates/layouts/veterinarian.html), [veterinarian/_pagination.html](../app/templates/veterinarian/_pagination.html) |

<a id="s21"></a>
## 21. Danh mục JavaScript và CSS

Các file sau là tài nguyên trong hai thư mục CSS/JS chính của ứng dụng. Chúng không tự quyết định quyền ghi dữ liệu; quyền và trạng thái cuối cùng được kiểm tra tại Backend. Ảnh upload cá nhân và tệp đính kèm không được liệt kê thành danh mục công khai.

### JavaScript

| File | Nhiệm vụ |
| --- | --- |
| [account.js](../app/static/js/account.js) | Tương tác trình duyệt: account. |
| [admin-access.js](../app/static/js/admin-access.js) | Tương tác trình duyệt: admin access. |
| [admin-create-user.js](../app/static/js/admin-create-user.js) | Tương tác trình duyệt: admin create user. |
| [admin-dashboard.js](../app/static/js/admin-dashboard.js) | Tương tác trình duyệt: admin dashboard. |
| [admin-user-detail.js](../app/static/js/admin-user-detail.js) | Tương tác trình duyệt: admin user detail. |
| [admin-users.js](../app/static/js/admin-users.js) | Tương tác trình duyệt: admin users. |
| [appointment-list-refresh.js](../app/static/js/appointment-list-refresh.js) | Tương tác trình duyệt: appointment list refresh. |
| [booking-alerts.js](../app/static/js/booking-alerts.js) | Tương tác trình duyệt: booking alerts. |
| [booking-create.js](../app/static/js/booking-create.js) | Tương tác trình duyệt: booking create. |
| [booking-detail.js](../app/static/js/booking-detail.js) | Tương tác trình duyệt: booking detail. |
| [booking-list-refresh.js](../app/static/js/booking-list-refresh.js) | Tương tác trình duyệt: booking list refresh. |
| [booking-list.js](../app/static/js/booking-list.js) | Tương tác trình duyệt: booking list. |
| [cart.js](../app/static/js/cart.js) | Tương tác trình duyệt: cart. |
| [change-proposal.js](../app/static/js/change-proposal.js) | Tương tác trình duyệt: change proposal. |
| [checkout.js](../app/static/js/checkout.js) | Tương tác trình duyệt: checkout. |
| [dashboard.js](../app/static/js/dashboard.js) | Tương tác trình duyệt: dashboard. |
| [forgot-password-otp.js](../app/static/js/forgot-password-otp.js) | Tương tác trình duyệt: forgot password otp. |
| [forgot-password.js](../app/static/js/forgot-password.js) | Tương tác trình duyệt: forgot password. |
| [home.js](../app/static/js/home.js) | Tương tác trình duyệt: home. |
| [login.js](../app/static/js/login.js) | Tương tác trình duyệt: login. |
| [manager-product.js](../app/static/js/manager-product.js) | Tương tác trình duyệt: manager product. |
| [manager-voucher.js](../app/static/js/manager-voucher.js) | Tương tác trình duyệt: manager voucher. |
| [manager.js](../app/static/js/manager.js) | Tương tác trình duyệt: manager. |
| [notifications.js](../app/static/js/notifications.js) | Hiển thị/tương tác chuông và danh sách thông báo. |
| [orders.js](../app/static/js/orders.js) | Tương tác trình duyệt: orders. |
| [pets.js](../app/static/js/pets.js) | Tương tác trình duyệt: pets. |
| [pickup-deadline.js](../app/static/js/pickup-deadline.js) | Tương tác trình duyệt: pickup deadline. |
| [public-scroll.js](../app/static/js/public-scroll.js) | Tương tác trình duyệt: public scroll. |
| [public.js](../app/static/js/public.js) | Tương tác trình duyệt: public. |
| [reception-overview.js](../app/static/js/reception-overview.js) | Tương tác trình duyệt: reception overview. |
| [reception-shop-payment.js](../app/static/js/reception-shop-payment.js) | Tương tác trình duyệt: reception shop payment. |
| [reception-shop-scroll.js](../app/static/js/reception-shop-scroll.js) | Tương tác trình duyệt: reception shop scroll. |
| [receptionist-appointments.js](../app/static/js/receptionist-appointments.js) | Tương tác trình duyệt: receptionist appointments. |
| [refund-ui.js](../app/static/js/refund-ui.js) | Tương tác trình duyệt: refund ui. |
| [register.js](../app/static/js/register.js) | Tương tác trình duyệt: register. |
| [request-modal.js](../app/static/js/request-modal.js) | Tương tác trình duyệt: request modal. |
| [reschedule-request.js](../app/static/js/reschedule-request.js) | Tương tác trình duyệt: reschedule request. |
| [reset-password.js](../app/static/js/reset-password.js) | Tương tác trình duyệt: reset password. |
| [return-processing.js](../app/static/js/return-processing.js) | Tương tác trình duyệt: return processing. |
| [return-request.js](../app/static/js/return-request.js) | Tương tác trình duyệt: return request. |
| [seasonal-winter.js](../app/static/js/seasonal-winter.js) | Tương tác trình duyệt: seasonal winter. |
| [shop-order-payment.js](../app/static/js/shop-order-payment.js) | Tương tác trình duyệt: shop order payment. |
| [shop.js](../app/static/js/shop.js) | Tương tác trình duyệt: shop. |
| [verify-email.js](../app/static/js/verify-email.js) | Tương tác trình duyệt: verify email. |
| [veterinarian-diagnostics.js](../app/static/js/veterinarian-diagnostics.js) | Tương tác trình duyệt: veterinarian diagnostics. |
| [veterinarian-lookup.js](../app/static/js/veterinarian-lookup.js) | Tương tác trình duyệt: veterinarian lookup. |
| [veterinarian-prescriptions.js](../app/static/js/veterinarian-prescriptions.js) | Tương tác trình duyệt: veterinarian prescriptions. |
| [veterinarian-vaccinations.js](../app/static/js/veterinarian-vaccinations.js) | Tương tác trình duyệt: veterinarian vaccinations. |
| [vetmate-toast.js](../app/static/js/vetmate-toast.js) | Tương tác trình duyệt: vetmate toast. |

### CSS

| File | Nhiệm vụ |
| --- | --- |
| [account.css](../app/static/css/account.css) | Định dạng giao diện: account. |
| [admin-access.css](../app/static/css/admin-access.css) | Định dạng giao diện: admin access. |
| [auth.css](../app/static/css/auth.css) | Định dạng giao diện: auth. |
| [booking.css](../app/static/css/booking.css) | Định dạng giao diện: booking. |
| [cart.css](../app/static/css/cart.css) | Định dạng giao diện: cart. |
| [dashboard.css](../app/static/css/dashboard.css) | Định dạng giao diện: dashboard. |
| [emergency.css](../app/static/css/emergency.css) | Định dạng giao diện: emergency. |
| [forgot-password.css](../app/static/css/forgot-password.css) | Định dạng giao diện: forgot password. |
| [home-redesign.css](../app/static/css/home-redesign.css) | Định dạng giao diện: home redesign. |
| [home.css](../app/static/css/home.css) | Định dạng giao diện: home. |
| [manager-product.css](../app/static/css/manager-product.css) | Định dạng giao diện: manager product. |
| [manager-reports.css](../app/static/css/manager-reports.css) | Định dạng giao diện: manager reports. |
| [manager-shop-orders.css](../app/static/css/manager-shop-orders.css) | Định dạng giao diện: manager shop orders. |
| [manager-stock-shop.css](../app/static/css/manager-stock-shop.css) | Định dạng giao diện: manager stock shop. |
| [manager-voucher.css](../app/static/css/manager-voucher.css) | Định dạng giao diện: manager voucher. |
| [manager.css](../app/static/css/manager.css) | Định dạng giao diện: manager. |
| [notifications.css](../app/static/css/notifications.css) | Định dạng thông báo. |
| [owner-invoices.css](../app/static/css/owner-invoices.css) | Định dạng giao diện: owner invoices. |
| [pet-health.css](../app/static/css/pet-health.css) | Định dạng giao diện: pet health. |
| [pets.css](../app/static/css/pets.css) | Định dạng giao diện: pets. |
| [pickup-deadline.css](../app/static/css/pickup-deadline.css) | Định dạng giao diện: pickup deadline. |
| [public-pages.css](../app/static/css/public-pages.css) | Bố cục trang công khai, giới thiệu/liên hệ và khung tư vấn sản phẩm. |
| [public.css](../app/static/css/public.css) | Định dạng giao diện: public. |
| [reception-billing.css](../app/static/css/reception-billing.css) | Định dạng giao diện: reception billing. |
| [reception-overview.css](../app/static/css/reception-overview.css) | Định dạng giao diện: reception overview. |
| [reception-shop.css](../app/static/css/reception-shop.css) | Định dạng giao diện: reception shop. |
| [receptionist.css](../app/static/css/receptionist.css) | Định dạng giao diện: receptionist. |
| [refund-ui.css](../app/static/css/refund-ui.css) | Định dạng giao diện: refund ui. |
| [register.css](../app/static/css/register.css) | Định dạng giao diện: register. |
| [request-modal.css](../app/static/css/request-modal.css) | Định dạng giao diện: request modal. |
| [return-request.css](../app/static/css/return-request.css) | Định dạng giao diện: return request. |
| [seasonal-winter.css](../app/static/css/seasonal-winter.css) | Định dạng giao diện: seasonal winter. |
| [shop-order-completed.css](../app/static/css/shop-order-completed.css) | Định dạng giao diện: shop order completed. |
| [shop.css](../app/static/css/shop.css) | Định dạng giao diện: shop. |
| [theme.css](../app/static/css/theme.css) | Chuyển chế độ giao diện theo cơ chế hiện tại. |
| [veterinarian.css](../app/static/css/veterinarian.css) | Định dạng giao diện: veterinarian. |
| [vetmate-mascot.css](../app/static/css/vetmate-mascot.css) | Định dạng giao diện: vetmate mascot. |
| [vetmate-toast.css](../app/static/css/vetmate-toast.css) | Định dạng giao diện: vetmate toast. |
| [vouchers.css](../app/static/css/vouchers.css) | Định dạng giao diện: vouchers. |

<a id="s22"></a>
## 22. Danh mục SQL theo vị trí mới

Danh mục phản ánh **88 file SQL có trong workspace**, gồm cả 5 file kiểm thử cục bộ bị ignore. Trình tự tham chiếu và phụ thuộc xem [database/README.md](../database/README.md). Mục đích dưới đây lấy từ bảng phân loại đã cập nhật; không thực thi SQL khi sinh danh mục. Di chuyển thư mục không thay đổi checksum SQL hoặc trạng thái database.

### migrations

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [08_booking_clinic_fk.sql](../database/migrations/08_booking_clinic_fk.sql) | FK booking–clinic | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [09_booking_workflow.sql](../database/migrations/09_booking_workflow.sql) | Tiếp nhận trực tiếp, nguồn đặt và ràng buộc loại hẹn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [10.1_booking_preferred_veterinarian.sql](../database/migrations/10.1_booking_preferred_veterinarian.sql) | Bác sĩ mong muốn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [11.1_booking_appointment_requests.sql](../database/migrations/11.1_booking_appointment_requests.sql) | Yêu cầu điều chỉnh/hủy lịch hẹn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [11.2_booking_request_holds.sql](../database/migrations/11.2_booking_request_holds.sql) | Thời hạn giữ chỗ cho yêu cầu | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [12.1_notification.sql](../database/migrations/12.1_notification.sql) | Bảng thông báo chung | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [14_medical_prescription_inventory_fk.sql](../database/migrations/14_medical_prescription_inventory_fk.sql) | FK chi tiết đơn thuốc sang sản phẩm | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BOOK01_intake_mode.sql](../database/migrations/BOOK01_intake_mode.sql) | Bổ sung intakeMode cho lịch hẹn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [MERGE04A_emergency_billing.sql](../database/migrations/MERGE04A_emergency_billing.sql) | Cho hóa đơn CLINIC gắn ca cấp cứu chưa xác định chủ nuôi; mở rộng điện thoại; chạy sau QLPK_17 và BILL04_online_invoice | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [MERGE04B_vaccination_stock.sql](../database/migrations/MERGE04B_vaccination_stock.sql) | Liên kết vaccine/lần tiêm với sản phẩm/lô, giao dịch VACCINATION và chi tiết hóa đơn; chạy sau nền tiêm phòng, kho và BILL | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_02_shared_audit.sql](../database/migrations/QLPK_02_shared_audit.sql) | Nhật ký audit dùng chung | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_05_service_pricing.sql](../database/migrations/QLPK_05_service_pricing.sql) | Lịch giá và dịch vụ đã thực hiện | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_07_schedule_teams.sql](../database/migrations/QLPK_07_schedule_teams.sql) | Nhóm và quy tắc lịch luân phiên | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_09_leave_policy.sql](../database/migrations/QLPK_09_leave_policy.sql) | Chính sách nghỉ 24 giờ, ngày nghỉ và phương án thay thế | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_10_leave_impacts.sql](../database/migrations/QLPK_10_leave_impacts.sql) | Tác động cần điều phối khi duyệt nghỉ | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_12_inventory_catalog.sql](../database/migrations/QLPK_12_inventory_catalog.sql) | Nhà cung cấp, lịch sử giá sản phẩm và phần mở rộng danh mục | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_14_inventory_stock.sql](../database/migrations/QLPK_14_inventory_stock.sql) | Lô hàng, giao dịch kho và các ràng buộc liên quan | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_17_emergency_temporary_pets.sql](../database/migrations/QLPK_17_emergency_temporary_pets.sql) | Bổ sung thông tin hồ sơ tạm vào pets | DDL, quyền hoặc dữ liệu nền theo nhóm |

### migrations/billing

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [BILL01_migration.sql](../database/migrations/billing/BILL01_migration.sql) | Hóa đơn và chi tiết hóa đơn khám | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL02_migration.sql](../database/migrations/billing/BILL02_migration.sql) | Hóa đơn POS, phân bổ lô và thanh toán | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL02_v2_migration.sql](../database/migrations/billing/BILL02_v2_migration.sql) | Thông tin khách hàng và giao dịch chuyển khoản POS | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL03_migration.sql](../database/migrations/billing/BILL03_migration.sql) | Liên kết hóa đơn với đơn cửa hàng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL04_online_invoice.sql](../database/migrations/billing/BILL04_online_invoice.sql) | Loại hóa đơn ONLINE | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL04_sepay_migration.sql](../database/migrations/billing/BILL04_sepay_migration.sql) | Tham chiếu thanh toán hóa đơn đã hủy | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL06_migration.sql](../database/migrations/billing/BILL06_migration.sql) | Điều chỉnh, trả hàng, hoàn tiền và đối soát hóa đơn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [BILL06_v2_migration.sql](../database/migrations/billing/BILL06_v2_migration.sql) | Bổ sung thời điểm phát hành và chỉ mục liên quan | DDL, quyền hoặc dữ liệu nền theo nhóm |

### migrations/shop

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [SHOP_01_product_catalog.sql](../database/migrations/shop/SHOP_01_product_catalog.sql) | Mở rộng thuộc tính và chính sách bán sản phẩm | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_02_product_variants.sql](../database/migrations/shop/SHOP_02_product_variants.sql) | Nhóm và biến thể sản phẩm | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_03_cart.sql](../database/migrations/shop/SHOP_03_cart.sql) | Giỏ hàng và chi tiết | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_04_cart_merge_receipts.sql](../database/migrations/shop/SHOP_04_cart_merge_receipts.sql) | Ghi nhận gộp giỏ hàng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_05_orders.sql](../database/migrations/shop/SHOP_05_orders.sql) | Đơn hàng và chi tiết | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_06_storefront.sql](../database/migrations/shop/SHOP_06_storefront.sql) | Dữ liệu hỗ trợ giao diện cửa hàng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_07_order_checkout.sql](../database/migrations/shop/SHOP_07_order_checkout.sql) | Thông tin checkout | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_08_order_placement.sql](../database/migrations/shop/SHOP_08_order_placement.sql) | Đặt đơn và giữ tồn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_09_order_workflow.sql](../database/migrations/shop/SHOP_09_order_workflow.sql) | Trạng thái đơn và yêu cầu hủy | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_10_fulfillment.sql](../database/migrations/shop/SHOP_10_fulfillment.sql) | Thực hiện và bàn giao đơn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_11_sepay_payment.sql](../database/migrations/shop/SHOP_11_sepay_payment.sql) | Giao dịch thanh toán SePay | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_12_ghn_and_online_delivery.sql](../database/migrations/shop/SHOP_12_ghn_and_online_delivery.sql) | GHN, giao hàng và ngoại lệ thanh toán | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_13_ghn_simulator.sql](../database/migrations/shop/SHOP_13_ghn_simulator.sql) | Nguồn vận chuyển và bảng sự kiện; vẫn là migration cấu trúc | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_14_return_inspection.sql](../database/migrations/shop/SHOP_14_return_inspection.sql) | Kiểm tra hàng trả | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_15_pickup_deadline.sql](../database/migrations/shop/SHOP_15_pickup_deadline.sql) | Hạn và gia hạn nhận hàng tại quầy | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_16_refunds.sql](../database/migrations/shop/SHOP_16_refunds.sql) | Hoàn tiền đơn hàng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_17_ghn_tracking_history.sql](../database/migrations/shop/SHOP_17_ghn_tracking_history.sql) | Thông tin theo dõi vận đơn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_18_return_requests.sql](../database/migrations/shop/SHOP_18_return_requests.sql) | Yêu cầu trả hàng, chi tiết và minh chứng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_19_return_processing.sql](../database/migrations/shop/SHOP_19_return_processing.sql) | Xử lý trả hàng, kiểm tra lô và hoàn tiền | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_20_return_inspection_reconciliation.sql](../database/migrations/shop/SHOP_20_return_inspection_reconciliation.sql) | Đối soát hàng trả và tồn kho | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_21_return_reconciliation_fix.sql](../database/migrations/shop/SHOP_21_return_reconciliation_fix.sql) | Bổ sung dữ liệu xử lý chênh lệch | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_22_return_shipping.sql](../database/migrations/shop/SHOP_22_return_shipping.sql) | Vận chuyển hàng trả | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_23_return_fees.sql](../database/migrations/shop/SHOP_23_return_fees.sql) | Phí trả hàng và bên chịu phí | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_24_return_shipping_lifecycle.sql](../database/migrations/shop/SHOP_24_return_shipping_lifecycle.sql) | Số lần và lịch sử vận chuyển hàng trả | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_25_parcel_dimensions.sql](../database/migrations/shop/SHOP_25_parcel_dimensions.sql) | Khối lượng, kích thước và thông tin kiện hàng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_26_vouchers.sql](../database/migrations/shop/SHOP_26_vouchers.sql) | Các bảng voucher và giảm giá đơn hàng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [SHOP_27_voucher_lifecycle.sql](../database/migrations/shop/SHOP_27_voucher_lifecycle.sql) | Trigger cập nhật lượt sử dụng voucher theo trạng thái đơn | DDL, quyền hoặc dữ liệu nền theo nhóm |

### permissions

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [15_seed_veterinarian_phase1_permissions.sql](../database/permissions/15_seed_veterinarian_phase1_permissions.sql) | Tổng quan, lịch và nghỉ phép bác sĩ | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [16_seed_veterinarian_phase2_permissions.sql](../database/permissions/16_seed_veterinarian_phase2_permissions.sql) | Lịch khám, hàng đợi, bắt đầu và xem ca | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [17_seed_veterinarian_phase3_permissions.sql](../database/permissions/17_seed_veterinarian_phase3_permissions.sql) | Bệnh án và hoàn tất ca | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [19_seed_veterinarian_phase4_permissions.sql](../database/permissions/19_seed_veterinarian_phase4_permissions.sql) | Chỉ định và kết quả | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [20_seed_veterinarian_phase5_permissions.sql](../database/permissions/20_seed_veterinarian_phase5_permissions.sql) | Đơn thuốc | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [22_seed_veterinarian_phase6_permissions.sql](../database/permissions/22_seed_veterinarian_phase6_permissions.sql) | Tiêm phòng và tái khám | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [ADMIN07_seed_reception_owner_permissions.sql](../database/permissions/ADMIN07_seed_reception_owner_permissions.sql) | Quyền lịch hẹn, hồ sơ, cửa hàng, hóa đơn và thông báo cho lễ tân/chủ nuôi | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_01_seed_manager_permissions.sql](../database/permissions/QLPK_01_seed_manager_permissions.sql) | Tổng quan quản lý | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_04_seed_staff_permissions.sql](../database/permissions/QLPK_04_seed_staff_permissions.sql) | Hồ sơ nhân sự/chuyên môn | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_06_seed_service_permissions.sql](../database/permissions/QLPK_06_seed_service_permissions.sql) | Dịch vụ và lịch giá | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_08_seed_schedule_permissions.sql](../database/permissions/QLPK_08_seed_schedule_permissions.sql) | Lịch bác sĩ | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_11_seed_leave_permissions.sql](../database/permissions/QLPK_11_seed_leave_permissions.sql) | Duyệt nghỉ và điều phối | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_13_seed_inventory_permissions.sql](../database/permissions/QLPK_13_seed_inventory_permissions.sql) | Danh mục thuốc/sản phẩm, nhà cung cấp | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_15_seed_stock_permissions.sql](../database/permissions/QLPK_15_seed_stock_permissions.sql) | Kho và cấp phát | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_16_seed_report_permissions.sql](../database/permissions/QLPK_16_seed_report_permissions.sql) | Báo cáo và xuất Excel | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_SHOP04_permissions.sql](../database/permissions/QLPK_SHOP04_permissions.sql) | Xem và quản lý voucher cho CLINIC_MANAGER | DDL, quyền hoặc dữ liệu nền theo nhóm |

### schema

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [01_create_schemas.sql](../database/schema/01_create_schemas.sql) | Tạo các schema PostgreSQL | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [02_auth.sql](../database/schema/02_auth.sql) | User, role, permission, liên kết quyền và token xác minh | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [04_medical_pet.sql](../database/schema/04_medical_pet.sql) | Hồ sơ chủ nuôi, loài, giống và thú cưng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [06_booking.sql](../database/schema/06_booking.sql) | Lịch hẹn và hàng đợi | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [07_clinic.sql](../database/schema/07_clinic.sql) | Nhân sự, bác sĩ, chuyên môn, dịch vụ, lịch làm và đơn nghỉ nền | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [10_medical_visits.sql](../database/schema/10_medical_visits.sql) | Ca khám, bác sĩ tham gia và lịch sử cân nặng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [11_medical_diagnostics.sql](../database/schema/11_medical_diagnostics.sql) | Chỉ định và các mục kết quả | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [12_medical_vaccinations_followups.sql](../database/schema/12_medical_vaccinations_followups.sql) | Vaccine, ghi nhận tiêm và đề nghị tái khám | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [13_medical_prescriptions.sql](../database/schema/13_medical_prescriptions.sql) | Đơn thuốc và chi tiết | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [21_inventory_medicine_catalog.sql](../database/schema/21_inventory_medicine_catalog.sql) | Nhóm sản phẩm, sản phẩm và hồ sơ thuốc tối thiểu | DDL, quyền hoặc dữ liệu nền theo nhóm |

### seeds

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [03_seed_auth.sql](../database/seeds/03_seed_auth.sql) | Role, permission và mapping nền | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [05_seed_medical_catalog.sql](../database/seeds/05_seed_medical_catalog.sql) | Loài và giống thú cưng | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [ADMIN01_staff_roles.sql](../database/seeds/ADMIN01_staff_roles.sql) | Bổ sung hồ sơ nhân viên/bác sĩ còn thiếu từ role của tài khoản hiện có; không tạo tài khoản mới | DDL, quyền hoặc dữ liệu nền theo nhóm |
| [QLPK_03_bootstrap_manager_staff.sql](../database/seeds/QLPK_03_bootstrap_manager_staff.sql) | Bổ sung hồ sơ nhân viên quản lý còn thiếu, dùng tài khoản đã có | DDL, quyền hoặc dữ liệu nền theo nhóm |

### testing

| File | Nội dung | Phạm vi |
| --- | --- | --- |
| [10_seed_clinic_demo.sql](../database/testing/10_seed_clinic_demo.sql) | Demo phòng khám/đặt lịch, có giả định tài khoản riêng trong nội dung; không phải bước dựng database bắt buộc | Chỉ cục bộ/kiểm thử |
| [18_seed_veterinarian_phase3_test_data.sql](../database/testing/18_seed_veterinarian_phase3_test_data.sql) | Dữ liệu bác sĩ giai đoạn 3; file cục bộ đang được `.gitignore` loại trừ | Chỉ cục bộ/kiểm thử |
| [23_seed_veterinarian_all_phases_test_data.sql](../database/testing/23_seed_veterinarian_all_phases_test_data.sql) | Dữ liệu kiểm thử nhiều giai đoạn bác sĩ; file cục bộ đang được `.gitignore` loại trừ | Chỉ cục bộ/kiểm thử |
| [QLPK_seed_vaccination_reminder_testing.sql](../database/testing/QLPK_seed_vaccination_reminder_testing.sql) | Nhắc tiêm phòng, dùng tài khoản chủ nuôi/bác sĩ/lễ tân có sẵn theo cấu hình trong file | Chỉ cục bộ/kiểm thử |
| [SHOP_26_vouchers_seed.sql](../database/testing/SHOP_26_vouchers_seed.sql) | Voucher mẫu, có mã PETTEST; tùy chọn sau SHOP_26/27, không bắt buộc để khởi tạo cấu trúc | Chỉ cục bộ/kiểm thử |

<a id="s23"></a>
## 23. Kiểm thử, công cụ và tài liệu

Các mục này phục vụ bảo trì và kiểm thử, không được website tự gọi chỉ vì file tồn tại. `tests/`, `report/`, `database/testing/` bị ignore theo quy ước hiện tại; repository của người khác có thể không có đủ các tài liệu cục bộ này. Không tự chạy các công cụ tạo tài khoản, seed, sửa dữ liệu hoặc gửi email khi chỉ muốn đọc tài liệu.

### Kiểm thử Python cục bộ

| File | Hàm test khai báo | Nhóm |
| --- | --- | --- |
| [inventory_fixture.py](../tests/inventory_fixture.py) | 0 | Kịch bản/fixture inventory fixture. |
| [test_admin_staff_identity.py](../tests/test_admin_staff_identity.py) | 10 | Kịch bản/fixture admin staff identity. |
| [test_booking_integration.py](../tests/test_booking_integration.py) | 15 | Kịch bản/fixture booking integration. |
| [test_emergency_intake.py](../tests/test_emergency_intake.py) | 38 | Kịch bản/fixture emergency intake. |
| [test_follow_up_flow.py](../tests/test_follow_up_flow.py) | 16 | Kịch bản/fixture follow up flow. |
| [test_leave_coverage_scope.py](../tests/test_leave_coverage_scope.py) | 6 | Kịch bản/fixture leave coverage scope. |
| [test_leave_policy.py](../tests/test_leave_policy.py) | 26 | Kịch bản/fixture leave policy. |
| [test_manager_phase1.py](../tests/test_manager_phase1.py) | 14 | Kịch bản/fixture manager phase1. |
| [test_manager_phase2.py](../tests/test_manager_phase2.py) | 27 | Kịch bản/fixture manager phase2. |
| [test_manager_phase3.py](../tests/test_manager_phase3.py) | 32 | Kịch bản/fixture manager phase3. |
| [test_manager_phase4.py](../tests/test_manager_phase4.py) | 32 | Kịch bản/fixture manager phase4. |
| [test_manager_phase5.py](../tests/test_manager_phase5.py) | 34 | Kịch bản/fixture manager phase5. |
| [test_manager_phase6.py](../tests/test_manager_phase6.py) | 22 | Kịch bản/fixture manager phase6. |
| [test_manager_phase7.py](../tests/test_manager_phase7.py) | 31 | Kịch bản/fixture manager phase7. |
| [test_manager_phase8.py](../tests/test_manager_phase8.py) | 29 | Kịch bản/fixture manager phase8. |
| [test_manager_phase9.py](../tests/test_manager_phase9.py) | 7 | Kịch bản/fixture manager phase9. |
| [test_manager_schedule_display.py](../tests/test_manager_schedule_display.py) | 8 | Kịch bản/fixture manager schedule display. |
| [test_request_policy.py](../tests/test_request_policy.py) | 1 | Kịch bản/fixture request policy. |
| [test_schedule_leave_display.py](../tests/test_schedule_leave_display.py) | 5 | Kịch bản/fixture schedule leave display. |
| [test_shared_audit.py](../tests/test_shared_audit.py) | 10 | Kịch bản/fixture shared audit. |
| [test_staff_notifications.py](../tests/test_staff_notifications.py) | 14 | Kịch bản/fixture staff notifications. |
| [test_veterinarian_phase1.py](../tests/test_veterinarian_phase1.py) | 17 | Kịch bản/fixture veterinarian phase1. |
| [test_veterinarian_phase2.py](../tests/test_veterinarian_phase2.py) | 20 | Kịch bản/fixture veterinarian phase2. |
| [test_veterinarian_phase3.py](../tests/test_veterinarian_phase3.py) | 27 | Kịch bản/fixture veterinarian phase3. |
| [test_veterinarian_phase4.py](../tests/test_veterinarian_phase4.py) | 28 | Kịch bản/fixture veterinarian phase4. |
| [test_veterinarian_phase5.py](../tests/test_veterinarian_phase5.py) | 23 | Kịch bản/fixture veterinarian phase5. |
| [test_veterinarian_phase6.py](../tests/test_veterinarian_phase6.py) | 45 | Kịch bản/fixture veterinarian phase6. |
| [test_veterinarian_phase7.py](../tests/test_veterinarian_phase7.py) | 17 | Kịch bản/fixture veterinarian phase7. |

Số hàm khai báo không phải số test đã chạy/đạt. Bộ dữ liệu, SQLite trong bộ nhớ và môi trường PostgreSQL có thể bao phủ các tình huống khác nhau. Không gán kết quả lịch sử của một giai đoạn cho toàn bộ phiên bản sau merge.

### Công cụ và tệp cấu hình được theo dõi

| File | Ghi chú |
| --- | --- |
| [run.py](../run.py) | Chạy ứng dụng development. |
| [requirements.txt](../requirements.txt) | Thư viện Python. |
| [.gitignore](../.gitignore) | Quy tắc Git ignore. |
| [scripts/assign_role.py](../scripts/assign_role.py) | Đọc mã nguồn trước khi chạy; có thể ghi dữ liệu hoặc tạo tài khoản. |
| [scripts/create_admin.py](../scripts/create_admin.py) | Đọc mã nguồn trước khi chạy; có thể ghi dữ liệu hoặc tạo tài khoản. |

### Tài liệu trong report/

| Tệp | Cách sử dụng |
| --- | --- |
| [cac_bang.docx](../report/cac_bang.docx) | Báo cáo hoặc tài liệu thiết kế; không tự xác nhận đầy đủ trạng thái DB/source hiện tại. |
| [Chuong_1_Co_so_ly_thuyet_va_cong_nghe_su_dung.md](../report/Chuong_1_Co_so_ly_thuyet_va_cong_nghe_su_dung.md) | Hướng dẫn/chuyên đề cục bộ; kiểm tra lại tên SQL và điều kiện hiện hành. |
| [Huong_dan_chuyen_audit_dung_chung.md](../report/Huong_dan_chuyen_audit_dung_chung.md) | Hướng dẫn/chuyên đề cục bộ; kiểm tra lại tên SQL và điều kiện hiện hành. |
| [Huong_dan_du_lieu_kiem_thu_toan_he_thong.md](../report/Huong_dan_du_lieu_kiem_thu_toan_he_thong.md) | Hướng dẫn/chuyên đề cục bộ; kiểm tra lại tên SQL và điều kiện hiện hành. |
| [Huong_dan_du_lieu_thuoc_va_ton_kho.md](../report/Huong_dan_du_lieu_thuoc_va_ton_kho.md) | Hướng dẫn/chuyên đề cục bộ; kiểm tra lại tên SQL và điều kiện hiện hành. |
| [Huong_dan_kiem_thu_bac_si_7_giai_doan.md](../report/Huong_dan_kiem_thu_bac_si_7_giai_doan.md) | Hướng dẫn/chuyên đề cục bộ; kiểm tra lại tên SQL và điều kiện hiện hành. |
| [Ke_hoach_hoan_thien_ngoai_le_thong_bao_tai_kham_nhac_tiem.md](../report/Ke_hoach_hoan_thien_ngoai_le_thong_bao_tai_kham_nhac_tiem.md) | Kế hoạch lịch sử; phạm vi/trạng thái cần đối chiếu mã nguồn hiện tại. |
| [Ke_hoach_trien_khai_module_bac_si_thu_y.md](../report/Ke_hoach_trien_khai_module_bac_si_thu_y.md) | Kế hoạch lịch sử; phạm vi/trạng thái cần đối chiếu mã nguồn hiện tại. |
| [Ke_hoach_trien_khai_module_quan_ly_phong_kham.md](../report/Ke_hoach_trien_khai_module_quan_ly_phong_kham.md) | Kế hoạch lịch sử; phạm vi/trạng thái cần đối chiếu mã nguồn hiện tại. |
| [Kich_ban_kiem_thu_web_bac_si_va_quan_ly_phong_kham.md](../report/Kich_ban_kiem_thu_web_bac_si_va_quan_ly_phong_kham.md) | Hướng dẫn/chuyên đề cục bộ; kiểm tra lại tên SQL và điều kiện hiện hành. |
| [readme.md](../report/readme.md) | Tài liệu hệ thống hiện hành, chính là file này. |
| [readme1.md](../report/readme1.md) | Bản lịch sử trước tích hợp, không thay hướng dẫn hiện tại. |
| [Review_bieu_do_bao_cao_quan_ly_01_12_2026.md](../report/Review_bieu_do_bao_cao_quan_ly_01_12_2026.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_chinh_sach_nghi_phep_24h.md](../report/Review_chinh_sach_nghi_phep_24h.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_dieu_chinh_giao_dien_quan_ly_30_11_2026.md](../report/Review_dieu_chinh_giao_dien_quan_ly_30_11_2026.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_1_bac_si_thu_y.md](../report/Review_giai_doan_1_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_1_quan_ly_phong_kham.md](../report/Review_giai_doan_1_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_2_bac_si_thu_y.md](../report/Review_giai_doan_2_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_2_quan_ly_phong_kham.md](../report/Review_giai_doan_2_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_3_bac_si_thu_y.md](../report/Review_giai_doan_3_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_3_quan_ly_phong_kham.md](../report/Review_giai_doan_3_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_4_bac_si_thu_y.md](../report/Review_giai_doan_4_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_4_quan_ly_phong_kham.md](../report/Review_giai_doan_4_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_5_bac_si_thu_y.md](../report/Review_giai_doan_5_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_5_quan_ly_phong_kham.md](../report/Review_giai_doan_5_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_6_bac_si_thu_y.md](../report/Review_giai_doan_6_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_6_quan_ly_phong_kham.md](../report/Review_giai_doan_6_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_7_bac_si_thu_y.md](../report/Review_giai_doan_7_bac_si_thu_y.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_7_quan_ly_phong_kham.md](../report/Review_giai_doan_7_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_8_quan_ly_phong_kham.md](../report/Review_giai_doan_8_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_giai_doan_9_quan_ly_phong_kham.md](../report/Review_giai_doan_9_quan_ly_phong_kham.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_sua_luong_dat_lich_2026_11_27.md](../report/Review_sua_luong_dat_lich_2026_11_27.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Review_toi_uu_lich_bac_si_01_12_2026.md](../report/Review_toi_uu_lich_bac_si_01_12_2026.md) | Biên bản rà soát tại thời điểm ghi; không phải chứng nhận toàn phiên bản mới. |
| [Tiểu luận chuyên ngành (Báo cáo).docx](../report/Ti%E1%BB%83u%20lu%E1%BA%ADn%20chuy%C3%AAn%20ng%C3%A0nh%20%28B%C3%A1o%20c%C3%A1o%29.docx) | Báo cáo hoặc tài liệu thiết kế; không tự xác nhận đầy đủ trạng thái DB/source hiện tại. |
| [Tiểu luận chuyên ngành (Hoàn thiện chương 4).docx](../report/Ti%E1%BB%83u%20lu%E1%BA%ADn%20chuy%C3%AAn%20ng%C3%A0nh%20%28Ho%C3%A0n%20thi%E1%BB%87n%20ch%C6%B0%C6%A1ng%204%29.docx) | Báo cáo hoặc tài liệu thiết kế; không tự xác nhận đầy đủ trạng thái DB/source hiện tại. |
| [VetMate_Chuc_nang_5_role_va_luong_nghiep_vu.docx](../report/VetMate_Chuc_nang_5_role_va_luong_nghiep_vu.docx) | Báo cáo hoặc tài liệu thiết kế; không tự xác nhận đầy đủ trạng thái DB/source hiện tại. |
| [~$ểu luận chuyên ngành (Hoàn thiện chương 4).docx](../report/~%24%E1%BB%83u%20lu%E1%BA%ADn%20chuy%C3%AAn%20ng%C3%A0nh%20%28Ho%C3%A0n%20thi%E1%BB%87n%20ch%C6%B0%C6%A1ng%204%29.docx) | Báo cáo hoặc tài liệu thiết kế; không tự xác nhận đầy đủ trạng thái DB/source hiện tại. |

### Quy tắc cập nhật tài liệu

Khi thay route/model hoặc di chuyển SQL, cập nhật danh mục và đường dẫn ở hai README. Khi thay quy trình, phân biệt trạng thái của lịch, ca, kho, thanh toán và đơn SHOP; không dùng một nhãn chung để suy ra mọi đối tượng đã hoàn tất. Không đưa giá trị `.env`, mã OTP, khóa webhook hoặc dữ liệu riêng của người dùng vào bản đồ mã nguồn.
