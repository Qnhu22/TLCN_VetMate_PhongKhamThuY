"""SHOP17.2: Clinic return receiving, inspection, inventory reconciliation, and refund processing."""

from __future__ import annotations

import json
import re
import urllib.error
import urllib.request
from decimal import Decimal, InvalidOperation
from urllib.parse import urlencode

from app.extensions import db
from app.shop.refunds import BANKS
from app.shop.workflow import notify_order

RETURN_STATUS_LABELS = {
    "PENDING": "Chờ xét duyệt",
    "APPROVED": "Chờ mang hàng đến",
    "REJECTED": "Yêu cầu bị từ chối",
    "EXPIRED": "Quá hạn trả hàng",
    "RECEIVED": "Đã tiếp nhận, chờ kiểm tra",
    "NEED_REFUND": "Đang chờ hoàn tiền",
    "REFUNDED": "Đã hoàn tiền",
    "NO_REFUND": "Không đủ điều kiện hoàn tiền",
}

ACTUAL_CAUSES = {
    "DEFECT": "Sản phẩm lỗi do phòng khám / nhà cung cấp",
    "EXPIRED": "Sản phẩm hết hạn",
    "WRONG": "Giao sai sản phẩm",
    "DESCRIPTION": "Sản phẩm không đúng mô tả",
    "OWNER_ELIGIBLE": "Khách thay đổi nhu cầu, hàng đủ điều kiện trả",
    "OWNER_DAMAGED": "Khách sử dụng hoặc làm hư hỏng hàng",
    "MISSING": "Không mang đủ số lượng",
    "CLINIC_SHORTAGE": "Phòng khám giao thiếu sản phẩm",
    "OTHER": "Nguyên nhân khác",
}

CORRECT_PART_CAUSES = {
    k: v for k, v in ACTUAL_CAUSES.items() if k not in ("WRONG", "CLINIC_SHORTAGE")
}

NON_RESTOCKABLE_CAUSES = {"DEFECT", "EXPIRED", "OWNER_DAMAGED"}

DISPOSITIONS = {
    "RETURN_TO_OWNER": "Trả lại hàng không đạt cho khách",
    "OWNER_AGREED_KEEP": "Khách đồng ý phương án xử lý tại phòng khám",
}


def _sql(statement: str, /, **params):
    return db.session.execute(db.text(statement), params)


def record_return_event(order_id: int, status: str, note: str, actor_user_id: int | None = None):
    _sql(
        'INSERT INTO billing."shopReturnEvents" ("orderID", status, note, "actorUserID") '
        "VALUES (:oid, :status, :note, :uid)",
        oid=order_id,
        status=status,
        note=note,
        uid=actor_user_id,
    )


def return_events(order_id: int):
    return (
        _sql(
            'SELECT e.*, u."fullName" AS actor_name '
            'FROM billing."shopReturnEvents" e '
            'LEFT JOIN auth.users u ON u."userID" = e."actorUserID" '
            'WHERE e."orderID" = :oid ORDER BY e."eventID" DESC',
            oid=order_id,
        )
        .mappings()
        .all()
    )


def return_refund_info(order_id: int) -> dict | None:
    row = (
        _sql(
            'SELECT * FROM billing."shopReturnRefunds" WHERE "orderID" = :oid',
            oid=order_id,
        )
        .mappings()
        .first()
    )
    if not row:
        return None
    result = dict(row)
    result["bank_name"] = BANKS.get(row["bank"], row["bank"])
    result["qr"] = (
        "https://img.vietqr.io/image/"
        + row["bank"]
        + "-"
        + row["account"]
        + "-compact2.png?"
        + urlencode(
            {
                "amount": int(Decimal(row["amount"]).quantize(Decimal("1"))),
                "addInfo": row["ref"],
                "accountName": row["holder"],
            }
        )
    )
    return result


def process_return_deadlines(order_id: int | None = None) -> dict:
    """Send 24h reminders (once) and expire overdue CLINIC return requests safely."""
    extra = ' AND "orderID" = :oid' if order_id is not None else ""
    params = {"oid": order_id} if order_id is not None else {}

    reminded = 0
    remind_rows = (
        _sql(
            'SELECT "orderID", "returnDeadline" FROM billing."shopReturnRequests" '
            "WHERE status = 'APPROVED' AND method = 'CLINIC' "
            'AND "shortageVerified" = false '
            'AND "returnDeadline" IS NOT NULL AND "reminderSentAt" IS NULL '
            'AND "returnDeadline" > now() '
            'AND "returnDeadline" <= now() + interval \'24 hours\''
            + extra
            + " FOR UPDATE SKIP LOCKED",
            **params,
        )
        .mappings()
        .all()
    )
    for row in remind_rows:
        oid = row["orderID"]
        _sql(
            'UPDATE billing."shopReturnRequests" SET "reminderSentAt" = now() '
            'WHERE "orderID" = :oid',
            oid=oid,
        )
        notify_order(
            oid,
            "SHOP_RETURN_REMINDER",
            "Sắp hết hạn mang hàng trả",
            "Còn dưới 24 giờ để mang sản phẩm trả đến phòng khám.",
        )
        reminded += 1

    expired = 0
    exp_rows = (
        _sql(
            'SELECT "orderID" FROM billing."shopReturnRequests" '
            "WHERE status = 'APPROVED' AND method = 'CLINIC' "
            'AND "shortageVerified" = false '
            'AND "returnDeadline" IS NOT NULL AND "returnDeadline" <= now()'
            + extra
            + " FOR UPDATE SKIP LOCKED",
            **params,
        )
        .scalars()
        .all()
    )
    for oid in exp_rows:
        _sql(
            'UPDATE billing."shopReturnRequests" '
            "SET status = 'EXPIRED', \"expiredAt\" = now() "
            'WHERE "orderID" = :oid',
            oid=oid,
        )
        record_return_event(
            oid,
            "EXPIRED",
            "Quá hạn 3 ngày mang hàng đến phòng khám.",
            actor_user_id=None,
        )
        notify_order(
            oid,
            "SHOP_RETURN_EXPIRED",
            "Yêu cầu trả hàng đã quá hạn",
            "Yêu cầu trả hàng đã hết thời hạn 3 ngày mang hàng đến phòng khám.",
        )
        expired += 1

    return {"reminded": reminded, "expired": expired}


def consumed_lots_for_order(order_id: int) -> list[dict]:
    """Return consumed SALE lots for an order, tracking prior RETURN and ADJUSTMENT qty."""
    rows = (
        _sql(
            """
            SELECT r."reservationID", r."productID", r."batchID", r.quantity,
                   b."lotNumber", b."expiryDate", p.name AS "productName", p."productCode",
                   (b.status = 'ACTIVE' AND p.status = 'ACTIVE' AND c."isActive"
                    AND (b."expiryDate" IS NULL OR b."expiryDate" >= (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)
                   ) AS eligible,
                   (SELECT t."transactionID"
                    FROM inventory."inventoryTransactions" t
                    WHERE t."referenceType" = 'SHOP_ORDER'
                      AND t."referenceID" = r."orderID"
                      AND t."batchID" = r."batchID"
                      AND t."transactionType" = 'SALE'
                    ORDER BY t."transactionID" ASC LIMIT 1) AS original_tx_id,
                   COALESCE((
                       SELECT SUM(li."restockQty")
                       FROM billing."shopReturnLotInspections" li
                       WHERE li."orderID" = r."orderID" AND li."batchID" = r."batchID"
                   ), 0) AS already_returned,
                   COALESCE((
                       SELECT SUM(rec."restoreAppliedQty" + rec."priorAdjustedQty")
                       FROM billing."shopReturnReconciliations" rec
                       WHERE rec."orderID" = r."orderID" AND rec."originalBatchID" = r."batchID"
                   ), 0) AS already_reconciled
            FROM billing."orderStockReservations" r
            JOIN inventory."productBatches" b ON b."batchID" = r."batchID"
            JOIN inventory.products p ON p."productID" = r."productID"
            JOIN inventory."productCategories" c ON c."productCategoryID" = p."categoryID"
            WHERE r."orderID" = :oid AND r.status = 'CONSUMED'
            ORDER BY r."reservationID"
            """,
            oid=order_id,
        )
        .mappings()
        .all()
    )
    result = []
    for r in rows:
        rem = max(0, int(r["quantity"]) - int(r["already_returned"]) - int(r["already_reconciled"]))
        result.append(dict(r, remaining_returnable=rem, remaining_adjustable=rem))
    return result


def active_products_with_batches() -> list[dict]:
    """Eligible active products & lots for verifying wrong-product/wrong-lot returns."""
    rows = (
        _sql(
            """
            SELECT b."batchID", b."productID", b."lotNumber", b."expiryDate",
                   p.name AS "productName", p."productCode",
                   COALESCE((
                       SELECT SUM(t."quantityChange")
                       FROM inventory."inventoryTransactions" t
                       WHERE t."batchID" = b."batchID"
                   ), 0) AS book_stock
            FROM inventory."productBatches" b
            JOIN inventory.products p ON p."productID" = b."productID"
            JOIN inventory."productCategories" c ON c."productCategoryID" = p."categoryID"
            WHERE b.status = 'ACTIVE' AND p.status = 'ACTIVE' AND c."isActive"
              AND (b."expiryDate" IS NULL OR b."expiryDate" >= (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)
            ORDER BY p.name, b."expiryDate" NULLS LAST, b."batchID"
            """
        )
        .mappings()
        .all()
    )
    return [dict(r, book_stock=int(r["book_stock"])) for r in rows]


def recent_adjustments_for_batches(batch_ids: list[int] | None = None) -> list[dict]:
    """List manual ADJUSTMENT transactions so staff can explicitly reference prior adjustments."""
    where_extra = ' AND t."batchID" = ANY(:bids)' if batch_ids else ""
    params = {"bids": batch_ids} if batch_ids else {}
    rows = (
        _sql(
            """
            SELECT t."transactionID", t."batchID", b."lotNumber", p.name AS "productName",
                   t."quantityChange", t."referenceType", t."referenceID", t.reason, t."createdAt"
            FROM inventory."inventoryTransactions" t
            JOIN inventory."productBatches" b ON b."batchID" = t."batchID"
            JOIN inventory.products p ON p."productID" = b."productID"
            WHERE t."transactionType" = 'ADJUSTMENT'
            """
            + where_extra
            + ' ORDER BY t."transactionID" DESC LIMIT 100',
            **params,
        )
        .mappings()
        .all()
    )
    return [dict(r) for r in rows]


def batch_book_stock(batch_id: int) -> int:
    val = _sql(
        'SELECT COALESCE(SUM("quantityChange"), 0) FROM inventory."inventoryTransactions" '
        'WHERE "batchID" = :bid',
        bid=batch_id,
    ).scalar()
    return int(val or 0)


