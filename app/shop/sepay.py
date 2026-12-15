"""SePay VietQR payment generation, webhook verification, and transaction sync."""

from __future__ import annotations

import hmac
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request
from decimal import Decimal, InvalidOperation

from flask import Blueprint, current_app, jsonify, request
from sqlalchemy.exc import SQLAlchemyError

from app.extensions import db
from app.manager.staff_service import lock_management
from app.shop.workflow import notify_order

sepay_webhook_bp = Blueprint("sepay_webhook", __name__)

_REF_PATTERN = re.compile(r"(?<![A-Z0-9])(VM\d+)(?![A-Z0-9])")


def sepay_config() -> dict:
    """Read SePay settings from environment variables."""
    return {
        "bank_code": os.getenv("SEPAY_BANK_CODE", "").strip(),
        "bank_account": os.getenv("SEPAY_BANK_ACCOUNT", "").strip(),
        "account_name": os.getenv("SEPAY_ACCOUNT_NAME", "").strip(),
        "webhook_api_key": os.getenv("SEPAY_WEBHOOK_API_KEY", "").strip(),
        "api_token": os.getenv("SEPAY_API_TOKEN", "").strip(),
    }


def is_sepay_configured() -> bool:
    cfg = sepay_config()
    return bool(cfg["bank_code"] and cfg["bank_account"])


def build_qr_url(bank_code: str, account_number: str, amount: Decimal, payment_ref: str) -> str:
    """Build dynamic VietQR image URL hosted by SePay."""
    amount_int = int(Decimal(amount).quantize(Decimal("1")))
    query = urllib.parse.urlencode(
        {
            "acc": account_number,
            "bank": bank_code,
            "amount": amount_int,
            "des": payment_ref,
            "template": "compact",
        }
    )
    return f"https://qr.sepay.vn/img?{query}"


def _serialize_payment(row) -> dict | None:
    if not row:
        return None
    cfg = sepay_config()
    return {
        "paymentID": row["paymentID"],
        "orderID": row["orderID"],
        "provider": row["provider"],
        "paymentRef": row["paymentRef"],
        "expectedAmount": float(row["expectedAmount"]),
        "paidAmount": float(row["paidAmount"]) if row["paidAmount"] is not None else None,
        "status": row["status"],
        "bankCode": row["bankCode"],
        "accountNumber": row["accountNumber"],
        "accountName": cfg["account_name"],
        "qrUrl": row["qrUrl"],
        "referenceCode": row["referenceCode"],
        "gateway": row["gateway"],
        "paidAt": row["paidAt"].isoformat() if row["paidAt"] else None,
    }


def latest_payment_for_order(order_id: int) -> dict | None:
    row = (
        db.session.execute(
            db.text(
                'SELECT * FROM billing."paymentTransactions" '
                'WHERE "orderID" = :oid ORDER BY "paymentID" DESC LIMIT 1'
            ),
            {"oid": order_id},
        )
        .mappings()
        .first()
    )
    return _serialize_payment(row)


