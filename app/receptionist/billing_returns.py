"""BILL06B & BILL06D: POS/CLINIC product returns, batch-exact restocking, and refunds."""
from app.auth.decorators import permission_required, permission_if_authenticated
from datetime import datetime, timedelta, timezone
from decimal import Decimal
import re
from uuid import uuid4
from urllib.parse import urlencode

from flask import jsonify, abort, flash, redirect, render_template, request, send_file, session, url_for
from flask_login import current_user
from sqlalchemy import inspect, text

from app.auth.decorators import role_required
from app.extensions import db
from app.inventory.stock import today as stock_today
from app.manager.staff_service import lock_management
from app.receptionist import receptionist_bp
from app.receptionist.csrf import get_customer_csrf_token, validate_customer_csrf
from app.receptionist.overview import require_reception
from app.shop.refunds import BANKS

POS_RETURN_WINDOW_DAYS = 7

RETURN_STATUS_LABELS = {
    'REQUESTED': 'Chờ tiếp nhận',
    'RECEIVED': 'Đã tiếp nhận',
    'COMPLETED': 'Đã hoàn tất trả hàng',
    'REJECTED': 'Đã từ chối',
}

REFUND_STATUS_LABELS = {
    'NONE': 'Chưa hoàn tiền',
    'NEED_REFUND': 'Chờ hoàn tiền',
    'REFUNDED': 'Đã hoàn tiền',
}

CONDITION_LABELS = {
    'ELIGIBLE': 'Đủ điều kiện bán lại (nhập lại đúng lô)',
    'DAMAGED': 'Hư hỏng / không đủ điều kiện bán lại',
    'EXPIRED': 'Hết hạn sử dụng (không nhập kho)',
    'UNSELLABLE': 'Không thể bán lại (không nhập kho)',
    'SHOP_SYNC': 'Đồng bộ từ trả hàng Shop',
}


def bill06_schema_ready() -> bool:
    conn = db.session.connection()
    insp = inspect(conn)
    required = (
        'invoiceAdjustments',
        'invoiceAdjustmentItems',
        'invoiceRefunds',
        'invoiceReconciliations',
        'invoiceAdjustmentEvents',
    )
    return all(insp.has_table(t, schema='billing') for t in required)


def _rows(sql, **params):
    return db.session.execute(text(sql), params).mappings().all()


def staff_id() -> int:
    row = _rows(
        'SELECT "staffID" FROM clinic."clinicStaff" WHERE "userID"=:u AND status=\'ACTIVE\'',
        u=current_user.userID,
    )
    if not row:
        abort(403)
    return int(row[0]['staffID'])


def _log_event(adjustment_id: int, event_type: str, message: str, actor_staff_id: int | None = None):
    db.session.execute(
        text(
            'INSERT INTO billing."invoiceAdjustmentEvents" '
            '("adjustmentID", "eventType", message, "actorStaffID") '
            'VALUES (:aid, :etype, :msg, :sid)'
        ),
        {'aid': adjustment_id, 'etype': event_type, 'msg': message, 'sid': actor_staff_id},
    )


