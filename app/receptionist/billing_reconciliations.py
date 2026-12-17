"""BILL06E: SePay reconciliation management for POS/CLINIC invoices."""
from app.auth.decorators import permission_required, permission_if_authenticated
from decimal import Decimal
import re

from flask import abort, flash, redirect, render_template, request, url_for
from sqlalchemy import text

from app.auth.decorators import role_required
from app.extensions import db
from app.manager.staff_service import lock_management
from app.receptionist import receptionist_bp
from app.receptionist.billing_returns import _log_event, _rows, bill06_schema_ready, staff_id
from app.receptionist.csrf import get_customer_csrf_token, validate_customer_csrf
from app.receptionist.overview import require_reception
from app.shop.refunds import BANKS

RECON_REASON_LABELS = {
    'CANCELLED_QR': 'Chuyển khoản sau khi hủy QR',
    'VOIDED_DRAFT': 'Chuyển khoản vào bản nháp đã hủy',
    'PAID_CASH_THEN_BANK': 'Đã thu tiền mặt nhưng vẫn chuyển khoản',
    'OVERPAID': 'Chuyển khoản dư tiền',
    'UNDERPAID': 'Chuyển khoản thiếu tiền',
    'DUPLICATE_PAYMENT': 'Chuyển khoản nhiều lần / trùng',
    'WRONG_REF': 'Sai hoặc không khớp mã chuyển khoản',
    'OUTGOING_MISMATCH': 'Giao dịch hoàn tiền không khớp',
    'OTHER': 'Bất thường khác',
}

RECON_STATUS_LABELS = {
    'PENDING': 'Chờ đối soát',
    'VERIFIED': 'Đã xác minh',
    'ALLOCATED': 'Đã phân bổ thanh toán',
    'REFUND_CREATED': 'Đã tạo yêu cầu hoàn tiền',
    'IGNORED': 'Đã bỏ qua / đóng',
}


@receptionist_bp.get('/billing/reconciliations/<int:recon_id>')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RECONCILE")
def billing_reconciliation_detail(recon_id):
    require_reception()
    if not bill06_schema_ready():
        abort(503, description='Chưa chạy migration 026_invoices_payments.sql.')

    rec = _rows(
        '''SELECT r.*, i.status AS "invoiceStatus", i."invoiceType", i.total AS "invoiceTotal",
                  coalesce(i."customerName", u."fullName", 'Khách lẻ') AS customer,
                  i."customerPhone", pt.status AS "transferStatus",
                  u2."fullName" AS resolved_by_name,
                  a."refundStatus" AS "linkedRefundStatus", a."refundAmount" AS "linkedRefundAmount",
                  (SELECT coalesce(sum(p.amount),0) FROM billing.payments p WHERE p."invoiceID"=i."invoiceID" AND p.status='SUCCESS' AND p."paymentMethod"='CASH') AS "cashPaid"
           FROM billing."invoiceReconciliations" r
           LEFT JOIN billing."invoiceAdjustments" a ON a."adjustmentID"=r."resolvedAdjustmentID"
           LEFT JOIN billing.invoices i ON i."invoiceID" = r."invoiceID"
           LEFT JOIN medical."ownerProfiles" o ON o."ownerID" = i."ownerID"
           LEFT JOIN auth.users u ON u."userID" = o."userID"
           LEFT JOIN billing."posTransfers" pt ON pt."invoiceID" = r."invoiceID"
           LEFT JOIN clinic."clinicStaff" cs ON cs."staffID" = r."resolvedByStaffID"
           LEFT JOIN auth.users u2 ON u2."userID" = cs."userID"
           WHERE r."reconciliationID" = :rid''',
        rid=recon_id,
    )
    if not rec:
        abort(404)
    return render_template(
        'receptionist/billing/reconciliation_detail.html',
        rec=rec[0],
        reason_labels=RECON_REASON_LABELS,
        status_labels=RECON_STATUS_LABELS,
        banks=BANKS,
        csrf=get_customer_csrf_token(),
    )


