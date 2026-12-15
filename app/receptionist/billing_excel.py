"""Dependency-free XLSX exporter for VetMate receptionist invoices."""
from decimal import Decimal
from io import BytesIO
from zipfile import ZipFile, ZIP_DEFLATED
from xml.etree.ElementTree import Element, SubElement, tostring
from zoneinfo import ZoneInfo
import re

NS = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
INVALID_XML = re.compile('[\x00-\x08\x0b\x0c\x0e-\x1f]')


def _col(index):
    name = ''
    while index:
        index, rem = divmod(index - 1, 26)
        name = chr(65 + rem) + name
    return name


def _text(row, col_idx, value, style=0):
    c = SubElement(row, 'c', r=f'{_col(col_idx)}{row.attrib["r"]}', t='inlineStr', s=str(style))
    t = SubElement(SubElement(c, 'is'), 't', {'xml:space': 'preserve'})
    t.text = INVALID_XML.sub('', str(value))[:32767]


def _num(row, col_idx, value, style=4):
    number = Decimal(value or 0)
    if not number.is_finite() or len(number.as_tuple().digits) > 15 or number.adjusted() > 14:
        _text(row, col_idx, format(number, 'f'), style)
        return
    c = SubElement(row, 'c', r=f'{_col(col_idx)}{row.attrib["r"]}', s=str(style))
    SubElement(c, 'v').text = format(number, 'f')