def invoice_adjustment_summary(invoice_id: int) -> dict:
    inv = _rows('SELECT * FROM billing.invoices WHERE "invoiceID"=:i', i=invoice_id)
    if not inv:
        return {}
    inv = inv[0]
    original = Decimal(inv['total'] or 0)
    paid_row = _rows(
        'SELECT coalesce(sum(amount), 0) AS s FROM billing.payments WHERE "invoiceID"=:i AND status=\'SUCCESS\'',
        i=invoice_id,
    )[0]['s']
    clinic_paid = Decimal(paid_row or 0)
    linked_row = _rows(
        'SELECT coalesce(sum(l."alreadyPaid"),0) AS prior, coalesce(sum(CASE WHEN o."paidAt" IS NOT NULL THEN o."paidAmount" ELSE 0 END),0) AS paid FROM billing."invoiceOrders" l JOIN billing.orders o USING ("orderID") WHERE l."invoiceID"=:i',
        i=invoice_id,
    )[0]
    online_prior_paid = Decimal(linked_row['prior'] or 0)
    online_paid = Decimal(linked_row['paid'] or 0)
    gross_total = original + online_prior_paid if inv['invoiceType'] == 'CLINIC' else original
    paid_total = clinic_paid + online_paid
    # Clinic payments already exclude Shop receipts. Only PRODUCT lines are returnable.
    product_total = Decimal(_rows(
        "SELECT coalesce(sum(amount),0) AS s FROM billing.\"invoiceItems\" WHERE \"invoiceID\"=:i AND \"sourceType\"='PRODUCT'", i=invoice_id,
    )[0]['s'])
    pos_paid_cap = min(clinic_paid, product_total) if inv['invoiceType'] in ('POS', 'CLINIC') else Decimal(0)

    empty_summary = {
        'original_total': original,
        'gross_total': gross_total,
        'paid_total': paid_total,
        'pos_paid_cap': pos_paid_cap,
        'requested_refund_total': Decimal(0),
        'pos_adjustment_total': Decimal(0),
        'shop_adjustment_total': Decimal(0),
        'adjustment_total': Decimal(0),
        'pending_refund_total': Decimal(0),
        'pending_return_refund_total': Decimal(0),
        'pending_recon_refund_total': Decimal(0),
        'refunded_total': Decimal(0),
        'refunded_return_total': Decimal(0),
        'refunded_recon_total': Decimal(0),
        'net_total': gross_total,
        'refundable_remaining': pos_paid_cap,
        'adjustments': [],
    }
    if not bill06_schema_ready():
        return empty_summary

    adjs = _rows(
        '''SELECT a.*, r."refundID", r.method AS refund_method, r.status AS refund_row_status,
                  r.bank, r.account, r.holder, r.ref AS refund_ref, r."bankReference",
                  r."refundedAt"
           FROM billing."invoiceAdjustments" a
           LEFT JOIN billing."invoiceRefunds" r ON r."adjustmentID" = a."adjustmentID"
           WHERE a."invoiceID" = :i
           ORDER BY a."adjustmentID" DESC''',
        i=invoice_id,
    )
    requested_ref = sum((Decimal(a['refundAmount']) for a in adjs if a['returnStatus'] == 'REQUESTED'), Decimal(0))
    pos_adj = sum((Decimal(a['adjustmentAmount']) for a in adjs if a['returnStatus'] == 'COMPLETED' and a['sourceKind'] == 'POS_RETURN'), Decimal(0))
    shop_adj = sum((Decimal(a['adjustmentAmount']) for a in adjs if a['returnStatus'] == 'COMPLETED' and a['sourceKind'] == 'SHOP_RETURN'), Decimal(0))
    adj_total = pos_adj + shop_adj

    pending_return_ref = sum((Decimal(a['refundAmount']) for a in adjs if a['refundStatus'] == 'NEED_REFUND' and a['sourceKind'] != 'SEPAY_OVERPAY'), Decimal(0))
    pending_recon_ref = sum((Decimal(a['refundAmount']) for a in adjs if a['refundStatus'] == 'NEED_REFUND' and a['sourceKind'] == 'SEPAY_OVERPAY'), Decimal(0))
    pending_pos_ref = sum((Decimal(a['refundAmount']) for a in adjs if a['refundStatus'] == 'NEED_REFUND' and a['sourceKind'] == 'POS_RETURN'), Decimal(0))

    refunded_return = sum((Decimal(a['refundAmount']) for a in adjs if a['refundStatus'] == 'REFUNDED' and a['sourceKind'] != 'SEPAY_OVERPAY'), Decimal(0))
    refunded_recon = sum((Decimal(a['refundAmount']) for a in adjs if a['refundStatus'] == 'REFUNDED' and a['sourceKind'] == 'SEPAY_OVERPAY'), Decimal(0))
    refunded_pos = sum((Decimal(a['refundAmount']) for a in adjs if a['refundStatus'] == 'REFUNDED' and a['sourceKind'] == 'POS_RETURN'), Decimal(0))

    return {
        'original_total': original,
        'gross_total': gross_total,
        'paid_total': paid_total,
        'pos_paid_cap': pos_paid_cap,
        'requested_refund_total': requested_ref,
        'pos_adjustment_total': pos_adj,
        'shop_adjustment_total': shop_adj,
        'adjustment_total': adj_total,
        'pending_refund_total': pending_return_ref + pending_recon_ref,
        'pending_return_refund_total': pending_return_ref,
        'pending_recon_refund_total': pending_recon_ref,
        'refunded_total': refunded_return + refunded_recon,
        'refunded_return_total': refunded_return,
        'refunded_recon_total': refunded_recon,
        'net_total': max(Decimal(0), gross_total - adj_total),
        'refundable_remaining': max(Decimal(0), pos_paid_cap - pending_pos_ref - refunded_pos),
        'adjustments': adjs,
    }


def within_pos_return_window(invoice) -> tuple[bool, datetime]:
    issued_at = invoice.get('issuedAt') or invoice['createdAt']
    deadline = issued_at + timedelta(days=POS_RETURN_WINDOW_DAYS)
    return datetime.now(timezone.utc) <= deadline, deadline


def eligible_return_lines(invoice_id: int) -> list[dict]:
    """Return product items + original batch allocations with remaining returnable qty."""
    rows = _rows(
        '''SELECT ii."invoiceItemID", ii."sourceID" AS "productID", ii.name AS "itemName",
                  ii."unitPrice", isa."batchID", isa.quantity AS "purchasedQty",
                  pb."lotNumber", pb."expiryDate", pb.status AS "batchStatus",
                  p."productCode"
           FROM billing."invoiceItems" ii
           JOIN billing."invoiceStockAllocations" isa ON isa."invoiceItemID" = ii."invoiceItemID"
           JOIN inventory."productBatches" pb ON pb."batchID" = isa."batchID"
           JOIN inventory.products p ON p."productID" = ii."sourceID"
           WHERE ii."invoiceID" = :i AND ii."sourceType" = 'PRODUCT'
           ORDER BY ii."invoiceItemID", isa."batchID"''',
        i=invoice_id,
    )
    claimed_map = {}
    if bill06_schema_ready():
        claimed = _rows(
            '''SELECT ai."invoiceItemID", ai."batchID", coalesce(sum(ai.quantity), 0) AS qty
               FROM billing."invoiceAdjustmentItems" ai
               JOIN billing."invoiceAdjustments" a ON a."adjustmentID" = ai."adjustmentID"
               WHERE a."invoiceID" = :i AND a."returnStatus" <> 'REJECTED'
               GROUP BY ai."invoiceItemID", ai."batchID"''',
            i=invoice_id,
        )
        claimed_map = {(r['invoiceItemID'], r['batchID']): Decimal(r['qty']) for r in claimed}

    result = []
    for r in rows:
        purchased = Decimal(r['purchasedQty'])
        returned = claimed_map.get((r['invoiceItemID'], r['batchID']), Decimal(0))
        remaining = max(Decimal(0), purchased - returned)
        item = dict(r)
        item['purchasedQty'] = purchased
        item['returnedQty'] = returned
        item['remainingQty'] = remaining
        result.append(item)
    return result


