"""GHN Sandbox (dev-online-gateway.ghn.vn) shipping integration."""

from __future__ import annotations

import hmac
import hashlib
import json
import os
import urllib.error
import urllib.request
from decimal import Decimal

from flask import Blueprint, current_app, jsonify, request
from sqlalchemy.exc import SQLAlchemyError

from app.extensions import db
from app.manager.staff_service import lock_management
from app.shop.checkout import order_items, order_total
from app.shop.workflow import notify_order

ghn_webhook_bp = Blueprint("ghn_webhook", __name__)

GHN_STATUS_LABELS = {
    "ready_to_pick": "Chờ lấy hàng",
    "picking": "Shipper đang đến lấy",
    "picked": "Đã lấy hàng",
    "storing": "Đang lưu kho trung chuyển",
    "transporting": "Đang luân chuyển",
    "sorting": "Đang phân loại",
    "delivering": "Đang giao tới khách",
    "money_collect_delivering": "Đang giao và thu hộ",
    "delivered": "Giao hàng thành công",
    "delivery_fail": "Giao hàng thất bại",
    "waiting_to_return": "Chờ hoàn hàng",
    "return": "Đang hoàn hàng",
    "return_transporting": "Đang hoàn về shop",
    "return_sorting": "Đang phân loại hoàn",
    "returning": "Đang trả hàng về shop",
    "returned": "Đã hoàn hàng về shop",
    "cancel": "Vận đơn đã hủy",
    "damage": "Hàng hư hỏng",
    "lost": "Thất lạc",
}


def ghn_config() -> dict:
    """Read GHN Sandbox settings from environment variables."""
    from_district = os.getenv("GHN_FROM_DISTRICT_ID", "").strip()
    return {
        "base_url": os.getenv(
            "GHN_API_BASE",
            "https://dev-online-gateway.ghn.vn/shiip/public-api",
        )
        .strip()
        .rstrip("/"),
        "token": os.getenv("GHN_TOKEN", "").strip(),
        "shop_id": os.getenv("GHN_SHOP_ID", "").strip(),
        "from_district_id": int(from_district) if from_district.isdigit() else None,
        "from_ward_code": os.getenv("GHN_FROM_WARD_CODE", "").strip() or None,
        "webhook_token": os.getenv("GHN_WEBHOOK_TOKEN", "").strip(),
    }


def demo_enabled():
    return os.getenv("GHN_DEMO_ENABLED", "false").lower() == "true"


def hybrid_enabled():
    return (demo_enabled() and os.getenv("GHN_HYBRID_ENABLED", "false").lower() == "true"
            and ghn_config()["base_url"] == "https://dev-online-gateway.ghn.vn/shiip/public-api")


def is_hybrid_order(order):
    # The original carrier is retained; native simulator orders use GHN (kiểm thử).
    return order.get('shippingSource') == 'GHN_DEMO' and order.get('carrier') == 'GHN'


PICKED_STATES = ("picked", "storing", "transporting", "sorting", "delivering", "money_collect_delivering", "delivered")

def record_shipping_event(oid, source, status, code=None):
    db.session.execute(db.text('INSERT INTO billing."shippingEvents" ("orderID",source,status,"trackingCode") VALUES (:id,:source,:status,:code)'), dict(id=oid,source=source,status=status,code=code))


def is_ghn_configured() -> bool:
    cfg = ghn_config()
    return bool(cfg["token"] and cfg["shop_id"])


