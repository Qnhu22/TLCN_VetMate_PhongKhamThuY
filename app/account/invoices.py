"""Read-only, owner-scoped issued invoices."""
from app.auth.decorators import permission_required, permission_if_authenticated
from datetime import date
from flask import abort, render_template, request, send_file, url_for
from flask_login import current_user
from sqlalchemy import text
from app.account import account_bp
from app.auth.decorators import role_required
from app.extensions import db
from app.models import OwnerProfile


def owner_id():
    if not current_user.is_authenticated or not current_user.has_role('PET_OWNER') or current_user.status != 'ACTIVE':
        abort(403)
    owner = OwnerProfile.query.filter_by(userID=current_user.userID).first()
    if owner is None:
        abort(404)
    return owner.ownerID


def rows(sql, **params):
    return db.session.execute(text(sql), params).mappings().all()


BASE = '''SELECT i.*, v."visitCode", v."petID", p.name AS pet,
 CASE WHEN i."invoiceType"='CLINIC' THEN i.total + coalesce((SELECT sum(l."alreadyPaid") FROM billing."invoiceOrders" l WHERE l."invoiceID"=i."invoiceID"),0) ELSE i.total END AS gross
 FROM billing.invoices i LEFT JOIN medical."medicalVisits" v ON v."visitID"=i."visitID"
 LEFT JOIN medical.pets p ON p."petID"=v."petID"
 WHERE i."ownerID"=:owner AND i.status='ISSUED' '''


def linked_invoice(kind, value):
    # Called only from authenticated owner pages; never trust a supplied owner ID.
    oid = owner_id()
    clause = {'visit': ' AND i."visitID"=:value', 'order': ' AND EXISTS (SELECT 1 FROM billing."invoiceOrders" l JOIN billing.orders o USING ("orderID") WHERE l."invoiceID"=i."invoiceID" AND l."orderID"=:value AND o."ownerID"=:owner)'}[kind]
    result = rows(BASE + clause, owner=oid, value=value)
    return result[0] if result else None


@account_bp.get('/invoices')
@role_required('PET_OWNER')
@permission_required("OWNER_INVOICE_VIEW")
def invoices():
    oid = owner_id()
    kind = request.args.get('kind', '')
    if kind not in ('CLINIC', 'POS', 'ONLINE'): kind = ''
    day = request.args.get('day', '')
    try: day = date.fromisoformat(day).isoformat() if day else ''
    except ValueError: day = ''
    page = max(1, min(100000, request.args.get('page', 1, type=int)))
    sql = BASE
    params = dict(owner=oid, offset=(page-1)*20)
    if kind: sql += ' AND i."invoiceType"=:kind'; params['kind'] = kind
    if day: sql += " AND (i.\"createdAt\" AT TIME ZONE 'Asia/Ho_Chi_Minh')::date=CAST(:day AS date)"; params['day'] = day
    result = rows(sql+' ORDER BY i."createdAt" DESC,i."invoiceID" DESC LIMIT 21 OFFSET :offset', **params)
    return render_template('account/invoices.html', invoices=result[:20], more=len(result)>20, page=page, kind=kind, day=day)


def invoice_data(invoice_id):
    result = rows(BASE+' AND i."invoiceID"=:iid', owner=owner_id(), iid=invoice_id)
    if not result: abort(404)
    inv = result[0]
    lines = rows('SELECT * FROM billing."invoiceItems" WHERE "invoiceID"=:i ORDER BY "invoiceItemID"', i=invoice_id)
    payments = rows('SELECT * FROM billing.payments WHERE "invoiceID"=:i AND status=\'SUCCESS\' ORDER BY "paymentID"', i=invoice_id)
    linked = rows('SELECT l.*,o."orderCode",o."refundStatus",o."paidVia" FROM billing."invoiceOrders" l JOIN billing.orders o USING ("orderID") WHERE l."invoiceID"=:i AND o."ownerID"=:owner ORDER BY l."orderID"', i=invoice_id, owner=inv['ownerID'])
    online = None
    if inv['invoiceType']=='ONLINE':
        if len(linked)!=1: abort(404)
        online = rows('SELECT * FROM billing.orders WHERE "orderID"=:o AND "ownerID"=:owner', o=linked[0]['orderID'], owner=inv['ownerID'])[0]
    return inv, lines, payments, linked, online