def default_refund_method(invoice_id: int) -> str:
    pays = _rows(
        'SELECT "paymentMethod" FROM billing.payments WHERE "invoiceID"=:i AND status=\'SUCCESS\' ORDER BY "paymentID" DESC LIMIT 1',
        i=invoice_id,
    )
    if pays and pays[0]['paymentMethod'] == 'BANK_TRANSFER':
        return 'BANK_TRANSFER'
    return 'CASH'


@receptionist_bp.route('/billing/pos/<int:invoice_id>/return', methods=['GET', 'POST'])
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_create(invoice_id):
    require_reception()
    if not bill06_schema_ready():
        abort(503, description='Chưa chạy migration 026_invoices_payments.sql.')

    inv = _rows(
        '''SELECT i.*, coalesce(i."customerName", u."fullName", 'Khách lẻ') AS customer
           FROM billing.invoices i
           LEFT JOIN medical."ownerProfiles" o ON o."ownerID" = i."ownerID"
           LEFT JOIN auth.users u ON u."userID" = o."userID"
           WHERE i."invoiceID" = :i AND i.status = 'ISSUED' AND i."invoiceType" IN ('POS', 'CLINIC')''',
        i=invoice_id,
    )
    if not inv:
        abort(404)
    inv = inv[0]
    within_window, deadline = within_pos_return_window(inv)
    lines = eligible_return_lines(invoice_id)
    summary = invoice_adjustment_summary(invoice_id)
    pref_method = default_refund_method(invoice_id)

    if request.method == 'POST':
        validate_customer_csrf()
        if not within_window:
            flash(f'Hóa đơn đã quá thời hạn trả hàng {POS_RETURN_WINDOW_DAYS} ngày kể từ ngày phát hành.', 'error')
            return redirect(url_for('receptionist.billing_return_create', invoice_id=invoice_id))

        idem_key = (request.form.get('idempotency_key') or '').strip()[:100]
        if not idem_key:
            flash('Thiếu mã chống gửi trùng. Vui lòng thử lại.', 'error')
            return redirect(url_for('receptionist.billing_return_create', invoice_id=invoice_id))

        reason = (request.form.get('reason') or '').strip()
        note = (request.form.get('note') or '').strip()
        method = (request.form.get('method') or pref_method).strip()
        bank = (request.form.get('bank') or '').strip()
        account = (request.form.get('account') or '').strip()
        holder = (request.form.get('holder') or '').strip()

        if len(reason) < 3:
            flash('Vui lòng nhập lý do trả hàng rõ ràng.', 'error')
            return render_template(
                'receptionist/billing/return_create.html',
                invoice=inv, lines=lines, summary=summary, within_window=within_window,
                deadline=deadline, banks=BANKS, pref_method=method,
                csrf=get_customer_csrf_token(), idem_key=idem_key, form=request.form,
            )

        if method not in ('CASH', 'BANK_TRANSFER'):
            flash('Phương thức hoàn tiền không hợp lệ.', 'error')
            return redirect(url_for('receptionist.billing_return_create', invoice_id=invoice_id))

        if method == 'BANK_TRANSFER':
            if bank not in BANKS or not re.fullmatch(r'[0-9]{6,24}', account) or not 2 <= len(holder) <= 100:
                flash('Vui lòng kiểm tra ngân hàng, số tài khoản (6-24 số) và tên chủ tài khoản.', 'error')
                return render_template(
                    'receptionist/billing/return_create.html',
                    invoice=inv, lines=lines, summary=summary, within_window=within_window,
                    deadline=deadline, banks=BANKS, pref_method=method,
                    csrf=get_customer_csrf_token(), idem_key=idem_key, form=request.form,
                )

        lock_management()
        existing_idem = _rows(
            'SELECT "adjustmentID" FROM billing."invoiceAdjustments" WHERE "idempotencyKey"=:k',
            k=idem_key,
        )
        if existing_idem:
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=existing_idem[0]['adjustmentID']))

        _rows('SELECT "invoiceID" FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE', i=invoice_id)
        fresh_lines = eligible_return_lines(invoice_id)
        fresh_summary = invoice_adjustment_summary(invoice_id)

        picked = []
        total_amount = Decimal(0)
        for ln in fresh_lines:
            key = f"{ln['invoiceItemID']}_{ln['batchID']}"
            raw_qty = (request.form.get(f'qty_{key}') or '0').strip()
            try:
                qty = Decimal(raw_qty)
            except Exception:
                qty = Decimal(-1)
            if qty == 0:
                continue
            if not qty.is_finite() or qty < 0 or qty != qty.to_integral_value() or qty > ln['remainingQty']:
                flash(f"Số lượng trả của {ln['itemName']} (lô {ln['lotNumber']}) không hợp lệ.", 'error')
                return render_template(
                    'receptionist/billing/return_create.html',
                    invoice=inv, lines=fresh_lines, summary=fresh_summary, within_window=within_window,
                    deadline=deadline, banks=BANKS, pref_method=method,
                    csrf=get_customer_csrf_token(), idem_key=idem_key, form=request.form,
                )
            cond = (request.form.get(f'cond_{key}') or 'ELIGIBLE').strip()
            if cond not in ('ELIGIBLE', 'DAMAGED', 'EXPIRED', 'UNSELLABLE'):
                cond = 'UNSELLABLE'
            amt = (qty * Decimal(ln['unitPrice'])).quantize(Decimal('0.01'))
            total_amount += amt
            picked.append({**ln, 'qty': qty, 'cond': cond, 'amount': amt})

        if not picked:
            flash('Vui lòng chọn ít nhất một sản phẩm và số lượng cần trả.', 'error')
            return render_template(
                'receptionist/billing/return_create.html',
                invoice=inv, lines=fresh_lines, summary=fresh_summary, within_window=within_window,
                deadline=deadline, banks=BANKS, pref_method=method,
                csrf=get_customer_csrf_token(), idem_key=idem_key, form=request.form,
            )

        if total_amount > fresh_summary['refundable_remaining']:
            flash('Số tiền hoàn vượt quá số tiền thực thu còn lại có thể hoàn của hóa đơn.', 'error')
            return render_template(
                'receptionist/billing/return_create.html',
                invoice=inv, lines=fresh_lines, summary=fresh_summary, within_window=within_window,
                deadline=deadline, banks=BANKS, pref_method=method,
                csrf=get_customer_csrf_token(), idem_key=idem_key, form=request.form,
            )

        sid = staff_id()
        adj_id = db.session.execute(
            text(
                '''INSERT INTO billing."invoiceAdjustments"
                   ("invoiceID", "sourceKind", "returnStatus", "refundStatus",
                    "adjustmentAmount", "refundAmount", reason, note, "createdByStaffID", "idempotencyKey")
                   VALUES (:iid, 'POS_RETURN', 'REQUESTED', 'NONE', :amt, :amt, :reason, :note, :sid, :ikey)
                   RETURNING "adjustmentID"'''
            ),
            {
                'iid': invoice_id, 'amt': total_amount, 'reason': reason,
                'note': note or None, 'sid': sid, 'ikey': idem_key,
            },
        ).scalar_one()

        for p in picked:
            db.session.execute(
                text(
                    '''INSERT INTO billing."invoiceAdjustmentItems"
                       ("adjustmentID", "invoiceItemID", "productID", "batchID",
                        "itemName", quantity, "unitPrice", amount, condition)
                       VALUES (:aid, :ii, :pid, :bid, :name, :qty, :price, :amt, :cond)'''
                ),
                {
                    'aid': adj_id, 'ii': p['invoiceItemID'], 'pid': p['productID'],
                    'bid': p['batchID'], 'name': p['itemName'], 'qty': p['qty'],
                    'price': p['unitPrice'], 'amt': p['amount'], 'cond': p['cond'],
                },
            )

        if total_amount > 0:
            db.session.execute(
                text(
                    '''INSERT INTO billing."invoiceRefunds"
                       ("adjustmentID", "invoiceID", method, status, amount, bank, account, holder, ref)
                       VALUES (:aid, :iid, :method, 'PENDING', :amt, :bank, :acc, :holder, :ref)'''
                ),
                {
                    'aid': adj_id, 'iid': invoice_id, 'method': method, 'amt': total_amount,
                    'bank': bank if method == 'BANK_TRANSFER' else None,
                    'acc': account if method == 'BANK_TRANSFER' else None,
                    'holder': holder if method == 'BANK_TRANSFER' else None,
                    'ref': f'HOAN HD{invoice_id} DC{adj_id}',
                },
            )

        _log_event(adj_id, 'CREATED', f'Tạo yêu cầu trả hàng tại quầy ({len(picked)} dòng, dự kiến hoàn {total_amount:,.0f} đ).'.replace(',', '.'), sid)
        db.session.commit()
        session['bill_pos_ret_idem'] = str(uuid4())
        flash(f'Đã tạo phiếu trả hàng DC-{adj_id:06d}. Vui lòng kiểm tra và xác nhận tiếp nhận hàng.', 'success')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adj_id))

    if 'bill_pos_ret_idem' not in session:
        session['bill_pos_ret_idem'] = str(uuid4())
    return render_template(
        'receptionist/billing/return_create.html',
        invoice=inv, lines=lines, summary=summary, within_window=within_window,
        deadline=deadline, banks=BANKS, pref_method=pref_method,
        csrf=get_customer_csrf_token(), idem_key=session['bill_pos_ret_idem'], form={},
    )


