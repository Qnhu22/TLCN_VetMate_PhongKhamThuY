"""UC57–61 read-only queries over existing tables. No schema creation or writes."""
from datetime import date,datetime,time,timedelta,timezone
from decimal import Decimal
from types import SimpleNamespace
from zoneinfo import ZoneInfo
from flask import current_app
from sqlalchemy import inspect,union_all,MetaData,Table,Column,Numeric,DateTime,String,BigInteger
from sqlalchemy.exc import SQLAlchemyError
from app.extensions import db
from app.models import (Appointment,MedicalVisit,VisitVeterinarian,DiagnosticOrder,Service,ServiceCategory,
    Veterinarian,ClinicStaff,User,Product,ProductCategory,MedicineProfile,ProductBatch,InventoryTransaction)

LOCAL=ZoneInfo('Asia/Ho_Chi_Minh')
LIMIT=5000
KINDS={'appointments':'Thống kê lịch khám','services':'Thống kê dịch vụ','stock':'Báo cáo tồn kho',
       'revenue':'Báo cáo doanh thu','reconciliation':'Đối soát thanh toán','visits':'Giám sát ca khám',
       'shop_revenue':'Shop – Thu chi bán hàng','shop_products':'Shop – Sản phẩm bán ra','shop_vouchers':'Shop – Hiệu quả voucher'}
STATUSES={'PENDING':'Chờ xác nhận','CONFIRMED':'Đã xác nhận','CHECKED_IN':'Đã đến',
          'IN_PROGRESS':'Đang khám','COMPLETED':'Hoàn tất','CANCELLED':'Đã hủy','NO_SHOW':'Không đến'}

class SourceUnavailable(Exception):pass


def today():return datetime.now(LOCAL).date()


def filters(args,kind=None):
    try:
        first=date.fromisoformat(args.get('from') or today().replace(day=1).isoformat())
        last=date.fromisoformat(args.get('to') or today().isoformat())
        if first>last or (last-first).days>3660:raise ValueError
        start=datetime.combine(first,time.min,LOCAL).astimezone(timezone.utc)
        end=datetime.combine(last+timedelta(days=1),time.min,LOCAL).astimezone(timezone.utc)
        group=args.get('group','day')
        if group not in ('day','month','year'):raise ValueError
        values=dict(first=first,last=last,start=start,end=end,group=group)
        for field in ('doctor','service','category','product'):
            raw=args.get(field,'');key=int(raw) if raw else None
            if key is not None and not 0<key<=9223372036854775807:raise ValueError
            values[field]=key
        values['status']=args.get('status','')
        if kind=='appointments' and values['status'] not in ('',*STATUSES):raise ValueError
        if kind=='visits' and values['status'] not in ('','DRAFT','COMPLETED'):raise ValueError
        values['shop_method']=args.get('shop_method','')
        if values['shop_method'] not in ('','CASH','TRANSFER','COD'):raise ValueError
        values['method']=args.get('method','')
        if values['method'] not in ('','CASH','BANK_TRANSFER','CARD','OTHER','COD'):raise ValueError
        values['sort']=args.get('sort','usage')
        if values['sort'] not in ('usage','name'):raise ValueError
        values['product_kind']=args.get('product_kind','')
        if values['product_kind'] not in ('','medicine','goods'):raise ValueError
        values['alert']=args.get('alert','')
        if values['alert'] not in ('','LOW','EXPIRED','SOON'):raise ValueError
        warning=args.get('warningDays','')
        values['warning']=int(warning) if warning else None
        if values['warning'] is not None and not 0<=values['warning']<=365:raise ValueError
        if values['alert']=='SOON' and values['warning'] is None:raise ValueError
        return SimpleNamespace(**values)
    except (ValueError,OverflowError):
        raise ValueError('Bộ lọc không hợp lệ: kiểm tra ngày (tối đa 10 năm), mã, trạng thái và ngưỡng cảnh báo 0–365 ngày.')


def require(model,*columns):
    table=model.__table__;probe=inspect(db.session.connection())
    if not probe.has_table(table.name,schema=table.schema) or not set(columns)<={c['name'] for c in probe.get_columns(table.name,schema=table.schema)}:
        raise SourceUnavailable('Chưa có nguồn dữ liệu phù hợp cho báo cáo này.')


