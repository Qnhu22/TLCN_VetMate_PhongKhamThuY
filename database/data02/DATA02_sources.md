# DATA02 – Nguồn Tham khảo & Đối chiếu Dữ liệu Thực tế

Ngày truy cập & đối chiếu: **2026-12-16**  
Ghi chú: Toàn bộ **giá bán (VNĐ)** trong DATA02 là **giá mô phỏng phục vụ đồ án**, được tham khảo từ mặt bằng giá thị trường Việt Nam tại các nguồn dưới đây; thông tin chuyên môn thuốc và vaccine được đối chiếu từ trang chính thức của nhà sản xuất hoặc nhà phân phối thú y uy tín, không tự suy diễn liều dùng.

---

## 1. Thức ăn, bánh thưởng, vệ sinh & phụ kiện thú cưng

| Nhóm / Thương hiệu | Mã sản phẩm đại diện | Tên tài liệu / Website | URL | Đơn vị phát hành | Thông tin đã sử dụng | Chưa xác minh / Mô phỏng |
|---|---|---|---|---|---|---|
| Royal Canin (Chó & Mèo) | `FOOD-DOG-001..004`, `FOOD-CAT-001..005` | Royal Canin Việt Nam | https://www.royalcanin.com/vn | Royal Canin | Quy cách 400g/800g/2kg/4kg, phân nhóm giống nhỏ/vừa/lớn, Indoor 27, Kitten, Mother & Babycat | Giá bán chính thức tùy đại lý (dùng giá tham khảo VN) |
| Royal Canin / SmartHeart / CIAO / Whiskas | `FOOD-DOG-007..008`, `FOOD-CAT-006..007`, `TREAT-CAT-001..002`, `TREAT-DOG-003` | Paddy Pet Shop | https://paddy.vn | Paddy.vn | Tên thương mại, quy cách gói 80g/4x14g/1.2kg/1.5kg, mức giá tham khảo | Kích thước thùng vận chuyển GHN (ước lượng đóng gói) |
| Pedigree | `FOOD-DOG-005..006`, `FOOD-DOG-009`, `TREAT-DOG-001..002` | Emart Mall Việt Nam | https://www.emartmall.com.vn | Emart Vietnam | Quy cách 1.5kg, 3kg, Pate 130g, Dentastix 75g/180g và khoảng giá bán lẻ | Kích thước đóng gói |
| Me-O, Versele-Laga, Phụ kiện & Vật tư | `FOOD-CAT-008..009`, `TREAT-CAT-003`, `SM-FOOD-001..003`, `ACC-*`, `HYG-CARE-003..004`, `SUP-MED-*` | Pet Mart Việt Nam | https://petmart.vn | Pet Mart | Tên sản phẩm, quy cách, thương hiệu Versele-Laga, giá tham khảo | Kích thước đóng gói & nhà sản xuất vật tư nội địa (mô phỏng) |
| Cat's Best | `HYG-CAT-001..003` | Pet Things / Little Dog | https://www.petthings.vn ; https://littledog.vn | Pet Things / Little Dog | Phân loại Original 5L/10L, Smart Pellets 5L, xuất xứ Đức, khoảng giá | Trọng lượng vận chuyển quy đổi |
| KONG | `ACC-TOY-001..002` | Petmall Việt Nam | https://petmall.vn | Petmall | KONG Classic Size S, Size M, khoảng giá tham khảo 180.000–450.000 đ | Kích thước hộp chi tiết |
| Virbac (Chăm sóc tai & da) | `HYG-CARE-001..002`, `MED-DERM-002` | Virbac Global / VN | https://www.virbac.com | Virbac | Tên thương mại Epi-Otic (60ml/125ml), Ketochlor (200ml), thành phần & công dụng | Giá bán lẻ tùy phòng khám |

---

## 2. Thuốc thú y (Chuyên môn từ nhà sản xuất & tài liệu thú y)

