"""Small, dependency-free XLSX exporter for read-only report results.

All user-provided strings are inline strings, never formulas or hyperlinks.
"""
from datetime import date,datetime
from decimal import Decimal
from io import BytesIO
from zipfile import ZipFile,ZIP_DEFLATED
from xml.etree.ElementTree import Element,SubElement,tostring
import re

NS='http://schemas.openxmlformats.org/spreadsheetml/2006/main'
INVALID_XML=re.compile('[\x00-\x08\x0b\x0c\x0e-\x1f]')


def column(index):
    name=''
    while index:index,remainder=divmod(index-1,26);name=chr(65+remainder)+name
    return name


def text_cell(row,index,value,style=6):
    cell=SubElement(row,'c',r=f'{column(index)}{row.attrib["r"]}',t='inlineStr',s=str(style))
    node=SubElement(SubElement(cell,'is'),'t',{'xml:space':'preserve'})
    node.text=INVALID_XML.sub('',str(value))[:32767]


def cell(row,index,value,money=False):
    if value is None:text_cell(row,index,'—');return
    if isinstance(value,(datetime,date)):
        value=value.date() if isinstance(value,datetime) else value
        if value.year<1900:text_cell(row,index,value.isoformat());return
        serial=(value-date(1899,12,30)).days
        if value<date(1900,3,1):serial-=1
        node=SubElement(row,'c',r=f'{column(index)}{row.attrib["r"]}',s='5');SubElement(node,'v').text=str(serial);return
    if isinstance(value,(int,Decimal)) and not isinstance(value,bool):
        number=Decimal(value)
        if not number.is_finite():raise ValueError('Không thể xuất số liệu không hợp lệ.')
        # Excel only preserves 15 significant digits; keep larger exact values as text.
        if len(number.as_tuple().digits)>15 or number.adjusted()>14:text_cell(row,index,format(number,'f'));return
        node=SubElement(row,'c',r=f'{column(index)}{row.attrib["r"]}',s='4' if money else '3')
        SubElement(node,'v').text=format(number,'f');return
    text_cell(row,index,value)


def export(report,title,period,filter_text):
    if not report['available']:raise ValueError('Nguồn báo cáo chưa sẵn sàng.')
    sheet=Element('worksheet',xmlns=NS)
    views=SubElement(sheet,'sheetViews');view=SubElement(views,'sheetView',workbookViewId='0',showGridLines='0')
    columns=max(5,len(report['headers']));last=column(columns)
    widths=SubElement(sheet,'cols')
    for i in range(1,columns+1):SubElement(widths,'col',min=str(i),max=str(i),width='34' if i==2 else '23',customWidth='1')
    data=SubElement(sheet,'sheetData');merged=[]
    def line(values,style=None,height=None):
        number=len(data)+1;row=SubElement(data,'row',r=str(number))
        if height:row.set('ht',str(height));row.set('customHeight','1')
        for i,value in enumerate(values,1):
            if style is not None:text_cell(row,i,value,style)
            else:cell(row,i,value)
        return number,row
    for number,(value,style,height) in enumerate(((title,1,30),(period,0,22),(filter_text,0,30),
        (f'Dữ liệu tại {report["generated"]:%d/%m/%Y %H:%M:%S} · Giờ Việt Nam',0,22),(report['note'],6,62)),1):
        line([value],style,height);merged.append(f'A{number}:{last}{number}')
    line([])
    for label,value in report['summary']:
        _,row=line([label],0,22);cell(row,2,value,money='(đ)' in label)
    line([])
    header,_=line(report['headers'],2,30)
    for values in report['rows']:
        _,row=line([])
        height=max([20]+[min(150,16*(1+len(str(v))//(34 if i==2 else 23))) for i,v in enumerate(values,1) if isinstance(v,str)])
        row.set('ht',str(height));row.set('customHeight','1')
        for i,value in enumerate(values,1):cell(row,i,value,money='(đ)' in report['headers'][i-1])
    end=max(header,len(data));SubElement(view,'pane',ySplit=str(header),topLeftCell=f'A{header+1}',activePane='bottomLeft',state='frozen')
    SubElement(sheet,'autoFilter',ref=f'A{header}:{column(len(report["headers"]))}{end}')
    merges=SubElement(sheet,'mergeCells',count=str(len(merged)))
    for ref in merged:SubElement(merges,'mergeCell',ref=ref)
    if report.get('secondary'):
        line([]);line([report['secondary'].get('title','Diễn biến theo thời gian')],1,26)
        line(report['secondary']['headers'],2,26)
        for values in report['secondary']['rows']:line(values)
    SubElement(sheet,'pageMargins',left='.25',right='.25',top='.5',bottom='.5',header='.2',footer='.2')
    SubElement(sheet,'pageSetup',orientation='landscape',paperSize='9',fitToWidth='1',fitToHeight='0')
    styles='''<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="3"><numFmt numFmtId="164" formatCode="#,##0.###"/><numFmt numFmtId="165" formatCode="#,##0.00"/><numFmt numFmtId="166" formatCode="dd/mm/yyyy"/></numFmts><fonts count="3"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="16"/><color rgb="FF243447"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF243447"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="7"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment wrapText="1" vertical="top"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'''
    files={
        '[Content_Types].xml':'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
        '_rels/.rels':'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
        'xl/workbook.xml':'<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Bao cao" sheetId="1" r:id="rId1"/></sheets></workbook>',
        'xl/_rels/workbook.xml.rels':'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
        'xl/styles.xml':styles,'xl/worksheets/sheet1.xml':tostring(sheet,encoding='utf-8',xml_declaration=True)}
    output=BytesIO()
    with ZipFile(output,'w',ZIP_DEFLATED) as archive:
        for name,content in files.items():archive.writestr(name,content)
    if output.tell()>5*1024*1024:raise ValueError('File vượt 5 MB; thu hẹp bộ lọc trước khi xuất.')
    return output.getvalue()