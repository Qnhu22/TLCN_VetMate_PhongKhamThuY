from io import BytesIO
from pathlib import Path
from xml.sax.saxutils import escape
from decimal import Decimal


def make_pdf(invoice, lines, payments, linked=(), online=None):
    from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, HRFlowable
    from reportlab.lib.styles import ParagraphStyle
    from reportlab.lib import colors
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.lib.units import mm
    from zoneinfo import ZoneInfo

    font = next(
        (p for p in [Path('C:/Windows/Fonts/arial.ttf'), Path('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf')] if p.is_file()),
        None,
    )
    if font is None:
        raise RuntimeError('Cần font Arial hoặc DejaVu Sans.')
    pdfmetrics.registerFont(TTFont('VetMatePDF', str(font)))

    brand_color = colors.HexColor('#894d5b')
    ink_color = colors.HexColor('#1f2937')
    muted_color = colors.HexColor('#6b7280')
    soft_bg = colors.HexColor('#faf5f7')
    border_color = colors.HexColor('#e5d5dc')

    width = 80 * mm
    margin = 4.5 * mm
    content_w = width - 2 * margin

    normal = ParagraphStyle('normal', fontName='VetMatePDF', fontSize=8, leading=10.5, textColor=ink_color)
    muted = ParagraphStyle('muted', parent=normal, fontSize=7.2, leading=9.5, textColor=muted_color)
    right = ParagraphStyle('right', parent=normal, alignment=2)
    title = ParagraphStyle('title', parent=normal, fontSize=12, leading=15, textColor=brand_color, alignment=1)
    subtitle = ParagraphStyle('subtitle', parent=normal, fontSize=9, leading=12, textColor=ink_color, alignment=1)
    code_style = ParagraphStyle('code', parent=normal, fontSize=9.5, leading=12.5, textColor=brand_color, alignment=1)
    section_hdr = ParagraphStyle('section_hdr', parent=normal, fontSize=7.8, leading=10, textColor=brand_color)
    total_style = ParagraphStyle('total_style', parent=normal, fontSize=9.5, leading=13, textColor=brand_color, alignment=2)
    center_muted = ParagraphStyle('center_muted', parent=muted, alignment=1)

    def p(v, style=normal):
        return Paragraph(escape(str(v)), style)

    def money(v):
        return f'{v:,.0f}'.replace(',', '.') + ' đ'

    def qty(v):
        return format(Decimal(v).normalize(), 'f')

    dt = invoice['createdAt'].astimezone(ZoneInfo('Asia/Ho_Chi_Minh')).strftime('%d/%m/%Y %H:%M')
    inv_code = f"HD-{invoice['invoiceID']:06d}"

    story = [
        p('VETMATE · PHÒNG KHÁM THÚ Y', title),
        p('HÓA ĐƠN THANH TOÁN', subtitle),
        p(inv_code, code_style),
        p(f'Ngày lập: {dt}', center_muted),
        Spacer(1, 5),
        HRFlowable(width='100%', thickness=0.8, color=border_color, spaceBefore=1, spaceAfter=5),
    ]

    cust_rows = []
    for k, label in [
        ('customerName', 'Khách hàng'),
        ('customerPhone', 'Điện thoại'),
        ('customerEmail', 'Email'),
        ('customerAddress', 'Địa chỉ'),
    ]:
        if invoice[k]:
            cust_rows.append([p(label, muted), p(invoice[k], normal)])
    if cust_rows:
        cust_tbl = Table(cust_rows, colWidths=[content_w * 0.32, content_w * 0.68])
        cust_tbl.setStyle(TableStyle([
            ('BACKGROUND', (0, 0), (-1, -1), soft_bg),
            ('BOX', (0, 0), (-1, -1), 0.6, border_color),
            ('LEFTPADDING', (0, 0), (-1, -1), 5),
            ('RIGHTPADDING', (0, 0), (-1, -1), 5),
            ('TOPPADDING', (0, 0), (-1, -1), 3),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 3),
            ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ]))
        story.extend([cust_tbl, Spacer(1, 6)])

    for kind, label in [('SERVICE', 'DỊCH VỤ KHÁM'), ('MEDICINE', 'THUỐC ĐÃ CẤP'), ('VACCINATION','VACCINE ĐÃ TIÊM'), ('PRODUCT', 'SẢN PHẨM')]:
        group = [l for l in lines if l['sourceType'] == kind]
        if not group:
            continue
        story.append(p(label, section_hdr))
        story.append(Spacer(1, 2))
        tbl_rows = [[p('Mục / Số lượng', muted), p('Thành tiền', ParagraphStyle('rm', parent=muted, alignment=2))]]
        for l in group:
            desc = f"{l['name']}\n{qty(l['quantity'])} × {money(l['unitPrice'])}"
            tbl_rows.append([Paragraph(escape(desc).replace('\n', '<br/>'), normal), p(money(l['amount']), right)])
        tbl = Table(tbl_rows, colWidths=[content_w * 0.66, content_w * 0.34])
        tbl.setStyle(TableStyle([
            ('BACKGROUND', (0, 0), (-1, 0), soft_bg),
            ('LINEABOVE', (0, 0), (-1, 0), 0.6, border_color),
            ('LINEBELOW', (0, 0), (-1, 0), 0.6, border_color),
            ('LINEBELOW', (0, 1), (-1, -1), 0.35, colors.HexColor('#eeeeee')),
            ('LEFTPADDING', (0, 0), (-1, -1), 3),
            ('RIGHTPADDING', (0, 0), (-1, -1), 3),
            ('TOPPADDING', (0, 0), (-1, -1), 3),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 3),
            ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ]))
        story.extend([tbl, Spacer(1, 6)])

    if linked:
        story.append(p('ĐƠN ONLINE LIÊN KẾT', section_hdr))
        story.append(Spacer(1, 2))
        l_rows = [[p(l['orderCode'], normal), p(money(l['expectedAmount']), right)] for l in linked]
        l_tbl = Table(l_rows, colWidths=[content_w * 0.65, content_w * 0.35])
        l_tbl.setStyle(TableStyle([
            ('LINEBELOW', (0, 0), (-1, -1), 0.35, colors.HexColor('#eeeeee')),
            ('LEFTPADDING', (0, 0), (-1, -1), 3),
            ('RIGHTPADDING', (0, 0), (-1, -1), 3),
            ('TOPPADDING', (0, 0), (-1, -1), 2.5),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 2.5),
        ]))
        story.extend([l_tbl, Spacer(1, 6)])

    prior = sum((l['alreadyPaid'] for l in linked), Decimal(0))
    sum_rows = []
    if online is not None:
        sum_rows.append([p('Đơn online', muted), p(online['orderCode'], right)])
        sum_rows.append([p('Phí giao hàng', muted), p(money(online['shippingFee'] or 0), right)])
        disc = (online.get('productVoucherDiscount') or 0) + (online.get('shippingVoucherDiscount') or 0)
        if disc:
            sum_rows.append([p('Giảm giá voucher', muted), p('- ' + money(disc), right)])
    sum_rows.append([p('Tổng chi phí', normal), p(money(invoice['total'] + prior), right)])
    if prior:
        sum_rows.append([p('Đã trả trước', muted), p(money(prior), right)])
    final_label = 'Đã thu qua đơn hàng' if online is not None else 'Tổng thanh toán'
    sum_rows.append([p(final_label, section_hdr), p(money(invoice['total']), total_style)])

    sum_tbl = Table(sum_rows, colWidths=[content_w * 0.56, content_w * 0.44])
    sum_tbl.setStyle(TableStyle([
        ('BACKGROUND', (0, -1), (-1, -1), soft_bg),
        ('LINEABOVE', (0, -1), (-1, -1), 0.8, brand_color),
        ('BOX', (0, 0), (-1, -1), 0.5, border_color),
        ('LEFTPADDING', (0, 0), (-1, -1), 5),
        ('RIGHTPADDING', (0, 0), (-1, -1), 5),
        ('TOPPADDING', (0, 0), (-1, -1), 3.5),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 3.5),
    ]))
    story.extend([sum_tbl, Spacer(1, 5)])

    if online is not None:
        via = {'CASH': 'Tiền mặt', 'TRANSFER': 'Chuyển khoản', 'COD': 'COD', 'SEPAY': 'Chuyển khoản'}.get(
            online['paidVia'], str(online['paidVia'] or 'Theo đơn hàng')
        )
        story.append(p(f'Phương thức: {via}', center_muted))
        if online['refundStatus'] != 'NONE':
            story.append(p('Lưu ý: đơn có trạng thái hoàn tiền; đối chiếu lịch sử đơn.', center_muted))
    for pay in payments:
        method_label = 'Tiền mặt' if pay['paymentMethod'] == 'CASH' else 'Chuyển khoản'
        story.append(p(f"{method_label} · {money(pay['amount'])}", center_muted))

    story.extend([
        Spacer(1, 5),
        HRFlowable(width='100%', thickness=0.6, color=border_color, spaceBefore=2, spaceAfter=4),
        p('ĐÃ THANH TOÁN', code_style),
        p('Cảm ơn quý khách đã tin tưởng VetMate!', center_muted),
        p('Chứng từ thanh toán nội bộ.', center_muted),
    ])

    available = width - 2 * margin - 4
    height = sum(f.wrap(available, 100000)[1] for f in story) + 2 * margin + 28
    buf = BytesIO()
    SimpleDocTemplate(
        buf,
        pagesize=(width, height),
        leftMargin=margin,
        rightMargin=margin,
        topMargin=margin,
        bottomMargin=margin,
    ).build(story)
    buf.seek(0)
    return buf