@receptionist_bp.get('/billing/returns/<int:adjustment_id>')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_detail(adjustment_id):
    require_reception()
    if not bill06_schema_ready():
        abort(503, description='Chưa chạy migration 026_invoices_payments.sql.')

    adj = _rows(
        '''SELECT a.*, i."invoiceType", i."visitID", i."createdAt" AS "invoiceCreatedAt",
                  i.total AS "invoiceTotal",
                  coalesce(i."customerName", u."fullName", 'Khách lẻ') AS customer,
                  i."customerPhone", i."customerEmail", i."customerAddress"
           FROM billing."invoiceAdjustments" a
           JOIN billing.invoices i ON i."invoiceID" = a."invoiceID"
           LEFT JOIN medical."ownerProfiles" o ON o."ownerID" = i."ownerID"
           LEFT JOIN auth.users u ON u."userID" = o."userID"
           WHERE a."adjustmentID" = :aid''',
        aid=adjustment_id,
    )
    if not adj:
        abort(404)
    adj = adj[0]
    items = _rows(
        '''SELECT ai.*, pb."lotNumber", pb."expiryDate", pb.status AS "batchStatus"
           FROM billing."invoiceAdjustmentItems" ai
           LEFT JOIN inventory."productBatches" pb ON pb."batchID" = ai."batchID"
           WHERE ai."adjustmentID" = :aid
           ORDER BY ai."adjustmentItemID"''',
        aid=adjustment_id,
    )
    refund = _rows('SELECT * FROM billing."invoiceRefunds" WHERE "adjustmentID"=:aid', aid=adjustment_id)
    refund = refund[0] if refund else None
    events = _rows(
        '''SELECT e.*, u."fullName" AS actor_name
           FROM billing."invoiceAdjustmentEvents" e
           LEFT JOIN clinic."clinicStaff" cs ON cs."staffID" = e."actorStaffID"
           LEFT JOIN auth.users u ON u."userID" = cs."userID"
           WHERE e."adjustmentID" = :aid
           ORDER BY e."eventID" DESC''',
        aid=adjustment_id,
    )
    qr = None
    if refund and adj['refundStatus'] == 'NEED_REFUND' and refund['status'] == 'PENDING' and refund['method'] == 'BANK_TRANSFER' and refund['bank'] in BANKS and refund['account'] and refund['holder'] and refund['ref']:
        qr = f"https://img.vietqr.io/image/{refund['bank']}-{refund['account']}-compact2.png?" + urlencode(dict(amount=int(refund['amount']), addInfo=refund['ref'], accountName=refund['holder']))
    return render_template(
        'receptionist/billing/return_detail.html', qr=qr,
        adj=adj, items=items, refund=refund, events=events, banks=BANKS,
        status_labels=RETURN_STATUS_LABELS, refund_labels=REFUND_STATUS_LABELS,
        cond_labels=CONDITION_LABELS, csrf=get_customer_csrf_token(),
    )