def get_or_create_sepay_payment(order, total: Decimal, staff_id: int | None = None) -> dict:
    """Create or reuse a PENDING SePay QR transaction for pickup or online delivery."""
    is_pickup = order["status"] == "READY_PICKUP" and order["deliveryMethod"] == "PICKUP"
    is_online_delivery = (
        order["status"] == "PENDING"
        and order["deliveryMethod"] == "DELIVERY"
        and order.get("paymentMethod") == "SEPAY"
    )
    if not (is_pickup or is_online_delivery):
        raise ValueError("Trạng thái đơn hàng không hỗ trợ tạo mã QR thanh toán.")
    if order["paidAt"] is not None:
        raise ValueError("Đơn hàng đã được ghi nhận thanh toán.")

    cfg = sepay_config()
    if not cfg["bank_code"] or not cfg["bank_account"]:
        raise ValueError(
            "Chưa cấu hình tài khoản ngân hàng SePay trong file .env "
            "(SEPAY_BANK_CODE, SEPAY_BANK_ACCOUNT)."
        )

    expected = Decimal(total).quantize(Decimal("0.01"))
    if expected <= 0:
        raise ValueError("Số tiền thanh toán phải lớn hơn 0.")

    payment_ref = f"VM{order['orderID']}"
    qr_url = build_qr_url(cfg["bank_code"], cfg["bank_account"], expected, payment_ref)

    existing = (
        db.session.execute(
            db.text(
                'SELECT * FROM billing."paymentTransactions" '
                'WHERE "orderID" = :oid AND "paymentRef" = :ref FOR UPDATE'
            ),
            {"oid": order["orderID"], "ref": payment_ref},
        )
        .mappings()
        .first()
    )

    if existing:
        if existing["status"] == "PAID":
            return _serialize_payment(existing)
        updated = (
            db.session.execute(
                db.text(
                    'UPDATE billing."paymentTransactions" '
                    'SET "expectedAmount" = :amt, "bankCode" = :bank, '
                    '"accountNumber" = :acc, "qrUrl" = :qr, status = \'PENDING\', '
                    '"updatedAt" = now() '
                    'WHERE "paymentID" = :pid RETURNING *'
                ),
                {
                    "pid": existing["paymentID"],
                    "amt": expected,
                    "bank": cfg["bank_code"],
                    "acc": cfg["bank_account"],
                    "qr": qr_url,
                },
            )
            .mappings()
            .one()
        )
        return _serialize_payment(updated)

    created = (
        db.session.execute(
            db.text(
                'INSERT INTO billing."paymentTransactions" '
                '("orderID", provider, "paymentRef", "expectedAmount", status, '
                '"bankCode", "accountNumber", "qrUrl", "createdByStaffID") '
                "VALUES (:oid, 'SEPAY', :ref, :amt, 'PENDING', :bank, :acc, :qr, :staff) "
                "RETURNING *"
            ),
            {
                "oid": order["orderID"],
                "ref": payment_ref,
                "amt": expected,
                "bank": cfg["bank_code"],
                "acc": cfg["bank_account"],
                "qr": qr_url,
                "staff": staff_id,
            },
        )
        .mappings()
        .one()
    )
    return _serialize_payment(created)


def verify_sepay_webhook_auth(headers) -> bool:
    """Verify SePay webhook Authorization header using constant-time comparison."""
    expected_key = sepay_config()["webhook_api_key"]
    if not expected_key:
        return False

    auth_header = (headers.get("Authorization") or "").strip()
    if not auth_header:
        return False

    parts = auth_header.split(None, 1)
    if len(parts) != 2:
        return False

    scheme, token = parts[0].lower(), parts[1].strip()
    if scheme not in ("apikey", "bearer"):
        return False

    return hmac.compare_digest(token, expected_key)


def extract_payment_refs(code: str | None, content: str | None) -> list[str]:
    """Extract candidate VetMate payment references (e.g. VM123) from bank memo."""
    found: list[str] = []
    for raw in (code, content):
        if not raw:
            continue
        for match in _REF_PATTERN.findall(str(raw).upper()):
            if match not in found:
                found.append(match)
    return found


def _parse_amount(value) -> Decimal | None:
    if value is None:
        return None
    try:
        return Decimal(str(value)).quantize(Decimal("0.01"))
    except (InvalidOperation, ValueError):
        return None


def _normalize_transaction(raw: dict) -> dict | None:
    """Normalize both SePay Webhook JSON and SePay UserAPI transaction JSON."""
    if not isinstance(raw, dict):
        return None

    tx_id_raw = raw.get("id")
    try:
        tx_id = int(tx_id_raw)
    except (TypeError, ValueError):
        return None

    # Webhook uses transferType + transferAmount; UserAPI uses amount_in.
    if "transferType" in raw:
        if str(raw.get("transferType") or "").lower() != "in":
            return None
        amount = _parse_amount(raw.get("transferAmount"))
    else:
        amount = _parse_amount(raw.get("amount_in"))

    if amount is None or not amount.is_finite() or amount <= 0:
        return None

    return {
        "id": tx_id,
        "amount": amount,
        "code": raw.get("code"),
        "content": raw.get("content") if "content" in raw else raw.get("transaction_content"),
        "referenceCode": (
            raw.get("referenceCode")
            if "referenceCode" in raw
            else raw.get("reference_number")
        ),
        "gateway": (
            raw.get("gateway")
            if "gateway" in raw
            else raw.get("bank_brand_name")
        ),
        "transactionDate": (
            raw.get("transactionDate")
            if "transactionDate" in raw
            else raw.get("transaction_date")
        ),
        "raw": raw,
    }


