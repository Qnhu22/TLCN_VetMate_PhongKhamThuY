"""BILL07: read-only allocated receipts and actual sales refunds.
Unallocated bank movements are deliberately outside sales revenue.
"""
from sqlalchemy import text
from app.extensions import db

EVENTS = '''WITH item_totals AS (
 SELECT "invoiceID", "sourceType", sum(amount) amount
 FROM billing."invoiceItems" GROUP BY 1,2
), totals AS (SELECT "invoiceID",sum(amount) amount FROM item_totals GROUP BY 1),
events AS (
 SELECT p."paidAt" at, p."paymentMethod" method,
 CASE t."sourceType" WHEN 'SERVICE' THEN 'Dịch vụ' WHEN 'MEDICINE' THEN 'Thuốc' WHEN 'VACCINATION' THEN 'Vaccine' WHEN 'PRODUCT' THEN 'POS' ELSE 'Chưa phân loại' END category,
 CASE WHEN s.amount=p.amount THEN t.amount WHEN s.amount>0 THEN p.amount*t.amount/s.amount ELSE p.amount END received, 0::numeric refunded
 FROM billing.payments p LEFT JOIN totals s USING ("invoiceID") LEFT JOIN item_totals t USING ("invoiceID")
 WHERE p.status='SUCCESS'
 UNION ALL
 SELECT o."paidAt", CASE o."paidVia" WHEN 'TRANSFER' THEN 'BANK_TRANSFER' ELSE coalesce(o."paidVia",'OTHER') END,
 'Shop',o."paidAmount",0 FROM billing.orders o WHERE o."paidAt" IS NOT NULL
 UNION ALL
 SELECT r."refundedAt",r.method,'POS',0,r.amount FROM billing."invoiceRefunds" r
 JOIN billing."invoiceAdjustments" a USING ("adjustmentID") WHERE r.status='REFUNDED' AND a."sourceKind"='POS_RETURN'
 UNION ALL
 SELECT o."refundedAt",'OTHER','Shop',0,o."paidAmount" FROM billing.orders o WHERE o."refundStatus"='REFUNDED' AND o."refundedAt" IS NOT NULL
 UNION ALL
 SELECT r."refundedAt",CASE coalesce(r."actualRefundMethod",r."refundMethod") WHEN 'BANK' THEN 'BANK_TRANSFER' WHEN 'CASH' THEN 'CASH' ELSE 'OTHER' END,
 'Shop',0,r."finalRefundAmount" FROM billing."shopReturnRequests" r WHERE r.status='REFUNDED' AND r."refundedAt" IS NOT NULL
), filtered AS (SELECT * FROM events WHERE at>=:start AND at<:end AND (:method='' OR method=:method))
'''

def revenue(f):
    from app.manager.reporting import result, LIMIT
    params=dict(start=f.start,end=f.end,method=f.method,fmt={'day':'YYYY-MM-DD','month':'YYYY-MM','year':'YYYY'}[f.group])
    def read(sql):
        data=[tuple(r) for r in db.session.execute(text(sql),params)]
        if len(data)>LIMIT: raise ValueError('Báo cáo vượt 5.000 dòng. Thu hẹp bộ lọc.')
        return data
    data=read(EVENTS+'''SELECT to_char(timezone('Asia/Ho_Chi_Minh',at),:fmt), round(sum(received),2),round(sum(refunded),2),round(sum(received-refunded),2),
 round(sum(received) FILTER (WHERE category='Dịch vụ'),2),round(sum(received) FILTER (WHERE category='Thuốc'),2),round(sum(received) FILTER (WHERE category='POS'),2),round(sum(received) FILTER (WHERE category='Shop'),2)
 FROM filtered GROUP BY 1 ORDER BY 1''')
    detail=read(EVENTS+'''SELECT category, CASE method WHEN 'CASH' THEN 'Tiền mặt' WHEN 'BANK_TRANSFER' THEN 'Chuyển khoản' WHEN 'COD' THEN 'Thanh toán khi nhận hàng (COD)' WHEN 'CARD' THEN 'Thẻ' ELSE 'Chưa xác định / khác' END,
 round(sum(received),2),round(sum(refunded),2),round(sum(received-refunded),2) FROM filtered GROUP BY 1,2 ORDER BY 1,2''')
    return result(['Kỳ','Thực thu (đ)','Tiền hoàn trả hàng (đ)','Thu ròng (đ)','Thu dịch vụ','Thu thuốc','Thu POS','Thu Shop'],data,
      [('Thực thu bán hàng (đ)',sum(r[1] for r in data)),('Tiền hoàn trả hàng (đ)',sum(r[2] for r in data)),('Thu ròng (đ)',sum(r[3] for r in data))],[],
      'Theo ngày ghi nhận thu/hoàn, giờ Việt Nam. Khoản thu hóa đơn chỉ gồm phần nội bộ; Shop lấy từ đơn hàng, không cộng chứng từ SHOP_RETURN đồng bộ. Tiền chuyển dư/đến muộn và hoàn đối soát không phải doanh thu bán hàng. Phân loại khoản thu từng phần theo tỷ trọng giá trị dòng hóa đơn; hoàn hủy Shop chưa có phương thức hoàn xác thực nên xếp Khác. Thu ròng không phải lợi nhuận. Dấu —: không có dòng thuộc nhóm.',
      dict(title='Thu chi theo nguồn và phương thức thực tế',headers=['Nguồn','Phương thức','Thực thu (đ)','Hoàn (đ)','Thu ròng (đ)'],rows=detail))