def bucket(column,f,utc=False):
    if db.session.get_bind().dialect.name=='postgresql':
        local=db.func.timezone('Asia/Ho_Chi_Minh',column) if utc else column
        return db.func.to_char(local,{'day':'YYYY-MM-DD','month':'YYYY-MM','year':'YYYY'}[f.group])
    pattern={'day':'%Y-%m-%d','month':'%Y-%m','year':'%Y'}[f.group]
    return db.func.strftime(pattern,column,'+7 hours') if utc else db.func.strftime(pattern,column)


def rows(query):
    data=db.session.execute(query.limit(LIMIT+1)).all()
    if len(data)>LIMIT:raise ValueError('Báo cáo vượt 5.000 dòng. Chọn khoảng thời gian ngắn hơn hoặc thu hẹp bộ lọc.')
    return [tuple(row) for row in data]


def result(headers,data,summary=(),series=(),note='',secondary=None):
    if len(data)+(len(secondary['rows']) if secondary else 0)>LIMIT:
        raise ValueError('Báo cáo vượt 5.000 dòng dữ liệu. Thu hẹp khoảng thời gian hoặc bộ lọc.')
    return dict(available=True,headers=headers,rows=data,summary=list(summary),series=list(series),note=note,
        secondary=secondary,error=None,generated=datetime.now(LOCAL))


def appointments(f):
    require(Appointment,'appointmentID','scheduledDate','status','veterinarianID','serviceID')
    period=bucket(Appointment.scheduledDate,f)
    query=db.select(period,Appointment.status,db.func.count()).where(Appointment.scheduledDate.between(f.first,f.last))
    if f.doctor:query=query.where(Appointment.veterinarianID==f.doctor)
    if f.service:query=query.where(Appointment.serviceID==f.service)
    if f.status:query=query.where(Appointment.status==f.status)
    data=rows(query.group_by(period,Appointment.status).order_by(period,Appointment.status))
    counts={key:0 for key in STATUSES}
    for day,status,count in data:counts[status]=counts.get(status,0)+count
    return result(['Kỳ','Trạng thái','Số lịch'],[(day,STATUSES.get(status,status),count) for day,status,count in data],
        [('Tổng lịch theo bộ lọc',sum(counts.values())),('Lịch COMPLETED',counts['COMPLETED']),('Lịch CANCELLED',counts['CANCELLED']),('Lịch NO_SHOW',counts['NO_SHOW'])],
        [(label,counts[key]) for key,label in STATUSES.items()],
        'Theo ngày hẹn. PENDING/CONFIRMED không được tính là đã khám; COMPLETED là trạng thái lịch hẹn, không phải doanh thu.')


def service_events():
    require(MedicalVisit,'visitID','appointmentID','completedAt','status')
    require(Appointment,'appointmentID','serviceID')
    require(DiagnosticOrder,'diagnosticOrderID','visitID','serviceID','performedAt','status')
    primary=db.select(Appointment.serviceID.label('serviceID'),MedicalVisit.completedAt.label('at')).join(MedicalVisit,
        MedicalVisit.appointmentID==Appointment.appointmentID).where(MedicalVisit.status=='COMPLETED',MedicalVisit.completedAt.is_not(None))
    diagnostic=db.select(DiagnosticOrder.serviceID.label('serviceID'),DiagnosticOrder.performedAt.label('at')).where(
        DiagnosticOrder.status=='COMPLETED',DiagnosticOrder.performedAt.is_not(None))
    return union_all(primary,diagnostic).subquery()


