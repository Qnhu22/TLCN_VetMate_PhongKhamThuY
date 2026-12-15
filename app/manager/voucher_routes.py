from datetime import datetime, timedelta
from decimal import Decimal, InvalidOperation
from zoneinfo import ZoneInfo
import re
from flask_login import current_user
from flask import session, abort, flash, redirect, render_template, request, url_for
from sqlalchemy.exc import IntegrityError
from app.extensions import db
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager.staff_service import lock_management
from app.manager.audit import append_event

TZ = ZoneInfo('Asia/Ho_Chi_Minh')
OPTIONS = {'kind': {'PRODUCT_PERCENT':'Tiền hàng (%)','PRODUCT_FIXED':'Tiền hàng (đ)','SHIPPING_PERCENT':'Phí ship (%)','SHIPPING_FIXED':'Phí ship (đ)'}, 'scope':{'ALL':'Toàn bộ','PRODUCT':'Sản phẩm','CATEGORY':'Danh mục'}, 'audience':{'ALL':'Tất cả','FIRST_ORDER':'Đơn đầu tiên'}, 'payment':{'ALL':'Tất cả','COD':'COD','SEPAY':'SePay'}, 'fulfillment':{'ALL':'Tất cả','PICKUP':'Tại phòng khám','DELIVERY':'Giao hàng'}}
DATES = ('collectFrom','collectUntil','validFrom','validUntil')
STATES = {'DISABLED':'Ngừng áp dụng','EXPIRED':'Hết hạn','SOLD_OUT':'Hết lượt','UPCOMING':'Chưa đến ngày dùng','ACTIVE':'Đang áp dụng'}
FIELDS = ('code','name','description','value','maxDiscount','minSubtotal','usageLimit','perOwnerLimit',*DATES,*OPTIONS,'isPublic','isActive')

def sql(s, **p): return db.session.execute(db.text(s),p)

def rows(vid=None):
    return [dict(r) for r in sql('''SELECT v.*, now() AS at,
    (SELECT count(*) FROM billing."ownerVouchers" c WHERE c."voucherID"=v."voucherID") AS collected,
    (SELECT count(*) FROM billing."shopOrderVouchers" u WHERE u."voucherID"=v."voucherID" AND status='USED') AS used,
    (SELECT count(*) FROM billing."shopOrderVouchers" u WHERE u."voucherID"=v."voucherID" AND status='RESERVED') AS held,
    (SELECT count(*) FROM billing."shopOrderVouchers" u WHERE u."voucherID"=v."voucherID") AS history
    FROM billing."shopVouchers" v WHERE (:vid IS NULL OR v."voucherID"=:vid) ORDER BY v."voucherID" DESC'''.replace(':vid IS NULL','CAST(:vid AS bigint) IS NULL'),vid=vid).mappings()]

def state(v):
    if not v['isActive']: return 'DISABLED'
    if v['at']>=v['validUntil']: return 'EXPIRED'
    if v['used']+v['held']>=v['usageLimit']: return 'SOLD_OUT'
    if v['at']<v['validFrom']: return 'UPCOMING'
    return 'ACTIVE'

def get(vid):
    found=rows(vid)
    if not found: abort(404)
    return found[0]

def targets(vid):
    return {scope:sql(f'SELECT "{key}" FROM billing."{table}" WHERE "voucherID"=:vid',vid=vid).scalars().all() for scope,table,key in [('PRODUCT','shopVoucherProducts','productID'),('CATEGORY','shopVoucherCategories','categoryID')]}

def catalog():
    return {'PRODUCT':sql('SELECT "productID" AS id, name || \' · \' || "productCode" AS label FROM inventory.products WHERE status=\'ACTIVE\' AND "isPublished" AND "isSellable" ORDER BY name').mappings().all(), 'CATEGORY':sql('SELECT "productCategoryID" AS id,name AS label FROM inventory."productCategories" WHERE "isActive" ORDER BY name').mappings().all()}