@receptionist_bp.post('/billing/returns/<int:adjustment_id>/receive')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_receive(adjustment_id):
    """Confirm physical receipt, inspect condition, and restock eligible items to original lot."""
    require_reception()
    validate_customer_csrf()
    if not bill06_schema_ready():
        abort(503)

    lock_management()
    adj = _rows('SELECT * FROM billing."invoiceAdjustments" WHERE "adjustmentID"=:aid FOR UPDATE', aid=adjustment_id)
    if not adj:
        abort(404)
    adj = adj[0]
    _rows('SELECT "invoiceID" FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE', i=adj['invoiceID'])
    if adj['sourceKind'] != 'POS_RETURN' or adj['returnStatus'] != 'REQUESTED':
        flash('Phiếu trả hàng không ở trạng thái chờ tiếp nhận.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    if request.form.get('confirm_received') != 'yes':
        flash('Vui lòng xác nhận đã kiểm tra và nhận đủ sản phẩm trả tại quầy.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    summary = invoice_adjustment_summary(adj['invoiceID'])
    if Decimal(adj['refundAmount']) > summary['refundable_remaining']:
        flash('Số tiền hoàn vượt quá số tiền thực thu còn lại của hóa đơn.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    sid = staff_id()
    items = _rows(
        '''SELECT ai.*, pb."expiryDate", pb.status AS "batchStatus", pb."lotNumber",
                  isa.quantity AS "purchasedQty"
           FROM billing."invoiceAdjustmentItems" ai
           LEFT JOIN inventory."productBatches" pb ON pb."batchID" = ai."batchID"
           LEFT JOIN billing."invoiceStockAllocations" isa
                  ON isa."invoiceItemID" = ai."invoiceItemID" AND isa."batchID" = ai."batchID"
           WHERE ai."adjustmentID" = :aid
           ORDER BY ai."adjustmentItemID"''',
        aid=adjustment_id,
    )
    for it in items:
        if it['invoiceItemID'] and it['batchID']:
            already_done = _rows(
                '''SELECT coalesce(sum(ai.quantity), 0) AS qty
                   FROM billing."invoiceAdjustmentItems" ai
                   JOIN billing."invoiceAdjustments" a ON a."adjustmentID" = ai."adjustmentID"
                   WHERE a."invoiceID" = :iid AND a."adjustmentID" <> :aid
                     AND a."returnStatus" = 'COMPLETED'
                     AND ai."invoiceItemID" = :ii AND ai."batchID" = :bid''',
                iid=adj['invoiceID'], aid=adjustment_id, ii=it['invoiceItemID'], bid=it['batchID'],
            )[0]['qty']
            purchased = Decimal(it['purchasedQty'] or 0)
            if Decimal(it['quantity']) > max(Decimal(0), purchased - Decimal(already_done or 0)):
                flash(f"Số lượng trả của {it['itemName']} vượt quá số lượng còn lại trên hóa đơn.", 'error')
                return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))
    today_date = stock_today()
    restocked_lines = 0
    for it in items:
        cond = (request.form.get(f"cond_{it['adjustmentItemID']}") or it['condition']).strip()
        if cond not in ('ELIGIBLE', 'DAMAGED', 'EXPIRED', 'UNSELLABLE'):
            cond = 'UNSELLABLE'
        restock_qty = Decimal(0)
        if cond == 'ELIGIBLE' and it['batchID']:
            if it['batchStatus'] == 'ACTIVE' and (it['expiryDate'] is None or it['expiryDate'] >= today_date):
                restock_qty = Decimal(it['quantity'])
            else:
                cond = 'EXPIRED' if (it['expiryDate'] and it['expiryDate'] < today_date) else 'UNSELLABLE'

        if restock_qty > 0:
            db.session.execute(
                text(
                    '''INSERT INTO inventory."inventoryTransactions"
                       ("batchID", "transactionType", "quantityChange", "referenceType", "referenceID",
                        reason, "performedByStaffID", "operationKey")
                       VALUES (:bid, 'RETURN', :qty, 'INVOICE_ADJUSTMENT', :aid, :reason, :sid, :okey)
                       ON CONFLICT ("operationKey", "batchID") WHERE "prescriptionItemID" IS NULL DO NOTHING'''
                ),
                {
                    'bid': it['batchID'],
                    'qty': restock_qty,
                    'aid': adjustment_id,
                    'reason': f'Trả hàng hóa đơn HD-{adj["invoiceID"]:06d} · lô {it["lotNumber"]}',
                    'sid': sid,
                    'okey': f'BILL-RETURN-{adjustment_id}-{it["adjustmentItemID"]}',
                },
            )
            restocked_lines += 1

        db.session.execute(
            text(
                '''UPDATE billing."invoiceAdjustmentItems"
                   SET condition = :cond,
                       "restockQty" = :rqty,
                       "restockedAt" = CASE WHEN :rqty > 0 THEN now() ELSE NULL END
                   WHERE "adjustmentItemID" = :id'''
            ),
            {'cond': cond, 'rqty': restock_qty, 'id': it['adjustmentItemID']},
        )

    new_refund_status = 'NEED_REFUND' if Decimal(adj['refundAmount']) > 0 else 'NONE'
    db.session.execute(
        text(
            '''UPDATE billing."invoiceAdjustments"
               SET "returnStatus" = 'COMPLETED',
                   "refundStatus" = :rstatus,
                   "receivedByStaffID" = :sid,
                   "receivedAt" = now(),
                   "inspectedByStaffID" = :sid,
                   "inspectedAt" = now(),
                   "updatedAt" = now()
               WHERE "adjustmentID" = :aid'''
        ),
        {'rstatus': new_refund_status, 'sid': sid, 'aid': adjustment_id},
    )
    _log_event(
        adjustment_id,
        'RECEIVED',
        f'Đã tiếp nhận & kiểm tra hàng trả (nhập lại kho {restocked_lines} dòng đúng lô gốc).',
        sid,
    )
    db.session.commit()
    flash('Đã xác nhận tiếp nhận hàng trả và cập nhật tồn kho theo lô gốc.', 'success')
    return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))


