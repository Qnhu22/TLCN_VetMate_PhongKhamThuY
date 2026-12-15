"""Read-only management reports and XLSX downloads; no schema changes."""
from math import ceil
from datetime import date,datetime
from decimal import Decimal
from types import SimpleNamespace
from flask import abort,render_template,request,Response,url_for
from flask_login import current_user
from app.manager import manager_bp
from app.manager.policies import manager_required
from app.manager import reporting as report
from app.manager.report_excel import export


def parsed(kind=None):
    try:return report.filters(request.args,kind)
    except ValueError as exc:abort(400,description=str(exc))


def read(kind,f):
    if kind not in report.KINDS:abort(404)
    try:return report.run(kind,f)
    except ValueError as exc:abort(400,description=str(exc))


def filter_text(f,kind):
    parts=[f'Nhóm: {dict(day="ngày",month="tháng",year="năm")[f.group]}']
    fields={'appointments':('doctor','service','status'),'visits':('doctor','service','status'),
        'services':('category','service','sort'),'stock':('category','product','product_kind','alert','warning'),'revenue':('method',),'reconciliation':()}.get(kind,('shop_method',))
    labels=dict(shop_method='Phương thức thu Shop',doctor='Bác sĩ ID',service='Dịch vụ ID',status='Trạng thái',category='Nhóm ID',product='Sản phẩm ID',
        product_kind='Loại sản phẩm',alert='Cảnh báo',warning='Ngưỡng hạn dùng (ngày)',method='Phương thức',sort='Sắp xếp')
    for field in fields:
        value=getattr(f,field)
        if value is not None and value!='':parts.append(f'{labels[field]}: {value}')
    return ' · '.join(parts)


@manager_bp.get('/reports')
@manager_required('QLPK_REPORT_VIEW')
def reports():
    f=parsed()
    return render_template('manager/reports.html',kinds=report.KINDS,filters=f)


@manager_bp.get('/reports/<kind>')
@manager_required('QLPK_REPORT_VIEW')
def report_detail(kind):
    if kind not in report.KINDS:abort(404)
    f=parsed(kind);data=read(kind,f)
    try:page=int(request.args.get('page','1'))
    except ValueError:abort(400)
    per_page=10
    total=len(data['rows']);pages=max(1,ceil(total/per_page));page=min(max(page,1),pages)
    pager=SimpleNamespace(total=total,page=page,pages=pages,items=data['rows'][(page-1)*per_page:page*per_page])
    args=request.args.to_dict();args.pop('page',None)
    links={n:url_for('manager.report_detail',kind=kind,**dict(args,page=n)) for n in (page-1,page+1) if 1<=n<=pages}
    export_url=url_for('manager.report_export',kind=kind,**args)
    return render_template('manager/report_detail.html',kind=kind,title=report.KINDS[kind],report=data,filters=f,kinds=report.KINDS,
        pagination=pager,page_links=links,export_url=export_url,report_statuses=report.STATUSES,
        product_links={row[0]:url_for('manager.report_detail',kind=kind,**dict(args,product=data.get('product_ids',{})[row[0]])) for row in data['rows']} if kind=='stock' else {},
        service_links={row[0]:url_for('manager.report_detail',kind=kind,**dict(args,service=row[0])) for row in data['rows']} if kind=='services' else {},**report.choices(kind))


@manager_bp.get('/reports/<kind>/export')
@manager_required('QLPK_REPORT_VIEW')
def report_export(kind):
    if not current_user.has_permission('QLPK_REPORT_EXPORT'):abort(403)
    if kind not in report.KINDS:abort(404)
    f=parsed(kind);data=read(kind,f)
    if not data['available']:abort(503,description=data['error'])
    try:content=export(data,report.KINDS[kind],f'Từ {f.first:%d/%m/%Y} đến {f.last:%d/%m/%Y}',filter_text(f,kind))
    except ValueError as exc:abort(400,description=str(exc))
    response=Response(content,mimetype='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    response.headers['Content-Disposition']=f'attachment; filename="vetmate-{kind}-{f.first}-{f.last}.xlsx"'
    response.headers['Cache-Control']='no-store'
    response.headers['X-Content-Type-Options']='nosniff'
    return response

@manager_bp.app_template_filter('report_value')
def report_value(value):
    if value is None:return '—'
    if isinstance(value,(date,datetime)):return value.strftime('%d/%m/%Y')
    if isinstance(value,Decimal):return format(value,',.3f').rstrip('0').rstrip('.').replace(',','_').replace('.',',').replace('_','.')
    if isinstance(value,int):return format(value,',').replace(',','.')
    return str(value)