def services(f):
    require(Service,'serviceID','categoryID','name');require(ServiceCategory,'categoryID','name')
    events=service_events();period=bucket(events.c.at,f,True)
    query=db.select(Service.serviceID,Service.name,ServiceCategory.name,db.func.count().label('uses')).select_from(events).join(
        Service,Service.serviceID==events.c.serviceID).join(ServiceCategory,ServiceCategory.categoryID==Service.categoryID).where(events.c.at>=f.start,events.c.at<f.end)
    timeline=db.select(period,db.func.count()).select_from(events).join(Service,Service.serviceID==events.c.serviceID).where(events.c.at>=f.start,events.c.at<f.end)
    if f.category:query=query.where(Service.categoryID==f.category);timeline=timeline.where(Service.categoryID==f.category)
    if f.service:query=query.where(Service.serviceID==f.service);timeline=timeline.where(Service.serviceID==f.service)
    query=query.group_by(Service.serviceID,Service.name,ServiceCategory.name)
    query=query.order_by(Service.name,Service.serviceID) if f.sort=='name' else query.order_by(db.desc('uses'),Service.serviceID)
    data=rows(query);trend=rows(timeline.group_by(period).order_by(period))
    return result(['ID dịch vụ','Dịch vụ','Nhóm','Số lượt'],data,[('Số dịch vụ có sử dụng',len(data)),('Tổng lượt sử dụng',sum(row[3] for row in data))],
        [(row[1],row[3]) for row in data[:10]],
        'Một lượt dịch vụ chính cho mỗi ca COMPLETED có lịch hẹn; thêm một lượt cho mỗi chỉ định COMPLETED. Tính theo thời điểm hoàn tất (giờ Việt Nam), không theo lịch đặt hoặc giá danh mục. Chỉ phản ánh nguồn dịch vụ đã được ghi nhận.',
        dict(headers=['Kỳ','Số lượt thực hiện'],rows=trend))


def visits(f):
    for model,cols in ((MedicalVisit,('visitID','visitCode','visitDate','status','appointmentID')),
        (VisitVeterinarian,('visitID','veterinarianID','participationRole')),(Appointment,('appointmentID','serviceID')),
        (Veterinarian,('veterinarianID','staffID')),(ClinicStaff,('staffID','userID')),(User,('userID','fullName')),(Service,('serviceID','name'))):require(model,*cols)
    query=db.select(MedicalVisit.visitCode,MedicalVisit.visitDate,MedicalVisit.status,User.fullName,Service.name).outerjoin(VisitVeterinarian,
        db.and_(VisitVeterinarian.visitID==MedicalVisit.visitID,VisitVeterinarian.participationRole=='PRIMARY')).outerjoin(Veterinarian,
        Veterinarian.veterinarianID==VisitVeterinarian.veterinarianID).outerjoin(ClinicStaff,ClinicStaff.staffID==Veterinarian.staffID).outerjoin(
        User,User.userID==ClinicStaff.userID).outerjoin(Appointment,Appointment.appointmentID==MedicalVisit.appointmentID).outerjoin(
        Service,Service.serviceID==Appointment.serviceID).where(MedicalVisit.visitDate.between(f.first,f.last))
    if f.doctor:query=query.where(VisitVeterinarian.veterinarianID==f.doctor)
    if f.service:query=query.where(Appointment.serviceID==f.service)
    if f.status:query=query.where(MedicalVisit.status==f.status)
    data=rows(query.order_by(MedicalVisit.visitDate.desc(),MedicalVisit.visitID.desc()))
    completed=sum(row[2]=='COMPLETED' for row in data)
    return result(['Mã ca','Ngày khám','Trạng thái','Bác sĩ chính','Dịch vụ chính'],data,
        [('Số ca theo bộ lọc',len(data)),('Ca hoàn tất',completed),('Ca đang mở',len(data)-completed)],
        [('Hoàn tất',completed),('Đang mở',len(data)-completed)],
        'Theo ngày khám và bác sĩ PRIMARY. Chỉ hiển thị dữ liệu vận hành, không công bố bệnh án, chẩn đoán hoặc đơn thuốc.')


