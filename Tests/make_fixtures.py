"""시험용 문서를 만든다. 사용: python3 -I Tests/make_fixtures.py 출력폴더"""
import io, sys
from docx import Document
from docx.shared import Pt, RGBColor, Inches
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml.ns import qn
from docx.oxml import OxmlElement
from PIL import Image
out = sys.argv[1]
im = Image.new("RGB", (320, 160), (59, 111, 212)); b = io.BytesIO(); im.save(b, "PNG")
d = Document()
d.add_heading("애플TV에서 문서 편집하기", 0)
d.add_heading("1. 개요", 1)
p = d.add_paragraph("이 문서는 "); r = p.add_run("굵은 글"); r.bold = True
p.add_run("과 "); r = p.add_run("빨간 큰 글"); r.font.color.rgb = RGBColor(0xC0, 0x20, 0x20); r.font.size = Pt(18)
p.add_run("을 섞어 시험합니다. The quick brown fox jumps over the lazy dog. " * 3)
h = OxmlElement("w:hyperlink"); h.set(qn("r:id"), d.part.relate_to("https://example.com", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink", is_external=True))
rr = OxmlElement("w:r"); t = OxmlElement("w:t"); t.text = "링크 글"; rr.append(t); h.append(rr); p._p.append(h)
bm = OxmlElement("w:bookmarkStart"); bm.set(qn("w:id"), "7"); bm.set(qn("w:name"), "여기"); p._p.append(bm)
be = OxmlElement("w:bookmarkEnd"); be.set(qn("w:id"), "7"); p._p.append(be)
for s in ("첫째 항목", "둘째 항목", "셋째 항목"): d.add_paragraph(s, style="List Bullet")
for s in ("하나", "둘"): d.add_paragraph(s, style="List Number")
c = d.add_paragraph("가운데 정렬"); c.alignment = WD_ALIGN_PARAGRAPH.CENTER
t = d.add_table(rows=3, cols=3); t.style = "Light Grid Accent 1"
for i in range(3):
    for j in range(3): t.cell(i, j).text = f"{'제목' if i == 0 else '값'} {i}-{j}"
t.cell(1, 0).merge(t.cell(2, 0))
d.add_paragraph("그림 앞"); d.add_picture(io.BytesIO(b.getvalue()), width=Inches(3))
d.add_heading("2. 긴 글", 1)
for k in range(30): d.add_paragraph(f"{k + 1}번째 문단입니다. 쪽이 넘어가는지 보려고 넣은 글이며 줄이 두 줄 이상이 되도록 조금 길게 적었습니다. 가나다라마바사 아자차카타파하.")
d.save(f"{out}/1-sample.docx")

import openpyxl
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.chart import BarChart, Reference
w = openpyxl.Workbook(); s = w.active; s.title = "예산"
s.append(["항목", "1월", "2월", "3월", "합계"])
for i, (n, *v) in enumerate([("인건비", 1200, 1250, 1300), ("장비비", 340.5, 0, 125), ("재료비", 88, 92, 101)], 2):
    s.append([n, *v, f"=SUM(B{i}:D{i})"])
s.append(["합계"] + [f"=SUM({c}2:{c}4)" for c in "BCDE"])
for c in s[1]: c.font = Font(bold=True, color="FFFFFF"); c.fill = PatternFill("solid", fgColor="1F7A4D"); c.alignment = Alignment(horizontal="center")
for row in s["B2:E5"]:
    for c in row: c.number_format = "#,##0"; c.border = Border(bottom=Side("thin", color="AAAAAA"))
s.column_dimensions["A"].width = 16; s.freeze_panes = "B2"
s["A7"] = "메모: 글은 빈 옆 칸으로 넘칩니다"; s.merge_cells("A9:C9"); s["A9"] = "합친 칸"
ch = BarChart(); ch.add_data(Reference(s, min_col=2, max_col=4, min_row=1, max_row=4), titles_from_data=True); ch.set_categories(Reference(s, min_col=1, min_row=2, max_row=4)); s.add_chart(ch, "G2")
s2 = w.create_sheet("둘째 시트"); s2["B3"] = "=예산!E5*2"; s2["A1"] = "다른 시트 참조"
w.save(f"{out}/1-sample.xlsx")

from pptx import Presentation
from pptx.util import Inches as I, Pt as P
from pptx.dml.color import RGBColor as C
from pptx.enum.shapes import MSO_SHAPE
from pptx.chart.data import CategoryChartData
from pptx.enum.chart import XL_CHART_TYPE
p = Presentation(); p.slide_width, p.slide_height = I(13.333), I(7.5)
s = p.slides.add_slide(p.slide_layouts[0]); s.shapes.title.text = "애플TV 발표 편집기"; s.placeholders[1].text = "키보드와 마우스로 편집"
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "주요 기능"; tf = s.placeholders[1].text_frame; tf.text = "글 고치기"
for x in ("개체 옮기기", "크기 바꾸기"): tf.add_paragraph().text = x
s = p.slides.add_slide(p.slide_layouts[6])
a = s.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, I(1), I(1), I(4), I(2)); a.text_frame.text = "둥근 상자"; a.fill.solid(); a.fill.fore_color.rgb = C(0xD9, 0x5B, 0x2B)
tb = s.shapes.add_textbox(I(6), I(1), I(5), I(1)); q = tb.text_frame.paragraphs[0]; r = q.add_run(); r.text = "굵은 글상자"; r.font.bold = True; r.font.size = P(32)
s.shapes.add_picture(io.BytesIO(b.getvalue()), I(1), I(4), I(4))
cd = CategoryChartData(); cd.categories = ["가", "나", "다"]; cd.add_series("값", (3, 7, 5)); s.shapes.add_chart(XL_CHART_TYPE.COLUMN_CLUSTERED, I(7), I(3), I(5), I(4), cd)
g = s.shapes.add_group_shape(); g.shapes.add_shape(MSO_SHAPE.OVAL, I(5.3), I(5), I(1), I(1)).text_frame.text = "묶음"
p.save(f"{out}/1-sample.pptx")

# 큰 문서: 느려지지 않는지 본다
d = Document()
for k in range(3000):
    if k % 60 == 0: d.add_heading(f"{k // 60 + 1}장", 1)
    d.add_paragraph(f"{k + 1}번째 문단입니다. 큰 문서에서도 글자를 칠 때 밀리지 않는지 보려고 넣은 글입니다. " * (1 + k % 3))
    if k % 300 == 150:
        t = d.add_table(rows=8, cols=4); t.style = "Table Grid"
        for c in t._cells: c.text = "칸"
d.save(f"{out}/2-big.docx")
w = openpyxl.Workbook(); s = w.active; s.title = "큰 표"
for r in range(1, 4001): s.append([f"항목 {r}"] + [r * c % 977 for c in range(1, 12)] + [f"=SUM(B{r}:L{r})"])
s["N1"] = "=SUM(M1:M4000)"; w.save(f"{out}/2-big.xlsx")
p = Presentation(); p.slide_width, p.slide_height = I(13.333), I(7.5)
for k in range(80):
    s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = f"{k + 1}번 슬라이드"; s.placeholders[1].text = "큰 발표 문서 시험"
    s.shapes.add_picture(io.BytesIO(b.getvalue()), I(8), I(4), I(4))
p.save(f"{out}/2-big.pptx")

# 새 기능 시험용
Image.new("RGB", (400, 240), (240, 180, 60)).save(f"{out}/6-pic.png")
d = Document()
for t in ("시험 문서", "가나다 첫째 문단입니다 Hello World", "둘째 문단 banana", "셋째 문단 apple", "끝 문단"): d.add_paragraph(t)
d.save(f"{out}/4-ops.docx")
d = Document(); d.add_paragraph("표 시험"); t = d.add_table(rows=4, cols=3); t.style = "Table Grid"
for i, r in enumerate([("이름", "수량", "금액"), ("가위", "12", "3000"), ("풀", "50", "1200"), ("합계", "", "")]):
    for j, x in enumerate(r): t.cell(i, j).text = x
d.add_paragraph("표 뒤"); d.save(f"{out}/5-table.docx")
d = Document(); p = d.add_paragraph("처음 글 "); W = "w:"
def el(n, **a):
    e = OxmlElement(n)
    for k, v in a.items(): e.set(qn("w:" + k), v)
    return e
i = el("w:ins", id="901", author="검토자", date="2026-12-28T00:00:00Z"); r = el("w:r"); x = el("w:t"); x.text = "넣은 글"; r.append(x); i.append(r); p._p.append(i)
i = el("w:del", id="902", author="검토자", date="2026-12-28T00:00:00Z"); r = el("w:r"); x = el("w:delText"); x.text = "지운 글"; r.append(x); i.append(r); p._p.append(i)
d.settings.element.insert(0, el("w:trackRevisions")); d.save(f"{out}/6-track.docx")