@receptionist_bp.post('/billing/reconciliations/<int:recon_id>/resolve')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_RECONCILE")
def billing_reconciliation_resolve(recon_id):
    require_reception()
    validate_customer_csrf()
    if not bill06_schema_ready():
        abort(503)

    lock_management()
    rec = _rows(
        'SELECT * FROM billing."invoiceReconciliations" WHERE "reconciliationID"=:rid FOR UPDATE',
        rid=recon_id,
    )
    if not rec:
        abort(404)
    rec = rec[0]
    if rec['status'] not in ('PENDING', 'VERIFIED'):
        flash('Giao dịch đối soát này đã hoàn tất xử lý trước đó.', 'warning')
        return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

    action = (request.form.get('action') or '').strip()
    note = (request.form.get('resolution_note') or '').strip()
    sid = staff_id()

    if action == 'ignore':
        if Decimal(rec['receivedAmount'] or 0) > 0:
            flash('Không thể bỏ qua giao dịch đã thực nhận tiền từ ngân hàng. Vui lòng phân bổ hoặc tạo yêu cầu hoàn tiền.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
        if len(note) < 3:
            flash('Vui lòng nhập lý do đóng giao dịch.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
        db.session.execute(
            text(
                '''UPDATE billing."invoiceReconciliations"
                   SET status = 'IGNORED', "resolutionNote" = :note, "resolvedByStaffID" = :sid, "resolvedAt" = now()
                   WHERE "reconciliationID" = :rid'''
            ),
            {'note': note, 'sid': sid, 'rid': recon_id},
        )
        db.session.commit()
        flash('Đã đóng giao dịch đối soát.', 'success')
        return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

    if action == 'verify':
        if rec['status'] != 'PENDING':
            flash('Giao dịch này đã ở trạng thái đã xác minh.', 'warning')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
        if len(note) < 3:
            flash('Vui lòng nhập ghi chú xác minh.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
        db.session.execute(
            text(
                '''UPDATE billing."invoiceReconciliations"
                   SET status = 'VERIFIED', "resolutionNote" = :note, "resolvedByStaffID" = :sid, "resolvedAt" = now()
                   WHERE "reconciliationID" = :rid'''
            ),
            {'note': note, 'sid': sid, 'rid': recon_id},
        )
        db.session.commit()
        flash('Đã xác minh giao dịch. Bạn có thể tiếp tục phân bổ thanh toán hoặc tạo yêu cầu hoàn tiền.', 'success')
        return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

    if action == 'allocate':
        if not rec['invoiceID']:
            flash('Giao dịch chưa gắn hóa đơn hợp lệ để phân bổ.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
        inv = _rows('SELECT * FROM billing.invoices WHERE "invoiceID"=:i FOR UPDATE', i=rec['invoiceID'])[0]
        if inv['status'] != 'DRAFT':
            flash('Không thể phân bổ vào hóa đơn đã hủy hoặc đã phát hành.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
        pt = _rows('SELECT * FROM billing."posTransfers" WHERE "invoiceID"=:i FOR UPDATE', i=rec['invoiceID'])
        if not pt or pt[0]['status'] == 'PAID':
            flash('Hóa đơn đã ghi nhận thanh toán hoặc không có yêu cầu chuyển khoản hợp lệ.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

        exp = Decimal(pt[0]['expectedAmount'])
        received = Decimal(rec['receivedAmount'])
        if received < exp:
            flash('Số tiền thực nhận nhỏ hơn số tiền cần thu; không thể tự động phân bổ đủ.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

        db.session.execute(
            text("UPDATE billing.\"posTransfers\" SET status='PAID' WHERE \"invoiceID\"=:i"),
            {'i': rec['invoiceID']},
        )
        order_due = Decimal(
            str(
                db.session.execute(
                    text('SELECT coalesce(sum("expectedAmount"-"alreadyPaid"),0) FROM billing."invoiceOrders" WHERE "invoiceID"=:i'),
                    {'i': rec['invoiceID']},
                ).scalar_one()
                or 0
            )
        )
        pay_amt = exp - order_due
        if pay_amt > 0:
            db.session.execute(
                text(
                    'INSERT INTO billing.payments ("invoiceID", amount, status, "paymentMethod", "paidAt", "receivedByStaffID") '
                    "VALUES (:i, :a, 'SUCCESS', 'BANK_TRANSFER', now(), :s)"
                ),
                {'i': rec['invoiceID'], 'a': pay_amt, 's': sid},
            )
        excess = received - exp
        adj_id = None
        if excess > 0:
            adj_id = db.session.execute(
                text(
                    '''INSERT INTO billing."invoiceAdjustments"
                       ("invoiceID", "sourceKind", "returnStatus", "refundStatus",
                        "adjustmentAmount", "refundAmount", reason, note, "createdByStaffID", "idempotencyKey")
                       VALUES (:iid, 'SEPAY_OVERPAY', 'COMPLETED', 'NEED_REFUND',
                               0, :amt, :reason, :note, :sid, :ikey)
                       ON CONFLICT ("idempotencyKey") DO NOTHING
                       RETURNING "adjustmentID"'''
                ),
                {
                    'iid': rec['invoiceID'],
                    'amt': excess,
                    'reason': 'Tiền chuyển khoản thừa cần hoàn lại',
                    'note': note or f"Phân bổ hóa đơn từ GD SePay #{rec['sepayTxId']}, tiền thừa {excess:,.0f} đ",
                    'sid': sid,
                    'ikey': f"RECON-OVERPAY-{recon_id}",
                },
            ).scalar()
            if adj_id is not None:
                db.session.execute(
                    text(
                        '''INSERT INTO billing."invoiceRefunds"
                           ("adjustmentID", "invoiceID", method, status, amount, ref)
                           VALUES (:aid, :iid, 'CASH', 'PENDING', :amt, :ref)'''
                    ),
                    {
                        'aid': adj_id,
                        'iid': rec['invoiceID'],
                        'amt': excess,
                        'ref': f'HOAN THUA DS{recon_id} HD{rec["invoiceID"]}',
                    },
                )
                _log_event(adj_id, 'RECON_OVERPAY', f"Ghi nhận khoản tiền thừa {excess:,.0f} đ từ đối soát GD SePay #{rec['sepayTxId']}.", sid)
        db.session.execute(
            text(
                '''UPDATE billing."invoiceReconciliations"
                   SET status = 'ALLOCATED', "resolvedAdjustmentID" = COALESCE(:aid, "resolvedAdjustmentID"),
                       "resolutionNote" = :note, "resolvedByStaffID" = :sid, "resolvedAt" = now()
                   WHERE "reconciliationID" = :rid'''
            ),
            {'aid': adj_id, 'note': note or 'Đã xác minh và phân bổ thanh toán hợp lệ.', 'sid': sid, 'rid': recon_id},
        )
        db.session.commit()
        if adj_id is not None:
            flash(f'Đã phân bổ thanh toán và tạo phiếu theo dõi hoàn tiền thừa DC-{adj_id:06d}.', 'success')
            return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adj_id))
        flash('Đã phân bổ khoản tiền vào nghĩa vụ thanh toán của hóa đơn.', 'success')
        return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

    if action == 'create_refund':
        if not rec['invoiceID']:
            flash('Cần hóa đơn liên kết để tạo yêu cầu hoàn tiền thừa/bất thường.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

        # No allocation has occurred in PENDING/VERIFIED; refund the entire unallocated receipt.
        refund_amt = Decimal(rec['receivedAmount'])
        if refund_amt <= 0:
            flash('Số tiền cần hoàn không hợp lệ.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

        method = (request.form.get('method') or 'BANK_TRANSFER').strip()
        if method not in ('CASH', 'BANK_TRANSFER'):
            flash('Phương thức hoàn tiền không hợp lệ.', 'error')
            return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

        bank = (request.form.get('bank') or '').strip()
        account = (request.form.get('account') or '').strip()
        holder = (request.form.get('holder') or '').strip()
        if method == 'BANK_TRANSFER':
            if bank not in BANKS or not re.fullmatch(r'[0-9]{6,24}', account) or not 2 <= len(holder) <= 100:
                flash('Vui lòng nhập ngân hàng, số tài khoản (6-24 số) và tên chủ tài khoản nhận hoàn tiền.', 'error')
                return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))

        adj_id = db.session.execute(
            text(
                '''INSERT INTO billing."invoiceAdjustments"
                   ("invoiceID", "sourceKind", "returnStatus", "refundStatus",
                    "adjustmentAmount", "refundAmount", reason, note, "createdByStaffID", "idempotencyKey")
                   VALUES (:iid, 'SEPAY_OVERPAY', 'COMPLETED', 'NEED_REFUND',
                           0, :amt, :reason, :note, :sid, :ikey)
                   RETURNING "adjustmentID"'''
            ),
            {
                'iid': rec['invoiceID'],
                'amt': refund_amt,
                'reason': RECON_REASON_LABELS.get(rec['reason'], rec['reason']),
                'note': note or f"Đối soát giao dịch SePay #{rec['sepayTxId']}",
                'sid': sid,
                'ikey': f"RECON-REFUND-{recon_id}",
            },
        ).scalar_one()

        db.session.execute(
            text(
                '''INSERT INTO billing."invoiceRefunds"
                   ("adjustmentID", "invoiceID", method, status, amount, bank, account, holder, ref)
                   VALUES (:aid, :iid, :m, 'PENDING', :amt, :b, :a, :h, :ref)'''
            ),
            {
                'aid': adj_id,
                'iid': rec['invoiceID'],
                'm': method,
                'amt': refund_amt,
                'b': bank if method == 'BANK_TRANSFER' else None,
                'a': account if method == 'BANK_TRANSFER' else None,
                'h': holder if method == 'BANK_TRANSFER' else None,
                'ref': f'HOAN DS{recon_id} HD{rec["invoiceID"]}',
            },
        )
        _log_event(adj_id, 'RECON_REFUND', f"Tạo yêu cầu hoàn tiền đối soát SePay #{rec['sepayTxId']} ({refund_amt:,.0f} đ).", sid)
        db.session.execute(
            text(
                '''UPDATE billing."invoiceReconciliations"
                   SET status = 'REFUND_CREATED', "resolvedAdjustmentID" = :aid,
                       "resolutionNote" = :note, "resolvedByStaffID" = :sid, "resolvedAt" = now()
                   WHERE "reconciliationID" = :rid'''
            ),
            {'aid': adj_id, 'note': note or 'Đã tạo yêu cầu hoàn tiền từ đối soát.', 'sid': sid, 'rid': recon_id},
        )
        db.session.commit()
        flash(f'Đã tạo yêu cầu hoàn tiền DC-{adj_id:06d} từ giao dịch đối soát.', 'success')
        return redirect(url_for('receptionist.billing_return_detail', adjustment_id=adj_id))

    flash('Thao tác đối soát không hợp lệ.', 'error')
    return redirect(url_for('receptionist.billing_reconciliation_detail', recon_id=recon_id))
