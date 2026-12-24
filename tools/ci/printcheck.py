"""가상 프린터가 받은 파일을 풀어 쪽 수·글·크기를 견주고, 눈으로 볼 그림을 남긴다. printcheck.py out폴더 기대값.json"""
import glob, json, os, re, sys
import pypdfium2 as pdfium
from PIL import Image
o, want = sys.argv[1], json.load(open(sys.argv[2], encoding="utf-8"))
def ck(n, ok, d=""): print("PASS" if ok else "FAIL", n, d)
def urf(p):
    """AirPrint 그림(UNIRAST) 풀기 → [(머리, 그림)]"""
    b = open(p, "rb").read(); assert b[:8] == b"UNIRAST\0"; n = int.from_bytes(b[8:12], "big"); at = 12; out = []
    for _ in range(n):
        h = b[at:at + 32]; at += 32; bpp = h[0] // 8; w, hh, dpi = (int.from_bytes(h[k:k + 4], "big") for k in (12, 16, 20)); rows = []; y = 0
        while y < hh:
            rep = b[at] + 1; at += 1; r = bytearray()
            while len(r) < w * bpp:
                c = b[at]; at += 1
                if c < 128: r += b[at:at + bpp] * (c + 1); at += bpp
                elif c > 128: k = (257 - c) * bpp; r += b[at:at + k]; at += k
                else: r += b"\xff" * (w * bpp - len(r))
            assert len(r) == w * bpp, (y, len(r)); rows += [bytes(r)] * rep; y += rep
        assert y == hh; out.append((dict(bits=h[0], duplex=h[2], w=w, h=hh, dpi=dpi), Image.frombytes("RGB" if bpp == 3 else "L", (w, hh), b"".join(rows))))
    assert at == len(b), "남는 바이트"; return out
def files(k, e): return sorted(glob.glob(f"{o}/print/{k}/*.{e}"), key=lambda p: int(re.match(r"\d+", os.path.basename(p)).group()))
P, U = files("pdf", "pdf"), files("urf", "urf") + files("pdf", "urf")
ck("프린터가 받은 일의 수", [len(P), len(U)] == [len(want["pdf"]), len(want["urf"])], f"pdf {len(P)} urf {len(U)}")
for i, (p, w) in enumerate(zip(P, want["pdf"])):
    try:
        d = pdfium.PdfDocument(p); t = "".join(x.get_textpage().get_text_range() for x in d); sizes = {tuple(round(v) for v in x.get_size()) for x in d}
        for k, x in enumerate(d):
            if k < 4: x.render(scale=1.3).to_pil().convert("RGB").save(f"{o}/print-pdf{i + 1}-{k + 1}.jpg", quality=85)
        miss = [s for s in w["words"] if s.replace(" ", "") not in re.sub(r"\s", "", t)]
        ck(f"PDF {i + 1}", len(d) == w["pages"] and not miss and all(a < b for a, b in sizes), f"{len(d)}쪽 {sizes} {os.path.getsize(p)}바이트 빠진 글 {miss}")
    except Exception as e: ck(f"PDF {i + 1}", False, repr(e))
for i, (p, w) in enumerate(zip(U, want["urf"])):
    try:
        l = urf(p); ink = [round(1 - sum(v * k for k, v in enumerate(g.convert("L").histogram())) / 255 / g.width / g.height, 4) for _, g in l]
        for k, (_, g) in enumerate(l[:4]): g.convert("RGB").resize((g.width * 1000 // g.height, 1000)).save(f"{o}/print-urf{i + 1}-{k + 1}.jpg", quality=85)
        ck(f"URF {i + 1}", len(l) == w["pages"] and all(x > 0.0005 for x in ink), f"{len(l)}쪽 {l[0][0]} {os.path.getsize(p)}바이트 먹 {ink[:6]}")
    except Exception as e: ck(f"URF {i + 1}", False, repr(e))
log = "".join(open(f, encoding="utf-8", errors="replace").read() for f in glob.glob(f"{o}/*.log"))
ck("매수·양면을 프린터가 그대로 받음", "copies=2" in log and "sides=two-sided" in log and len(re.findall(r"accepted \| status=0 ", log)) == len(P) + len(U), str(re.findall(r"accepted \| status=\d+", log)))
