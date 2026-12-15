"""Small, dependency-free XLSX exporter for read-only report results.

All user-provided strings are inline strings, never formulas or hyperlinks.
"""
from datetime import date, datetime
from decimal import Decimal
from io import BytesIO
from zipfile import ZipFile, ZIP_DEFLATED
from xml.etree.ElementTree import Element, SubElement, tostring
import re

NS = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
INVALID_XML = re.compile('[\x00-\x08\x0b\x0c\x0e-\x1f]')


def column(index):
    name = ''
    while index:
        index, remainder = divmod(index - 1, 26)
        name = chr(65 + remainder) + name
    return name


def text_cell(row, index, value, style=7):
    cell_el = SubElement(row, 'c', r=f'{column(index)}{row.attrib["r"]}', t='inlineStr', s=str(style))
    node = SubElement(SubElement(cell_el, 'is'), 't', {'xml:space': 'preserve'})
    node.text = INVALID_XML.sub('', str(value))[:32767]


def cell(row, index, value, money=False, alt=False):
    if value is None:
        text_cell(row, index, '—', 13 if alt else 8)
        return
    if isinstance(value, (datetime, date)):
        value = value.date() if isinstance(value, datetime) else value
        if value.year < 1900:
            text_cell(row, index, value.isoformat(), 13 if alt else 8)
            return
        serial = (value - date(1899, 12, 30)).days
        if value < date(1900, 3, 1):
            serial -= 1
        node = SubElement(row, 'c', r=f'{column(index)}{row.attrib["r"]}', s='14' if alt else '9')
        SubElement(node, 'v').text = str(serial)
        return
    if isinstance(value, (int, Decimal)) and not isinstance(value, bool):
        number = Decimal(value)
        if not number.is_finite():
            raise ValueError('Không thể xuất số liệu không hợp lệ.')
        # Excel only preserves 15 significant digits; keep larger exact values as text.
        if len(number.as_tuple().digits) > 15 or number.adjusted() > 14:
            text_cell(row, index, format(number, 'f'), 12 if alt else 7)
            return
        if money:
            style_id = '16' if alt else '11'
        else:
            style_id = '15' if alt else '10'
        node = SubElement(row, 'c', r=f'{column(index)}{row.attrib["r"]}', s=style_id)
        SubElement(node, 'v').text = format(number, 'f')
        return
    text_cell(row, index, value, 12 if alt else 7)


def _compute_col_widths(headers, rows_data, summary, min_cols):
    total_cols = max(min_cols, len(headers))
    widths = [18] * total_cols
    for i, h in enumerate(headers):
        widths[i] = max(widths[i], min(34, len(str(h)) + 6))
    for r in rows_data[:200]:
        for i, val in enumerate(r):
            if i < total_cols and val is not None:
                s = f'{val:,.0f}' if isinstance(val, (int, Decimal)) else str(val)
                widths[i] = max(widths[i], min(38, len(s) + 5))
    # Summary labels sit in A:B merged; ensure A+B is wide enough
    if summary:
        max_lbl = max(len(str(lbl)) for lbl, _ in summary)
        if widths[0] + widths[1] < max_lbl + 6:
            widths[1] = max(widths[1], min(32, max_lbl + 6 - widths[0]))
    return widths