def ghn_request(
    method: str,
    path: str,
    payload: dict | None = None,
    include_shop_id: bool = True,
):
    """Send an authenticated request to GHN Sandbox API."""
    cfg = ghn_config()
    if not cfg["token"]:
        raise ValueError("Chưa cấu hình GHN_TOKEN trong file .env.")
    if include_shop_id and not cfg["shop_id"]:
        raise ValueError("Chưa cấu hình GHN_SHOP_ID trong file .env.")

    headers = {
        "Token": cfg["token"],
        "Content-Type": "application/json",
        "Accept": "application/json",
    }
    if include_shop_id:
        headers["ShopId"] = str(cfg["shop_id"])

    body_bytes = None
    if payload is not None:
        body_bytes = json.dumps(payload, ensure_ascii=False).encode("utf-8")

    req = urllib.request.Request(
        f"{cfg['base_url']}{path}",
        data=body_bytes,
        headers=headers,
        method=method.upper(),
    )
    try:
        with urllib.request.urlopen(req, timeout=12) as resp:
            parsed = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="ignore")
        msg = f"GHN API lỗi HTTP {exc.code}"
        try:
            err_json = json.loads(err_body)
            if err_json.get("message"):
                msg = f"GHN: {err_json['message']}"
        except json.JSONDecodeError:
            pass
        raise ValueError(msg) from exc
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise ValueError("Không thể kết nối tới GHN Sandbox lúc này.") from exc

    if parsed.get("code") not in (200, "200"):
        raise ValueError(f"GHN: {parsed.get('message') or 'Yêu cầu không thành công.'}")
    return parsed.get("data")


def get_provinces() -> list[dict]:
    data = ghn_request("GET", "/v3/master-data/province/all?offset=0&limit=200") or []
    return [{"id": p["_id"], "name": p["name"]} for p in data
            if p.get("status") == 1 and p.get("_id") and p.get("name")]


def get_wards(province_id: int) -> list[dict]:
    data = ghn_request("GET", f"/v3/master-data/ward/all-by-province-id?province_id={int(province_id)}&offset=0&limit=200") or []
    return [{"code": str(w["_id"]), "name": w["name"]} for w in data
            if w.get("status") == 1 and w.get("_id") and w.get("name")]


def destination_payload(address, *, fee=False):
    district = address.get("ghnDistrictId")
    ward = address.get("ghnWardCode")
    if not ward:
        raise ValueError("Vui lòng cập nhật địa chỉ theo danh mục GHN.")
    if district:
        return {"to_district_id": int(district), "to_ward_code": str(ward)}
    if not str(ward).isdigit() or not address.get("ghnProvinceId"):
        raise ValueError("Vui lòng chọn lại tỉnh/thành và phường/xã GHN.")
    full = ", ".join(address[k] for k in ("addressLine", "ward", "province") if address.get(k))
    if fee:
        return {"is_new_to_address": True, "to_ward_id_v2": int(ward), "to_address_v2": full}
    return {"is_new_to_address": True, "to_address": full,
            "to_ward_name": address["ward"], "to_province_name": address["province"]}


def calculate_shipping_fee(
    address: dict,
    package: dict,
    insurance_value: int = 0,
) -> Decimal:
    """Calculate shipping fee via GHN Sandbox; never substitute a fixed fee."""
    if not is_ghn_configured():
        raise ValueError("Chưa cấu hình GHN Sandbox.")

    cfg = ghn_config()
    payload = {
        "service_type_id": 2,
        **destination_payload(address, fee=True),
        **package,
        "insurance_value": min(5000000, max(0, int(insurance_value))),
    }
    if cfg["from_district_id"]:
        payload["from_district_id"] = cfg["from_district_id"]
    if cfg["from_ward_code"]:
        payload["from_ward_code"] = cfg["from_ward_code"]

    try:
        data = ghn_request("POST", "/v2/shipping-order/fee", payload)
        total_fee = int((data or {}).get("total") or 0)
        if total_fee <= 0:
            raise ValueError("GHN chưa trả về phí giao hàng hợp lệ.")
        return Decimal(total_fee)
    except (ValueError, TypeError) as exc:
        current_app.logger.warning("GHN shipping fee unavailable: %s", exc)
        raise ValueError("Chưa tính được phí GHN. Vui lòng kiểm tra địa chỉ hoặc thử lại.") from exc


