"""Reverse shipment Sandbox adapter. Never call the production gateway."""
from app.shop.parcel import parcel, spec, validate
import os
import re
from decimal import Decimal
from app.shop.ghn import ghn_config, ghn_request, destination_payload

def payload(ret, items, *, fee=True):
    cfg=ghn_config(); a=ret['address'] or {}
    if cfg['base_url']!='https://dev-online-gateway.ghn.vn/shiip/public-api':
        raise ValueError('Chỉ hỗ trợ GHN Sandbox cho hàng trả.')
    # Reverse the existing destination mapping for the customer's pickup address.
    try:
        origin={k.replace('to_', 'from_', 1): v for k,v in destination_payload(a, fee=fee).items()}
    except (ValueError, KeyError, TypeError) as exc:
        raise ValueError('Địa chỉ lấy hàng của chủ nuôi thiếu thông tin GHN.') from exc
    ward=cfg['from_ward_code']; district=cfg['from_district_id']
    if not ward:
        raise ValueError('Thiếu GHN_FROM_WARD_CODE của phòng khám.')
    if district:
        dest={'to_district_id':district,'to_ward_code':str(ward)}
    else:
        clinic={'ghnWardCode':ward,'ghnProvinceId':os.getenv('GHN_FROM_PROVINCE_ID',''), 'ward':os.getenv('GHN_FROM_WARD_NAME',''), 'province':os.getenv('GHN_FROM_PROVINCE_NAME',''), 'addressLine':os.getenv('VETMATE_CLINIC_ADDRESS','')}
        if not all(clinic.values()):
            raise ValueError('Địa chỉ phòng khám hai cấp cần mã tỉnh, tên tỉnh và tên phường GHN.')
        dest=destination_payload(clinic,fee=fee)
    return dict(**origin, **dest, service_type_id=2,**validate(ret.get('returnParcel') or parcel(items)),insurance_value=0)

def quote(ret, items):
    data=ghn_request('POST','/v2/shipping-order/fee',payload(ret,items)) or {}
    fee=int(data.get('total') or 0)
    if not 0<fee<=10000000: raise ValueError('GHN chưa trả phí hợp lệ.')
    return Decimal(fee)

def normalize_phone(value, label):
    phone = re.sub(r'[\s.()\-]', '', str(value or ''))
    if phone.startswith('+84'):
        phone = '0' + phone[3:]
    elif phone.startswith('84'):
        phone = '0' + phone[2:]
    if not re.fullmatch(r'0[35789][0-9]{8}|02[0-9]{9}', phone):
        raise ValueError(f'Số điện thoại {label} không hợp lệ. Vui lòng kiểm tra số điện thoại thực tế.')
    return phone

def create(ret, items):
    p=payload(ret,items,fee=False); a=ret['address']; code='VM-RETURN-'+str(ret['orderID'])+('-'+str(ret['returnShippingAttempt']) if ret.get('returnShippingAttempt') else '')
    address=os.getenv('VETMATE_CLINIC_ADDRESS',''); phone=os.getenv('VETMATE_CLINIC_PHONE','')
    if not address or not phone: raise ValueError('Cần cấu hình địa chỉ và điện thoại phòng khám.')
    p.update(from_name=a.get('recipientName'),from_phone=normalize_phone(a.get('phone'), 'chủ nuôi'),from_address=p.get('from_address') or a.get('addressLine'),to_name='VetMate',to_phone=normalize_phone(phone, 'phòng khám (VETMATE_CLINIC_PHONE)'),to_address=p.get('to_address') or address,payment_type_id=1,required_note='CHOXEMHANGKHONGTHU',cod_amount=0,client_order_code=code,content='VetMate return '+str(ret['orderID']),items=[dict(name=i['productName'][:100],quantity=int(i['approvedQuantity']),weight=spec(i)['weightGram']) for i in items if i['approvedQuantity']])
    try: data=ghn_request('POST','/v2/shipping-order/detail-by-client-code',{'client_order_code':code}) or {}
    except ValueError as e:
        if not any(x in str(e).lower() for x in ('not found','không tìm thấy','không tồn tại')): raise
        data={}
    if not data.get('order_code'): data=ghn_request('POST','/v2/shipping-order/create',p) or {}
    if not data.get('order_code'): raise ValueError('GHN chưa trả mã vận đơn.')
    return str(data['order_code'])


def cancel(code):
    if ghn_config()['base_url'] != 'https://dev-online-gateway.ghn.vn/shiip/public-api':
        raise ValueError('Chỉ hỗ trợ GHN Sandbox.')
    def detail():
        return ghn_request('POST','/v2/shipping-order/detail',{'order_code':code}) or {}
    state=detail().get('status')
    if state=='cancel': return
    if state not in ('ready_to_pick','picking','money_collect_picking','pick_fail'):
        raise ValueError('GHN không cho hủy ở trạng thái hiện tại.')
    try:
        ghn_request('POST','/v2/switch-status/cancel',{'order_codes':[code]})
    except ValueError:
        pass
    if detail().get('status')!='cancel':
        raise ValueError('GHN chưa xác nhận hủy. Không được tạo vận đơn mới.')