def export(report, title, period, filter_text):
    if not report['available']:
        raise ValueError('Nguồn báo cáo chưa sẵn sàng.')
    sheet = Element('worksheet', xmlns=NS)
    views = SubElement(sheet, 'sheetViews')
    view = SubElement(views, 'sheetView', workbookViewId='0', showGridLines='1')

    headers = report['headers']
    columns = max(5, len(headers))
    last = column(columns)
    col_widths = _compute_col_widths(headers, report['rows'], report.get('summary', ()), columns)

    widths_el = SubElement(sheet, 'cols')
    for i, w in enumerate(col_widths, 1):
        SubElement(widths_el, 'col', min=str(i), max=str(i), width=str(w), customWidth='1')

    data = SubElement(sheet, 'sheetData')
    merged = []

    def add_row(height=None):
        number = len(data) + 1
        row = SubElement(data, 'row', r=str(number))
        if height:
            row.set('ht', str(height))
            row.set('customHeight', '1')
        return number, row

    # Banner & metadata
    r1, row1 = add_row(30)
    text_cell(row1, 1, f'VETMATE · {title.upper()}', 1)
    for c_i in range(2, columns + 1):
        text_cell(row1, c_i, '', 1)
    merged.append(f'A{r1}:{last}{r1}')

    for meta_val in (
        period,
        filter_text,
        f'Dữ liệu tại {report["generated"]:%d/%m/%Y %H:%M:%S} · Giờ Việt Nam',
    ):
        rn, rown = add_row(19)
        text_cell(rown, 1, meta_val, 2)
        merged.append(f'A{rn}:{last}{rn}')

    note_text = str(report.get('note') or '')
    note_lines = max(2, 1 + len(note_text) // max(60, sum(col_widths) - 10))
    rn_note, row_note = add_row(min(110, note_lines * 16 + 10))
    for c_i in range(1, columns + 1):
        text_cell(row_note, c_i, note_text if c_i == 1 else '', 3)
    merged.append(f'A{rn_note}:{last}{rn_note}')

    add_row(10)

    # Summary KPI block (A:B merged label, C value)
    if report.get('summary'):
        r_sum_hdr, row_sh = add_row(22)
        for c_i in range(1, 4):
            text_cell(row_sh, c_i, 'TỔNG HỢP CHỈ SỐ' if c_i == 1 else '', 4)
        merged.append(f'A{r_sum_hdr}:C{r_sum_hdr}')

        for label, value in report['summary']:
            rn, row = add_row(22)
            text_cell(row, 1, label, 5)
            text_cell(row, 2, '', 5)
            merged.append(f'A{rn}:B{rn}')
            is_money = '(đ)' in str(label)
            if isinstance(value, (int, Decimal)) and not isinstance(value, bool):
                number = Decimal(value)
                node = SubElement(row, 'c', r=f'C{rn}', s='11' if is_money else '10')
                SubElement(node, 'v').text = format(number, 'f')
            else:
                text_cell(row, 3, value if value is not None else '—', 7)
        add_row(10)

    # Main table header
    header_row_num, hdr_row = add_row(28)
    for i, h in enumerate(headers, 1):
        text_cell(hdr_row, i, h, 4)

    # Main table rows
    for idx, values in enumerate(report['rows']):
        _, row = add_row()
        is_alt = idx % 2 == 1
        max_lines = 1
        for i, v in enumerate(values, 1):
            if isinstance(v, str) and i <= len(col_widths):
                max_lines = max(max_lines, 1 + len(v) // max(12, col_widths[i - 1] - 2))
            cell(row, i, v, money='(đ)' in headers[i - 1], alt=is_alt)
        row.set('ht', str(min(140, max(21, max_lines * 16 + 4))))
        row.set('customHeight', '1')

    end = max(header_row_num, len(data))
    SubElement(view, 'pane', ySplit=str(header_row_num), topLeftCell=f'A{header_row_num + 1}', activePane='bottomLeft', state='frozen')
    SubElement(sheet, 'autoFilter', ref=f'A{header_row_num}:{column(len(headers))}{end}')

    # Secondary breakdown table (if present)
    if report.get('secondary'):
        add_row(12)
        sec = report['secondary']
        sec_headers = sec['headers']
        sec_last = column(max(columns, len(sec_headers)))
        rs, row_s = add_row(26)
        for c_i in range(1, max(columns, len(sec_headers)) + 1):
            text_cell(row_s, c_i, sec.get('title', 'Diễn biến theo thời gian').upper() if c_i == 1 else '', 1)
        merged.append(f'A{rs}:{sec_last}{rs}')

        _, row_sh = add_row(26)
        for i, h in enumerate(sec_headers, 1):
            text_cell(row_sh, i, h, 4)
        for idx, values in enumerate(sec['rows']):
            _, row = add_row(21)
            is_alt = idx % 2 == 1
            for i, v in enumerate(values, 1):
                cell(row, i, v, money='(đ)' in sec_headers[i - 1], alt=is_alt)

    if merged:
        merges = SubElement(sheet, 'mergeCells', count=str(len(merged)))
        for ref in merged:
            SubElement(merges, 'mergeCell', ref=ref)

    SubElement(sheet, 'pageMargins', left='.3', right='.3', top='.45', bottom='.45', header='.2', footer='.2')
    SubElement(sheet, 'pageSetup', orientation='landscape', paperSize='9', fitToWidth='1', fitToHeight='0')

    # Styles:
    # 0: default
    # 1: banner title (navy/plum bold 14pt on soft tint)
    # 2: meta italic muted
    # 3: note box (soft fill + border + wrap)
    # 4: table header (white bold on #243447 + border)
    # 5: summary label (bold on #F1F5F9 + border)
    # 6: unused
    # 7: data text (border, wrap, left)
    # 8: data text centered (border)
    # 9: data date dd/mm/yyyy centered (border)
    # 10: data int/decimal #,##0.### right (border)
    # 11: data money #,##0 right (border)
    # 12..16: same as 7..11 with zebra #F8FAFC fill
    styles = '''<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="3">
  <numFmt numFmtId="164" formatCode="#,##0.###"/>
  <numFmt numFmtId="165" formatCode="#,##0"/>
  <numFmt numFmtId="166" formatCode="dd/mm/yyyy"/>
</numFmts>
<fonts count="5">
  <font><sz val="11"/><name val="Calibri"/><color rgb="FF1F2937"/></font>
  <font><b/><sz val="14"/><color rgb="FF894D5B"/><name val="Calibri"/></font>
  <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
  <font><i/><sz val="10"/><color rgb="FF4B5563"/><name val="Calibri"/></font>
  <font><b/><sz val="11"/><color rgb="FF1F2937"/><name val="Calibri"/></font>
</fonts>
<fills count="6">
  <fill><patternFill patternType="none"/></fill>
  <fill><patternFill patternType="gray125"/></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FF243447"/><bgColor indexed="64"/></patternFill></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FFFAF5F7"/><bgColor indexed="64"/></patternFill></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FFF1F5F9"/><bgColor indexed="64"/></patternFill></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/><bgColor indexed="64"/></patternFill></fill>
</fills>
<borders count="2">
  <border><left/><right/><top/><bottom/><diagonal/></border>
  <border>
    <left style="thin"><color rgb="FFCBD5E1"/></left>
    <right style="thin"><color rgb="FFCBD5E1"/></right>
    <top style="thin"><color rgb="FFCBD5E1"/></top>
    <bottom style="thin"><color rgb="FFCBD5E1"/></bottom>
    <diagonal/>
  </border>
</borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="17">
  <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
  <xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
  <xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment vertical="center"/></xf>
  <xf numFmtId="0" fontId="3" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>
  <xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
  <xf numFmtId="0" fontId="4" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
  <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>
  <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>
  <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="166" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  <xf numFmtId="0" fontId="0" fillId="5" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>
  <xf numFmtId="0" fontId="0" fillId="5" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="166" fontId="0" fillId="5" borderId="1" xfId="0" applyFill="1" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  <xf numFmtId="164" fontId="0" fillId="5" borderId="1" xfId="0" applyFill="1" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
  <xf numFmtId="165" fontId="0" fillId="5" borderId="1" xfId="0" applyFill="1" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>'''

    files = {
        '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
        '_rels/.rels': '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
        'xl/workbook.xml': '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Bao cao" sheetId="1" r:id="rId1"/></sheets></workbook>',
        'xl/_rels/workbook.xml.rels': '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
        'xl/styles.xml': styles.strip(),
        'xl/worksheets/sheet1.xml': tostring(sheet, encoding='utf-8', xml_declaration=True),
    }

    output = BytesIO()
    with ZipFile(output, 'w', ZIP_DEFLATED) as archive:
        for name, content in files.items():
            archive.writestr(name, content)
    if output.tell() > 5 * 1024 * 1024:
        raise ValueError('File vượt 5 MB; thu hẹp bộ lọc trước khi xuất.')
    return output.getvalue()