def create_ghn_order(order, items: list[dict], total: Decimal) -> dict:
    """Create a shipping order on GHN Sandbox and return tracking details."""
    snap = order.get("addressSnapshot") or {}
    cfg = ghn_config()
    is_paid = order.get("paidAt") is not None
    cod_amount = 0 if is_paid else int(Decimal(total).quantize(Decimal("1")))
    from app.shop.parcel import order_parcel, spec
    package = order.get("actualShippingParcel") or order_parcel(order,items)

    client_code = order["orderCode"]
    if order.get("ghnOrderCode"):
        client_code = "VMR-" + hashlib.sha256((client_code + ":" + order["ghnOrderCode"]).encode()).hexdigest()[:32]
    payload = {
        "payment_type_id": 1,
        "note": f"Đơn hàng VetMate {order['orderCode']}",
        "required_note": "CHOXEMHANGKHONGTHU",
        "client_order_code": client_code,
        "to_name": snap.get("recipientName") or "Khách hàng VetMate",
        "to_phone": snap.get("phone") or "",
        "to_address": snap.get("addressLine") or "",
        **destination_payload(snap),
        "cod_amount": cod_amount,
        "insurance_value": min(5000000, max(0, int(sum(Decimal(i["unitPrice"])*int(i["quantity"]) for i in items)))),
        "content": f"Sản phẩm thú cưng VetMate ({order['orderCode']})",
        **package,
        "service_type_id": 2,
        "items": [
            {
                "name": str(i["productName"])[:100],
                "quantity": int(i["quantity"]),
                "price": int(Decimal(i["unitPrice"]).quantize(Decimal("1"))),
                "weight": spec(i)["weightGram"],
            }
            for i in items
        ],
    }
    if cfg["from_district_id"]:
        payload["from_district_id"] = cfg["from_district_id"]
    if cfg["from_ward_code"]:
        payload["from_ward_code"] = cfg["from_ward_code"]

    # Recover a previously created shipment after a lost response/DB rollback.
    try:
        data = ghn_request("POST", "/v2/shipping-order/detail-by-client-code", {"client_order_code": client_code}) or {}
    except ValueError as exc:
        if not any(x in str(exc).lower() for x in ("not found", "không tìm thấy", "không tồn tại")):
            raise
        data = {}
    if not data.get("order_code"):
        data = ghn_request("POST", "/v2/shipping-order/create", payload) or {}
    order_code = data.get("order_code")
    if not order_code:
        raise ValueError("GHN Sandbox không trả về mã vận đơn.")

    data = ghn_request("POST", "/v2/shipping-order/detail", {"order_code": order_code}) or {}
    if data.get("status") not in ("ready_to_pick", "picking", *PICKED_STATES):
        raise ValueError("Vận đơn GHN không ở trạng thái phù hợp; cần kiểm tra trên GHN.")
    return {
        "status": data["status"],
        "order_code": str(order_code),
        "total_fee": Decimal(str(data.get("total_fee") or 0)),
        "expected_delivery_time": data.get("expected_delivery_time"),
        "raw": data,
    }


