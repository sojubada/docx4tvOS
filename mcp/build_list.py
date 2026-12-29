#!/usr/bin/env python3
"""기능 목록(features/*.txt)으로 엑셀 파일을 만든다. 이미 있으면 시험 결과는 옮겨 온다.

    python3 build_list.py [office4tvos-features.xlsx]
"""
import re, os, sys
from openpyxl import Workbook, load_workbook
from openpyxl.formatting.rule import CellIsRule, FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.worksheet.datavalidation import DataValidation

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "office4tvos-features.xlsx")
HEAD = ["번호", "묶음", "기능", "구현", "앱에서 하는 법", "시험 문서", "시험 명령", "시뮬레이터", "기기(애플TV)", "시험한 때", "걸린 초", "결과 메모"]
WIDTH = [9, 13, 30, 8, 42, 14, 60, 12, 14, 18, 9, 60]
STATE = {"O": "됨", "P": "일부", "N": "없음", "X": "범위 밖", "M": "메뉴"}
FONT = "맑은 고딕"

def rows(path):
    group, n, tag = "", 0, os.path.basename(path)[0].upper()
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if not line or line[0] in "#@": continue
        if line[0] == "[": group = line[1:-1]; continue
        f = [x.strip() for x in line.split("|", 4)]
        f += [""] * (5 - len(f)); n += 1
        assert f[1] in STATE, line
        yield [f"{tag}{n:03d}", group, f[0], STATE[f[1]], f[2], f[3], "\n".join(x.strip().replace("\\;", ";") for x in re.split(r"(?<!\\);", f[4]) if x.strip())]