def make_excel(invoice, lines, payments, linked=(), online=None):
    sheet = Element('worksheet', xmlns=NS)
    views = SubElement(sheet, 'sheetViews')
    SubElement(views, 'sheetView', workbookViewId='0', showGridLines='1')

    widths = SubElement(sheet, 'cols')
    for idx, w in enumerate((8, 18, 38, 12, 18, 20), 1):
        SubElement(widths, 'col', min=str(idx), max=str(idx), width=str(w), customWidth='1')

    data = SubElement(sheet, 'sheetData')
    merges = []

    def add_row(height=None):
        num = len(data) + 1
        row = SubElement(data, 'row', r=str(num))
        if height:
            row.set('ht', str(height))
            row.set('customHeight', '1')
        return num, row

    inv_code = f"HD-{invoice['invoiceID']:06d}"
    dt = invoice['createdAt'].astimezone(ZoneInfo('Asia/Ho_Chi_Minh')).strftime('%d/%m/%Y %H:%M')
    kind_map = {'POS': 'Bán hàng tại quầy', 'ONLINE': 'Đơn hàng online', 'CLINIC': 'Khám & điều trị'}
    inv_kind = kind_map.get(invoice.get('invoiceType'), 'Hóa đơn thanh toán')

    # Header banner
    r1, row1 = add_row(28)
    _text(row1, 1, 'VETMATE · PHÒNG KHÁM THÚ Y', 1)
    merges.append(f'A{r1}:F{r1}')

    r2, row2 = add_row(22)
    _text(row2, 1, f'HÓA ĐƠN THANH TOÁN · {inv_code} ({inv_kind})', 2)
    merges.append(f'A{r2}:F{r2}')

    r3, row3 = add_row(18)
    _text(row3, 1, f'Ngày lập: {dt} (Giờ Việt Nam)', 3)
    merges.append(f'A{r3}:F{r3}')

    add_row(10)

    # Customer info box
    for k, label in [
        ('customerName', 'Khách hàng'),
        ('customerPhone', 'Điện thoại'),
        ('customerEmail', 'Email'),
        ('customerAddress', 'Địa chỉ'),
    ]:
        if invoice.get(k):
            rn, row = add_row(20)
            _text(row, 1, label, 5)
            _text(row, 2, '', 5)
            merges.append(f'A{rn}:B{rn}')
            _text(row, 3, invoice[k], 6)
            for c_i in (4, 5, 6):
                _text(row, c_i, '', 6)
            merges.append(f'C{rn}:F{rn}')

    add_row(10)

    # Table header
    _, hdr = add_row(24)
    for idx, text_val in enumerate(('STT', 'Phân loại', 'Tên dịch vụ / sản phẩm', 'Số lượng', 'Đơn giá (đ)', 'Thành tiền (đ)'), 1):
        _text(hdr, idx, text_val, 7)

    group_labels = {'SERVICE': 'Dịch vụ khám', 'MEDICINE': 'Thuốc đã cấp', 'VACCINATION':'Vaccine đã tiêm', 'PRODUCT': 'Sản phẩm'}
    for stt, item in enumerate(lines, 1):
        _, row = add_row(21)
        _num(row, 1, stt, 8)
        _text(row, 2, group_labels.get(item['sourceType'], item['sourceType']), 9)
        _text(row, 3, item['name'], 9)
        _num(row, 4, Decimal(item['quantity']), 10)
        _num(row, 5, Decimal(item['unitPrice']), 11)
        _num(row, 6, Decimal(item['amount']), 11)

    if online is not None:
        ship = Decimal(online.get('shippingFee') or 0)
        disc = Decimal((online.get('productVoucherDiscount') or 0) + (online.get('shippingVoucherDiscount') or 0))
        _, r_ship = add_row(20)
        _text(r_ship, 1, '', 9); _text(r_ship, 2, 'Vận chuyển', 9); _text(r_ship, 3, f"Phí giao hàng ({online['orderCode']})", 9)
        _num(r_ship, 4, 1, 10); _num(r_ship, 5, ship, 11); _num(r_ship, 6, ship, 11)
        if disc:
            _, r_disc = add_row(20)
            _text(r_disc, 1, '', 9); _text(r_disc, 2, 'Ưu đãi', 9); _text(r_disc, 3, 'Giảm giá voucher', 9)
            _num(r_disc, 4, 1, 10); _num(r_disc, 5, -disc, 11); _num(r_disc, 6, -disc, 11)

    add_row(10)

    prior = sum((Decimal(l['alreadyPaid']) for l in linked), Decimal(0))
    summary_rows = [('Tổng chi phí (đ)', Decimal(invoice['total']) + prior, False)]
    if prior:
        summary_rows.append(('Đã trả trước qua đơn online (đ)', prior, False))
    summary_rows.append(('Tổng thanh toán (đ)', Decimal(invoice['total']), True))

    for label, val, is_total in summary_rows:
        rn, row = add_row(24 if is_total else 20)
        lbl_style = 12 if is_total else 5
        val_style = 13 if is_total else 11
        for c_i in range(1, 6):
            _text(row, c_i, label if c_i == 1 else '', lbl_style)
        merges.append(f'A{rn}:E{rn}')
        _num(row, 6, val, val_style)

    if payments:
        add_row(8)
        for pay in payments:
            rn, row = add_row(19)
            m_lbl = 'Tiền mặt' if pay['paymentMethod'] == 'CASH' else 'Chuyển khoản'
            _text(row, 1, f'Thanh toán ({m_lbl})', 5)
            _text(row, 2, '', 5)
            merges.append(f'A{rn}:B{rn}')
            for c_i in range(3, 6):
                _text(row, c_i, '', 6)
            merges.append(f'C{rn}:E{rn}')
            _num(row, 6, Decimal(pay['amount']), 11)

    if merges:
        mc = SubElement(sheet, 'mergeCells', count=str(len(merges)))
        for ref in merges:
            SubElement(mc, 'mergeCell', ref=ref)

    SubElement(sheet, 'pageMargins', left='.35', right='.35', top='.5', bottom='.5', header='.2', footer='.2')
    SubElement(sheet, 'pageSetup', orientation='portrait', paperSize='9', fitToWidth='1', fitToHeight='1')

    styles = '''<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="2">
  <numFmt numFmtId="164" formatCode="#,##0.###"/>
  <numFmt numFmtId="165" formatCode="#,##0"/>
</numFmts>
<fonts count="5">
  <font><sz val="11"/><name val="Calibri"/><color rgb="FF1F2937"/></font>
  <font><b/><sz val="15"/><color rgb="FF894D5B"/><name val="Calibri"/></font>
  <font><b/><sz val="12"/><color rgb="FF1F2937"/><name val="Calibri"/></font>
  <font><i/><sz val="10"/><color rgb="FF6B7280"/><name val="Calibri"/></font>
  <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
</fonts>
<fills count="4">
  <fill><patternFill patternType="none"/></fill>
  <fill><patternFill patternType="gray125"/></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FF894D5B"/><bgColor indexed="64"/></patternFill></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FFFAF5F7"/><bgColor indexed="64"/></patternFill></fill>
</fills>
<borders count="2">
  <border><left/><right/><top/><bottom/><diagonal/></border>
  <border>
    <left style="thin"><color rgb="FFE5D5DC"/></left>
    <right style="thin"><color rgb="FFE5D5DC"/></right>
    <top style="thin"><color rgb="FFE5D5DC"/></top>
    <bottom style="thin"><color rgb="FFE5D5DC"/></bottom>
    <diagonal/>
  </border>
</borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="14">
  <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
  <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
  <xf numFmtId="0" fontId="2" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
  <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>
  <xf numFmtId="0" fontId="4" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
  <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>
  <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  <xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  <xf numFmtId="165" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>'''

    files = {
        '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
        '_rels/.rels': '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
        'xl/workbook.xml': '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Hoa don" sheetId="1" r:id="rId1"/></sheets></workbook>',
        'xl/_rels/workbook.xml.rels': '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
        'xl/styles.xml': styles.strip(),
        'xl/worksheets/sheet1.xml': tostring(sheet, encoding='utf-8', xml_declaration=True),
    }

    buf = BytesIO()
    with ZipFile(buf, 'w', ZIP_DEFLATED) as zf:
        for name, content in files.items():
            zf.writestr(name, content)
    buf.seek(0)
    return buf