| Mã thuốc | Tên thương mại | Website / Tài liệu | URL | Nhà sản xuất | Thông tin chuyên môn đã sử dụng | Chưa xác minh / Ghi chú |
|---|---|---|---|---|---|---|
| `MED-PAR-001`, `MED-PAR-002` | NexGard, NexGard Spectra | Tiến Thắng Vet (tham chiếu hướng dẫn NSX) | https://tienthangvet.vn | Boehringer Ingelheim | Hoạt chất Afoxolaner / Milbemycin Oxime, chỉ định ngoại/nội ký sinh, liều 1 viên/tháng theo cân nặng | Số ĐK lưu hành cụ thể tại VN để `NULL` nếu chưa xác minh |
| `MED-PAR-003` | Bravecto 500mg | MSD Animal Health VN | https://www.msd-animal-health.com.vn | MSD Animal Health | Hoạt chất Fluralaner, chỉ định trị ve/bọ chét kéo dài 12 tuần cho chó 10–20kg | Số ĐK lưu hành cụ thể tại VN để `NULL` |
| `MED-PAR-004`, `MED-PAR-006`, `MED-ABX-001..002`, `MED-DERM-001` | Simparica Trio, Revolution Plus, Synulox, Apoquel | Zoetis Official | https://www.zoetis.com | Zoetis | Hoạt chất (Sarolaner/Moxidectin/Pyrantel, Selamectin/Sarolaner, Amoxicillin/Clavulanic, Oclacitinib), chỉ định & chống chỉ định (tuổi tối thiểu) | Liều lượng chi tiết theo cân nặng tùy đơn bác sĩ; giá mô phỏng |
| `MED-PAR-005` | Advocate Cho Mèo <4kg | Pet Things | https://petthings.vn | Elanco (Bayer) | Hoạt chất Imidacloprid + Moxidectin, nhỏ gáy 0.4ml/lần/tháng cho mèo <4kg | Số ĐK cụ thể tại VN để `NULL` |
| `MED-DEW-001`, `MED-DEW-002` | Drontal Plus (Chó), Drontal (Mèo) | Tiến Thắng Vet | https://tienthangvet.vn | Vetoquinol / Elanco | Hoạt chất Praziquantel + Pyrantel (+ Febantel cho chó), liều chuẩn 1 viên/10kg (chó) & 1 viên/4kg (mèo) | Giá bán lẻ mô phỏng theo viên |
| `MED-NSAID-001` | Metacam 1.5mg/ml | Tiến Thắng Vet | https://tienthangvet.vn | Boehringer Ingelheim | Hoạt chất Meloxicam, kháng viêm NSAID, liều khởi đầu 0.2 mg/kg ngày 1 và duy trì 0.1 mg/kg | Không tự suy diễn cho mèo từ chai 1.5mg/ml dành cho chó |
| `MED-EAR-001` | Surolan 15ml | Việt Pet | https://vietpet.net | Elanco | Hỗn dịch nhỏ tai Miconazole + Polymyxin B + Prednisolone, trị viêm tai ngoài | Giá bán mô phỏng |
| `MED-GI-001` | Men vi sinh Bio-Pro | Sản phẩm hỗ trợ tiêu hóa (mô phỏng VN) | https://petmart.vn | VetMate Partner | Men vi sinh hỗ trợ đường ruột (`CONSULTATION_REQUIRED`) | Sản phẩm nội địa mô phỏng phục vụ kịch bản tư vấn |

---

## 3. Vaccine thú y

| Mã kho | Tên vaccine | Tài liệu / Website | URL | Nhà sản xuất | Bệnh phòng ngừa & Phác đồ | Lưu ý `recommendedIntervalDays` |
|---|---|---|---|---|---|---|
| `VAC-DOG-001` | Vanguard Plus 5 | Zoetis | https://www.zoetis.com | Zoetis | 5 bệnh chó (Care, Parvo, Viêm gan CAV-1/CAV-2, Parainfluenza) | Schema chỉ có 1 cột số ngày → đặt `365` (nhắc lại hằng năm sau loạt mũi cơ bản cách nhau 21–28 ngày) |
| `VAC-DOG-002` | Vanguard Plus 5/CV-L | Zoetis | https://www.zoetis.com | Zoetis | 7 bệnh chó (bổ sung Coronavirus & Leptospira) | Đặt `365` (nhắc lại hằng năm; ghi rõ phác đồ cơ bản trong mô tả) |
| `VAC-DOG-003` | Nobivac DHPPi | MSD Animal Health VN | https://www.msd-animal-health.com.vn | MSD Animal Health | 4 bệnh cốt lõi chó | Đặt `365` (nhắc lại hằng năm) |
| `VAC-CAT-001` | Felocell 4 | Zoetis | https://www.zoetis.com | Zoetis | 4 bệnh mèo (FPV, FHV-1, Calicivirus, Chlamydia) | Đặt `365` (nhắc lại hằng năm sau mũi cơ bản) |
| `VAC-CAT-002` | Purevax RCPCh | Lapaw / Boehringer | https://lapaw.vn | Boehringer Ingelheim | 4 bệnh mèo (vaccine tái tổ hợp không tá chất) | Đặt `365` (nhắc lại hằng năm) |
| `VAC-ALL-001` | Rabisin | Navetco / Boehringer | https://navetco.com.vn | Boehringer Ingelheim | Phòng bệnh Dại cho chó & mèo | Đặt `365` (tiêm nhắc lại hằng năm theo quy định thú y VN) |

---

## 4. Bảng giá dịch vụ phòng khám thú y (Tham khảo mô phỏng)

- **Phòng khám Thú y Minh Vet** (https://phongkhamthuyminhvet.com) & **Hanoi Petcare** (https://hanoipetcare.vn) & **VetCenter** (https://vetcenter.vn):
  - Khám tổng quát / chuyên khoa: `100.000 – 200.000 đ`
  - Công thức máu / Sinh hóa máu: `180.000 – 350.000 đ`
  - Siêu âm ổ bụng / Chụp X-quang: `180.000 – 350.000 đ`
  - Triệt sản mèo đực/cái & chó đực/cái: `400.000 – 1.500.000 đ`
  - Phí thực hiện tiêm phòng (công tiêm + khám sàng lọc, **tách riêng tiền lọ vaccine** theo logic `billing.py` & `MERGE04B`): `60.000 – 80.000 đ`.