def reconciliation(f):
    from app.manager.reporting import result, LIMIT
    data=[tuple(r) for r in db.session.execute(text('''SELECT c."sepayTxId", i."invoiceID",c.reason,c."receivedAmount",c."expectedAmount",c.status,
 coalesce(r.amount,0),coalesce(r.status,'—'),c."createdAt" FROM billing."invoiceReconciliations" c
 LEFT JOIN billing.invoices i USING ("invoiceID") LEFT JOIN billing."invoiceRefunds" r ON r."adjustmentID"=c."resolvedAdjustmentID"
 WHERE c."createdAt">=:start AND c."createdAt"<:end ORDER BY c."createdAt" DESC LIMIT 5001'''),dict(start=f.start,end=f.end))]
    if len(data)>LIMIT: raise ValueError('Báo cáo vượt 5.000 dòng. Thu hẹp bộ lọc.')
    pending=sum(r[5]=='PENDING' or (r[5]=='REFUND_CREATED' and r[7]!='REFUNDED') for r in data)
    reasons={'CANCELLED_QR':'QR đã hủy','VOIDED_DRAFT':'Hóa đơn nháp đã hủy','PAID_CASH_THEN_BANK':'Đã thu tiền mặt nhưng vẫn chuyển khoản','OVERPAID':'Chuyển thừa','UNDERPAID':'Chuyển thiếu','DUPLICATE_PAYMENT':'Thanh toán trùng','WRONG_REF':'Sai mã chuyển khoản','OUTGOING_MISMATCH':'Tiền ra không khớp','OTHER':'Khác'}
    states={'PENDING':'Chờ đối soát','VERIFIED':'Đã xác minh','ALLOCATED':'Đã phân bổ','REFUND_CREATED':'Đã tạo yêu cầu hoàn tiền','IGNORED':'Đã bỏ qua'}
    refunds={'PENDING':'Chờ hoàn tiền','OBSERVED':'Đã ghi nhận tiền ra','REFUNDED':'Đã hoàn tiền','CANCELLED':'Đã hủy'}
    display=[(str(r[0]),f'HD-{r[1]:06d}' if r[1] is not None else '—',reasons.get(r[2],r[2]),r[3],r[4],states.get(r[5],r[5]),r[6],refunds.get(r[7],r[7]),r[8]) for r in data]
    return result(['GD SePay','Mã hóa đơn' ,'Lý do','Tiền ghi nhận','Dự kiến','Trạng thái đối soát','Tiền yêu cầu hoàn','Trạng thái hoàn','Ngày ghi nhận'],display,
      [('Hồ sơ trong kỳ',len(data)),('Chờ xử lý / hoàn',pending),('Đã hoàn (đ)',sum(r[6] for r in data if r[7]=='REFUNDED'))],[],
      'Theo ngày tạo hồ sơ; trạng thái hiện tại. Khoản hoàn đối soát tách khỏi hoàn hàng và doanh thu. Chỉ xem, không xử lý giao dịch tại báo cáo.')