@receptionist_bp.post('/billing/returns/<int:adjustment_id>/reject')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_reject(adjustment_id):
    require_reception()
    validate_customer_csrf()
    if not bill06_schema_ready():
        abort(503)

    reason = (request.form.get('rejected_reason') or '').strip()
    if len(reason) < 3:
        flash('Vui lòng nhập lý do từ chối yêu cầu trả hàng.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    lock_management()
    adj = _rows('SELECT * FROM billing."invoiceAdjustments" WHERE "adjustmentID"=:aid FOR UPDATE', aid=adjustment_id)
    if not adj:
        abort(404)
    adj = adj[0]
    if adj['sourceKind'] != 'POS_RETURN' or adj['returnStatus'] != 'REQUESTED':
        flash('Chỉ có thể từ chối phiếu trả hàng đang chờ tiếp nhận.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    sid = staff_id()
    db.session.execute(
        text(
            '''UPDATE billing."invoiceAdjustments"
               SET "returnStatus" = 'REJECTED',
                   "refundStatus" = 'NONE',
                   "rejectedReason" = :reason,
                   "rejectedByStaffID" = :sid,
                   "rejectedAt" = now(),
                   "updatedAt" = now()
               WHERE "adjustmentID" = :aid'''
        ),
        {'reason': reason, 'sid': sid, 'aid': adjustment_id},
    )
    db.session.execute(
        text(
            '''UPDATE billing."invoiceRefunds"
               SET status = 'CANCELLED', "updatedAt" = now()
               WHERE "adjustmentID" = :aid AND status = 'PENDING' '''
        ),
        {'aid': adjustment_id},
    )
    _log_event(adjustment_id, 'REJECTED', f'Từ chối yêu cầu trả hàng: {reason}', sid)
    db.session.commit()
    flash('Đã từ chối yêu cầu trả hàng.', 'success')
    return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))