def main():
    old = {}
    if os.path.exists(OUT):
        for ws in load_workbook(OUT).worksheets[1:]:
            for r in ws.iter_rows(min_row=2, values_only=True):
                if r[2]: old[(ws.title, r[1], r[2])] = (r[3], r[6], list(r[7:12]))
    wb = Workbook(); top = wb.active; top.title = "요약"
    line = Border(bottom=Side("thin", color="D9D9D9")); names = []
    for app in ("docx", "xlsx", "pptx", "hwp"):
        p = os.path.join(HERE, "features", app + ".txt")
        if not os.path.exists(p): continue
        ws = wb.create_sheet(("HWP" if app == "hwp" else app) + "4tvOS"); names.append(ws.title); ws.append(HEAD)
        for r in rows(p):
            o = old.get((ws.title, r[1], r[2]))
            keep = o[2] if o and (o[1] or "").strip() == r[6].strip() else [None] * 5      # 시험 방법이 바뀌었으면 옛 결과는 버린다
            ws.append(r + keep)
        last = ws.max_row
        for i, w in enumerate(WIDTH): ws.column_dimensions[chr(65 + i)].width = w
        for c in ws[1]: c.font = Font(name=FONT, bold=True, color="FFFFFF"); c.fill = PatternFill("solid", fgColor="1F4E79"); c.alignment = Alignment(horizontal="center", vertical="center")
        ws.row_dimensions[1].height = 24
        for row in ws.iter_rows(min_row=2, max_row=last):
            for c in row:
                c.font = Font(name=FONT if c.column != 7 else "Consolas", size=10); c.border = line
                c.alignment = Alignment(vertical="center", wrap_text=c.column in (5, 7, 12), horizontal="center" if c.column in (1, 4, 6, 8, 9, 10, 11) else None)
                if c.column in (3, 5, 7, 12): c.data_type = "s" if c.value else c.data_type
        ws.freeze_panes = "D2"; ws.auto_filter.ref = f"A1:L{last}"
        def rule(rng, t, bg, fg): ws.conditional_formatting.add(rng, CellIsRule(operator="equal", formula=[f'"{t}"'], fill=PatternFill("solid", bgColor=bg), font=Font(color=fg)))
        for t, bg, fg in (("됨", "E2EFDA", "375623"), ("일부", "FFF2CC", "7F6000"), ("없음", "F8CBAD", "843C0C"), ("범위 밖", "EDEDED", "7F7F7F"), ("메뉴", "DDEBF7", "1F4E79")): rule(f"D2:D{last}", t, bg, fg)
        for t, bg, fg in (("통과", "C6EFCE", "006100"), ("실패", "FFC7CE", "9C0006")): rule(f"H2:I{last}", t, bg, fg)
        dv = DataValidation(type="list", formula1='"통과,실패,건너뜀"', allow_blank=True); dv.add(f"H2:I{last}"); ws.add_data_validation(dv)
        ws.page_setup.orientation = "landscape"; ws.page_setup.paperSize = 9; ws.page_setup.fitToHeight = 0; ws.sheet_properties.pageSetUpPr.fitToPage = True; ws.print_title_rows = "1:1"
    top["A1"] = "애플TV 문서 편집기 — 기능과 시험 결과"; top["A1"].font = Font(name=FONT, size=16, bold=True)
    top["A2"] = "구현률 = 됨 ÷ (됨 + 일부 + 없음). ‘범위 밖’은 애플TV 에서 할 수 없는 것이라 뺍니다. 시험 명령이 빈 줄은 손으로 볼 것입니다. ‘메뉴’는 마우스 오른쪽 단추 시험이라 구현률에 세지 않습니다."; top["A2"].font = Font(name=FONT, size=10, color="595959")
    head = ["앱", "됨", "일부", "없음", "범위 밖", "구현률", "자동 시험 있음", "시뮬레이터 통과", "시뮬레이터 실패", "기기 통과", "기기 실패"]
    for i, h in enumerate(head): top.cell(4, i + 1, h)
    for k, n in enumerate(names, 5):
        q = f"'{n}'!"; top.cell(k, 1, n)
        for i, t in enumerate(("됨", "일부", "없음", "범위 밖")): top.cell(k, i + 2, f'=COUNTIF({q}D:D,"{t}")')
        top.cell(k, 6, f'=IFERROR(B{k}/SUM(B{k}:D{k}),"-")').number_format = "0.0%"
        top.cell(k, 7, f'=COUNTIF({q}G:G,"?*")-1')
        for i, (c, t) in enumerate((("H", "통과"), ("H", "실패"), ("I", "통과"), ("I", "실패"))): top.cell(k, i + 8, f'=COUNTIF({q}{c}:{c},"{t}")')
    e = 4 + len(names); k = e + 1; top.cell(k, 1, "합계")
    for i in (2, 3, 4, 5, 7, 8, 9, 10, 11): c = chr(64 + i); top.cell(k, i, f"=SUM({c}5:{c}{e})")
    top.cell(k, 6, f"=B{k}/SUM(B{k}:D{k})").number_format = "0.0%"
    for r in top.iter_rows(min_row=4, max_row=k, max_col=11):
        for c in r: c.border = Border(*[Side("thin", color="BFBFBF")] * 4); c.alignment = Alignment(horizontal="left" if c.column == 1 else "center", vertical="center"); c.font = Font(name=FONT, bold=c.row in (4, k), color="FFFFFF" if c.row == 4 else "000000")
        if r[0].row == 4:
            for c in r: c.fill = PatternFill("solid", fgColor="1F4E79")
        if r[0].row == k:
            for c in r: c.fill = PatternFill("solid", fgColor="DDEBF7")
    top.column_dimensions["A"].width = 16
    for i in range(2, 12): top.column_dimensions[chr(64 + i)].width = 16
    top.freeze_panes = "A5"; top.sheet_view.showGridLines = False
    for n, t in enumerate(("시험하는 법", "1. 애플TV 앱 첫 화면 → 진단 → ‘기능 시험 연결 켜기’. 주소와 번호 여섯 자리가 나옵니다.", "2. 맥의 Claude 에 mcp/tvtest_mcp.py 를 붙입니다(방법: mcp/README.md).", "3. “docx 앱 192.168.0.20, 번호 123456 으로 연결하고 기능 시험 돌려 줘” 라고 말하면 ‘기기’ 칸이 채워집니다. 그동안 이 파일은 닫아 두십시오.", "4. 시험 명령이 빈 줄은 직접 해 보고 ‘기기’ 칸에서 통과·실패를 고릅니다."), k + 2):
        top.cell(n, 1, t).font = Font(name=FONT, size=11 if n == k + 2 else 10, bold=n == k + 2)
    top.page_setup.orientation = "landscape"; top.page_setup.paperSize = 9; top.page_setup.fitToHeight = 0; top.sheet_properties.pageSetUpPr.fitToPage = True
    wb.save(OUT); print(OUT, {w.title: w.max_row - 1 for w in wb.worksheets[1:]})
main()