def parse(form):
    v={k:form.get(k,'').strip() for k in FIELDS}
    v['code']=v['code'].upper()
    if not re.fullmatch(r'[A-Z0-9_-]{1,40}',v['code']) or not 1<=len(v['name'])<=200 or len(v['description'])>4000: raise ValueError('Kiểm tra mã, tên và mô tả voucher.')
    for k,opts in OPTIONS.items():
        if v[k] not in opts: raise ValueError('Điều kiện áp dụng không hợp lệ.')
    try:
        for k in ('value','maxDiscount','minSubtotal','usageLimit','perOwnerLimit'):
            if k=='maxDiscount' and not v[k]: v[k]=None; continue
            n=Decimal(v[k]); limit=Decimal('999999999999.99') if k=='value' else Decimal(2147483647 if k.endswith('Limit') else 9223372036854775807)
            if not n.is_finite() or n>limit or n<(0 if k=='minSubtotal' else Decimal('.01') if k=='value' else 1) or n!=n.quantize(Decimal('.01') if k=='value' else Decimal(1)): raise ValueError()
            v[k]=n if k=='value' else int(n)
        for k in DATES: v[k]=datetime.fromisoformat(v[k]).replace(tzinfo=TZ)
    except (ValueError,InvalidOperation,OverflowError): raise ValueError('Số tiền, giới hạn hoặc thời gian không hợp lệ.')
    if not (v['collectFrom']<v['collectUntil']<=v['validUntil'] and v['validFrom']<v['validUntil']): raise ValueError('Kiểm tra thứ tự các mốc thời gian.')
    if v['perOwnerLimit']>v['usageLimit']: raise ValueError('Lượt mỗi khách không vượt tổng lượt.')
    if v['kind'].endswith('PERCENT') and v['value']>100 or v['kind'].endswith('FIXED') and v['value']!=int(v['value']): raise ValueError('Phần trăm tối đa 100; giảm cố định phải là số nguyên đồng.')
    if v['kind'].startswith('SHIPPING') and v['fulfillment']=='PICKUP' or v['fulfillment']=='PICKUP' and v['payment']!='ALL': raise ValueError('Điều kiện nhận hàng và thanh toán không tương thích.')
    for k in ('isActive','isPublic'): v[k]=form.get(k)=='1'
    return v

def audit(v): return {k:v[k] for k in FIELDS if k!='description'}