def payment_review_required(order_id):
    return bool(db.session.execute(db.text('SELECT EXISTS (SELECT 1 FROM billing."sepayPaymentExceptions" WHERE "orderID"=:id)'), {'id': order_id}).scalar())


def expire_unpaid_sepay_orders(order_id: int | None = None) -> int:
    """Auto-cancel unpaid SEPAY delivery orders past their 15-minute window and release stock."""
    lock_management()
    where_extra = ' AND "orderID" = :oid' if order_id is not None else ""
    params = {"oid": order_id} if order_id is not None else {}
    expired_rows = db.session.execute(
        db.text(
            'SELECT "orderID" FROM billing.orders '
            'WHERE "deliveryMethod" = \'DELIVERY\' AND "paymentMethod" = \'SEPAY\' AND "paidAt" IS NULL '
            'AND status = \'PENDING\' AND "paymentExpiresAt" IS NOT NULL '
            'AND "paymentExpiresAt" <= now() AND NOT EXISTS (SELECT 1 FROM billing."sepayPaymentExceptions" e WHERE e."orderID"=orders."orderID")' + where_extra + " FOR UPDATE SKIP LOCKED"
        ),
        params,
    ).scalars().all()

    count = 0
    for oid in expired_rows:
        db.session.execute(
            db.text(
                'UPDATE billing.orders SET status = \'CANCELLED\', '
                '"cancelReason" = \'Quá hạn thanh toán QR (15 phút)\', '
                '"updatedAt" = now() WHERE "orderID" = :oid'
            ),
            {"oid": oid},
        )
        db.session.execute(
            db.text(
                'UPDATE billing."orderStockReservations" SET status = \'RELEASED\' '
                'WHERE "orderID" = :oid AND status = \'RESERVED\''
            ),
            {"oid": oid},
        )
        db.session.execute(
            db.text(
                'UPDATE billing."paymentTransactions" SET status = \'EXPIRED\', "updatedAt" = now() '
                'WHERE "orderID" = :oid AND status = \'PENDING\''
            ),
            {"oid": oid},
        )
        notify_order(
            oid,
            "SHOP_CANCELLED",
            "Đơn hàng tự hủy do quá hạn thanh toán",
            "Đơn đã tự động hủy vì chưa nhận được chuyển khoản trong 15 phút.",
        )
        count += 1
    return count