def clinic_revenue(f):
    probe=inspect(db.session.connection())
    required={'paymentID','amount','status','paidAt','paymentMethod','invoiceID'}
    if not probe.has_table('payments',schema='billing'):
        raise SourceUnavailable('Chưa tích hợp thanh toán. Chưa có nguồn báo cáo doanh thu thực thu.')
    if not probe.has_table('invoices',schema='billing') or 'invoiceID' not in {c['name'] for c in probe.get_columns('invoices',schema='billing')}:
        raise SourceUnavailable('Chưa tích hợp thanh toán: thiếu nguồn hóa đơn để đối chiếu giao dịch.')
    cols={c['name']:c['type'] for c in probe.get_columns('payments',schema='billing')}
    if (not required<=cols.keys() or not isinstance(cols['amount'],Numeric) or cols['amount'].scale!=2
        or not isinstance(cols['paidAt'],DateTime) or (db.session.get_bind().dialect.name=='postgresql' and not cols['paidAt'].timezone)):
        raise SourceUnavailable('Chưa tích hợp thanh toán: nguồn hiện có chưa khớp hợp đồng số tiền, trạng thái và thời điểm thanh toán.')
    # A local read-only SQL projection, not an ORM model, migration or table creation.
    payment=Table('payments',MetaData(),Column('paymentID',BigInteger),Column('invoiceID',BigInteger),Column('amount',Numeric(14,2)),
        Column('status',String),Column('paidAt',DateTime(timezone=True)),Column('paymentMethod',String),schema='billing')
    invoice=Table('invoices',MetaData(),Column('invoiceID',BigInteger),schema='billing')
    invoice_exists=db.exists(db.select(1).select_from(invoice).where(invoice.c.invoiceID==payment.c.invoiceID))
    invalid=db.session.scalar(db.select(db.exists(db.select(1).select_from(payment).where(payment.c.status=='SUCCESS',
        db.or_(payment.c.paidAt.is_(None),payment.c.amount.is_(None),payment.c.amount<=0,payment.c.paymentMethod.is_(None),
            payment.c.paymentMethod.notin_(('CASH','BANK_TRANSFER','CARD','OTHER')),~invoice_exists)))))
    if invalid:raise SourceUnavailable('Dữ liệu thanh toán SUCCESS thiếu thời điểm, số tiền hợp lệ hoặc hóa đơn tham chiếu; cần đối chiếu trước khi báo cáo.')
    period=bucket(payment.c.paidAt,f,True)
    query=db.select(period,payment.c.paymentMethod,db.func.count(),db.func.sum(payment.c.amount)).where(
        payment.c.status=='SUCCESS',payment.c.paidAt>=f.start,payment.c.paidAt<f.end)
    if f.method:query=query.where(payment.c.paymentMethod==f.method)
    data=rows(query.group_by(period,payment.c.paymentMethod).order_by(period,payment.c.paymentMethod))
    total=sum((Decimal(row[3]) for row in data),Decimal(0))
    if not total.is_finite():raise SourceUnavailable('Số tiền thanh toán không hợp lệ; chưa thể tổng hợp doanh thu.')
    return result(['Kỳ','Phương thức','Số giao dịch','Thực thu (đ)'],data,
        [('Thực thu (đ)',total),('Thanh toán SUCCESS',sum(row[2] for row in data))],[(f'{r[0]} · {r[1]}',r[3]) for r in data],
        'Chỉ cộng Payment.amount có status SUCCESS theo paidAt, giờ Việt Nam. Bao gồm các lần thanh toán từng phần thực tế; không cộng hóa đơn chưa thu, không lấy giá dịch vụ hiện tại. Chưa trừ hoàn tiền nếu module thanh toán chưa có nghiệp vụ đó.')


def revenue(f):
    from app.manager.billing_reporting import revenue as billing_revenue
    return billing_revenue(f)