def _lock_batches(batch_ids: list[int]):
    clean = sorted({int(b) for b in batch_ids if b is not None})
    if clean:
        _sql('SELECT "batchID" FROM inventory."productBatches" WHERE "batchID" = ANY(:bids) FOR UPDATE', bids=clean)


def lot_inspections_for_order(order_id: int) -> list[dict]:
    return (
        _sql(
            """
            SELECT li.*, p.name AS "productName",
                   ap.name AS "actualProductName",
                   b."lotNumber", b."expiryDate"
            FROM billing."shopReturnLotInspections" li
            JOIN inventory.products p ON p."productID" = li."productID"
            LEFT JOIN inventory.products ap ON ap."productID" = li."actualProductID"
            LEFT JOIN inventory."productBatches" b ON b."batchID" = li."batchID"
            WHERE li."orderID" = :oid
            ORDER BY li."inspectionID"
            """,
            oid=order_id,
        )
        .mappings()
        .all()
    )


def reconciliations_for_order(order_id: int) -> list[dict]:
    return (
        _sql(
            """
            SELECT rec.*,
                   op.name AS "orderedProductName",
                   ap.name AS "actualProductName",
                   ob."lotNumber" AS "originalLotNumber",
                   ab."lotNumber" AS "actualLotNumber",
                   ru."fullName" AS "resolvedByName"
            FROM billing."shopReturnReconciliations" rec
            JOIN inventory.products op ON op."productID" = rec."orderedProductID"
            LEFT JOIN inventory.products ap ON ap."productID" = rec."actualProductID"
            LEFT JOIN inventory."productBatches" ob ON ob."batchID" = rec."originalBatchID"
            LEFT JOIN inventory."productBatches" ab ON ab."batchID" = rec."actualBatchID"
            LEFT JOIN clinic."clinicStaff" rs ON rs."staffID" = rec."resolvedByStaffID"
            LEFT JOIN auth.users ru ON ru."userID" = rs."userID"
            WHERE rec."orderID" = :oid
            ORDER BY rec."reconciliationID"
            """,
            oid=order_id,
        )
        .mappings()
        .all()
    )


def _parse_nonneg_int(val, maximum: int, label: str) -> int:
    s = str(val if val is not None else "").strip()
    if not re.fullmatch(r"[0-9]{1,4}", s):
        raise ValueError(f"{label} phải là số nguyên không âm.")
    n = int(s)
    if n < 0 or n > maximum:
        raise ValueError(f"{label} vượt quá giới hạn cho phép ({maximum}).")
    return n