@receptionist_bp.post('/billing/returns/<int:adjustment_id>/refund')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_refund(adjustment_id):
    """Switch refund method (while PENDING) or confirm manual CASH / BANK_TRANSFER refund."""
    require_reception()
    validate_customer_csrf()
    if not bill06_schema_ready():
        abort(503)

    lock_management()
    adj = _rows('SELECT * FROM billing."invoiceAdjustments" WHERE "adjustmentID"=:aid FOR UPDATE', aid=adjustment_id)
    if not adj:
        abort(404)
    adj = adj[0]
    _rows('SELECT "invoiceID" FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE', i=adj['invoiceID'])
    ref_rows = _rows('SELECT * FROM billing."invoiceRefunds" WHERE "adjustmentID"=:aid FOR UPDATE', aid=adjustment_id)
    if not ref_rows:
        flash('Phiếu này không có nghĩa vụ hoàn tiền.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))
    ref = ref_rows[0]

    if adj['sourceKind'] == 'POS_RETURN' and adj['returnStatus'] != 'COMPLETED':
        flash('Chỉ được hoàn tiền sau khi đã tiếp nhận và kiểm tra hàng trả.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    if adj['refundStatus'] != 'NEED_REFUND' or ref['status'] == 'REFUNDED':
        flash('Khoản hoàn tiền đã hoàn tất hoặc chưa đủ điều kiện xác nhận.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    if adj['sourceKind'] == 'POS_RETURN':
        summary = invoice_adjustment_summary(adj['invoiceID'])
        # refundable_remaining already excludes pending NEED_REFUND, so add back this adjustment's own amount when checking cap
        allowed_cap = summary['refundable_remaining'] + Decimal(adj['refundAmount'])
        if Decimal(ref['amount']) > allowed_cap:
            flash('Số tiền hoàn vượt quá số tiền thực thu còn lại của hóa đơn.', 'error')
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    action = (request.form.get('action') or 'confirm').strip()
    sid = staff_id()

    if action == 'switch_method':
        new_method = (request.form.get('method') or '').strip()
        if new_method not in ('CASH', 'BANK_TRANSFER'):
            flash('Phương thức hoàn tiền không hợp lệ.', 'error')
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))
        if ref['status'] != 'PENDING' or ref['outTxId'] is not None:
            flash('Không thể đổi phương thức sau khi đã ghi nhận giao dịch hoàn tiền.', 'error')
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))
        if new_method == 'BANK_TRANSFER':
            bank = (request.form.get('bank') or '').strip()
            account = (request.form.get('account') or '').strip()
            holder = (request.form.get('holder') or '').strip()
            if bank not in BANKS or not re.fullmatch(r'[0-9]{6,24}', account) or not 2 <= len(holder) <= 100:
                flash('Vui lòng nhập đầy đủ ngân hàng, số tài khoản và tên chủ tài khoản.', 'error')
                return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))
            db.session.execute(
                text(
                    '''UPDATE billing."invoiceRefunds"
                       SET method = 'BANK_TRANSFER', bank = :b, account = :a, holder = :h, "updatedAt" = now()
                       WHERE "refundID" = :rid'''
                ),
                {'b': bank, 'a': account, 'h': holder, 'rid': ref['refundID']},
            )
        else:
            db.session.execute(
                text('UPDATE billing."invoiceRefunds" SET method = \'CASH\', "updatedAt" = now() WHERE "refundID" = :rid'),
                {'rid': ref['refundID']},
            )
        if new_method != ref['method']:
            _log_event(adjustment_id, 'METHOD_CHANGED', 'Đổi phương thức hoàn tiền sang ' + ('Tiền mặt' if new_method == 'CASH' else 'Chuyển khoản') + '.', sid)
        elif new_method == 'BANK_TRANSFER' and (bank, account, holder) != (ref['bank'], ref['account'], ref['holder']):
            _log_event(adjustment_id, 'ACCOUNT_CHANGED', 'Cập nhật tài khoản nhận hoàn tiền.', sid)
        db.session.commit()
        flash('Đã cập nhật phương thức hoàn tiền.', 'success')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    if request.form.get('confirm_refund') != 'yes':
        flash('Vui lòng tích xác nhận đã thực tế hoàn đủ tiền cho khách hàng.', 'error')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    bank_ref = None
    if ref['method'] == 'BANK_TRANSFER':
        bank_ref = (ref['bankReference'] or '').strip() if ref['outTxId'] and ref['bankReference'] else (request.form.get('bank_reference') or '').strip()
        if len(bank_ref) < 3 or len(bank_ref) > 120:
            flash('Vui lòng nhập mã giao dịch ngân hàng thực tế để đối soát.', 'error')
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))
        dup = _rows(
            '''SELECT 1 FROM billing."invoiceRefunds" WHERE "bankReference" = :r AND "refundID" <> :rid
               UNION ALL
               SELECT 1 FROM billing."orderRefunds" WHERE "bankReference" = :r
               UNION ALL SELECT 1 FROM billing."shopReturnRefunds" WHERE "bankReference" = :r
               UNION ALL SELECT 1 FROM billing."shopReturnRequests" WHERE "refundReference" = :r
               UNION ALL SELECT 1 FROM billing.orders WHERE "refundNote" = 'Mã giao dịch: ' || :r''',
            r=bank_ref, rid=ref['refundID'],
        )
        if dup:
            flash('Mã giao dịch ngân hàng này đã được dùng cho một giao dịch hoàn tiền khác.', 'error')
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))

    db.session.execute(
        text(
            '''UPDATE billing."invoiceRefunds"
               SET status = 'REFUNDED',
                   "bankReference" = COALESCE(:bref, "bankReference"),
                   "refundedByStaffID" = :sid,
                   "refundedAt" = now(),
                   note = :note,
                   "updatedAt" = now()
               WHERE "refundID" = :rid'''
        ),
        {'bref': bank_ref, 'sid': sid, 'note': (request.form.get('refund_note') or '').strip() or None, 'rid': ref['refundID']},
    )
    db.session.execute(
        text('UPDATE billing."invoiceAdjustments" SET "refundStatus" = \'REFUNDED\', "updatedAt" = now() WHERE "adjustmentID" = :aid'),
        {'aid': adjustment_id},
    )
    _log_event(
        adjustment_id,
        'REFUNDED',
        f'Đã xác nhận hoàn {Decimal(ref["amount"]):,.0f} đ'.replace(",", ".") + (" (Tiền mặt)" if ref["method"] == "CASH" else " (Chuyển khoản)") + (" · " + bank_ref if bank_ref else ""),
        sid,
    )
    db.session.commit()
    flash('Đã xác nhận hoàn tiền thành công.', 'success')
    return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adjustment_id))


@receptionist_bp.get('/billing/returns/<int:adjustment_id>/pdf')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_pdf(adjustment_id):
    require_reception()
    if not bill06_schema_ready():
        abort(503)
    from app.receptionist.billing_pdf import make_adjustment_pdf

    adj = _rows(
        '''SELECT a.*, i."customerName", i."customerPhone", i."customerEmail", i."customerAddress"
           FROM billing."invoiceAdjustments" a
           JOIN billing.invoices i ON i."invoiceID" = a."invoiceID"
           WHERE a."adjustmentID" = :aid''',
        aid=adjustment_id,
    )
    if not adj:
        abort(404)
    items = _rows(
        '''SELECT ai.*, pb."lotNumber"
           FROM billing."invoiceAdjustmentItems" ai
           LEFT JOIN inventory."productBatches" pb ON pb."batchID" = ai."batchID"
           WHERE ai."adjustmentID" = :aid
           ORDER BY ai."adjustmentItemID"''',
        aid=adjustment_id,
    )
    refund = _rows('SELECT * FROM billing."invoiceRefunds" WHERE "adjustmentID"=:aid', aid=adjustment_id)
    buf = make_adjustment_pdf(adj[0], items, refund[0] if refund else None)
    return send_file(
        buf,
        mimetype='application/pdf',
        as_attachment=request.args.get('inline') != '1',
        download_name=f'DC-{adjustment_id:06d}.pdf',
    )