def process_sepay_transaction(raw_payload: dict, expected_ref: str | None = None) -> dict:
    """Match an incoming SePay bank transaction to a pending order payment."""
    lock_management()
    tx_data = _normalize_transaction(raw_payload)
    if not tx_data:
        return {"matched": False, "reason": "ignored_transaction"}

    already = db.session.execute(
        db.text(
            'SELECT "paymentID", "orderID" FROM billing."paymentTransactions" '
            'WHERE "sepayTxId" = :tid'
        ),
        {"tid": tx_data["id"]},
    ).first()
    if already:
        return {"matched": True, "already_processed": True, "order_id": already[1]}

    if db.session.execute(db.text('SELECT 1 FROM billing."sepayPaymentExceptions" WHERE "sepayTxId"=:tid'), {'tid':tx_data['id']}).scalar():
        return {"matched": False, "reason": "already_flagged", "review_required": True}
    from sqlalchemy import inspect
    conn = db.session.connection()
    insp = inspect(conn)
    has_recon = insp.has_table('invoiceReconciliations', schema='billing')

    def _record_recon(iid, ref, expected_amt, received_amt, reason):
        if not has_recon:
            return
        db.session.execute(
            db.text(
                '''INSERT INTO billing."invoiceReconciliations"
                   ("sepayTxId", "invoiceID", "paymentRef", "expectedAmount", "receivedAmount", "differenceAmount", reason, status, "rawPayload")
                   VALUES (:tid, :iid, :ref, :exp, :rec, :diff, :reason, 'PENDING', CAST(:raw AS jsonb))
                   ON CONFLICT ("sepayTxId") DO NOTHING'''
            ),
            {
                'tid': tx_data['id'],
                'iid': iid,
                'ref': ref,
                'exp': Decimal(str(expected_amt or 0)),
                'rec': Decimal(str(received_amt)),
                'diff': Decimal(str(received_amt)) - Decimal(str(expected_amt or 0)),
                'reason': reason,
                'raw': json.dumps(raw_payload, ensure_ascii=False),
            },
        )

    if insp.has_table('posTransfers',schema='billing'):
        pos_refs=re.findall(r'(?<![A-Z0-9])VP[0-9]+(?![A-Z0-9])',str(tx_data['code'] or '')+' '+str(tx_data['content'] or '').upper())
        if db.session.execute(db.text('SELECT 1 FROM billing."posTransferEvents" WHERE "sepayTxId"=:id'),{'id':tx_data['id']}).scalar():
            return {'matched':True,'already_processed':True}
        if has_recon and db.session.execute(db.text('SELECT 1 FROM billing."invoiceReconciliations" WHERE "sepayTxId"=:id'),{'id':tx_data['id']}).scalar():
            return {'matched':False,'already_flagged':True,'review_required':True}
        if pos_refs and not expected_ref:
            if insp.has_table('cancelledInvoiceRefs',schema='billing'):
                old=db.session.execute(db.text('SELECT * FROM billing."cancelledInvoiceRefs" WHERE "paymentRef"=ANY(:refs)'),{'refs':pos_refs}).mappings().first()
                if old:
                    inv_row=db.session.execute(db.text('SELECT status, total FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE'),{'i':old['invoiceID']}).mappings().first()
                    db.session.execute(db.text('INSERT INTO billing."posTransferEvents" ("sepayTxId","invoiceID",amount,"rawPayload") VALUES (:id,:i,:a,CAST(:raw AS jsonb))'),dict(id=tx_data['id'],i=old['invoiceID'],a=tx_data['amount'],raw=json.dumps(raw_payload,ensure_ascii=False)))
                    db.session.execute(db.text("UPDATE billing.\"posTransfers\" SET status='REVIEW' WHERE \"invoiceID\"=:i AND status='PENDING'"),dict(i=old['invoiceID']))
                    r_reason = 'VOIDED_DRAFT' if inv_row and inv_row['status']=='VOIDED' else ('PAID_CASH_THEN_BANK' if inv_row and inv_row['status']=='ISSUED' else 'CANCELLED_QR')
                    _record_recon(old['invoiceID'], old['paymentRef'], inv_row['total'] if inv_row else 0, tx_data['amount'], r_reason)
                    return {'matched':False,'review_required':True,'invoice_id':old['invoiceID']}
            pos=db.session.execute(db.text('SELECT * FROM billing."posTransfers" WHERE "paymentRef"=ANY(:refs) FOR UPDATE'),{'refs':pos_refs}).mappings().all()
            if len(pos)==1:
                row=pos[0]; iid=row['invoiceID']; amt=tx_data['amount']
                inv_row=db.session.execute(db.text('SELECT status, total FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE'),{'i':iid}).mappings().first()
                db.session.execute(db.text('INSERT INTO billing."posTransferEvents" ("sepayTxId","invoiceID",amount,"rawPayload") VALUES (:id,:i,:a,CAST(:raw AS jsonb))'),dict(id=tx_data['id'],i=iid,a=amt,raw=json.dumps(raw_payload,ensure_ascii=False)))
                if inv_row and inv_row['status']=='VOIDED':
                    _record_recon(iid, row['paymentRef'], row['expectedAmount'], amt, 'VOIDED_DRAFT')
                    return {'matched':False,'review_required':True,'invoice_id':iid}
                if inv_row and inv_row['status']=='ISSUED':
                    _record_recon(iid, row['paymentRef'], row['expectedAmount'], amt, 'PAID_CASH_THEN_BANK')
                    return {'matched':False,'review_required':True,'invoice_id':iid}
                if row['status']=='PENDING' and amt==row['expectedAmount']:
                    db.session.execute(db.text("UPDATE billing.\"posTransfers\" SET status='PAID' WHERE \"invoiceID\"=:i"),dict(i=iid))
                    order_due=Decimal(str(db.session.execute(db.text('SELECT coalesce(sum("expectedAmount"-"alreadyPaid"),0) FROM billing."invoiceOrders" WHERE "invoiceID"=:i'),dict(i=iid)).scalar_one() or 0))
                    pay_amt=amt-order_due
                    if pay_amt>0:
                        db.session.execute(db.text("INSERT INTO billing.payments (\"invoiceID\",amount,status,\"paymentMethod\",\"paidAt\") VALUES (:i,:a,'SUCCESS','BANK_TRANSFER',now())"),dict(i=iid,a=pay_amt))
                    return {'matched':True,'invoice_id':iid}
                if row['status']=='PENDING':
                    db.session.execute(db.text("UPDATE billing.\"posTransfers\" SET status='REVIEW' WHERE \"invoiceID\"=:i"),dict(i=iid))
                r_reason = 'DUPLICATE_PAYMENT' if row['status']=='PAID' else ('OVERPAID' if amt>row['expectedAmount'] else ('UNDERPAID' if amt<row['expectedAmount'] else 'CANCELLED_QR'))
                _record_recon(iid, row['paymentRef'], row['expectedAmount'], amt, r_reason)
                return {'matched':False,'review_required':True,'invoice_id':iid}
            if len(pos) != 1 and not extract_payment_refs(tx_data["code"], tx_data["content"]):
                _record_recon(None, ','.join(pos_refs[:3]), 0, tx_data['amount'], 'WRONG_REF')
                return {'matched':False,'review_required':True}
    refs = extract_payment_refs(tx_data["code"], tx_data["content"])
    if expected_ref:
        refs = [r for r in refs if r == expected_ref.upper()]
    if not refs:
        return {"matched": False, "reason": "no_matching_ref"}

    tx_row = (
        db.session.execute(
            db.text(
                'SELECT * FROM billing."paymentTransactions" '
                'WHERE "paymentRef" = ANY(:refs) '
                'ORDER BY "paymentID" DESC LIMIT 1 FOR UPDATE'
            ),
            {"refs": refs},
        )
        .mappings()
        .first()
    )
    if not tx_row:
        return {"matched": False, "reason": "no_pending_payment"}

    expire_unpaid_sepay_orders(order_id=tx_row["orderID"])
    from app.shop.pickup import expire_pickups
    expire_pickups(tx_row["orderID"])

    order = (
        db.session.execute(
            db.text(
                'SELECT * FROM billing.orders WHERE "orderID" = :oid FOR UPDATE'
            ),
            {"oid": tx_row["orderID"]},
        )
        .mappings()
        .first()
    )
    if not order:
        return {"matched": False, "reason": "missing_order"}
    expected_amt = Decimal(str(tx_row["expectedAmount"]))
    reason = None
    if order["paidAt"] is not None:
        reason = "DUPLICATE_PAYMENT"
    elif order["status"] == "CANCELLED" or tx_row["status"] != "PENDING":
        reason = "LATE_PAYMENT"
    elif payment_review_required(order["orderID"]):
        reason = "REVIEW_REQUIRED"
    elif tx_data["amount"] != expected_amt:
        reason = "UNDERPAID" if tx_data["amount"] < expected_amt else "OVERPAID"
    if reason:
        inserted = db.session.execute(db.text("""INSERT INTO billing."sepayPaymentExceptions"
            ("sepayTxId", "orderID", amount, reason, "rawPayload")
            VALUES (:tid,:oid,:amt,:reason,CAST(:raw AS jsonb)) ON CONFLICT ("sepayTxId") DO NOTHING
            RETURNING "sepayTxId"""), dict(tid=tx_data['id'],oid=order['orderID'],amt=tx_data['amount'],reason=reason,raw=json.dumps(tx_data['raw'],ensure_ascii=False))).scalar()
        if inserted is not None:
            notify_order(order['orderID'], 'SHOP_PAID', 'Giao dịch cần đối soát', f'Đã nhận {tx_data["amount"]} đ. Vui lòng kiểm tra giao dịch trong chi tiết đơn.', reception=True)
            notify_order(order['orderID'], 'SHOP_PAID', 'Thanh toán cần kiểm tra', 'Phòng khám đang kiểm tra giao dịch của bạn. Vui lòng không chuyển thêm tiền.')
        return {"matched": False, "reason": reason, "review_required": True}

    db.session.execute(
        db.text(
            'UPDATE billing."paymentTransactions" '
            'SET status = \'PAID\', "paidAmount" = :amt, "sepayTxId" = :sid, '
            '"referenceCode" = :ref_code, "transferContent" = :content, '
            'gateway = :gateway, "transactionDate" = :tx_date, '
            '"rawPayload" = CAST(:raw AS jsonb), "paidAt" = now(), "updatedAt" = now() '
            'WHERE "paymentID" = :pid'
        ),
        {
            "pid": tx_row["paymentID"],
            "amt": tx_data["amount"],
            "sid": tx_data["id"],
            "ref_code": (tx_data["referenceCode"] or "")[:100] or None,
            "content": tx_data["content"],
            "gateway": (tx_data["gateway"] or "")[:100] or None,
            "tx_date": str(tx_data["transactionDate"] or "")[:100] or None,
            "raw": json.dumps(tx_data["raw"], ensure_ascii=False),
        },
    )

    db.session.execute(
        db.text(
            'UPDATE billing.orders '
            'SET "paidAt" = now(), "paidAmount" = :amt, "paidVia" = \'TRANSFER\', '
            '"updatedAt" = now() '
            'WHERE "orderID" = :oid'
        ),
        {"oid": order["orderID"], "amt": expected_amt},
    )

    formatted_amt = f"{int(expected_amt):,} đ".replace(",", ".")
    notify_order(
        order["orderID"],
        "SHOP_PAID",
        "Đã nhận thanh toán chuyển khoản",
        f"Đã xác nhận thanh toán {formatted_amt} qua QR SePay.",
        reception=True,
    )
    notify_order(
        order["orderID"],
        "SHOP_PAID",
        "Đã nhận thanh toán",
        f"Phòng khám đã nhận chuyển khoản {formatted_amt} cho đơn hàng của bạn.",
    )
    return {"matched": True, "already_processed": False, "order_id": order["orderID"]}