def make_adjustment_pdf(adj, items, refund=None):
    from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, HRFlowable
    from reportlab.lib.styles import ParagraphStyle
    from reportlab.lib import colors
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.lib.units import mm
    from zoneinfo import ZoneInfo

    font = next(
        (p for p in [Path('C:/Windows/Fonts/arial.ttf'), Path('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf')] if p.is_file()),
        None,
    )
    if font is None:
        raise RuntimeError('Cần font Arial hoặc DejaVu Sans.')
    pdfmetrics.registerFont(TTFont('VetMatePDF', str(font)))

    brand_color = colors.HexColor('#894d5b')
    ink_color = colors.HexColor('#1f2937')
    muted_color = colors.HexColor('#6b7280')
    soft_bg = colors.HexColor('#faf5f7')
    border_color = colors.HexColor('#e5d5dc')

    width = 80 * mm
    margin = 4.5 * mm
    content_w = width - 2 * margin

    normal = ParagraphStyle('normal', fontName='VetMatePDF', fontSize=8, leading=10.5, textColor=ink_color)
    muted = ParagraphStyle('muted', parent=normal, fontSize=7.2, leading=9.5, textColor=muted_color)
    right = ParagraphStyle('right', parent=normal, alignment=2)
    title = ParagraphStyle('title', parent=normal, fontSize=11.5, leading=14.5, textColor=brand_color, alignment=1)
    subtitle = ParagraphStyle('subtitle', parent=normal, fontSize=8.8, leading=11.5, textColor=ink_color, alignment=1)
    code_style = ParagraphStyle('code', parent=normal, fontSize=9.5, leading=12.5, textColor=brand_color, alignment=1)
    section_hdr = ParagraphStyle('section_hdr', parent=normal, fontSize=7.8, leading=10, textColor=brand_color)
    total_style = ParagraphStyle('total_style', parent=normal, fontSize=9.5, leading=13, textColor=brand_color, alignment=2)
    center_muted = ParagraphStyle('center_muted', parent=muted, alignment=1)

    def p(v, style=normal):
        return Paragraph(escape(str(v)), style)

    def money(v):
        return f'{Decimal(v or 0):,.0f}'.replace(',', '.') + ' đ'

    def qty(v):
        return format(Decimal(v).normalize(), 'f')

    dt = adj['createdAt'].astimezone(ZoneInfo('Asia/Ho_Chi_Minh')).strftime('%d/%m/%Y %H:%M')
    adj_code = f"DC-{adj['adjustmentID']:06d}"
    inv_code = f"HD-{adj['invoiceID']:06d}"

    story = [
        p('VETMATE · PHÒNG KHÁM THÚ Y', title),
        p('CHỨNG TỪ ĐIỀU CHỈNH / HOÀN TIỀN', subtitle),
        p(f'{adj_code} · Hóa đơn gốc {inv_code}', code_style),
        p(f'Ngày lập: {dt}', center_muted),
        Spacer(1, 5),
        HRFlowable(width='100%', thickness=0.8, color=border_color, spaceBefore=1, spaceAfter=5),
    ]

    cust_rows = []
    for k, label in [
        ('customerName', 'Khách hàng'),
        ('customerPhone', 'Điện thoại'),
        ('customerEmail', 'Email'),
        ('customerAddress', 'Địa chỉ'),
    ]:
        if adj.get(k):
            cust_rows.append([p(label, muted), p(adj[k], normal)])
    if adj.get('reason'):
        cust_rows.append([p('Lý do', muted), p(adj['reason'], normal)])
    if cust_rows:
        cust_tbl = Table(cust_rows, colWidths=[content_w * 0.32, content_w * 0.68])
        cust_tbl.setStyle(TableStyle([
            ('BACKGROUND', (0, 0), (-1, -1), soft_bg),
            ('BOX', (0, 0), (-1, -1), 0.6, border_color),
            ('LEFTPADDING', (0, 0), (-1, -1), 5),
            ('RIGHTPADDING', (0, 0), (-1, -1), 5),
            ('TOPPADDING', (0, 0), (-1, -1), 3),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 3),
            ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ]))
        story.extend([cust_tbl, Spacer(1, 6)])

    if items:
        story.append(p('CHI TIẾT ĐIỀU CHỈNH', section_hdr))
        story.append(Spacer(1, 2))
        tbl_rows = [[p('Sản phẩm / Lô', muted), p('Giá trị', ParagraphStyle('rm', parent=muted, alignment=2))]]
        for it in items:
            lot = f" · Lô {it['lotNumber']}" if it.get('lotNumber') else ''
            desc = f"{it['itemName']}\n{qty(it['quantity'])} × {money(it['unitPrice'])}{lot}"
            tbl_rows.append([Paragraph(escape(desc).replace('\n', '<br/>'), normal), p(money(it['amount']), right)])
        tbl = Table(tbl_rows, colWidths=[content_w * 0.66, content_w * 0.34])
        tbl.setStyle(TableStyle([
            ('BACKGROUND', (0, 0), (-1, 0), soft_bg),
            ('LINEABOVE', (0, 0), (-1, 0), 0.6, border_color),
            ('LINEBELOW', (0, 0), (-1, 0), 0.6, border_color),
            ('LINEBELOW', (0, 1), (-1, -1), 0.35, colors.HexColor('#eeeeee')),
            ('LEFTPADDING', (0, 0), (-1, -1), 3),
            ('RIGHTPADDING', (0, 0), (-1, -1), 3),
            ('TOPPADDING', (0, 0), (-1, -1), 3),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 3),
            ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ]))
        story.extend([tbl, Spacer(1, 6)])

    ret_label = {'REQUESTED': 'Chờ tiếp nhận', 'RECEIVED': 'Đã tiếp nhận', 'COMPLETED': 'Hoàn tất trả hàng', 'REJECTED': 'Đã từ chối'}.get(adj['returnStatus'], adj['returnStatus'])
    ref_label = {'NONE': 'Không hoàn tiền', 'NEED_REFUND': 'Chờ hoàn tiền', 'REFUNDED': 'Đã hoàn tiền'}.get(adj['refundStatus'], adj['refundStatus'])

    if adj['returnStatus'] == 'REJECTED':
        adj_val = Decimal(0)
        ref_amt_label = 'Số tiền hoàn'
        ref_amt_val = Decimal(0)
        footer_stamp = 'PHIẾU TRẢ HÀNG ĐÃ TỪ CHỐI'
    elif adj['returnStatus'] == 'REQUESTED':
        adj_val = Decimal(0)
        ref_amt_label = 'Số tiền dự kiến hoàn'
        ref_amt_val = adj['refundAmount']
        footer_stamp = 'CHỜ TIẾP NHẬN & KIỂM TRA'
    elif adj['refundStatus'] == 'NEED_REFUND':
        adj_val = adj['adjustmentAmount']
        ref_amt_label = 'Số tiền chờ hoàn'
        ref_amt_val = adj['refundAmount']
        footer_stamp = 'CHỜ HOÀN TIỀN'
    elif adj['refundStatus'] == 'REFUNDED':
        adj_val = adj['adjustmentAmount']
        ref_amt_label = 'Số tiền đã hoàn'
        ref_amt_val = adj['refundAmount']
        footer_stamp = 'ĐÃ HOÀN TIỀN'
    else:
        adj_val = adj['adjustmentAmount']
        ref_amt_label = 'Số tiền hoàn'
        ref_amt_val = adj['refundAmount']
        footer_stamp = 'CHỨNG TỪ ĐIỀU CHỈNH HÓA ĐƠN'

    sum_rows = [
        [p('Trạng thái trả hàng', muted), p(ret_label, right)],
        [p('Trạng thái hoàn tiền', muted), p(ref_label, right)],
        [p('Giá trị điều chỉnh', normal), p(money(adj_val), right)],
        [p(ref_amt_label, section_hdr), p(money(ref_amt_val), total_style)],
    ]
    if refund:
        m_txt = 'Tiền mặt' if refund['method'] == 'CASH' else 'Chuyển khoản'
        sum_rows.append([p('Phương thức hoàn', muted), p(m_txt, right)])
        if refund.get('bankReference'):
            sum_rows.append([p('Mã GD ngân hàng', muted), p(refund['bankReference'], right)])
        if refund.get('refundedAt'):
            r_dt = refund['refundedAt'].astimezone(ZoneInfo('Asia/Ho_Chi_Minh')).strftime('%d/%m/%Y %H:%M')
            sum_rows.append([p('Thời điểm hoàn tiền', muted), p(r_dt, right)])

    sum_tbl = Table(sum_rows, colWidths=[content_w * 0.52, content_w * 0.48])
    sum_tbl.setStyle(TableStyle([
        ('BACKGROUND', (0, 3), (-1, 3), soft_bg),
        ('LINEABOVE', (0, 3), (-1, 3), 0.8, brand_color),
        ('BOX', (0, 0), (-1, -1), 0.5, border_color),
        ('LEFTPADDING', (0, 0), (-1, -1), 5),
        ('RIGHTPADDING', (0, 0), (-1, -1), 5),
        ('TOPPADDING', (0, 0), (-1, -1), 3.5),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 3.5),
    ]))
    story.extend([
        sum_tbl,
        Spacer(1, 5),
        HRFlowable(width='100%', thickness=0.6, color=border_color, spaceBefore=2, spaceAfter=4),
        p(footer_stamp, code_style),
        p('Không thay thế hóa đơn gốc đã phát hành.', center_muted),
    ])

    available = width - 2 * margin - 4
    height = sum(f.wrap(available, 100000)[1] for f in story) + 2 * margin + 28
    buf = BytesIO()
    SimpleDocTemplate(
        buf,
        pagesize=(width, height),
        leftMargin=margin,
        rightMargin=margin,
        topMargin=margin,
        bottomMargin=margin,
    ).build(story)
    buf.seek(0)
    return buf
