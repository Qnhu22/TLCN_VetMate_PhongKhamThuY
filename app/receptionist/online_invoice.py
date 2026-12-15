from app.auth.decorators import permission_required, permission_if_authenticated
from flask import abort, flash, redirect, render_template, url_for
from flask_login import current_user
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from app.extensions import db
from app.auth.decorators import role_required
from app.receptionist import receptionist_bp
from app.receptionist.overview import require_reception
from app.receptionist.csrf import validate_customer_csrf
from app.manager.staff_service import lock_management
from app.shop.checkout import order_items, order_total
from app.shop.sepay import payment_review_required
from app.receptionist.billing import rows
from decimal import Decimal

@receptionist_bp.post('/billing/online/order/<int:order_id>')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_online_issue(order_id):
    require_reception(); validate_customer_csrf()
    try:
        lock_management()
        order=rows('SELECT * FROM billing.orders WHERE "orderID"=:o FOR UPDATE',o=order_id)
        if not order: abort(404)
        o=order[0]
        existing=rows('SELECT i.* FROM billing."invoiceOrders" l JOIN billing.invoices i USING ("invoiceID") WHERE l."orderID"=:o',o=order_id)
        if existing:
            i=existing[0]; db.session.rollback()
            return redirect(url_for('receptionist.billing_visit',visit_id=i['visitID']) if i['visitID'] else url_for('receptionist.billing_online_detail',invoice_id=i['invoiceID']))
        items=order_items(order_id); total=order_total(o,items)
        if not items or o['status']!='COMPLETED' or not o['paidAt'] or o['paidAmount']!=total or o['refundStatus']!='NONE' or payment_review_required(order_id):
            raise ValueError('Chỉ lập hóa đơn khi đơn hoàn tất, đã thu đủ tiền và không cần đối soát hoặc hoàn tiền.')
        if rows("SELECT 1 FROM billing.\"shopReturnRequests\" WHERE \"orderID\"=:o AND status NOT IN ('REJECTED','CANCELLED')",o=order_id):
            raise ValueError('Đơn có yêu cầu trả hàng; cần đối chiếu trước khi lập hóa đơn.')
        customer=rows('SELECT u."fullName",u.phone,u.email,p.address FROM medical."ownerProfiles" p JOIN auth.users u USING ("userID") WHERE p."ownerID"=:o',o=o['ownerID'])[0]
        staff=rows("SELECT \"staffID\" FROM clinic.\"clinicStaff\" WHERE \"userID\"=:u AND status='ACTIVE'",u=current_user.userID)[0]['staffID']
        iid=db.session.execute(text('''INSERT INTO billing.invoices ("ownerID","createdByStaffID",total,status,"issuedAt","invoiceType","customerName","customerPhone","customerEmail","customerAddress") VALUES (:o,:s,:t,'ISSUED',now(),'ONLINE',:n,:p,:e,:a) RETURNING "invoiceID"'''),dict(o=o['ownerID'],s=staff,t=total,n=customer['fullName'],p=customer['phone'],e=customer['email'],a=customer['address'])).scalar_one()
        db.session.execute(text('INSERT INTO billing."invoiceOrders" VALUES (:i,:o,:t,:t)'),dict(i=iid,o=order_id,t=total))
        for item in items:
            db.session.execute(text('''INSERT INTO billing."invoiceItems" ("invoiceID","sourceType","sourceID",name,quantity,"unitPrice",amount) VALUES (:i,'PRODUCT',:p,:n,:q,:v,:a)'''),dict(i=iid,p=item['productID'],n=item['productName']+(' · '+item['variantLabel'] if item['variantLabel'] else ''),q=item['quantity'],v=item['unitPrice'],a=item['quantity']*item['unitPrice']))
        db.session.commit(); return redirect(url_for('receptionist.billing_online_detail',invoice_id=iid))
    except (ValueError,SQLAlchemyError) as e:
        db.session.rollback(); flash(str(e) if isinstance(e,ValueError) else 'Không thể lập hóa đơn. Kiểm tra dữ liệu và thử lại.','warning')
    return redirect(url_for('receptionist.shop_order_detail',order_id=order_id))

def data(invoice):
    i=invoice['invoiceID']
    o=rows('SELECT o.* FROM billing.orders o JOIN billing."invoiceOrders" l USING ("orderID") WHERE l."invoiceID"=:i',i=i)[0]
    lines=rows('SELECT * FROM billing."invoiceItems" WHERE "invoiceID"=:i ORDER BY "invoiceItemID"',i=i)
    return o,lines

@receptionist_bp.get('/billing/online/<int:invoice_id>')
@role_required('RECEPTIONIST')
@permission_required("REC_BILLING_MANAGE")
def billing_online_detail(invoice_id):
    require_reception()
    found=rows("SELECT * FROM billing.invoices WHERE \"invoiceID\"=:i AND \"invoiceType\"='ONLINE' AND status='ISSUED'",i=invoice_id)
    if not found: abort(404)
    o,lines=data(found[0])
    from app.receptionist.billing_returns import invoice_adjustment_summary, RETURN_STATUS_LABELS, REFUND_STATUS_LABELS
    return render_template(
        'receptionist/billing/online_detail.html',
        invoice=found[0], order=o, lines=lines,
        adj_summary=invoice_adjustment_summary(invoice_id),
        ret_labels=RETURN_STATUS_LABELS, ref_labels=REFUND_STATUS_LABELS,
    )

def online_pdf(invoice):
    from app.receptionist.billing_pdf import make_pdf
    o,lines=data(invoice)
    return make_pdf(invoice,lines,[],online=o)