def stock(f):
    for model,cols in ((Product,('productID','productCode','name','unit','categoryID','minimumStock','status')),
        (ProductCategory,('productCategoryID','isActive')),(MedicineProfile,('productID',)),
        (ProductBatch,('batchID','productID','lotNumber','receivedAt','expiryDate','status')),(InventoryTransaction,('batchID','quantityChange','createdAt'))):require(model,*cols)
    t=InventoryTransaction;q=t.quantityChange;during=db.and_(t.createdAt>=f.start,t.createdAt<f.end)
    aggregate=db.select(t.batchID,db.func.sum(q).label('book'),
        db.func.sum(db.case((t.createdAt<f.start,q),else_=0)).label('opening'),
        db.func.sum(db.case((db.and_(during,q>0),q),else_=0)).label('incoming'),
        db.func.sum(db.case((db.and_(during,q<0),-q),else_=0)).label('outgoing'),
        db.func.sum(db.case((t.createdAt<f.end,q),else_=0)).label('closing')).group_by(t.batchID).subquery()
    book=db.func.coalesce(aggregate.c.book,0);usable=db.case((db.and_(ProductBatch.status=='ACTIVE',
        db.or_(ProductBatch.expiryDate.is_(None),ProductBatch.expiryDate>=today()),Product.status=='ACTIVE',ProductCategory.isActive.is_(True)),book),else_=0)
    expired=db.case((db.and_(book>0,ProductBatch.expiryDate<today()),1),else_=0)
    soon=db.case((db.and_(book>0,ProductBatch.expiryDate.between(today(),today()+timedelta(days=f.warning or 0))),1),else_=0)
    query=db.select(Product.productID,Product.productCode,Product.name,Product.unit,Product.minimumStock,Product.status,
        ProductCategory.isActive,db.func.coalesce(db.func.sum(aggregate.c.opening),0),db.func.coalesce(db.func.sum(aggregate.c.incoming),0),
        db.func.coalesce(db.func.sum(aggregate.c.outgoing),0),db.func.coalesce(db.func.sum(aggregate.c.closing),0),
        db.func.coalesce(db.func.sum(book),0),db.func.coalesce(db.func.sum(usable),0),db.func.sum(expired),db.func.sum(soon)).outerjoin(
        ProductBatch,ProductBatch.productID==Product.productID).outerjoin(aggregate,aggregate.c.batchID==ProductBatch.batchID).join(
        ProductCategory,ProductCategory.productCategoryID==Product.categoryID)
    if f.product:query=query.where(Product.productID==f.product)
    if f.category:query=query.where(Product.categoryID==f.category)
    has_medicine=db.exists(db.select(1).where(MedicineProfile.productID==Product.productID))
    if f.product_kind:query=query.where(has_medicine if f.product_kind=='medicine' else ~has_medicine)
    query=query.group_by(Product.productID,Product.productCode,Product.name,Product.unit,Product.minimumStock,Product.status,ProductCategory.isActive).order_by(Product.name,Product.productID)
    if f.alert=='LOW':query=query.having(Product.status=='ACTIVE',ProductCategory.isActive.is_(True),Product.minimumStock>0,db.func.coalesce(db.func.sum(usable),0)<=Product.minimumStock)
    elif f.alert=='EXPIRED':query=query.having(db.func.sum(expired)>0)
    elif f.alert=='SOON':query=query.having(db.func.sum(soon)>0)
    raw=rows(query);data=[];low_count=expired_count=soon_count=0
    for id,code,name,unit,minimum,status,category_active,opening,inc,out,closing,current,available,expired_lots,soon_lots in raw:
        low=status=='ACTIVE' and category_active and available<minimum
        if f.alert=='LOW' and not low or f.alert=='EXPIRED' and not expired_lots or f.alert=='SOON' and not soon_lots:continue
        low_count+=bool(low);expired_count+=expired_lots or 0;soon_count+=soon_lots or 0
        alerts=[]
        if low:alerts.append('Dưới mức tối thiểu')
        if expired_lots:alerts.append(f'{expired_lots} lô hết hạn')
        if f.warning is not None and soon_lots:alerts.append(f'{soon_lots} lô sắp hết hạn')
        data.append((code,name,unit,opening,inc,out,closing,current,available,'; '.join(alerts) or '—'))
    detail=None
    if f.product and data:
        detail_query=db.select(ProductBatch.lotNumber,ProductBatch.receivedAt,ProductBatch.expiryDate,ProductBatch.status,
            db.func.coalesce(aggregate.c.opening,0),db.func.coalesce(aggregate.c.incoming,0),db.func.coalesce(aggregate.c.outgoing,0),
            db.func.coalesce(aggregate.c.closing,0),book,usable).select_from(ProductBatch).join(Product,Product.productID==ProductBatch.productID).join(
            ProductCategory,ProductCategory.productCategoryID==Product.categoryID).outerjoin(aggregate,aggregate.c.batchID==ProductBatch.batchID).where(
            ProductBatch.productID==f.product).order_by(ProductBatch.expiryDate.asc().nullslast(),ProductBatch.batchID)
        lot_rows=[]
        for lot,received,*values in rows(detail_query):
            if received.tzinfo is None:received=received.replace(tzinfo=timezone.utc)
            lot_rows.append((lot,received.astimezone(LOCAL).date(),*values))
        detail=dict(title='Chi tiết tồn theo lô',headers=['Lô','Ngày nhập','Hạn dùng','Trạng thái','Đầu kỳ','Tăng','Giảm','Cuối kỳ','Tồn hiện tại','Khả dụng'],rows=lot_rows)
    output=result(['Mã','Sản phẩm','Đơn vị','Đầu kỳ','Nhập/tăng','Xuất/giảm','Cuối kỳ','Tồn sổ hiện tại','Khả dụng hiện tại','Cảnh báo'],data,
        [('Sản phẩm theo bộ lọc',len(data)),('Sản phẩm tồn thấp',low_count),('Lô còn hàng đã hết hạn',expired_count),
         ('Lô sắp hết hạn',soon_count if f.warning is not None else 'Chưa chọn ngưỡng')],(),
        'Đầu kỳ + tăng − giảm = cuối kỳ. Tăng/giảm bao gồm mọi biến động có dấu, kể cả điều chỉnh; không cộng initialQuantity. Tồn sổ/khả dụng và cảnh báo là hiện tại, khác tồn cuối kỳ. Không cộng lượng khác đơn vị thành một tổng. '+
        (f'Ngưỡng sắp hết hạn: {f.warning} ngày.' if f.warning is not None else 'Chọn ngưỡng để theo dõi sắp hết hạn.'),secondary=detail)
    ids={row[1]:row[0] for row in raw}
    output['product_ids']={row[0]:ids[row[0]] for row in data}
    return output


