from app.auth.decorators import permission_required, permission_if_authenticated
from flask import abort, jsonify, render_template, redirect, url_for, request
from flask_login import current_user, login_required
from app.extensions import db
from app.shop import shop_bp
from app.shop.cart import owner
from app.auth.csrf import get_activation_csrf_token, validate_activation_csrf
from app.shop.voucher_rules import collect_status


def cards(oid=None, mine=False):
    rows = db.session.execute(db.text('''SELECT v.*, now() AS at, ov."collectedAt",
      (SELECT count(*) FROM billing."shopOrderVouchers" u WHERE u."voucherID"=v."voucherID" AND u.status IN ('USED','RESERVED')) AS taken,
      (SELECT count(*) FROM billing."shopOrderVouchers" u WHERE u."voucherID"=v."voucherID" AND u."ownerID"=:oid AND u.status='USED') AS used,
      (SELECT count(*) FROM billing."shopOrderVouchers" u WHERE u."voucherID"=v."voucherID" AND u."ownerID"=:oid AND u.status='RESERVED') AS held
      FROM billing."shopVouchers" v LEFT JOIN billing."ownerVouchers" ov ON ov."voucherID"=v."voucherID" AND ov."ownerID"=:oid
      WHERE (CAST(:mine AS boolean) AND ov."ownerID" IS NOT NULL) OR (NOT CAST(:mine AS boolean) AND v."isPublic" AND v."isActive" AND now()>=v."collectFrom" AND now()<v."collectUntil" AND now()<v."validUntil")
      ORDER BY v."validUntil",v."voucherID"'''),dict(oid=oid,mine=mine)).mappings()
    result=[]
    for row in rows:
        v=dict(row); at=v['at']; collected=v['collectedAt'] is not None
        state=collect_status(v,at,collected)
        if v['isActive'] and at<v['validUntil']:
            if v['used']>=v['perOwnerLimit']: state='USED'
            elif v['used']+v['held']>=v['perOwnerLimit']: state='HELD'
            elif v['taken']>=v['usageLimit']: state='SOLD_OUT'
            elif collected: state='UPCOMING' if at<v['validFrom'] else 'AVAILABLE'
        v['state']=state; result.append(v)
    return result


def viewer():
    return owner() if current_user.is_authenticated and current_user.status=='ACTIVE' and current_user.has_role('PET_OWNER') else None

@shop_bp.get('/vouchers')
def vouchers():
    return render_template('shop/vouchers.html', vouchers=cards(viewer()), mine=False, voucher_owner=viewer(), voucher_csrf=get_activation_csrf_token(), tab='all')

@shop_bp.get('/vouchers/mine')
@login_required
@permission_required("OWNER_SHOP_VOUCHER_MANAGE")
def my_vouchers():
    oid=owner(); tab=request.args.get('tab','all')
    groups={'all':None,'available':{'AVAILABLE','UPCOMING','HELD'},'used':{'USED'},'expired':{'EXPIRED','DISABLED','SOLD_OUT'}}
    if tab not in groups: abort(400)
    items=cards(oid,True)
    return render_template('shop/vouchers.html', vouchers=[v for v in items if groups[tab] is None or v['state'] in groups[tab]],mine=True,voucher_owner=oid,voucher_csrf=get_activation_csrf_token(),tab=tab)

@shop_bp.post('/vouchers/<int:vid>/collect')
@login_required
@permission_required("OWNER_SHOP_VOUCHER_MANAGE")
def collect_voucher(vid):
    wants_json = (
        request.headers.get('X-Requested-With') == 'XMLHttpRequest'
        or 'application/json' in (request.headers.get('Accept') or '')
    )
    oid=owner(); validate_activation_csrf()
    db.session.execute(db.text('SELECT pg_advisory_xact_lock(22093,2)'))
    v=db.session.execute(db.text('SELECT *, now() AS at FROM billing."shopVouchers" WHERE "voucherID"=:vid FOR UPDATE'),dict(vid=vid)).mappings().first()
    if not v or not v['isPublic']:
        if wants_json:
            return jsonify(ok=False, message='Không tìm thấy voucher.'), 404
        abort(404)
    existing=db.session.execute(db.text('SELECT 1 FROM billing."ownerVouchers" WHERE "ownerID"=:oid AND "voucherID"=:vid'),dict(oid=oid,vid=vid)).first()
    if not existing:
        if collect_status(v,v['at'])!='COLLECTABLE':
            msg = 'Voucher không còn trong thời gian thu thập.'
            if wants_json:
                return jsonify(ok=False, message=msg), 409
            abort(409,description=msg)
        count=db.session.execute(db.text('SELECT count(*) FROM billing."shopOrderVouchers" WHERE "voucherID"=:vid AND status IN (\'USED\',\'RESERVED\')'),dict(vid=vid)).scalar_one()
        if count>=v['usageLimit']:
            msg = 'Voucher đã hết lượt sử dụng.'
            if wants_json:
                return jsonify(ok=False, message=msg), 409
            abort(409,description=msg)
        db.session.execute(db.text('INSERT INTO billing."ownerVouchers" ("ownerID","voucherID") VALUES (:oid,:vid) ON CONFLICT DO NOTHING'),dict(oid=oid,vid=vid))
    db.session.commit()
    if wants_json:
        status_text = 'Đã thu thập' if v['at'] >= v['validFrom'] else 'Chưa đến ngày dùng'
        return jsonify(ok=True, voucherID=vid, status_text=status_text)
    return redirect(url_for('main.home')+'#shop-vouchers' if request.form.get('origin')=='home' else url_for('shop.vouchers'))