def sync_shop_refund_to_invoice(
    order_id: int,
    *,
    amount,
    reason: str = 'Đồng bộ hoàn tiền đơn hàng Shop',
    actor_staff_id: int | None = None,
    source_return_id: int | None = None,
    bank_reference: str | None = None,
) -> int | None:
    """BILL06C: Idempotently sync a completed Shop refund to its linked ISSUED invoice."""
    if not bill06_schema_ready():
        return None
    amt = Decimal(str(amount or 0)).quantize(Decimal('0.01'))
    if amt <= 0:
        return None

    linked = _rows(
        '''SELECT l."invoiceID", l."expectedAmount", l."alreadyPaid",
                  i."invoiceType", i.status, o."orderCode"
           FROM billing."invoiceOrders" l
           JOIN billing.invoices i ON i."invoiceID" = l."invoiceID"
           JOIN billing.orders o ON o."orderID" = l."orderID"
           WHERE l."orderID" = :oid AND i.status = 'ISSUED'
           FOR UPDATE OF i''',
        oid=order_id,
    )
    if not linked:
        return None
    link = linked[0]
    inv_id = link['invoiceID']

    adj_id = db.session.execute(
        text(
            '''INSERT INTO billing."invoiceAdjustments"
               ("invoiceID", "sourceKind", "sourceOrderID", "sourceReturnID",
                "returnStatus", "refundStatus", "adjustmentAmount", "refundAmount",
                reason, note, "createdByStaffID", "inspectedByStaffID", "inspectedAt", "idempotencyKey")
               VALUES (:iid, 'SHOP_RETURN', :oid, :rid,
                       'COMPLETED', 'REFUNDED', :amt, :amt,
                       :reason, :note, :sid, :sid, now(), :ikey)
               ON CONFLICT ("invoiceID", "sourceKind", "sourceOrderID")
               WHERE "sourceKind" = 'SHOP_RETURN' AND "sourceOrderID" IS NOT NULL
               DO NOTHING
               RETURNING "adjustmentID"'''
        ),
        {
            'iid': inv_id,
            'oid': order_id,
            'rid': source_return_id or order_id,
            'amt': amt,
            'reason': reason,
            'note': f'Mã GD: {bank_reference}' if bank_reference else None,
            'sid': actor_staff_id,
            'ikey': f'SHOP-SYNC-{inv_id}-{order_id}',
        },
    ).scalar()

    if adj_id is None:
        return None

    ret_items = _rows(
        '''SELECT sri."productID", oi."productName", (sri."restockRefundQty" + sri."refundNoRestockQty" + COALESCE((SELECT sum(r."refundQty") FROM billing."shopReturnReconciliations" r WHERE r."orderID"=sri."orderID" AND r."orderedProductID"=sri."productID"),0)) AS "refundEligibleQty",
                  oi."unitPrice"
           FROM billing."shopReturnItems" sri
           JOIN billing."orderItems" oi ON oi."orderID" = sri."orderID" AND oi."productID" = sri."productID"
           WHERE sri."orderID" = :oid''',
        oid=order_id,
    )
    ret_items = [ri for ri in ret_items if ri['refundEligibleQty'] > 0]
    if ret_items:
        for ri in ret_items:
            q = Decimal(ri['refundEligibleQty'])
            up = Decimal(ri['unitPrice'])
            db.session.execute(
                text(
                    '''INSERT INTO billing."invoiceAdjustmentItems"
                       ("adjustmentID", "productID", "itemName", quantity, "unitPrice", amount, condition, "restockQty")
                       VALUES (:aid, :pid, :name, :qty, :price, :amt, 'SHOP_SYNC', 0)'''
                ),
                {
                    'aid': adj_id,
                    'pid': ri['productID'],
                    'name': ri['productName'],
                    'qty': q,
                    'price': up,
                    'amt': (q * up).quantize(Decimal('0.01')),
                },
            )
    else:
        db.session.execute(
            text(
                '''INSERT INTO billing."invoiceAdjustmentItems"
                   ("adjustmentID", "itemName", quantity, "unitPrice", amount, condition, "restockQty")
                   VALUES (:aid, :name, 1, :amt, :amt, 'SHOP_SYNC', 0)'''
            ),
            {'aid': adj_id, 'name': f"Hoàn tiền đơn online {link['orderCode']}", 'amt': amt},
        )

    _log_event(
        adj_id,
        'SHOP_SYNCED',
        f"Đồng bộ hoàn tiền đơn Shop {link['orderCode']} ({amt:,.0f} đ) sang hóa đơn HD-{inv_id:06d}.",
        actor_staff_id,
    )
    return adj_id


@receptionist_bp.get('/billing/returns/<int:adjustment_id>/refund-status')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RETURN_MANAGE")
def billing_return_refund_status(adjustment_id):
    require_reception()
    if not bill06_schema_ready():
        abort(503)
    rows = _rows('SELECT status FROM billing."invoiceRefunds" WHERE "adjustmentID"=:aid', aid=adjustment_id)
    if not rows:
        abort(404)
    response = jsonify(status=rows[0]['status'])
    response.headers['Cache-Control'] = 'no-store'
    return response
