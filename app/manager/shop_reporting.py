"""Read-only Shop reports; cash movements and completed sales are separate bases."""
from sqlalchemy import text
from app.extensions import db


def run(kind, f):
    from app.manager.reporting import result, LIMIT
    fmt={'day':'YYYY-MM-DD','month':'YYYY-MM','year':'YYYY'}[f.group]
    params=dict(start=f.start,end=f.end,fmt=fmt,method=f.shop_method)
    method=' AND (:method = \'\' OR o."paidVia" = :method)'
    def read(sql):
        data=[tuple(r) for r in db.session.execute(text(sql+' LIMIT 5001'),params)]
        if len(data)>LIMIT: raise ValueError('Báo cáo vượt 5.000 dòng. Thu hẹp bộ lọc.')
        return data
    if kind=='shop_revenue':
        data=read('''WITH events AS (
          SELECT o."paidAt" at, o."paidAmount" received, 0::numeric refunded, 1 receipts, 0 refunds
          FROM billing.orders o WHERE o."paidAt" IS NOT NULL'''+method+'''
          UNION ALL SELECT o."refundedAt",0,o."paidAmount",0,1 FROM billing.orders o
          WHERE o."refundStatus"='REFUNDED' AND o."refundedAt" IS NOT NULL'''+method+'''
          UNION ALL SELECT r."refundedAt",0,r."finalRefundAmount",0,1
          FROM billing."shopReturnRequests" r JOIN billing.orders o USING ("orderID")
          WHERE r.status='REFUNDED' AND r."refundedAt" IS NOT NULL'''+method+'''
        ) SELECT to_char(timezone('Asia/Ho_Chi_Minh',at),:fmt),sum(receipts),sum(refunds),sum(received),sum(refunded),sum(received-refunded)
        FROM events WHERE at>=:start AND at<:end GROUP BY 1 ORDER BY 1''')
        return result(['Kỳ','Lượt thu','Lượt hoàn','Thực thu (đ)','Đã hoàn (đ)','Thu ròng (đ)'],data,
          [('Thực thu Shop (đ)',sum(r[3] for r in data)),('Đã hoàn (đ)',sum(r[4] for r in data)),('Thu ròng (đ)',sum(r[5] for r in data)),('Lượt thu',sum(r[1] for r in data))],
          [(r[0],r[3]) for r in data], 'Theo ngày thu/hoàn tiền thực tế, gồm cả tiền thu trước và tiền vận chuyển. Hoàn tiền hủy/giao thất bại và trả hàng được ghi nhận riêng theo ngày hoàn. Thu ròng không phải lợi nhuận. Biểu đồ đối chiếu thực thu, hoàn tiền và thu ròng; không cộng trùng vào báo cáo hóa đơn khám.')
    if kind=='shop_products':
        data=read('''SELECT i."productID",i."productName",sum(i.quantity),sum(i.quantity*i."unitPrice")
        FROM billing."orderItems" i JOIN billing.orders o USING ("orderID")
        WHERE o.status='COMPLETED' AND o."paidAt">=:start AND o."paidAt"<:end'''+method+' GROUP BY 1,2 ORDER BY 3 DESC,1,2')
        return result(['ID sản phẩm','Tên khi bán','SL bán gộp','Tiền hàng trước giảm (đ)'],data,
          [('SL bán gộp',sum(r[2] for r in data)),('Tiền hàng trước giảm (đ)',sum(r[3] for r in data))],[(r[1],r[2]) for r in data[:20]],
          'Đơn hiện đã hoàn tất, lọc theo ngày thanh toán. Số lượng và tiền hàng gộp trước voucher, chưa trừ hàng trả; không phải doanh thu thuần.')
    data=read('''SELECT v."voucherID",COALESCE(v.snapshot->>'code', sv.code),count(*),sum(v.discount)
      FROM billing."shopOrderVouchers" v JOIN billing.orders o USING ("orderID") JOIN billing."shopVouchers" sv ON sv."voucherID"=v."voucherID"
      WHERE v.status='USED' AND o.status='COMPLETED' AND o."paidAt">=:start AND o."paidAt"<:end'''+method+' GROUP BY 1,2 ORDER BY 4 DESC,1,2')
    return result(['ID voucher','Mã voucher','Lượt đã dùng','Giảm gộp (đ)'],data,
      [('Lượt đã dùng',sum(r[2] for r in data)),('Giảm gộp (đ)',sum(r[3] for r in data))],[(r[1],r[3]) for r in data[:20]],
      'Voucher đã dùng trên đơn hoàn tất, lọc theo ngày thanh toán; giảm gộp lúc bán, chưa điều chỉnh theo trả hàng.')