def receive_return(order_id: int, staff_id: int, user_id: int, form):
    """Confirm physical receipt of CLINIC return items with actual received quantities."""
    process_return_deadlines(order_id)
    order = _sql('SELECT * FROM billing.orders WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    ret = _sql('SELECT * FROM billing."shopReturnRequests" WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    if not order or not ret:
        raise ValueError("Không tìm thấy yêu cầu trả hàng.")
    if order["status"] != "COMPLETED":
        raise ValueError("Đơn hàng gốc không ở trạng thái hoàn tất.")
    if ret["method"] == "SHIP" and ret.get("returnShippingStatus") != "DELIVERED":
        raise ValueError("Vận đơn trả hàng chưa giao về phòng khám.")
    if ret["status"] == "EXPIRED":
        raise ValueError("Yêu cầu trả hàng đã quá hạn 3 ngày, không thể tiếp nhận.")
    if ret["status"] != "APPROVED" or ret["receivedAt"] is not None:
        raise ValueError("Yêu cầu không còn ở trạng thái chờ tiếp nhận.")
    if form.get("received_confirm") != "yes":
        raise ValueError("Vui lòng tick xác nhận đã nhận hàng thực tế.")

    items = (
        _sql(
            'SELECT r.*, i."productName" '
            'FROM billing."shopReturnItems" r '
            'JOIN billing."orderItems" i USING ("orderID", "productID") '
            'WHERE r."orderID" = :oid AND COALESCE(r."approvedQuantity", 0) > 0 '
            'ORDER BY r."productID" FOR UPDATE OF r',
            oid=order_id,
        )
        .mappings()
        .all()
    )
    if not items:
        raise ValueError("Không có sản phẩm được duyệt trả.")

    total_received = 0
    received_map: dict[int, tuple[int, int]] = {}
    summary_parts = []
    for item in items:
        pid = int(item["productID"])
        approved = int(item["approvedQuantity"])
        already_shortage = int(item.get("clinicShortageQty") or 0)
        max_receivable = max(0, approved - already_shortage)
        rec_qty = _parse_nonneg_int(
            form.get(f"received_{pid}"),
            max_receivable,
            f"Số lượng thực nhận ({item['productName']})",
        )
        missing_qty = max_receivable - rec_qty
        received_map[pid] = (rec_qty, missing_qty)
        total_received += rec_qty
        summary_parts.append(f"{item['productName']}: nhận {rec_qty}/{max_receivable}")

    if total_received <= 0:
        raise ValueError(
            "Không thể tiếp nhận thông thường khi tổng số lượng thực nhận bằng 0. "
            "Nếu phòng khám giao thiếu ban đầu, hãy dùng mục Xác minh phòng khám giao thiếu."
        )

    for pid, (rec_qty, missing_qty) in received_map.items():
        _sql(
            'UPDATE billing."shopReturnItems" '
            'SET "receivedQuantity" = :rec, "missingQty" = :miss '
            'WHERE "orderID" = :oid AND "productID" = :pid',
            oid=order_id,
            pid=pid,
            rec=rec_qty,
            miss=missing_qty,
        )

    _sql(
        'UPDATE billing."shopReturnRequests" '
        "SET status = 'RECEIVED', \"receivedAt\" = now(), \"receivedByStaffID\" = :staff "
        'WHERE "orderID" = :oid',
        oid=order_id,
        staff=staff_id,
    )
    record_return_event(
        order_id,
        "RECEIVED",
        "Đã tiếp nhận hàng trả tại phòng khám (" + "; ".join(summary_parts) + ").",
        actor_user_id=user_id,
    )
    notify_order(
        order_id,
        "SHOP_RETURN_RECEIVED",
        "Phòng khám đã nhận hàng trả",
        "Phòng khám đã tiếp nhận sản phẩm trả của bạn và đang tiến hành kiểm tra.",
    )


def calculate_return_refund(
    paid_amount: Decimal,
    approved_items: list[dict],
    refund_qty_by_product: dict[int, int],
    actual_shipping_fee: Decimal = Decimal(0),
    deduction: Decimal = Decimal(0),
    already_refunded: Decimal = Decimal(0),
    original_shipping_refund: Decimal = Decimal(0),
) -> dict:
    """Authoritative server-side refund calculation based on original paid unit prices."""
    goods_refund = Decimal(0)
    ineligible_value = Decimal(0)

    for item in approved_items:
        pid = int(item["productID"])
        approved_qty = int(item["approvedQuantity"])
        unit_price = Decimal(str(item["unitPrice"]))
        r_qty = max(0, min(approved_qty, int(refund_qty_by_product.get(pid, 0))))
        non_r_qty = max(0, approved_qty - r_qty)
        from app.shop.return_voucher import net_value
        goods_refund += net_value(item, r_qty)
        ineligible_value += net_value(item, approved_qty) - net_value(item, r_qty)

    max_refundable = max(Decimal(0), Decimal(str(paid_amount or 0)) - Decimal(str(already_refunded or 0)))
    goods_refund = min(goods_refund, max_refundable)
    net_refund = max(Decimal(0), goods_refund + Decimal(original_shipping_refund) - Decimal(deduction))
    net_refund = min(net_refund, max_refundable)

    return {
        "goods_refund": goods_refund.quantize(Decimal("0.01")),
        "ineligible_value": ineligible_value.quantize(Decimal("0.01")),
        "actual_shipping_fee": Decimal(actual_shipping_fee).quantize(Decimal("0.01")),
        "deduction": Decimal(deduction).quantize(Decimal("0.01")),
        "final_refund": net_refund.quantize(Decimal("0.01")),
    }


def _build_auto_inspection_note(totals: dict[str, int], extra_note: str) -> str:
    parts = [f"Đã nhận {totals.get('received', 0)}/{totals.get('approved', 0)} sản phẩm"]
    sub = []
    if totals["restock"]:
        sub.append(f"{totals['restock']} sản phẩm giao đúng đủ điều kiện nhập kho và hoàn tiền")
    if totals["refund_no_restock"]:
        sub.append(f"{totals['refund_no_restock']} sản phẩm giao đúng được hoàn tiền nhưng không nhập kho")
    if totals["wrong"]:
        sub.append(f"{totals['wrong']} sản phẩm giao nhầm thuộc {totals.get('wrong_groups', 1)} nhóm sản phẩm/lô")
    if totals["ineligible"]:
        sub.append(f"{totals['ineligible']} sản phẩm không đủ điều kiện hoàn tiền")
    if totals["shortage"]:
        sub.append(f"{totals['shortage']} sản phẩm xác nhận phòng khám giao thiếu ban đầu")
    if totals["missing"]:
        sub.append(f"{totals['missing']} sản phẩm khách chưa mang đến")
    summary = parts[0] + (": " + "; ".join(sub) + "." if sub else ".")
    if totals.get("reconciled_applied"):
        summary += " Đã xác minh và điều chỉnh chênh lệch xuất kho."
    elif totals.get("reconciled_pending"):
        summary += " Còn hạng mục đối soát kho cần kiểm tra thêm."
    if extra_note:
        return f"{summary} Ghi chú thêm: {extra_note}"
    return summary


def _check_order_refund_conflicts(order_id: int, paid_amount: Decimal, new_refund: Decimal):
    """FIX 06: Block conflicting or excess order-wide refund obligations rather than silently reducing."""
    order = _sql('SELECT "refundStatus", "paidAmount" FROM billing.orders WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().one()
    shop16_amt = _sql(
        'SELECT COALESCE(SUM(amount), 0) FROM billing."orderRefunds" WHERE "orderID" = :oid',
        oid=order_id,
    ).scalar() or Decimal(0)
    prior_ret_amt = _sql(
        'SELECT COALESCE("finalRefundAmount", 0) FROM billing."shopReturnRequests" '
        'WHERE "orderID" = :oid AND status IN (\'NEED_REFUND\', \'REFUNDED\')',
        oid=order_id,
    ).scalar() or Decimal(0)

    if new_refund > 0:
        if order["refundStatus"] in ("NEED_REFUND", "REFUNDED") or Decimal(shop16_amt) > 0 or Decimal(prior_ret_amt) > 0:
            raise ValueError(
                "Đơn hàng đã có nghĩa vụ hoàn tiền từ nghiệp vụ khác; không thể tạo thêm nghĩa vụ hoàn tiền khi chưa đối soát."
            )
        if Decimal(shop16_amt) + Decimal(prior_ret_amt) + new_refund > Decimal(str(paid_amount or 0)):
            raise ValueError("Tổng số tiền hoàn vượt quá số tiền thực tế khách hàng đã thanh toán.")


def _finalize_inspection_refund(order, ret, items, refund_qty_by_pid, staff_id, user_id, actual_cause, auto_note, disposition, recon_status, shortage_note=None):
    paid_amt = Decimal(str(order["paidAmount"] or 0))
    # Use persisted inspection results, not the preliminary review cause.
    inspected = _sql('SELECT * FROM billing."shopReturnItems" WHERE "orderID"=:oid', oid=order["orderID"]).mappings().all()
    purchased = _sql('SELECT "productID", quantity FROM billing."orderItems" WHERE "orderID"=:oid', oid=order["orderID"]).mappings().all()
    from app.shop.return_fee_policy import fee_policy
    from app.shop.return_voucher import refund_lines
    items = refund_lines(order["orderID"], items)
    inspected = refund_lines(order["orderID"], inspected)
    fees = fee_policy(order, ret, purchased, inspected, refund_qty_by_pid)
    calc = calculate_return_refund(
        paid_amount=paid_amt, approved_items=items, refund_qty_by_product=refund_qty_by_pid,
        actual_shipping_fee=fees["return_fee"], deduction=fees["deduction"],
        original_shipping_refund=fees["original_refund"],
    )
    _sql('UPDATE billing."shopReturnRequests" SET "originalShippingRefund"=:amount, "finalFeePayer"=:payer WHERE "orderID"=:oid', amount=fees["original_refund"], payer=fees["payer"], oid=order["orderID"])
    final_refund = calc["final_refund"]
    _check_order_refund_conflicts(order["orderID"], paid_amt, final_refund)

    next_status = "NEED_REFUND" if final_refund > 0 else "NO_REFUND"
    actual_refund_method = ret["refundMethod"] if final_refund > 0 else None

    _sql(
        'UPDATE billing."shopReturnRequests" '
        'SET status = :status, "inspectedAt" = now(), "inspectedByStaffID" = :staff, '
        '"actualCause" = :cause, "inspectionNote" = :note, "ineligibleDisposition" = :disp, '
        '"shortageNote" = COALESCE(:snote, "shortageNote"), '
        '"goodsRefundAmount" = :goods, "actualShippingFee" = :ship_fee, '
        '"refundDeduction" = :deduct, "finalRefundAmount" = :final_amt, '
        '"actualRefundMethod" = :rmethod, '
        '"inventoryReconciled" = :recon_done, "reconciliationStatus" = :recon_status '
        'WHERE "orderID" = :oid',
        oid=order["orderID"],
        status=next_status,
        staff=staff_id,
        cause=actual_cause,
        note=auto_note,
        disp=disposition,
        snote=shortage_note,
        goods=calc["goods_refund"],
        ship_fee=calc["actual_shipping_fee"],
        deduct=calc["deduction"],
        final_amt=final_refund,
        rmethod=actual_refund_method,
        recon_done=(recon_status == "DONE"),
        recon_status=recon_status,
    )

    if final_refund > 0 and actual_refund_method == "BANK":
        if not ret["bank"] or not ret["account"] or not ret["holder"]:
            raise ValueError("Thiếu thông tin tài khoản nhận hoàn tiền.")
        _sql(
            'INSERT INTO billing."shopReturnRefunds" ("orderID", bank, account, holder, amount, ref) '
            "VALUES (:oid, :bank, :acc, :holder, :amt, :ref) "
            'ON CONFLICT ("orderID") DO UPDATE '
            "SET bank = EXCLUDED.bank, account = EXCLUDED.account, holder = EXCLUDED.holder, "
            'amount = EXCLUDED.amount, "updatedAt" = now() '
            'WHERE billing."shopReturnRefunds"."outTxId" IS NULL',
            oid=order["orderID"],
            bank=ret["bank"],
            acc=ret["account"],
            holder=ret["holder"],
            amt=final_refund,
            ref=f"TR VM{order['orderID']}",
        )

    record_return_event(order["orderID"], next_status, auto_note, actor_user_id=user_id)

    if next_status == "NEED_REFUND":
        formatted = f"{int(final_refund):,} đ".replace(",", ".")
        notify_order(
            order["orderID"],
            "SHOP_RETURN_INSPECTED",
            "Đã kiểm tra xong yêu cầu trả hàng",
            f"Kết quả kiểm tra hoàn tất. Số tiền hoàn chính thức: {formatted}.",
        )
    else:
        notify_order(
            order["orderID"],
            "SHOP_RETURN_NO_REFUND",
            "Không đủ điều kiện hoàn tiền",
            f"Kết quả kiểm tra: {auto_note}",
        )


def _validate_prior_tx(tx_id_raw, batch_id: int, claimed: int, claims: dict) -> tuple[int | None, int]:
    """Verify an explicitly referenced prior ADJUSTMENT transaction on the given batch."""
    if not str(tx_id_raw or "").strip():
        raise ValueError("Vui lòng chọn giao dịch điều chỉnh tương ứng với số lượng đã khai báo.")
    if not str(tx_id_raw).strip().isdigit():
        raise ValueError("Mã giao dịch điều chỉnh trước đó không hợp lệ.")
    tx_id = int(tx_id_raw)
    row = (
        _sql(
            'SELECT "transactionID", "batchID", "transactionType", "quantityChange" '
            'FROM inventory."inventoryTransactions" WHERE "transactionID" = :tid FOR UPDATE',
            tid=tx_id,
        )
        .mappings()
        .first()
    )
    if not row or int(row["batchID"]) != int(batch_id) or row["transactionType"] != "ADJUSTMENT":
        raise ValueError("Giao dịch điều chỉnh tham chiếu không thuộc lô này hoặc không phải ADJUSTMENT.")
    delta = int(row["quantityChange"])
    used = _sql(
        'SELECT COALESCE(SUM(CASE WHEN "priorTxID" = :tid THEN "priorAdjustedQty" ELSE 0 END + '
        'CASE WHEN "priorActualTxID" = :tid THEN "priorDeductedQty" ELSE 0 END), 0) '
        'FROM billing."shopReturnReconciliations" WHERE "reconciliationState" = \'APPLIED\'', tid=tx_id
    ).scalar()
    if claimed <= 0 or int(used or 0) + claims.get(tx_id, 0) + claimed > abs(delta):
        raise ValueError("Số lượng tham chiếu vượt giao dịch điều chỉnh còn khả dụng.")
    claims[tx_id] = claims.get(tx_id, 0) + claimed
    return tx_id, delta


def _actual_stock_delta(damaged, prior_deducted):
    net = prior_deducted - damaged
    return max(0, -net), max(0, net)


def _require_sellable_batch(batch_id):
    if not any(int(b["batchID"]) == batch_id for b in active_products_with_batches()):
        raise ValueError("Lô không còn đủ điều kiện nhập kho bán.")


def verify_clinic_shortage(order_id: int, staff_id: int, user_id: int, form):
    """Verify initial clinic under-delivery directly from APPROVED without fake physical receipt."""
    process_return_deadlines(order_id)
    order = _sql('SELECT * FROM billing.orders WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    ret = _sql('SELECT * FROM billing."shopReturnRequests" WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    if not order or not ret:
        raise ValueError("Không tìm thấy yêu cầu trả hàng.")
    if order["status"] != "COMPLETED":
        raise ValueError("Đơn hàng gốc không ở trạng thái hoàn tất.")
    if ret["method"] != "CLINIC":
        raise ValueError("Chỉ áp dụng cho đơn trả tại phòng khám.")
    if ret["status"] == "EXPIRED":
        raise ValueError("Yêu cầu trả hàng đã quá hạn 3 ngày.")
    if ret["status"] != "APPROVED" or ret["inspectedAt"] is not None:
        raise ValueError("Yêu cầu không ở trạng thái chờ xác minh giao thiếu.")
    if form.get("shortage_confirm") != "yes":
        raise ValueError("Vui lòng xác nhận kết quả xác minh giao thiếu.")

    note = (form.get("shortage_note") or "").strip()
    if not 3 <= len(note) <= 500:
        raise ValueError("Vui lòng nhập ghi chú / bằng chứng xác minh giao thiếu (3–500 ký tự).")

    items = (
        _sql(
            'SELECT r.*, i."productName" '
            'FROM billing."shopReturnItems" r '
            'JOIN billing."orderItems" i USING ("orderID", "productID") '
            'WHERE r."orderID" = :oid AND COALESCE(r."approvedQuantity", 0) > 0 '
            'ORDER BY r."productID" FOR UPDATE OF r',
            oid=order_id,
        )
        .mappings()
        .all()
    )
    if not items:
        raise ValueError("Không có sản phẩm được duyệt.")

    lots_by_pid: dict[int, list[dict]] = {}
    all_lot_ids: list[int] = []
    for lot in consumed_lots_for_order(order_id):
        lots_by_pid.setdefault(int(lot["productID"]), []).append(lot)
        all_lot_ids.append(int(lot["batchID"]))
    _lock_batches(all_lot_ids)
    prior_claims = {}

    refund_qty_by_pid: dict[int, int] = {}
    total_shortage = 0
    total_approved = 0
    has_applied = False
    has_pending = False
    remaining_physical = form.get("remaining_physical") == "yes"

    for item in items:
        pid = int(item["productID"])
        approved = int(item["approvedQuantity"])
        total_approved += approved
        prior_short = int(item.get("clinicShortageQty") or 0)
        max_new_short = max(0, approved - prior_short)
        shortage_qty = _parse_nonneg_int(
            form.get(f"shortage_{pid}", 0),
            max_new_short,
            f"Số lượng giao thiếu ({item['productName']})",
        )
        total_shortage += shortage_qty
        refund_qty_by_pid[pid] = prior_short + shortage_qty

        if shortage_qty > 0:
            mode = (form.get(f"shortage_mode_{pid}") or "PENDING_REVIEW").strip()
            if mode == "PENDING_REVIEW":
                has_pending = True
                _sql(
                    'INSERT INTO billing."shopReturnReconciliations" '
                    '("orderID", "orderedProductID", "actualProductID", quantity, "refundQty", '
                    '"adjustmentType", "reconciliationState", note, "verifiedByStaffID") '
                    "VALUES (:oid, :pid, :pid, :qty, :qty, 'CLINIC_SHORTAGE', 'PENDING_REVIEW', :note, :staff)",
                    oid=order_id,
                    pid=pid,
                    qty=shortage_qty,
                    note=note,
                    staff=staff_id,
                )
            else:
                p_lots = [l for l in lots_by_pid.get(pid, []) if l["eligible"] and l["remaining_adjustable"] > 0]
                if not p_lots or sum(l["remaining_adjustable"] for l in p_lots) < shortage_qty:
                    raise ValueError(
                        f"Không đủ số lượng lô xuất gốc hợp lệ cho '{item['productName']}'. "
                        "Chọn 'Chưa xác minh được lô kho (giữ trạng thái cần đối soát)' nếu muốn hoàn tiền trước."
                    )
                allocs = []
                if len(p_lots) == 1:
                    allocs.append((p_lots[0], shortage_qty))
                else:
                    spec_sum = 0
                    for l in p_lots:
                        q_l = _parse_nonneg_int(
                            form.get(f"shortage_lot_{pid}_{l['batchID']}", 0),
                            l["remaining_adjustable"],
                            f"Lô {l['lotNumber']}",
                        )
                        if q_l > 0:
                            allocs.append((l, q_l))
                            spec_sum += q_l
                    if spec_sum != shortage_qty:
                        raise ValueError(
                            f"Tổng phân bổ lô gốc giao thiếu của '{item['productName']}' phải bằng {shortage_qty}."
                        )

                for l, q_l in allocs:
                    prior_adj = _parse_nonneg_int(
                        form.get(f"shortage_prior_{pid}_{l['batchID']}", 0),
                        q_l,
                        "Số lượng đã điều chỉnh trước đó",
                    )
                    prior_tx_id = None
                    if prior_adj > 0:
                        prior_tx_id, tx_delta = _validate_prior_tx(
                            form.get(f"shortage_prior_tx_{pid}_{l['batchID']}"),
                            int(l["batchID"]), prior_adj, prior_claims,
                        )
                        if tx_delta <= 0:
                            raise ValueError("Giao dịch điều chỉnh trước đó phải là giao dịch cộng tồn kho (+).")
                    _require_sellable_batch(int(l["batchID"]))
                    restore_now = q_l - prior_adj
                    op_key = f"SHOP-RECON-SHORT-{order_id}-{pid}-{l['batchID']}"
                    _sql(
                        'INSERT INTO billing."shopReturnReconciliations" '
                        '("orderID", "orderedProductID", "actualProductID", "originalBatchID", '
                        'quantity, "refundQty", "adjustmentType", "reconciliationState", '
                        '"originalTxID", "priorTxID", "priorAdjustedQty", "restoreAppliedQty", "operationKey", note, "verifiedByStaffID") '
                        "VALUES (:oid, :pid, :pid, :obid, :qty, :qty, 'CLINIC_SHORTAGE', 'APPLIED', "
                        ":otx, :ptx, :prior, :restore, :opkey, :note, :staff)",
                        oid=order_id,
                        pid=pid,
                        obid=l["batchID"],
                        qty=q_l,
                        otx=l["original_tx_id"],
                        ptx=prior_tx_id,
                        prior=prior_adj,
                        restore=restore_now,
                        opkey=op_key,
                        note=note,
                        staff=staff_id,
                    )
                    if restore_now > 0:
                        _sql(
                            'INSERT INTO inventory."inventoryTransactions" '
                            '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
                            "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
                            batch=l["batchID"],
                            qty=restore_now,
                            oid=order_id,
                            reason=f"Khôi phục tồn kho do phòng khám giao thiếu ({note[:120]})",
                            staff=staff_id,
                            key=op_key,
                        )
                    has_applied = True

        new_total_short = prior_short + shortage_qty
        missing_qty = 0 if remaining_physical else max(0, approved - new_total_short)
        _sql(
            'UPDATE billing."shopReturnItems" '
            'SET "clinicShortageQty" = :sh, "missingQty" = :miss, '
            '"actualCause" = CASE WHEN :sh > 0 THEN \'CLINIC_SHORTAGE\' ELSE "actualCause" END, '
            '"itemNote" = :note '
            'WHERE "orderID" = :oid AND "productID" = :pid',
            oid=order_id,
            pid=pid,
            sh=new_total_short,
            miss=missing_qty,
            note=note[:300],
        )

    if total_shortage <= 0:
        raise ValueError("Cần nhập ít nhất 1 sản phẩm xác nhận phòng khám giao thiếu.")

    _sql(
        'UPDATE billing."shopReturnRequests" '
        'SET "shortageVerified" = true, "shortageNote" = :snote '
        'WHERE "orderID" = :oid',
        oid=order_id,
        snote=note,
    )
    recon_status = "PENDING_REVIEW" if has_pending else ("DONE" if has_applied else "NONE")

    # FIX 09: If remaining physical items exist and receptionist keeps them open for owner to bring in, stay APPROVED.
    total_all_short = sum(refund_qty_by_pid.values())
    if remaining_physical and total_all_short < total_approved:
        _sql(
            'UPDATE billing."shopReturnRequests" '
            'SET "reconciliationStatus" = :rstat, "inventoryReconciled" = :rdone '
            'WHERE "orderID" = :oid',
            oid=order_id,
            rstat=recon_status,
            rdone=(recon_status == "DONE"),
        )
        record_return_event(
            order_id,
            "APPROVED",
            f"Đã xác minh phòng khám giao thiếu {total_shortage} sản phẩm ({note}). Phần còn lại chờ chủ nuôi mang hàng đến.",
            actor_user_id=user_id,
        )
        return

    auto_note = _build_auto_inspection_note(
        {
            "received": 0,
            "approved": total_approved,
            "restock": 0,
            "refund_no_restock": 0,
            "wrong": 0,
            "ineligible": 0,
            "shortage": total_all_short,
            "missing": max(0, total_approved - total_all_short),
            "reconciled_applied": has_applied and not has_pending,
            "reconciled_pending": has_pending,
        },
        note,
    )
    _finalize_inspection_refund(
        order=order,
        ret=ret,
        items=items,
        refund_qty_by_pid=refund_qty_by_pid,
        staff_id=staff_id,
        user_id=user_id,
        actual_cause="CLINIC_SHORTAGE",
        auto_note=auto_note,
        disposition=None,
        recon_status=recon_status,
        shortage_note=note,
    )


def inspect_return_request(order_id: int, staff_id: int, user_id: int, form):
    """Inspect received CLINIC return items, handle mixed correct/wrong-product & shortages, restock & reconcile."""
    order = _sql('SELECT * FROM billing.orders WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    ret = _sql('SELECT * FROM billing."shopReturnRequests" WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    if not order or not ret:
        raise ValueError("Không tìm thấy yêu cầu trả hàng.")
    if order["status"] != "COMPLETED":
        raise ValueError("Đơn hàng gốc không ở trạng thái hoàn tất.")
    if ret["status"] != "RECEIVED" or ret["inspectedAt"] is not None:
        raise ValueError("Yêu cầu không ở trạng thái chờ kiểm tra hoặc đã kiểm tra trước đó.")
    if form.get("inspect_confirm") != "yes":
        raise ValueError("Vui lòng xác nhận kết quả kiểm tra hàng thực tế.")

    actual_cause = (form.get("actual_cause") or "").strip()
    if actual_cause not in ACTUAL_CAUSES:
        raise ValueError("Vui lòng chọn nguyên nhân thực tế sau kiểm tra.")
    extra_note = (form.get("extra_note") or "").strip()
    if len(extra_note) > 500:
        raise ValueError("Ghi chú bổ sung tối đa 500 ký tự.")
    if actual_cause == "OTHER" and not extra_note:
        raise ValueError("Vui lòng nhập giải thích khi chọn nguyên nhân khác.")

    items = (
        _sql(
            'SELECT r.*, i."productName" '
            'FROM billing."shopReturnItems" r '
            'JOIN billing."orderItems" i USING ("orderID", "productID") '
            'WHERE r."orderID" = :oid AND COALESCE(r."approvedQuantity", 0) > 0 '
            'ORDER BY r."productID" FOR UPDATE OF r',
            oid=order_id,
        )
        .mappings()
        .all()
    )
    if not items:
        raise ValueError("Không có sản phẩm được duyệt để kiểm tra.")

    lots_by_product: dict[int, list[dict]] = {}
    lock_batch_ids: list[int] = []
    for lot in consumed_lots_for_order(order_id):
        lots_by_product.setdefault(int(lot["productID"]), []).append(lot)
        lock_batch_ids.append(int(lot["batchID"]))
    eligible_batches = {int(b["batchID"]): b for b in active_products_with_batches()}
    lock_batch_ids.extend(eligible_batches.keys())
    _lock_batches(lock_batch_ids)
    prior_claims = {}
    eligible_batches = {int(b["batchID"]): b for b in active_products_with_batches()}

    totals = {
        "received": 0,
        "approved": 0,
        "restock": 0,
        "refund_no_restock": 0,
        "wrong": 0,
        "wrong_groups": 0,
        "ineligible": 0,
        "shortage": 0,
        "missing": 0,
        "reconciled_applied": False,
        "reconciled_pending": False,
    }
    refund_qty_by_pid: dict[int, int] = {}
    item_updates: list[dict] = []
    lot_actions: list[dict] = []
    recon_actions: list[dict] = []
    shortage_note_all: list[str] = []

    planned_restore_by_batch: dict[int, int] = {}
    planned_deduct_by_batch: dict[int, int] = {}

    for item in items:
        pid = int(item["productID"])
        approved_qty = int(item["approvedQuantity"])
        prior_short = int(item.get("clinicShortageQty") or 0)
        totals["approved"] += approved_qty

        # FIX 05: Never guess or fallback receivedQuantity to approved_qty when NULL
        if item.get("receivedQuantity") is not None:
            received_qty = int(item["receivedQuantity"])
        else:
            raw_rec = form.get(f"received_{pid}")
            if raw_rec is None or str(raw_rec).strip() == "":
                raise ValueError(
                    f"Đơn tiếp nhận cũ chưa có số lượng thực nhận cho '{item['productName']}'. "
                    "Vui lòng nhập rõ số lượng thực nhận trước khi kiểm tra."
                )
            received_qty = _parse_nonneg_int(
                raw_rec,
                max(0, approved_qty - prior_short),
                f"Số lượng thực nhận ({item['productName']})",
            )

        totals["received"] += received_qty
        unreceived = max(0, approved_qty - received_qty - prior_short)
        new_shortage = _parse_nonneg_int(
            form.get(f"shortage_{pid}", 0),
            unreceived,
            f"Số lượng phòng khám giao thiếu ({item['productName']})",
        )
        missing_qty = unreceived - new_shortage
        total_short_pid = prior_short + new_shortage
        totals["shortage"] += total_short_pid
        totals["missing"] += missing_qty

        item_cause = (form.get(f"item_cause_{pid}") or actual_cause).strip()
        if item_cause not in ACTUAL_CAUSES:
            raise ValueError("Nguyên nhân từng sản phẩm không hợp lệ.")
        item_note = (form.get(f"item_note_{pid}") or "").strip()
        if len(item_note) > 300:
            raise ValueError("Ghi chú sản phẩm tối đa 300 ký tự.")
        if item_cause == "OTHER" and not (item_note or extra_note):
            raise ValueError(f"Cần ghi chú giải thích cho '{item['productName']}' khi chọn Nguyên nhân khác.")

        if new_shortage > 0:
            s_evid = (form.get(f"shortage_note_{pid}") or item_note or extra_note).strip()
            if len(s_evid) < 3:
                raise ValueError(
                    f"Cần nhập bằng chứng / ghi chú xác minh phòng khám giao thiếu cho '{item['productName']}'."
                )
            shortage_note_all.append(f"{item['productName']}: {s_evid}")

        correct_cause = None
        if item_cause == "WRONG":
            correct_qty = _parse_nonneg_int(
                form.get(f"correct_qty_{pid}", 0),
                received_qty,
                f"Số lượng giao đúng ({item['productName']})",
            )
            wrong_qty = _parse_nonneg_int(
                form.get(f"wrong_qty_{pid}", received_qty - correct_qty),
                received_qty,
                f"Số lượng giao nhầm ({item['productName']})",
            )
            if correct_qty + wrong_qty != received_qty:
                raise ValueError(
                    f"Tổng số lượng giao đúng và giao nhầm của '{item['productName']}' phải bằng số lượng thực nhận ({received_qty})."
                )
            if correct_qty > 0:
                correct_cause = (form.get(f"correct_cause_{pid}") or "").strip()
                if correct_cause not in CORRECT_PART_CAUSES:
                    raise ValueError(f"Vui lòng chọn nguyên nhân hợp lệ cho phần hàng giao đúng của '{item['productName']}'.")
                if correct_cause == "OTHER" and not (item_note or extra_note):
                    raise ValueError(f"Cần ghi chú giải thích cho phần hàng giao đúng của '{item['productName']}'.")
        else:
            correct_qty = received_qty
            wrong_qty = 0
            correct_cause = item_cause

        # --- Phần A: Hàng giao đúng ---
        if correct_qty > 0:
            restock = _parse_nonneg_int(form.get(f"restock_{pid}", 0), correct_qty, "Nhập kho & hoàn tiền")
            refund_no_restock = _parse_nonneg_int(
                form.get(f"refund_no_restock_{pid}", 0), correct_qty, "Hoàn tiền không nhập kho"
            )
            ineligible = _parse_nonneg_int(form.get(f"ineligible_{pid}", 0), correct_qty, "Không đủ ĐK hoàn tiền")
            if restock + refund_no_restock + ineligible != correct_qty:
                raise ValueError(
                    f"Tổng phân loại hàng giao đúng của '{item['productName']}' phải bằng {correct_qty}."
                )
            if restock > 0 and correct_cause in NON_RESTOCKABLE_CAUSES:
                raise ValueError(
                    f"Sản phẩm '{item['productName']}' có nguyên nhân '{ACTUAL_CAUSES[correct_cause]}' nên không được nhập lại kho bán."
                )
        else:
            restock = refund_no_restock = ineligible = 0

        totals["restock"] += restock
        totals["refund_no_restock"] += refund_no_restock
        totals["ineligible"] += ineligible
        totals["wrong"] += wrong_qty

        if restock > 0:
            product_lots = lots_by_product.get(pid, [])
            eligible_lots = [l for l in product_lots if l["eligible"] and l["remaining_returnable"] > 0]
            if sum(l["remaining_returnable"] for l in eligible_lots) < restock:
                raise ValueError(
                    f"Sản phẩm '{item['productName']}' không đủ số lượng thuộc lô hợp lệ để nhập lại kho ({restock})."
                )
            allocs = []
            if len(eligible_lots) == 1:
                allocs.append((eligible_lots[0], restock))
            else:
                spec_sum = 0
                has_spec = any(
                    form.get(f"lot_restock_{pid}_{l['batchID']}") not in (None, "") for l in eligible_lots
                )
                if not has_spec:
                    raise ValueError(
                        f"Sản phẩm '{item['productName']}' xuất từ nhiều lô, vui lòng nhập rõ số lượng nhập lại từng lô."
                    )
                for l in eligible_lots:
                    raw_l = form.get(f"lot_restock_{pid}_{l['batchID']}", 0)
                    q_l = _parse_nonneg_int(raw_l, l["remaining_returnable"], f"Lô {l['lotNumber']}")
                    if q_l > 0:
                        allocs.append((l, q_l))
                        spec_sum += q_l
                if spec_sum != restock:
                    raise ValueError(
                        f"Tổng phân bổ theo lô của '{item['productName']}' phải bằng {restock}."
                    )

            first = True
            for l, take in allocs:
                obid = int(l["batchID"])
                planned_restore_by_batch[obid] = planned_restore_by_batch.get(obid, 0) + take
                lot_actions.append(
                    {
                        "order_id": order_id,
                        "product_id": pid,
                        "batch_id": obid,
                        "actual_product_id": pid,
                        "restock": take,
                        "refund_no_restock": refund_no_restock if first else 0,
                        "ineligible": ineligible if first else 0,
                        "missing": missing_qty if first else 0,
                        "note": item_note or f"Nhập lại kho từ trả hàng đơn #{order_id}",
                    }
                )
                first = False
        elif refund_no_restock > 0 or ineligible > 0 or missing_qty > 0:
            lot_actions.append(
                {
                    "order_id": order_id,
                    "product_id": pid,
                    "batch_id": None,
                    "actual_product_id": pid,
                    "restock": 0,
                    "refund_no_restock": refund_no_restock,
                    "ineligible": ineligible,
                    "missing": missing_qty,
                    "note": item_note or ACTUAL_CAUSES.get(correct_cause or item_cause, ""),
                }
            )

        # --- Phần B: Đối soát hàng giao nhầm (FIX 02, 08, 09) ---
        wrong_refund_sum = 0
        wrong_inelig_sum = 0
        if wrong_qty > 0:
            raw_groups = form.get(f"wrong_groups_{pid}") or "[]"
            try:
                groups = json.loads(raw_groups)
            except json.JSONDecodeError as exc:
                raise ValueError(f"Dữ liệu nhóm giao nhầm của '{item['productName']}' không hợp lệ.") from exc
            if not isinstance(groups, list) or not groups:
                raise ValueError(f"Vui lòng thêm ít nhất một nhóm đối soát hàng giao nhầm cho '{item['productName']}'.")

            totals["wrong_groups"] += len(groups)
            group_qty_sum = 0
            seen_keys = set()
            p_lots = {int(l["batchID"]): l for l in lots_by_product.get(pid, [])}

            for idx, g in enumerate(groups):
                if not isinstance(g, dict):
                    raise ValueError("Nhóm giao nhầm không hợp lệ.")
                g_qty = _parse_nonneg_int(g.get("qty"), wrong_qty, "Số lượng nhóm giao nhầm")
                if g_qty <= 0:
                    raise ValueError("Số lượng mỗi nhóm giao nhầm phải lớn hơn 0.")
                g_good = _parse_nonneg_int(g.get("good_qty", 0), g_qty, "Số lượng đủ ĐK bán lại")
                g_dam = _parse_nonneg_int(g.get("damaged_qty", 0), g_qty, "Số lượng không đủ ĐK bán lại")
                if g_good + g_dam != g_qty:
                    raise ValueError("Tổng số lượng đạt/không đạt bán lại trong nhóm giao nhầm phải bằng số lượng nhóm.")
                g_refund = _parse_nonneg_int(g.get("refund_qty", g_qty), g_qty, "Số lượng được hoàn tiền")

                g_apid = g.get("actual_product_id")
                g_abid = g.get("actual_batch_id")
                g_obid = g.get("orig_batch_id")
                g_mode = (g.get("reconcile_mode") or "PENDING_REVIEW").strip()
                g_note = str(g.get("note") or "").strip()[:300]
                g_prior_adj = _parse_nonneg_int(g.get("prior_adj_qty", 0), g_qty, "SL lô gốc đã ĐC trước")
                g_prior_ded = _parse_nonneg_int(g.get("prior_deduct_qty", 0), g_qty, "SL lô thực giao đã trừ trước")
                g_prior_tx_raw = g.get("prior_tx_id")

                if g_mode not in ("APPLY", "PENDING_REVIEW"):
                    raise ValueError("Chế độ đối soát kho không hợp lệ.")

                apid = int(g_apid) if str(g_apid or "").isdigit() else None
                abid = int(g_abid) if str(g_abid or "").isdigit() else None
                obid = int(g_obid) if str(g_obid or "").isdigit() else None

                if g_mode == "APPLY":
                    if apid is None or abid is None or obid is None:
                        raise ValueError(
                            "Để áp dụng điều chỉnh kho ngay, vui lòng chọn đầy đủ sản phẩm thực giao, lô thực giao và lô gốc."
                        )
                    batch_info = eligible_batches.get(abid)
                    if not batch_info or int(batch_info["productID"]) != apid:
                        raise ValueError("Sản phẩm thực giao và lô thực giao không khớp hoặc lô không hợp lệ.")
                    if apid == pid and abid == obid:
                        raise ValueError("Lô thực giao trùng với lô gốc, không phải trường hợp giao sai lô.")
                elif abid is not None and apid is not None:
                    batch_info = eligible_batches.get(abid)
                    if batch_info and int(batch_info["productID"]) != apid:
                        raise ValueError("Sản phẩm thực giao và lô thực giao không khớp.")
                    if apid == pid and obid is not None and abid == obid:
                        raise ValueError("Lô thực giao trùng với lô gốc.")

                dup_key = (apid, abid, obid, idx if g_mode == "PENDING_REVIEW" and abid is None else 0)
                if dup_key in seen_keys:
                    raise ValueError("Phát hiện nhóm giao nhầm trùng sản phẩm và lô. Vui lòng gộp chung một nhóm.")
                seen_keys.add(dup_key)

                restore_qty = 0
                deduct_qty = 0
                restock_actual_qty = 0
                orig_tx_id = None
                prior_tx_id = None
                prior_actual_tx_id = None

                if g_mode == "APPLY":
                    if obid not in p_lots:
                        raise ValueError("Lô gốc không thuộc lịch sử xuất kho của đơn hàng này.")
                    orig_lot = p_lots[obid]
                    if not orig_lot["eligible"]:
                        raise ValueError(f"Lô gốc {orig_lot['lotNumber']} không đủ điều kiện khôi phục tồn kho bán.")
                    already_planned = planned_restore_by_batch.get(obid, 0)
                    if orig_lot["remaining_adjustable"] - already_planned < g_qty:
                        raise ValueError(
                            f"Tổng số lượng khôi phục/nhập lại trên lô {orig_lot['lotNumber']} vượt quá lượng SALE gốc còn lại."
                        )
                    if g_prior_adj > 0:
                        prior_tx_id, tx_delta = _validate_prior_tx(g_prior_tx_raw, obid, g_prior_adj, prior_claims)
                        if tx_delta <= 0:
                            raise ValueError("Giao dịch điều chỉnh lô gốc trước đó phải mang dấu (+).")

                    _require_sellable_batch(obid)
                    restore_qty = g_qty - g_prior_adj
                    planned_restore_by_batch[obid] = already_planned + g_qty
                    orig_tx_id = orig_lot["original_tx_id"]

                    # FIX 08: Hỗ trợ cả phần đã trừ trước đó trên lô thực giao (chỉ trừ thêm phần thiếu, hoặc cộng lại nếu đã trừ trước đó mà nay trả về còn tốt)
                    if g_prior_ded > 0:
                        prior_actual_tx_id, tx_delta = _validate_prior_tx(g.get("prior_actual_tx_id"), abid, g_prior_ded, prior_claims)
                        if tx_delta >= 0:
                            raise ValueError("Giao dịch trừ lô thực giao trước đó phải mang dấu (-).")

                    need_deduct, need_restock_actual = _actual_stock_delta(g_dam, g_prior_ded)
                    if need_restock_actual:
                        _require_sellable_batch(abid)

                    if need_deduct > 0:
                        cur_book = batch_book_stock(abid) - planned_deduct_by_batch.get(abid, 0)
                        if cur_book < need_deduct:
                            raise ValueError(
                                f"Tồn kho lô thực giao không đủ để giảm trừ thêm {need_deduct} đơn vị. "
                                "Vui lòng chọn chế độ 'Cần đối soát thêm'."
                            )
                        deduct_qty = need_deduct
                        planned_deduct_by_batch[abid] = planned_deduct_by_batch.get(abid, 0) + deduct_qty

                    restock_actual_qty = need_restock_actual

                if g_mode == "APPLY":
                    totals["reconciled_applied"] = True
                else:
                    totals["reconciled_pending"] = True

                adj_type = "WRONG_LOT" if apid == pid else "WRONG_PRODUCT"
                recon_actions.append(
                    {
                        "order_id": order_id,
                        "ordered_pid": pid,
                        "actual_pid": apid,
                        "orig_bid": obid,
                        "actual_bid": abid,
                        "qty": g_qty,
                        "good_qty": g_good,
                        "damaged_qty": g_dam,
                        "refund_qty": g_refund,
                        "adj_type": adj_type,
                        "state": "APPLIED" if g_mode == "APPLY" else "PENDING_REVIEW",
                        "orig_tx_id": orig_tx_id,
                        "prior_tx_id": prior_tx_id,
                        "prior_actual_tx_id": prior_actual_tx_id,
                        "prior_adj": g_prior_adj if g_mode == "APPLY" else 0,
                        "prior_ded": g_prior_ded if g_mode == "APPLY" else 0,
                        "restore_qty": restore_qty,
                        "deduct_qty": deduct_qty,
                        "restock_actual_qty": restock_actual_qty,
                        "idx": idx + 1,
                        "note": g_note or f"Đối soát giao nhầm đơn #{order_id}",
                    }
                )
                group_qty_sum += g_qty
                wrong_refund_sum += g_refund
                wrong_inelig_sum += (g_qty - g_refund)

            if group_qty_sum != wrong_qty:
                raise ValueError(
                    f"Tổng số lượng các nhóm giao nhầm của '{item['productName']}' ({group_qty_sum}) phải bằng {wrong_qty}."
                )
            totals["ineligible"] += wrong_inelig_sum

        # --- FIX 03: Mixed clinic shortage across multiple lots ---
        if new_shortage > 0:
            s_mode = (form.get(f"shortage_mode_{pid}") or "PENDING_REVIEW").strip()
            p_lots_elig = [l for l in lots_by_product.get(pid, []) if l["eligible"] and l["remaining_adjustable"] > 0]
            if s_mode == "APPLY":
                if not p_lots_elig:
                    raise ValueError(
                        f"Không có lô hợp lệ để khôi phục giao thiếu cho '{item['productName']}'. Chọn 'Cần đối soát thêm'."
                    )
                s_allocs = []
                if len(p_lots_elig) == 1:
                    s_allocs.append((p_lots_elig[0], new_shortage))
                else:
                    s_sum = 0
                    for l in p_lots_elig:
                        q_s = _parse_nonneg_int(
                            form.get(f"shortage_lot_{pid}_{l['batchID']}", 0),
                            l["remaining_adjustable"],
                            f"Giao thiếu lô {l['lotNumber']}",
                        )
                        if q_s > 0:
                            s_allocs.append((l, q_s))
                            s_sum += q_s
                    if s_sum != new_shortage:
                        raise ValueError(
                            f"Tổng phân bổ lô gốc giao thiếu của '{item['productName']}' phải bằng {new_shortage}."
                        )
                for s_idx, (l, q_s) in enumerate(s_allocs):
                    obid = int(l["batchID"])
                    already_p = planned_restore_by_batch.get(obid, 0)
                    if l["remaining_adjustable"] - already_p < q_s:
                        raise ValueError(
                            f"Tổng điều chỉnh/nhập kho trên lô {l['lotNumber']} vượt quá lượng SALE gốc còn lại."
                        )
                    _require_sellable_batch(obid)
                    planned_restore_by_batch[obid] = already_p + q_s
                    recon_actions.append(
                        {
                            "order_id": order_id,
                            "ordered_pid": pid,
                            "actual_pid": pid,
                            "orig_bid": obid,
                            "actual_bid": None,
                            "qty": q_s,
                            "good_qty": 0,
                            "damaged_qty": 0,
                            "refund_qty": q_s,
                            "adj_type": "CLINIC_SHORTAGE",
                            "state": "APPLIED",
                            "orig_tx_id": l["original_tx_id"],
                            "prior_tx_id": None,
                            "prior_adj": 0,
                            "prior_ded": 0,
                            "restore_qty": q_s,
                            "deduct_qty": 0,
                            "restock_actual_qty": 0,
                            "idx": 900 + s_idx,
                            "note": form.get(f"shortage_note_{pid}") or item_note or "Phòng khám giao thiếu ban đầu",
                        }
                    )
                totals["reconciled_applied"] = True
            else:
                recon_actions.append(
                    {
                        "order_id": order_id,
                        "ordered_pid": pid,
                        "actual_pid": pid,
                        "orig_bid": None,
                        "actual_bid": None,
                        "qty": new_shortage,
                        "good_qty": 0,
                        "damaged_qty": 0,
                        "refund_qty": new_shortage,
                        "adj_type": "CLINIC_SHORTAGE",
                        "state": "PENDING_REVIEW",
                        "orig_tx_id": None,
                        "prior_tx_id": None,
                        "prior_adj": 0,
                        "prior_ded": 0,
                        "restore_qty": 0,
                        "deduct_qty": 0,
                        "restock_actual_qty": 0,
                        "idx": 999,
                        "note": form.get(f"shortage_note_{pid}") or item_note or "Phòng khám giao thiếu ban đầu (chờ đối soát kho)",
                    }
                )
                totals["reconciled_pending"] = True

        total_refund_pid = restock + refund_no_restock + wrong_refund_sum + total_short_pid
        if total_refund_pid > approved_qty:
            raise ValueError(f"Tổng số lượng hoàn tiền của '{item['productName']}' vượt số lượng đã duyệt.")
        refund_qty_by_pid[pid] = total_refund_pid

        item_updates.append(
            {
                "pid": pid,
                "received": received_qty,
                "restock": restock,
                "rnr": refund_no_restock,
                "inel": ineligible + wrong_inelig_sum,
                "miss": missing_qty,
                "shortage": total_short_pid,
                "wrong": wrong_qty,
                "cause": item_cause,
                "correct_cause": correct_cause if item_cause == "WRONG" and correct_qty > 0 else None,
                "note": item_note,
            }
        )

    disposition = (form.get("ineligible_disposition") or "").strip() or None
    if totals["ineligible"] > 0:
        if disposition not in DISPOSITIONS:
            raise ValueError("Cần ghi nhận phương án xử lý đối với sản phẩm không đủ điều kiện hoàn tiền.")
    else:
        disposition = None

    for upd in item_updates:
        _sql(
            'UPDATE billing."shopReturnItems" '
            'SET "receivedQuantity" = :rec, "restockRefundQty" = :restock, '
            '"refundNoRestockQty" = :rnr, "ineligibleQty" = :inel, '
            '"missingQty" = :miss, "clinicShortageQty" = :shortage, '
            '"wrongTotalQty" = :wrong, "actualCause" = :cause, '
            '"correctCause" = :ccause, "itemNote" = :note '
            'WHERE "orderID" = :oid AND "productID" = :pid',
            oid=order_id,
            pid=upd["pid"],
            rec=upd["received"],
            restock=upd["restock"],
            rnr=upd["rnr"],
            inel=upd["inel"],
            miss=upd["miss"],
            shortage=upd["shortage"],
            wrong=upd["wrong"],
            cause=upd["cause"],
            ccause=upd["correct_cause"],
            note=upd["note"] or None,
        )

    for act in lot_actions:
        _sql(
            'INSERT INTO billing."shopReturnLotInspections" '
            '("orderID", "productID", "batchID", "actualProductID", '
            '"restockQty", "refundNoRestockQty", "ineligibleQty", "missingQty", note, "staffID") '
            "VALUES (:oid, :pid, :bid, :apid, :restock, :rnr, :inel, :miss, :note, :staff)",
            oid=act["order_id"],
            pid=act["product_id"],
            bid=act["batch_id"],
            apid=act["actual_product_id"],
            restock=act["restock"],
            rnr=act["refund_no_restock"],
            inel=act["ineligible"],
            miss=act["missing"],
            note=act["note"],
            staff=staff_id,
        )
        if act["restock"] > 0 and act["batch_id"] is not None:
            _sql(
                'INSERT INTO inventory."inventoryTransactions" '
                '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
                "VALUES (:batch, 'RETURN', :qty, 'SHOP_RETURN', :oid, :reason, :staff, :key)",
                batch=act["batch_id"],
                qty=act["restock"],
                oid=order_id,
                reason=act["note"][:200],
                staff=staff_id,
                key=f"SHOP-RET-{order_id}",
            )

    for rec in recon_actions:
        op_key = (
            f"SHOP-RECON-{rec['adj_type']}-{order_id}-{rec['ordered_pid']}-{rec['idx']}"
            if rec["state"] == "APPLIED"
            else None
        )
        _sql(
            'INSERT INTO billing."shopReturnReconciliations" '
            '("orderID", "orderedProductID", "actualProductID", "originalBatchID", "actualBatchID", '
            'quantity, "goodQty", "damagedQty", "refundQty", "adjustmentType", "reconciliationState", '
            '"originalTxID", "priorTxID", "priorActualTxID", "priorAdjustedQty", "priorDeductedQty", '
            '"restoreAppliedQty", "deductAppliedQty", "restockAppliedQty", '
            '"operationKey", note, "verifiedByStaffID") '
            "VALUES (:oid, :opid, :apid, :obid, :abid, :qty, :good, :dam, :refq, :atype, :state, "
            ":otx, :ptx, :patx, :padj, :pded, :restore, :deduct, :restock_act, :opkey, :note, :staff)",
            oid=order_id,
            opid=rec["ordered_pid"],
            apid=rec["actual_pid"],
            obid=rec["orig_bid"],
            abid=rec["actual_bid"],
            qty=rec["qty"],
            good=rec["good_qty"],
            dam=rec["damaged_qty"],
            refq=rec["refund_qty"],
            atype=rec["adj_type"],
            state=rec["state"],
            otx=rec["orig_tx_id"],
            ptx=rec["prior_tx_id"],
            patx=rec.get("prior_actual_tx_id"),
            padj=rec["prior_adj"],
            pded=rec["prior_ded"],
            restore=rec["restore_qty"],
            deduct=rec["deduct_qty"],
            restock_act=rec["restock_actual_qty"],
            opkey=op_key,
            note=rec["note"],
            staff=staff_id,
        )
        if rec["state"] == "APPLIED":
            if rec["restore_qty"] > 0 and rec["orig_bid"] is not None:
                _sql(
                    'INSERT INTO inventory."inventoryTransactions" '
                    '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
                    "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
                    batch=rec["orig_bid"],
                    qty=rec["restore_qty"],
                    oid=order_id,
                    reason=f"Khôi phục xuất kho sai ({rec['note'][:120]})",
                    staff=staff_id,
                    key=f"{op_key}-RES",
                )
            if rec["deduct_qty"] > 0 and rec["actual_bid"] is not None:
                _sql(
                    'INSERT INTO inventory."inventoryTransactions" '
                    '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
                    "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
                    batch=rec["actual_bid"],
                    qty=-rec["deduct_qty"],
                    oid=order_id,
                    reason=f"Điều chỉnh hàng giao nhầm hư hỏng ({rec['note'][:120]})",
                    staff=staff_id,
                    key=f"{op_key}-DED",
                )
            if rec["restock_actual_qty"] > 0 and rec["actual_bid"] is not None:
                _sql(
                    'INSERT INTO inventory."inventoryTransactions" '
                    '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
                    "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
                    batch=rec["actual_bid"],
                    qty=rec["restock_actual_qty"],
                    oid=order_id,
                    reason=f"Khôi phục hàng giao nhầm còn tốt đã trừ kho trước đó ({rec['note'][:100]})",
                    staff=staff_id,
                    key=f"{op_key}-ACT",
                )

    recon_status = (
        "PENDING_REVIEW"
        if totals["reconciled_pending"]
        else ("DONE" if totals["reconciled_applied"] else "NONE")
    )
    auto_note = _build_auto_inspection_note(totals, extra_note)
    _finalize_inspection_refund(
        order=order,
        ret=ret,
        items=items,
        refund_qty_by_pid=refund_qty_by_pid,
        staff_id=staff_id,
        user_id=user_id,
        actual_cause=actual_cause,
        auto_note=auto_note,
        disposition=disposition,
        recon_status=recon_status,
        shortage_note="; ".join(shortage_note_all) if shortage_note_all else None,
    )


def resolve_pending_reconciliation(order_id: int, recon_id: int, staff_id: int, user_id: int, form):
    """FIX 04: Complete a PENDING_REVIEW reconciliation record without altering refund obligations."""
    rec = (
        _sql(
            'SELECT * FROM billing."shopReturnReconciliations" '
            'WHERE "reconciliationID" = :rid AND "orderID" = :oid FOR UPDATE',
            rid=recon_id,
            oid=order_id,
        )
        .mappings()
        .first()
    )
    if not rec:
        raise ValueError("Không tìm thấy bản ghi đối soát.")
    if rec["reconciliationState"] != "PENDING_REVIEW":
        raise ValueError("Bản ghi đối soát này đã được xử lý trước đó.")

    note = (form.get("resolution_note") or "").strip()
    if not 3 <= len(note) <= 500:
        raise ValueError("Vui lòng nhập ghi chú xác minh đối soát (3–500 ký tự).")

    pid = int(rec["orderedProductID"])
    qty = int(rec["quantity"])
    good_qty = int(rec["goodQty"])
    damaged_qty = int(rec["damagedQty"])
    adj_type = rec["adjustmentType"]

    lots = {int(l["batchID"]): l for l in consumed_lots_for_order(order_id) if int(l["productID"]) == pid}
    eligible_batches = {int(b["batchID"]): b for b in active_products_with_batches()}
    _lock_batches(list(lots.keys()) + list(eligible_batches.keys()))
    prior_claims = {}
    eligible_batches = {int(b["batchID"]): b for b in active_products_with_batches()}

    orig_bid_raw = (form.get("orig_batch_id") or "").strip()
    if not orig_bid_raw.isdigit() or int(orig_bid_raw) not in lots:
        raise ValueError("Vui lòng chọn đúng lô gốc bị trừ nhầm của đơn hàng.")
    obid = int(orig_bid_raw)
    orig_lot = lots[obid]
    if not orig_lot["eligible"]:
        raise ValueError(f"Lô gốc {orig_lot['lotNumber']} không đủ điều kiện khôi phục tồn kho.")

    prior_adj = _parse_nonneg_int(form.get("prior_adj_qty", 0), qty, "SL lô gốc đã ĐC trước")
    prior_tx_id = None
    if prior_adj > 0:
        prior_tx_id, tx_delta = _validate_prior_tx(form.get("prior_tx_id"), obid, prior_adj, prior_claims)
        if tx_delta <= 0:
            raise ValueError("Giao dịch điều chỉnh lô gốc trước đó phải mang dấu (+).")

    if orig_lot["remaining_adjustable"] < qty:
        raise ValueError(f"Lô gốc {orig_lot['lotNumber']} chỉ còn {orig_lot['remaining_adjustable']} đơn vị có thể điều chỉnh.")
    _require_sellable_batch(obid)
    restore_qty = qty - prior_adj

    abid = rec["actualBatchID"]
    apid = rec["actualProductID"]
    deduct_qty = 0
    restock_actual_qty = 0
    prior_ded = 0
    prior_actual_tx_id = None

    if adj_type in ("WRONG_PRODUCT", "WRONG_LOT"):
        act_bid_raw = (form.get("actual_batch_id") or "").strip()
        if not act_bid_raw.isdigit() or int(act_bid_raw) not in eligible_batches:
            raise ValueError("Vui lòng chọn lô thực giao hợp lệ.")
        abid = int(act_bid_raw)
        b_info = eligible_batches[abid]
        apid = int(b_info["productID"])
        if apid == pid and abid == obid:
            raise ValueError("Lô thực giao trùng với lô gốc.")
        adj_type = "WRONG_LOT" if apid == pid else "WRONG_PRODUCT"

        prior_ded = _parse_nonneg_int(form.get("prior_deduct_qty", 0), qty, "SL lô thực giao đã trừ trước")
        if prior_ded > 0:
            prior_actual_tx_id, tx2_delta = _validate_prior_tx(form.get("prior_actual_tx_id"), abid, prior_ded, prior_claims)
            if tx2_delta >= 0:
                raise ValueError("Giao dịch trừ lô thực giao trước đó phải mang dấu (-).")

        need_deduct, restock_actual_qty = _actual_stock_delta(damaged_qty, prior_ded)
        if need_deduct > 0:
            if batch_book_stock(abid) < need_deduct:
                raise ValueError("Tồn kho lô thực giao hiện tại không đủ để giảm trừ.")
            deduct_qty = need_deduct
        if restock_actual_qty:
            _require_sellable_batch(abid)

    op_key = f"SHOP-RECON-RES-{order_id}-{recon_id}"
    _sql(
        'UPDATE billing."shopReturnReconciliations" '
        'SET "actualProductID" = :apid, "originalBatchID" = :obid, "actualBatchID" = :abid, '
        '"adjustmentType" = :atype, "reconciliationState" = \'APPLIED\', '
        '"originalTxID" = :otx, "priorTxID" = :ptx, "priorActualTxID" = :patx, '
        '"priorAdjustedQty" = :padj, "priorDeductedQty" = :pded, '
        '"restoreAppliedQty" = :restore, "deductAppliedQty" = :deduct, "restockAppliedQty" = :ract, '
        '"operationKey" = :opkey, "resolvedByStaffID" = :staff, "resolvedAt" = now(), "resolutionNote" = :rnote '
        'WHERE "reconciliationID" = :rid',
        rid=recon_id,
        apid=apid,
        obid=obid,
        abid=abid,
        atype=adj_type,
        otx=orig_lot["original_tx_id"],
        ptx=prior_tx_id,
        patx=prior_actual_tx_id,
        padj=prior_adj,
        pded=prior_ded,
        restore=restore_qty,
        deduct=deduct_qty,
        ract=restock_actual_qty,
        opkey=op_key,
        staff=staff_id,
        rnote=note,
    )

    if restore_qty > 0:
        _sql(
            'INSERT INTO inventory."inventoryTransactions" '
            '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
            "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
            batch=obid,
            qty=restore_qty,
            oid=order_id,
            reason=f"Hoàn tất đối soát lô gốc ({note[:120]})",
            staff=staff_id,
            key=f"{op_key}-RES",
        )
    if deduct_qty > 0 and abid is not None:
        _sql(
            'INSERT INTO inventory."inventoryTransactions" '
            '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
            "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
            batch=abid,
            qty=-deduct_qty,
            oid=order_id,
            reason=f"Hoàn tất đối soát lô thực giao hỏng ({note[:110]})",
            staff=staff_id,
            key=f"{op_key}-DED",
        )
    if restock_actual_qty > 0 and abid is not None:
        _sql(
            'INSERT INTO inventory."inventoryTransactions" '
            '("batchID", "transactionType", "quantityChange", "referenceType", "referenceID", reason, "performedByStaffID", "operationKey") '
            "VALUES (:batch, 'ADJUSTMENT', :qty, 'SHOP_RECON', :oid, :reason, :staff, :key)",
            batch=abid,
            qty=restock_actual_qty,
            oid=order_id,
            reason=f"Khôi phục hàng giao nhầm còn tốt ({note[:120]})",
            staff=staff_id,
            key=f"{op_key}-ACT",
        )

    still_pending = _sql(
        'SELECT EXISTS(SELECT 1 FROM billing."shopReturnReconciliations" '
        'WHERE "orderID" = :oid AND "reconciliationState" = \'PENDING_REVIEW\')',
        oid=order_id,
    ).scalar()
    if not still_pending:
        _sql(
            'UPDATE billing."shopReturnRequests" '
            'SET "reconciliationStatus" = \'DONE\', "inventoryReconciled" = true '
            'WHERE "orderID" = :oid',
            oid=order_id,
        )

    cur_status = _sql('SELECT status FROM billing."shopReturnRequests" WHERE "orderID" = :oid', oid=order_id).scalar()
    record_return_event(
        order_id,
        cur_status,
        f"Hoàn tất đối soát kho #{recon_id}: {note}",
        actor_user_id=user_id,
    )


def switch_return_refund_method(order_id: int, staff_id: int, user_id: int, form):
    """FIX 01 Safety Fix: Never switch BANK -> CASH once bank refund obligation exists; CASH -> BANK requires consent."""
    ret = _sql('SELECT * FROM billing."shopReturnRequests" WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    if not ret:
        raise ValueError("Không tìm thấy yêu cầu trả hàng.")
    if ret["status"] != "NEED_REFUND" or ret["refundedAt"] is not None or Decimal(str(ret["finalRefundAmount"] or 0)) <= 0:
        raise ValueError("Chỉ được đổi phương thức khi yêu cầu đang chờ hoàn tiền.")

    existing_refund = _sql(
        'SELECT "outTxId" FROM billing."shopReturnRefunds" WHERE "orderID" = :oid FOR UPDATE',
        oid=order_id,
    ).mappings().first()
    if existing_refund is not None:
        raise ValueError("Đã tạo nghĩa vụ hoàn tiền chuyển khoản, không thể đổi phương thức hoàn tiền.")

    current_method = ret.get("actualRefundMethod") or ret["refundMethod"]
    target = (form.get("target_method") or "").strip()
    if target != "BANK" or current_method != "CASH":
        raise ValueError("Không cho phép chuyển từ chuyển khoản sang tiền mặt sau khi đã tạo nghĩa vụ hoàn chuyển khoản.")
    if form.get("owner_consent") != "yes" and form.get("switch_consent") != "yes":
        raise ValueError("Cần xác nhận chủ nuôi đồng ý đổi sang hoàn tiền chuyển khoản.")

    bank = (form.get("bank") or "").strip()
    account = (form.get("account") or "").strip()
    holder = (form.get("holder") or "").strip()
    if bank not in BANKS or not re.fullmatch(r"[0-9]{6,24}", account) or not 2 <= len(holder) <= 100:
        raise ValueError("Vui lòng nhập đầy đủ ngân hàng, số tài khoản và tên chủ tài khoản hợp lệ.")

    _sql(
        'INSERT INTO billing."shopReturnRefunds" ("orderID", bank, account, holder, amount, ref) '
        "VALUES (:oid, :bank, :acc, :holder, :amt, :ref)",
        oid=order_id,
        bank=bank,
        acc=account,
        holder=holder,
        amt=ret["finalRefundAmount"],
        ref=f"TR VM{order_id}",
    )
    _sql(
        'UPDATE billing."shopReturnRequests" '
        'SET "actualRefundMethod" = \'BANK\', bank = :bank, account = :acc, holder = :holder '
        'WHERE "orderID" = :oid',
        oid=order_id,
        bank=bank,
        acc=account,
        holder=holder,
    )
    record_return_event(order_id, "NEED_REFUND", "Đổi phương thức hoàn tiền sang Chuyển khoản (có xác nhận của khách).", actor_user_id=user_id)


def confirm_return_refund(order_id: int, staff_id: int, user_id: int, form):
    """Confirm CASH or BANK refund payout with cross-module reference uniqueness check."""
    ret = _sql('SELECT * FROM billing."shopReturnRequests" WHERE "orderID" = :oid FOR UPDATE', oid=order_id).mappings().first()
    if not ret:
        raise ValueError("Không tìm thấy yêu cầu trả hàng.")
    if ret["status"] != "NEED_REFUND" or ret["refundedAt"] is not None or Decimal(str(ret["finalRefundAmount"] or 0)) <= 0:
        raise ValueError("Yêu cầu không ở trạng thái chờ hoàn tiền.")

    method = ret.get("actualRefundMethod") or ret["refundMethod"]
    if method == "CASH":
        if form.get("cash_verified") != "1":
            raise ValueError("Vui lòng xác nhận đã giao đủ tiền mặt cho khách.")
        reference = "CASH"
    else:
        if form.get("refund_verified") != "1":
            raise ValueError("Vui lòng xác nhận đã kiểm tra chứng từ và đúng tài khoản nhận tiền.")
        recorded = (
            _sql(
                'SELECT "outTxId", "bankReference" FROM billing."shopReturnRefunds" '
                'WHERE "orderID" = :oid FOR UPDATE',
                oid=order_id,
            )
            .mappings()
            .first()
        )
        reference = (form.get("refund_reference") or "").strip()
        if recorded and recorded["outTxId"] and recorded["bankReference"]:
            reference = recorded["bankReference"]
        if not reference or len(reference) > 120:
            raise ValueError("Vui lòng nhập mã giao dịch ngân hàng.")

        # FIX 01: Cross-check manual reference uniqueness across SHOP16 and SHOP17.2
        dup = _sql(
            """
            SELECT 1 WHERE EXISTS (
                SELECT 1 FROM billing."orderRefunds" WHERE "bankReference" = :ref
            ) OR EXISTS (
                SELECT 1 FROM billing."shopReturnRefunds" WHERE "bankReference" = :ref AND "orderID" <> :oid
            ) OR EXISTS (
                SELECT 1 FROM billing."shopReturnRequests" WHERE "refundReference" = :ref AND "orderID" <> :oid
            ) OR EXISTS (
                SELECT 1 FROM billing.orders WHERE "refundNote" = :note AND "orderID" <> :oid
            )
            """,
            ref=reference,
            note="Mã giao dịch: " + reference,
            oid=order_id,
        ).scalar()
        from app.receptionist.billing_returns import bill06_schema_ready
        if not dup and bill06_schema_ready():
            dup = db.session.execute(db.text('SELECT 1 FROM billing."invoiceRefunds" WHERE "bankReference"=:ref'), {"ref": reference}).scalar()
        if dup:
            raise ValueError("Mã giao dịch ngân hàng này đã được sử dụng cho một giao dịch hoàn tiền khác.")

    _sql(
        'UPDATE billing."shopReturnRequests" '
        "SET status = 'REFUNDED', \"refundedAt\" = now(), "
        '"refundedByStaffID" = :staff, "refundReference" = :ref '
        'WHERE "orderID" = :oid',
        oid=order_id,
        staff=staff_id,
        ref=reference,
    )
    record_return_event(
        order_id,
        "REFUNDED",
        "Đã hoàn tiền mặt tại phòng khám." if method == "CASH" else f"Đã hoàn tiền chuyển khoản (Mã GD: {reference}).",
        actor_user_id=user_id,
    )
    formatted = f"{int(Decimal(ret['finalRefundAmount'])):,} đ".replace(",", ".")
    from app.receptionist.billing_returns import sync_shop_refund_to_invoice
    sync_shop_refund_to_invoice(
        order_id,
        amount=ret["finalRefundAmount"],
        reason="Hoàn tiền trả hàng đơn Shop",
        actor_staff_id=staff_id,
        source_return_id=order_id,
        bank_reference=reference,
    )
    notify_order(
        order_id,
        "SHOP_RETURN_REFUNDED",
        "Hoàn tiền trả hàng thành công",
        f"Phòng khám đã hoàn {formatted} ({'Tiền mặt' if method == 'CASH' else 'Chuyển khoản'}) cho yêu cầu trả hàng của bạn.",
    )


def observe_return_outgoing(raw: dict, source_account: str) -> dict:
    """Match an outgoing SePay transfer to a pending shopReturnRefunds record (TR VM<id>)."""
    if not source_account or str(raw.get("accountNumber", "")).strip() != source_account:
        return {"matched": False}
    refs = re.findall(r"(?<![A-Z0-9])TR VM[0-9]+(?![A-Z0-9])", str(raw.get("content", "")).upper())
    if len(refs) != 1:
        return {"matched": False}
    try:
        amount = Decimal(str(raw.get("transferAmount")))
        tx_id = int(raw["id"])
        if not amount.is_finite() or amount <= 0:
            return {"matched": False}
    except (InvalidOperation, ValueError, TypeError, KeyError):
        return {"matched": False}

    reference = str(raw.get("referenceCode") or "").strip()
    row = (
        _sql(
            """
            UPDATE billing."shopReturnRefunds" r
            SET "outTxId" = :tx,
                "observedAt" = now(),
                "bankReference" = NULLIF(:reference, ''),
                "updatedAt" = now()
            FROM billing."shopReturnRequests" req
            WHERE req."orderID" = r."orderID"
              AND req.status = 'NEED_REFUND'
              AND req."actualRefundMethod" = 'BANK'
              AND r.ref = :ref
              AND r.amount = :amount
              AND r."outTxId" IS NULL
              AND NOT EXISTS (
                  SELECT 1 FROM billing."shopReturnRefunds" x
                  WHERE x."outTxId" = :tx
                     OR (x."bankReference" = :reference AND :reference <> '')
              )
              AND NOT EXISTS (
                  SELECT 1 FROM billing."orderRefunds" y
                  WHERE y."outTxId" = :tx
                     OR (y."bankReference" = :reference AND :reference <> '')
              )
            RETURNING r."orderID"
            """,
            tx=tx_id,
            reference=reference,
            ref=refs[0],
            amount=amount,
        )
        .first()
    )
    if row:
        oid = row[0]
        notify_order(
            oid,
            "SHOP_RETURN_REFUND_OBSERVED",
            "SePay ghi nhận giao dịch hoàn tiền trả hàng",
            f"Đã ghi nhận tiền ra khớp mã {refs[0]}. Vui lòng đối soát và xác nhận hoàn tiền.",
            reception=True,
        )
        return {"matched": True, "review_required": True, "order_id": oid}
    return {"matched": False}


def sync_return_sepay_outgoing(order_id: int) -> dict:
    """Manual fallback: poll SePay UserAPI for outgoing transfer matching TR VM<orderID>."""
    from app.shop.sepay import sepay_config

    cfg = sepay_config()
    token = cfg["api_token"]
    if not token:
        raise ValueError("Chưa cấu hình SEPAY_API_TOKEN trong .env để kiểm tra giao dịch thủ công.")

    req = urllib.request.Request(
        "https://my.sepay.vn/userapi/transactions/list?limit=20",
        headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            body = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raise ValueError(f"SePay API trả về lỗi HTTP {exc.code}.") from exc
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise ValueError("Không thể kết nối tới SePay API lúc này.") from exc

    target_ref = f"TR VM{order_id}"
    for tx in body.get("transactions") or []:
        amt_out = tx.get("amount_out")
        if amt_out in (None, "", "0", 0):
            continue
        normalized = {
            "id": tx.get("id"),
            "accountNumber": tx.get("account_number"),
            "transferAmount": amt_out,
            "content": tx.get("transaction_content"),
            "referenceCode": tx.get("reference_number"),
        }
        if target_ref not in str(normalized["content"] or "").upper():
            continue
        res = observe_return_outgoing(normalized, cfg["bank_account"])
        if res.get("matched"):
            return res
    return {"matched": False}
