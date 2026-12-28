import sys, os, zipfile, docx
from docx import Document
o = sys.argv[1]
def t(p): return "\n".join(x.text for x in Document(p).paragraphs)
def ck(n, f):
    try: r = f()
    except Exception as e: r = False; n += f" — {e}"
    print("PASS" if r else "FAIL", n)
ck("사본에 한글 입력", lambda: "한글 입력" in t(f"{o}/files/1-sample (편집).docx"))
ck("원본은 그대로", lambda: "한글 입력" not in t(f"{o}/files/1-sample.docx"))
ck("WebDAV 덮어쓰기", lambda: "dav-ok" in t(f"{o}/dav/문서/원격 시험.docx"))
ck("WebDAV .bak 남음", lambda: os.path.exists(f"{o}/dav/문서/원격 시험.docx.bak") and not os.path.exists(f"{o}/dav/문서/.원격 시험.docx.tmp"))
ck("FTP 덮어쓰기", lambda: "ftp-ok" in t(f"{o}/ftp/문서/원격 시험.docx"))
ck("FTP .bak 남음", lambda: os.path.exists(f"{o}/ftp/문서/원격 시험.docx.bak"))
ck("새 문서", lambda: "hello new\nsecond" in t(f"{o}/files/새로 만든 문서.docx"))
def memo():
    d = docx.Document(f"{o}/files/3-memo (편집).docx"); return [(c.author, c.text) for c in d.comments]
ck("메모와 답글", lambda: ("홍길동", "의견\n둘째 줄") in memo() and ("홍길동", "답글") in memo() and ("김검토", "오피스에서 단 메모입니다") in memo())
ck("답글 연결·해결 표시", lambda: (lambda x: x.count("paraIdParent") == 1 and x.count('done="1"') == 2)(zipfile.ZipFile(f"{o}/files/3-memo (편집).docx").read("word/commentsExtended.xml").decode()))
ck("목록에서 친 글자가 본문에 없음", lambda: "zzz" not in t(f"{o}/files/3-memo (편집).docx") and "애플TV에서 문서" in t(f"{o}/files/3-memo (편집).docx"))
import glob
ck("포커스 옮기기 실패 없음", lambda: not [l for f in glob.glob(f"{o}/*.log") for l in open(f, encoding="utf-8", errors="replace") if "focus not settled" in l])
O = f"{o}/files/4-ops (편집).docx"
X = lambda n="word/document.xml": zipfile.ZipFile(O).read(n).decode()
D = lambda: docx.Document(O)
ck("글자 모양", lambda: all(s in X() for s in ('<w:strike/>', 'w:eastAsia="바탕"', 'w:val="wave"', 'C00000')))
ck("문단 모양", lambda: all(s in X() for s in ('w:line="384"', 'w:fill="FFC000"', '<w:pBdr>', '<w:numPr>')) and "ganada" in X("word/numbering.xml"))
ck("제목 스타일", lambda: any(p.style.name == "Heading 1" and "가나다" in p.text for p in D().paragraphs))
ck("표와 계산식", lambda: (lambda t: t.cell(0, 0).text == "abc" and "SUM(ABOVE)" in X() and "<w:t>30</w:t>" in X() and len(t.columns) == 4)(D().tables[0]))
ck("칸 합치기·표 스타일", lambda: 'w:gridSpan w:val="2"' in X() and "TvBlue" in X("word/styles.xml"))
ck("그림·도형·차트", lambda: X().count("<wp:inline") >= 3 and "도형글" in X() and any("charts/" in n for n in zipfile.ZipFile(O).namelist()))
ck("바닥글·워터마크", lambda: "NUMPAGES" in "".join(X(n) for n in zipfile.ZipFile(O).namelist() if n.startswith("word/footer")) and "초안" in "".join(X(n) for n in zipfile.ZipFile(O).namelist() if n.startswith("word/header")))
ck("각주·목차·여백", lambda: "각주글" in X("word/footnotes.xml") and "TOC \\o" in X() and D().sections[-1].left_margin.pt == 36)
ck("웹·PDF 내보내기", lambda: "<table" in open(f"{o}/files/4-ops.html", encoding="utf-8").read() and open(f"{o}/files/4-ops.pdf", "rb").read(5) == b"%PDF-")