@manager_bp.get('/vouchers')
@manager_required('QLPK_VOUCHER_VIEW')
def voucher_list():
    all_rows=rows(); q=request.args.get('q','').strip().casefold(); st=request.args.get('state',''); kind=request.args.get('kind','')
    for v in all_rows: v['state']=state(v)
    filtered=[v for v in all_rows if (not q or q in (v['code']+' '+v['name']).casefold()) and (not st or st==v['state']) and (not kind or kind==v['kind'])]
    page=max(1,request.args.get('page',1,type=int)); pages=max(1,(len(filtered)+19)//20); page=min(page,pages)
    return render_template('manager/voucher_list.html', vouchers=filtered[(page-1)*20:page*20], total=len(all_rows), active=sum(v['state']=='ACTIVE' for v in all_rows), held=sum(v['held'] for v in all_rows), used=sum(v['used'] for v in all_rows), options=OPTIONS, states=STATES,page=page,pages=pages,q=q,st=st,kind=kind)

@manager_bp.get('/vouchers/<int:vid>')
@manager_required('QLPK_VOUCHER_VIEW')
def voucher_detail(vid):
    v=get(vid); v['state']=state(v)
    q=request.args.get('q','').strip()[:200]; st=request.args.get('usage_state','')
    if st not in ('USED','RESERVED','RELEASED'): st=''
    base=''' FROM billing."shopOrderVouchers" u JOIN billing.orders o ON o."orderID"=u."orderID"
    JOIN medical."ownerProfiles" op ON op."ownerID"=u."ownerID" JOIN auth.users au ON au."userID"=op."userID"
    WHERE u."voucherID"=:vid AND (:st='' OR u.status=:st)
    AND (:q='' OR strpos(lower(concat(o."orderCode",' ',o."orderID",' ',au."fullName")),lower(:q))>0)'''
    params=dict(vid=vid,st=st,q=q)
    total=sql('SELECT count(*)'+base,**params).scalar_one(); pages=max(1,(total+19)//20)
    page=min(pages,max(1,request.args.get('page',1,type=int)))
    usage=sql('''SELECT u."orderID",u.status,u.discount,u."createdAt",o."orderCode",o.status AS order_status,
    o."createdAt" AS order_at,au."fullName" AS owner_name,
    (SELECT sum(i.quantity*i."unitPrice") FROM billing."orderItems" i WHERE i."orderID"=o."orderID") AS subtotal'''+base+' ORDER BY u."createdAt" DESC,u."orderID" DESC LIMIT 20 OFFSET :offset',offset=(page-1)*20,**params).mappings().all()
    from app.models.audit_event import AuditEvent
    events=db.session.scalars(db.select(AuditEvent).where(AuditEvent.entityType=='SHOP_VOUCHER',AuditEvent.entityID==vid).order_by(AuditEvent.createdAt.desc(),AuditEvent.eventID.desc()).limit(100)).all()
    actor_ids={e.actorUserID for e in events}
    from app.models.user import User
    actors={u.userID:u.fullName for u in db.session.scalars(db.select(User).where(User.userID.in_(actor_ids))).all()}
    return render_template('manager/voucher_detail.html',v=v,usage=usage,options=OPTIONS,states=STATES,dates=DATES,selected=targets(vid),tz=TZ,saved_draft=session.pop('vmv_saved_draft',None),q=q,st=st,page=page,pages=pages,total=total,events=events,actors=actors)

@manager_bp.route('/vouchers/new',methods=['GET','POST'])
@manager_bp.route('/vouchers/<int:vid>/edit',methods=['GET','POST'])
@manager_required('QLPK_VOUCHER_MANAGE')
def voucher_edit(vid=None):
    if not current_user.has_permission('QLPK_VOUCHER_VIEW'): abort(403)
    if request.method=='POST': lock_management()
    old=get(vid) if vid else None
    if vid and request.method=='POST':
        sql('SELECT "voucherID" FROM billing."shopVouchers" WHERE "voucherID"=:vid FOR UPDATE',vid=vid)
        old=get(vid)
    locked=bool(old and (old['collected'] or old['history']))
    if locked:
        if request.method=='POST':
            if request.form.get('release_only')!='1':
                flash('Điều kiện đã khóa. Hãy tải lại form và chỉ thay đổi trạng thái.','error')
            else:
                try:
                    active=request.form.get('isActive')=='1'
                    change_status(old,active,request.form.get('reason','').strip())
                    db.session.commit(); flash('Đã lưu trạng thái voucher.','success')
                    return redirect(url_for('manager.voucher_detail',vid=vid))
                except (ValueError,IntegrityError) as exc:
                    db.session.rollback(); flash(str(exc) if isinstance(exc,ValueError) else 'Không thể lưu trạng thái.','error')
        return render_template('manager/voucher_release.html',v=old,states=STATES,state=state(old))
    draft_key=f"vmv:v3:{current_user.get_id()}:{vid or 'new'}"
    choices=catalog(); selected=targets(vid) if vid else {'PRODUCT':[],'CATEGORY':[]}
    now=datetime.now(TZ).replace(second=0,microsecond=0)
    v=dict(old) if old else dict(code='',name='',description='',kind='PRODUCT_PERCENT',value='',maxDiscount='',minSubtotal=0,usageLimit=100,perOwnerLimit=1,audience='ALL',scope='ALL',payment='ALL',fulfillment='ALL',isPublic=True,isActive=False,collectFrom=now,validFrom=now,collectUntil=now+timedelta(days=30),validUntil=now+timedelta(days=30))
    for k in DATES: v[k]=v[k].astimezone(TZ).strftime('%Y-%m-%dT%H:%M')
    if request.method=='POST':
        try:
            data=parse(request.form); scope=data['scope']; ids=[]
            reason=request.form.get('reason','').strip()
            changed=bool(old and old['isActive']!=data['isActive'])
            if len(reason)>500 or ((changed or (not old and data['isActive'])) and not reason): raise ValueError('Nhập lý do thay đổi trạng thái (tối đa 500 ký tự).')
            if data['isActive'] and data['validUntil']<=datetime.now(TZ): raise ValueError('Voucher đã hết hạn.')
            if scope!='ALL':
                ids=list(set(map(int,request.form.getlist(scope))))
                if not ids or not set(ids)<= {r['id'] for r in choices[scope]}: raise ValueError('Chọn phạm vi áp dụng hợp lệ.')
            if old:
                sql('UPDATE billing."shopVouchers" SET '+','.join(f'"{k}"=:{k}' for k in FIELDS)+' WHERE "voucherID"=:vid',vid=vid,**data)
            else:
                vid=sql('INSERT INTO billing."shopVouchers" ('+','.join(f'"{k}"' for k in FIELDS)+') VALUES ('+','.join(':'+k for k in FIELDS)+') RETURNING "voucherID"',**data).scalar_one()
            for s,table,key in [('PRODUCT','shopVoucherProducts','productID'),('CATEGORY','shopVoucherCategories','categoryID')]:
                sql(f'DELETE FROM billing."{table}" WHERE "voucherID"=:vid',vid=vid)
                if scope==s:
                    for target in ids: sql(f'INSERT INTO billing."{table}" ("voucherID","{key}") VALUES (:vid,:target)',vid=vid,target=target)
            append_event('UPDATE' if old else 'CREATE','SHOP_VOUCHER',vid,before=audit(old) if old else None,after=audit(data),reason=reason or 'Cập nhật cấu hình voucher')
            if changed: append_event('STATUS_CHANGE','SHOP_VOUCHER',vid,before={'isActive':old['isActive']},after={'isActive':data['isActive']},reason=reason)
            db.session.commit(); session['vmv_saved_draft']=draft_key; flash('Đã lưu voucher.','success'); return redirect(url_for('manager.voucher_detail',vid=vid))
        except (ValueError,IntegrityError) as exc:
            db.session.rollback(); flash(str(exc) if isinstance(exc,ValueError) else 'Mã đã tồn tại hoặc dữ liệu không hợp lệ.','error')
            v=dict(request.form); v.update(isActive=request.form.get('isActive')=='1',isPublic=request.form.get('isPublic')=='1'); selected={s:request.form.getlist(s,type=int) for s in ('PRODUCT','CATEGORY')}
    existing_codes=sql('SELECT code FROM billing."shopVouchers"').scalars().all()
    return render_template('manager/voucher_edit.html',v=v,options=OPTIONS,dates=DATES,choices=choices,selected=selected,editing=bool(old),existing_codes=existing_codes,original_code=old['code'] if old else '',draft_key=draft_key,posted=request.method=='POST',original_active=bool(old and old['isActive']))

def change_status(v,active,reason):
    if active==v['isActive']: return
    if not reason or len(reason)>500: raise ValueError('Nhập lý do thay đổi trạng thái (tối đa 500 ký tự).')
    if active and v['at']>=v['validUntil']: raise ValueError('Voucher đã hết hạn.')
    sql('UPDATE billing."shopVouchers" SET "isActive"=:active WHERE "voucherID"=:vid',active=active,vid=v['voucherID'])
    append_event('STATUS_CHANGE','SHOP_VOUCHER',v['voucherID'],before={'isActive':v['isActive']},after={'isActive':active},reason=reason)
