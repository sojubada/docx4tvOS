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
