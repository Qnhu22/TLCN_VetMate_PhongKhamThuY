"""Read-only public product context for contact and booking."""
from werkzeug.exceptions import NotFound
from app.shop.catalog import get_product, positive_id

POLICY_TEXT = {
    'PRESCRIPTION_REQUIRED': ('Yêu cầu đơn thuốc', 'Thuốc yêu cầu đơn thuốc hợp lệ. Nếu chưa có đơn, hãy đặt lịch để bác sĩ đánh giá; nếu đã có, liên hệ phòng khám để kiểm tra điều kiện cấp phát.'),
    'CONSULTATION_REQUIRED': ('Cần tư vấn bác sĩ', 'Không tự ý sử dụng thuốc. Hãy đặt lịch hoặc liên hệ phòng khám để được bác sĩ đánh giá trước khi dùng.'),
    'NOT_AVAILABLE': ('Không bán trực tuyến', 'Sản phẩm không hỗ trợ đặt mua trực tuyến. Liên hệ phòng khám để xác nhận điều kiện mua hoặc sử dụng; đặt lịch nếu cần bác sĩ đánh giá.'),
}

def consultation_product(raw):
    if not raw:
        return None
    try:
        item = get_product(positive_id(raw))
    except (ValueError, NotFound):
        return None
    policy = item['effective_policy']
    if policy not in POLICY_TEXT:
        return None
    p = item['product']
    label, guidance = POLICY_TEXT[policy]
    return dict(id=p.productID, name=p.name, code=p.productCode, policy=policy,
                label=label, guidance=guidance, sellable=p.isSellable)

def consultation_reason(context):
    return ('Tôi muốn được tư vấn về sản phẩm ' + context['name'] + ' (' + context['code'] + ').')[:1000]