def apply_ghn_status_update(
    order,
    ghn_status: str,
    raw_payload: dict | None = None,
    failure_reason: str | None = None,
    cancellation_approval: bool = False,
) -> dict:
    """Apply a GHN Sandbox status transition to billing.orders."""
    norm = (ghn_status or "").strip().lower()
    if norm not in GHN_STATUS_LABELS:
        return {"updated": False, "reason": "empty_status"}

    if norm == order.get("ghnStatus"):
        return {"updated": False, "ghn_status": norm}
    if order["status"] in ("COMPLETED", "CANCELLED", "DELIVERY_FAILED"):
        return {"updated": False, "ghn_status": order.get("ghnStatus")}
    old = order.get("ghnStatus")
    if old in ("cancel", "returned", "lost", "damage", "delivered") or (old in PICKED_STATES and norm in ("ready_to_pick", "picking")):
        return {"updated": False, "ghn_status": old}
    oid = order["orderID"]
    record_shipping_event(oid, order.get("shippingSource") or "GHN_SANDBOX", norm, order.get("ghnOrderCode"))
    if norm == "cancel" and order["status"] == "READY_SHIP" and not cancellation_approval:
        notify_order(oid, "SHOP_READY", "Vận đơn đã hủy", "Cần đăng ký lại vận chuyển.", reception=True)
        notify_order(oid, "SHOP_READY", "Đang sắp xếp lại vận chuyển", "Đơn hàng vẫn được tiếp tục xử lý.")
    if norm in PICKED_STATES and old not in PICKED_STATES and order["status"] == "READY_SHIP":
        notify_order(oid, "SHOP_READY", "GHN đã lấy hàng", "Kiểm tra và xác nhận bàn giao.", reception=True)
    raw_json = json.dumps(raw_payload, ensure_ascii=False) if raw_payload else None

    # Carrier status is evidence, not a cash receipt or physical handover.
    if norm in ("returned", "cancel", "damage", "lost") and order["status"] == "SHIPPING":
        reason = GHN_STATUS_LABELS[norm]
        db.session.execute(db.text("""UPDATE billing.orders SET status='DELIVERY_FAILED',
            "deliveryFailure"=:reason, "refundStatus"=CASE WHEN "paidAt" IS NOT NULL THEN 'NEED_REFUND' ELSE 'NONE' END
            WHERE "orderID"=:oid"""), dict(oid=oid, reason=reason))
        notify_order(oid, 'SHOP_DELIVERY_FAILED', 'Có hàng hoàn cần kiểm tra' if norm=='returned' else 'Vận đơn cần xử lý', reason, reception=True)
        if order['paymentMethod']=='SEPAY' and order['paidAt'] is not None:
            notify_order(oid,'SHOP_DELIVERY_FAILED','Cần cung cấp thông tin nhận hoàn tiền','Đơn giao không thành công. Vui lòng cung cấp tài khoản nhận hoàn tiền trong chi tiết đơn.')
    if norm == 'returning' and order['status']=='SHIPPING':
        notify_order(oid,'SHOP_DELIVERY_FAILED','Đơn hàng đang hoàn về','Kiện hàng đang được hoàn về phòng khám.')
    if norm == 'delivery_fail' and order['status'] == 'SHIPPING':
        notify_order(oid,'SHOP_DELIVERY_FAILED','Giao hàng chưa thành công','Vui lòng theo dõi hành trình giao hàng.')
        notify_order(oid, 'SHOP_DELIVERY_FAILED', 'Giao hàng chưa thành công', 'Kiểm tra hành trình để xử lý giao lại hoặc hoàn hàng.', reception=True)
    if norm == 'delivered' and order['status'] == 'SHIPPING':
        notify_order(oid, 'SHOP_DELIVERED', 'Đã giao hàng thành công', 'Vui lòng kiểm tra và đối soát thanh toán.', reception=True)
    # delivery_fail and return-in-progress remain SHIPPING; no automatic restock.
    db.session.execute(
        db.text(
            'UPDATE billing.orders '
            'SET "ghnStatus" = :gs, '
            '"ghnRawPayload" = COALESCE(CAST(:raw AS jsonb), "ghnRawPayload"), '
            '"updatedAt" = now() '
            'WHERE "orderID" = :oid'
        ),
        {"oid": oid, "gs": norm, "raw": raw_json},
    )
    return {"updated": True, "order_status": "DELIVERY_FAILED" if norm in ("returned", "cancel", "damage", "lost") and order["status"] == "SHIPPING" else order["status"], "ghn_status": norm}


def sync_ghn_order_status(order) -> dict:
    """Fetch latest order status from GHN Sandbox and apply it."""
    if order.get("shippingSource") == "GHN_DEMO":
        raise ValueError("Vận đơn kiểm thử không đồng bộ với GHN.")
    code = order.get("ghnOrderCode")
    if not code:
        raise ValueError("Đơn hàng chưa có mã vận đơn GHN.")

    data = ghn_request("POST", "/v2/shipping-order/detail", {"order_code": code}) or {}
    ghn_status = data.get("status")
    if not ghn_status:
        raise ValueError("GHN chưa trả về trạng thái vận đơn.")
    return apply_ghn_status_update(order, ghn_status, raw_payload=data)