@account_bp.get('/invoices/<int:invoice_id>')
@role_required('PET_OWNER')
@permission_required("OWNER_INVOICE_VIEW")
def invoice_detail(invoice_id):
    inv, lines, payments, linked, online = invoice_data(invoice_id)
    from app.receptionist.billing_returns import bill06_schema_ready, RETURN_STATUS_LABELS, REFUND_STATUS_LABELS
    adjustments = []
    refunded_total = 0
    adj_total = 0
    if bill06_schema_ready():
        adjustments = rows(
            '''SELECT "adjustmentID", "sourceKind", "returnStatus", "refundStatus",
                      "adjustmentAmount", "refundAmount", reason, "createdAt"
               FROM billing."invoiceAdjustments"
               WHERE "invoiceID" = :i AND "returnStatus" <> 'REJECTED'
                 AND "sourceKind" IN ('POS_RETURN', 'SHOP_RETURN')
               ORDER BY "adjustmentID" DESC''',
            i=invoice_id,
        )
        adj_total = sum(a['adjustmentAmount'] for a in adjustments if a['returnStatus'] == 'COMPLETED')
        refunded_total = sum(a['refundAmount'] for a in adjustments if a['refundStatus'] == 'REFUNDED')
    from_order = request.args.get('from_order', type=int)
    linked_ids = {l['orderID'] for l in linked}
    if online:
        linked_ids.add(online['orderID'])
    if from_order and from_order in linked_ids:
        back_url = url_for('shop.order_detail', order_id=from_order)
        back_label = '← Quay lại chi tiết đơn hàng'
    else:
        back_url = url_for('account.invoices')
        back_label = '← Hóa đơn của tôi'
    return render_template(
        'account/invoice_detail.html',
        invoice=inv, lines=lines, payments=payments, linked=linked, online=online,
        back_url=back_url, back_label=back_label,
        adjustments=adjustments, adj_total=adj_total, refunded_total=refunded_total,
        ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
    )


@account_bp.get('/invoices/<int:invoice_id>/adjustments/<int:adjustment_id>/pdf')
@role_required('PET_OWNER')
@permission_required("OWNER_INVOICE_VIEW")
def invoice_adjustment_pdf(invoice_id, adjustment_id):
    inv, _, _, _, _ = invoice_data(invoice_id)
    from app.receptionist.billing_returns import bill06_schema_ready
    if not bill06_schema_ready():
        abort(404)
    adj = rows(
        '''SELECT a.*, i."customerName", i."customerPhone", i."customerEmail", i."customerAddress"
           FROM billing."invoiceAdjustments" a
           JOIN billing.invoices i ON i."invoiceID" = a."invoiceID"
           WHERE a."adjustmentID" = :aid AND a."invoiceID" = :iid AND i."ownerID" = :oid''',
        aid=adjustment_id, iid=invoice_id, oid=inv['ownerID'],
    )
    if not adj:
        abort(404)
    items = rows(
        '''SELECT ai.*, pb."lotNumber"
           FROM billing."invoiceAdjustmentItems" ai
           LEFT JOIN inventory."productBatches" pb ON pb."batchID" = ai."batchID"
           WHERE ai."adjustmentID" = :aid
           ORDER BY ai."adjustmentItemID"''',
        aid=adjustment_id,
    )
    refund = rows('SELECT * FROM billing."invoiceRefunds" WHERE "adjustmentID"=:aid', aid=adjustment_id)
    from app.receptionist.billing_pdf import make_adjustment_pdf
    response = send_file(
        make_adjustment_pdf(adj[0], items, refund[0] if refund else None),
        mimetype='application/pdf',
        as_attachment=True,
        download_name=f'DC-{adjustment_id:06d}.pdf',
    )
    response.headers['Cache-Control'] = 'private, no-store'
    return response


@account_bp.get('/invoices/<int:invoice_id>/pdf')
@role_required('PET_OWNER')
@permission_required("OWNER_INVOICE_VIEW")
def invoice_pdf(invoice_id):
    inv, lines, payments, linked, online = invoice_data(invoice_id)
    from app.receptionist.billing_pdf import make_pdf
    response = send_file(make_pdf(inv, lines, payments, [] if online else linked, online=online), mimetype='application/pdf', as_attachment=True, download_name=f'HD-{invoice_id:06d}.pdf')
    response.headers['Cache-Control'] = 'private, no-store'
    return response


@account_bp.after_request
@permission_required("OWNER_INVOICE_VIEW")
def private_invoice_pages(response):
    if request.endpoint in ('account.invoices','account.invoice_detail','account.invoice_pdf','account.invoice_adjustment_pdf'):
        response.headers['Cache-Control'] = 'private, no-store'
    return response