def run(kind,f):
    try:
        with db.session.begin_nested():
            if kind=='reconciliation':
                from app.manager.billing_reporting import reconciliation
                return reconciliation(f)
            if kind.startswith('shop_'):
                from app.manager.shop_reporting import run as shop_run
                return shop_run(kind,f)
            return {'appointments':appointments,'services':services,'visits':visits,'stock':stock,'revenue':revenue}[kind](f)
    except SourceUnavailable as exc:
        return dict(available=False,headers=[],rows=[],summary=[],series=[],secondary=None,note='',error=str(exc),generated=datetime.now(LOCAL))
    except SQLAlchemyError:
        current_app.logger.exception('Không thể đọc báo cáo quản lý %s',kind)
        return dict(available=False,headers=[],rows=[],summary=[],series=[],secondary=None,note='',error='Không thể tải nguồn dữ liệu lúc này; chưa thể xác định kết quả.',generated=datetime.now(LOCAL))


def choices(kind):
    output=dict(doctors=[],services=[],categories=[],products=[])
    try:
        with db.session.begin_nested():
            if kind in ('appointments','visits'):
                for model,cols in ((Veterinarian,('veterinarianID','staffID')),(ClinicStaff,('staffID','userID','staffCode')),(User,('userID','fullName'))):require(model,*cols)
                output['doctors']=db.session.execute(db.select(Veterinarian.veterinarianID,ClinicStaff.staffCode,User.fullName).join(ClinicStaff,
                    ClinicStaff.staffID==Veterinarian.staffID).join(User,User.userID==ClinicStaff.userID).order_by(User.fullName)).all()
            if kind in ('appointments','visits','services'):
                require(Service,'serviceID','name');output['services']=db.session.execute(db.select(Service.serviceID,Service.name).order_by(Service.name)).all()
            if kind=='services':
                require(ServiceCategory,'categoryID','name');output['categories']=db.session.execute(db.select(ServiceCategory.categoryID,ServiceCategory.name).order_by(ServiceCategory.name)).all()
            if kind=='stock':
                require(ProductCategory,'productCategoryID','name');require(Product,'productID','name')
                output['categories']=db.session.execute(db.select(ProductCategory.productCategoryID,ProductCategory.name).order_by(ProductCategory.name)).all()
                output['products']=db.session.execute(db.select(Product.productID,Product.name).order_by(Product.name)).all()
    except (SourceUnavailable,SQLAlchemyError):pass
    return output