def cancel_shipping_order(order):
    """Confirm carrier cancellation before releasing reserved inventory."""
    code = order.get("ghnOrderCode")
    if not code:
        return
    if order.get("handedAt") or order["status"] != "READY_SHIP":
        raise ValueError("Đơn đã bàn giao hoặc không còn ở trạng thái chờ giao hàng.")
    if order.get("shippingSource") == "GHN_DEMO":
        if not demo_enabled():
            raise ValueError("Chế độ kiểm thử đang tắt.")
        if order.get("ghnStatus") == "cancel":
            return
        if order.get("ghnStatus") not in ("ready_to_pick", "picking"):
            raise ValueError("Vận đơn đã qua giai đoạn cho phép hủy.")
        mode = (order.get("ghnRawPayload") or {}).get("cancel_test", "success")
        if mode == "failure":
            raise ValueError("Đơn vị vận chuyển từ chối hủy vận đơn (kiểm thử). Đơn và hàng giữ vẫn nguyên.")
        if mode == "timeout":
            raise ValueError("Chưa nhận được phản hồi hủy vận đơn (kiểm thử). Đơn và hàng giữ vẫn nguyên; hãy thử lại.")
        apply_ghn_status_update(order, "cancel", {"simulation": True, "OrderCode": code, "Status": "cancel"}, cancellation_approval=True)
        return
    if order.get("shippingSource") != "GHN_SANDBOX":
        raise ValueError("Không xác định được nguồn vận đơn để hủy an toàn.")
    def detail():
        return ghn_request("POST", "/v2/shipping-order/detail", {"order_code": code}) or {}
    data = detail()
    if data.get("status") != "cancel":
        if data.get("status") not in ("ready_to_pick", "picking"):
            raise ValueError("GHN không còn ở trạng thái cho phép hủy trước bàn giao.")
        try:
            ghn_request("POST", "/v2/switch-status/cancel", {"order_codes": [code]})
        except ValueError:
            # A lost response may still mean GHN accepted the cancellation.
            current_app.logger.warning("GHN cancel response uncertain for order %s", order["orderID"])
        data = detail()
    if data.get("status") != "cancel":
        raise ValueError("GHN chưa xác nhận hủy vận đơn. Đơn và hàng giữ vẫn nguyên; vui lòng thử lại.")
    apply_ghn_status_update(order, "cancel", data, cancellation_approval=True)


def _verify_ghn_webhook_token() -> bool:
    expected = ghn_config()["webhook_token"]
    if not expected:
        return False
    submitted = (
        request.args.get("token")
        or request.headers.get("X-GHN-Token")
        or request.headers.get("Token")
        or ""
    ).strip()
    return bool(submitted) and hmac.compare_digest(submitted, expected)


@ghn_webhook_bp.post("/webhooks/ghn")
def ghn_webhook():
    """Receive delivery status updates from GHN Sandbox webhook."""
    if not _verify_ghn_webhook_token():
        return jsonify(code=401, message="Unauthorized"), 401

    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify(code=400, message="Invalid JSON"), 400

    order_code = (
        payload.get("OrderCode") or payload.get("order_code") or ""
    ).strip()
    ghn_status = (payload.get("Status") or payload.get("status") or "").strip()
    reason = (payload.get("Reason") or payload.get("reason") or "").strip() or None

    if not order_code or not ghn_status:
        return jsonify(code=200, message="Ignored"), 200

    try:
        lock_management()
        order = (
            db.session.execute(
                db.text(
                    'SELECT * FROM billing.orders '
                    'WHERE "ghnOrderCode" = :code '
                    "FOR UPDATE"
                ),
                {"code": order_code},
            )
            .mappings()
            .first()
        )
        if not order or order.get("shippingSource") == "GHN_DEMO":
            db.session.rollback()
            return jsonify(code=200, message="Order not found"), 200

        result = sync_ghn_order_status(order)
        db.session.commit()
        return jsonify(code=200, message="OK", result=result), 200
    except ValueError:
        db.session.rollback()
        return jsonify(code=503, message="GHN verification unavailable"), 503
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("GHN webhook failed")
        return jsonify(code=500, message="Internal error"), 500
