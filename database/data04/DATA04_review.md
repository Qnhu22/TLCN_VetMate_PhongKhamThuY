# DATA04_review.md – PHÂN TÍCH NGHIỆP VỤ, PHẠM VI & SỐ LIỆU TRƯỚC/SAU

## 1. Kết quả Audit DATA03 trên `vetmate_integration` (READ ONLY)
- `DATA03_verify.sql`: **12/12 `PASS`**, toàn bộ `error_count = 0`.
- Nền dữ liệu trước DATA04: `93` bảng, `27` chủ nuôi, `46` thú cưng, `22` địa chỉ, `63` mốc cân nặng, `602` lịch làm việc, `7` đơn nghỉ phép, `68` SKU `ACTIVE`, `124` lô hàng, `126` giao dịch tồn kho nền, `41` liên kết voucher chủ nuôi, `0` dữ liệu nghiệp vụ DATA04.

## 2. Phân tích trigger & quy tắc dữ liệu liên kết
- **`billing.guard_order_reservation` & `billing.check_consumed_sale` (DEFERRABLE INITIALLY DEFERRED) & `billing.guard_reserved_stock`:**
  - Khi xuất kho cho đơn hàng Shop ở trạng thái `READY_PICKUP` / `READY_SHIP`, `orderStockReservations` phải chuyển từ `RESERVED` sang `CONSUMED` **trước** khi ghi giao dịch `SALE` (`-qty`) vào `inventoryTransactions`, để `guard_reserved_stock` không báo lỗi xuất vào tồn đang giữ; cuối transaction, `check_consumed_sale` xác nhận đã có giao dịch `SALE` khớp `operationKey = 'SHOP-SALE-' || orderID`.
- **`billing.invoiceItems` (`bill_clinical_source`):**
  - Chỉ số `sourceID` của `SERVICE`, `MEDICINE`, `VACCINATION` phải tham chiếu lần lượt `performedServiceID`, `prescriptionItemID`, `vaccinationID` (không dùng `visitID` để tránh trùng khóa duy nhất `("sourceType", "sourceID")`).
- **`medical.vaccinationRecords` (`ckVaccinationNextDate`):**
  - Bắt buộc `nextDueDate > vaccinationDate`. Các trường hợp quá hạn nhắc tiêm (`nextDueDate < TODAY`) được gán từ các mũi tiêm đầu kỳ (`d <= 2026-12-06`).

## 3. Số liệu trước và sau DATA04

| Nghiệp vụ / Bảng | Trước DATA04 | Sau DATA04 | Phân bổ nổi bật |
|---|---:|---:|---|
| `booking.appointments` | 0 | **108** | `84` `SCHEDULED`, `17` `WALK_IN`, `7` `EMERGENCY` |
| `booking.appointmentRequests` | 0 | **15** | `CANCEL` & `RESCHEDULE` (`PENDING`, `ACCEPTED`, `REJECTED`, `WITHDRAWN`) |
| `booking.queueEntries` | 0 | **75** | `DONE` (lịch sử) + `WAITING` / `CALLED` / `IN_SERVICE` (hôm nay) |
| `medical.medicalVisits` | 0 | **72** | `70` `COMPLETED` + `2` `DRAFT` hôm nay |
| `medical.diagnosticOrders` | 0 | **28** | `28` `COMPLETED` kèm `diagnosticResultItems` |
| `medical.prescriptions` | 0 | **36** | `30` đã cấp đủ, `3` `ACTIVE` chưa cấp, `3` `CANCELLED` |
| `medical.vaccinationRecords` | 0 | **26** | Đúng loài Chó/Mèo, có `VACCINATION` trừ kho, có đến hạn hôm nay/sắp tới/quá hạn |
| `medical.followUps` | 0 | **18** | `COMPLETED`, `UPCOMING` (hôm nay & sắp tới), `OVERDUE`, `CANCELLED` |
| `billing.orders` | 0 | **85** | `44` `COMPLETED`, `8` `SHIPPING`, `4` `READY_SHIP`, `8` `READY_PICKUP`, `6` `CONFIRMED`, `6` `PENDING`, `3` `DELIVERY_FAILED`, `6` `CANCELLED` |
| `billing.orderCancelRequests` | 0 | **8** | `3` `APPROVED`, `3` `REJECTED`, `2` `PENDING` |
| `billing.shopReturnRequests` | 0 | **7** | `2` `REFUNDED`, `1` `NEED_REFUND`, `1` `RECEIVED`, `1` `APPROVED`, `1` `PENDING`, `1` `REJECTED` |
| `billing.invoices` | 0 | **116** | `62` `CLINIC`, `44` `POS`, `10` `ONLINE` (`111` `ISSUED`, `5` `DRAFT`) |
| `billing.invoiceAdjustments` | 0 | **3** | `POS_RETURN` (`COMPLETED/REFUNDED`, `COMPLETED/NEED_REFUND`, `REQUESTED`) |
| `billing.invoiceReconciliations` | 0 | **4** | `OVERPAID` (`PENDING`), `PAID_CASH_THEN_BANK` (`REFUND_CREATED`), `CANCELLED_QR` (`VERIFIED`), `UNDERPAID` (`ALLOCATED`) |
| `notification.notifications` | 0 | **50** | Đã đọc & chưa đọc gắn đúng lịch hẹn / đơn hàng |

## 4. Đối chiếu tồn kho & doanh thu
- **Tồn kho (`DATA04_inventory_reconciliation.csv`):** Toàn bộ `124` lô hàng có `Diff = 0`, không âm tồn, không giữ chỗ vượt tồn khả dụng (`soon=5`, `low=3`, `empty=5`).
- **Doanh thu (`DATA04_revenue_reconciliation.csv`):**
  - Tháng trước (`2026-11`): Gross `15.151.000 đ`, Thực thu `11.055.000 đ`, Draft chưa thu `398.000 đ`.
  - Tháng này (`2026-12`): Gross `18.285.000 đ`, Thực thu `17.935.000 đ`, Draft chưa thu `510.000 đ`.
  - Hôm nay (`2026-12-16`): Gross `220.000 đ`, Thực thu `220.000 đ`.
  - Hoàn tiền đã hoàn tất: Shop `320.000 đ`, POS `75.000 đ`; Khoản đối soát SePay `PENDING`: `200.000 đ`.

## 5. Giới hạn còn tồn tại
- Không gọi GHN API, SePay hay SMTP thật; toàn bộ mã vận đơn (`GHN-DEMO-*`) và mã giao dịch SePay (`SP-D04-*`, `POS-D04-*`, `RECON-D04-*`) đều là dữ liệu mô phỏng.
- Các lô DATA03 nhận từ `2026-10-17` đến `2026-12-08`, nên giao dịch xuất thuốc/vaccine/bán hàng DATA04 được phân bổ từ `2026-11-18` trở đi để bảo đảm không xuất trước ngày nhập lô (`receivedAt`).