def sync_sepay_transactions_for_order(order_id: int) -> dict:
    """Poll SePay UserAPI directly as a manual fallback when webhook tunnel is offline."""
    token = sepay_config()["api_token"]
    if not token:
        raise ValueError(
            "Chưa cấu hình SEPAY_API_TOKEN trong .env để kiểm tra giao dịch thủ công."
        )

    req = urllib.request.Request(
        "https://my.sepay.vn/userapi/transactions/list?limit=20",
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        },
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            body = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raise ValueError(f"SePay API trả về lỗi HTTP {exc.code}.") from exc
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise ValueError("Không thể kết nối tới SePay API lúc này.") from exc

    transactions = body.get("transactions") or []
    expected_ref = f"VM{order_id}"
    for tx in transactions:
        result = process_sepay_transaction(tx, expected_ref=expected_ref)
        if result.get("matched") and result.get("order_id") == order_id:
            return result
    return {"matched": False, "reason": "not_found_yet"}


@sepay_webhook_bp.post("/webhooks/sepay")
def sepay_webhook():
    """Receive incoming bank transfer notifications from SePay."""
    if not verify_sepay_webhook_auth(request.headers):
        return jsonify(success=False, message="Unauthorized"), 401

    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify(success=False, message="Invalid JSON payload"), 400

    try:
        lock_management()
        if str(payload.get("transferType", "")).lower() == "out":
            from app.shop.refunds import observe_outgoing
            from app.shop.return_processing import observe_return_outgoing
            bank_acc = sepay_config()["bank_account"]
            result = observe_outgoing(payload, bank_acc)
            if not result.get("matched"):
                result = observe_return_outgoing(payload, bank_acc)
            if not result.get("matched"):
                from app.shop.invoice_refunds import observe_invoice_outgoing
                result = observe_invoice_outgoing(payload, bank_acc)
        else:
            result = process_sepay_transaction(payload)
        db.session.commit()
        return jsonify(success=True, result=result), 200
    except SQLAlchemyError:
        db.session.rollback()
        current_app.logger.exception("SePay webhook processing failed")
        return jsonify(success=False, message="Internal database error"), 500
