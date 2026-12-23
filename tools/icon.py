"""앱 아이콘(tvOS 네 겹)과 Top Shelf 를 그린다. 사용: python3 tools/icon.py docx|xlsx|pptx 결과.xcassets
세 앱이 같은 짜임(바탕 → 받침 → 물건 → 커서)을 쓰고, 물건과 색만 다르다. 원본은 이 파일뿐이다."""
import json, math, os, shutil, sys
import cairocffi as C
from PIL import Image, ImageFilter
import numpy as np
W, H = 1280, 768
APP = sys.argv[1]; OUT = sys.argv[2]
BG = dict(docx=("#2D5FB8", "#7FB2FF"), xlsx=("#0F6A48", "#5FD39A"), pptx=("#B23A1C", "#FFA265"))[APP]
hexc = lambda h, a=1: (*[int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)], a)

def surf(w=W, h=H):
    s = C.ImageSurface(C.FORMAT_ARGB32, w, h); return s, C.Context(s)
def img(s):
    a = np.ndarray((s.get_height(), s.get_width(), 4), np.uint8, bytes(s.get_data()), strides=(s.get_stride(), 4, 1)).copy()
    al = a[..., 3:4].astype(np.float32) / 255
    rgb = np.where(al > 0, a[..., :3] / np.maximum(al, 1e-6), 0).clip(0, 255).astype(np.uint8)[..., ::-1]
    return Image.fromarray(np.dstack([rgb, a[..., 3]]), "RGBA")
def rr(c, x, y, w, h, r):
    c.new_sub_path()
    for cx, cy, a in ((x + w - r, y + r, -90), (x + w - r, y + h - r, 0), (x + r, y + h - r, 90), (x + r, y + r, 180)):
        c.arc(cx, cy, r, math.radians(a), math.radians(a + 90))
    c.close_path()
def lin(c, y0, y1, a, b):
    g = C.LinearGradient(0, y0, 0, y1); g.add_color_stop_rgba(0, *hexc(a)); g.add_color_stop_rgba(1, *hexc(b)); c.set_source(g)
def shadow(im, blur, dy, alpha):
    a = im.split()[3].filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * alpha))
    m = Image.new("L", im.size); m.paste(a, (0, dy))
    k = Image.new("RGBA", im.size, (10, 14, 28, 0)); k.putalpha(m); return k

def back():
    s, c = surf(); g = C.LinearGradient(0, 0, W * .5, H); g.add_color_stop_rgba(0, *hexc(BG[1])); g.add_color_stop_rgba(1, *hexc(BG[0])); c.set_source(g); c.paint()
    c.set_source_rgba(1, 1, 1, .10); c.set_line_width(3)
    if APP == "docx":
        for y in range(60, H, 72): c.move_to(0, y); c.line_to(W, y)
    elif APP == "xlsx":
        for y in range(48, H, 96): c.move_to(0, y); c.line_to(W, y)
        for x in range(64, W, 144): c.move_to(x, 0); c.line_to(x, H)
    else:
        for a in range(-60, 61, 15):
            c.move_to(W / 2, -260); c.line_to(W / 2 + math.tan(math.radians(a)) * 1500, 1240)
    c.stroke(); return img(s).convert("RGB")

def lower():
    s, c = surf()
    if APP == "docx":   # 뒤에 놓인 종이
        c.save(); c.translate(W / 2 + 26, H / 2 + 6); c.rotate(math.radians(7)); rr(c, -205, -262, 410, 524, 26); lin(c, -262, 262, "#DCE8FF", "#B9D0F7"); c.fill(); c.restore()
    elif APP == "xlsx":
        rr(c, W / 2 - 330, H / 2 - 232, 660, 480, 22); lin(c, 150, 620, "#0E5A3E", "#0A4630"); c.fill()
    else:               # 뒤 슬라이드
        rr(c, W / 2 - 300, H / 2 - 262, 600, 370, 40); c.set_source_rgba(1, 1, 1, .45); c.fill()
    im = img(s); o = shadow(im, 22, 18, .45); o.alpha_composite(im); return o

def middle():
    s, c = surf()
    if APP == "docx":
        x, y, w, h = W / 2 - 215, H / 2 - 262, 410, 524
        f = 96
        c.move_to(x + 26, y); c.line_to(x + w - f, y); c.line_to(x + w, y + f); c.line_to(x + w, y + h - 26); c.arc(x + w - 26, y + h - 26, 26, 0, math.pi / 2)
        c.line_to(x + 26, y + h); c.arc(x + 26, y + h - 26, 26, math.pi / 2, math.pi); c.line_to(x, y + 26); c.arc(x + 26, y + 26, 26, math.pi, 1.5 * math.pi); c.close_path()
        lin(c, y, y + h, "#FFFFFF", "#EEF4FF"); c.fill()
        c.move_to(x + w - f, y); c.line_to(x + w - f, y + f - 18); c.arc_negative(x + w - f + 18, y + f - 18, 18, math.pi, math.pi / 2); c.line_to(x + w, y + f); c.close_path(); c.set_source_rgba(*hexc("#A9C6F5")); c.fill()
        rr(c, x + 54, y + 78, 190, 34, 17); c.set_source_rgba(*hexc("#2D5FB8")); c.fill()
        for i, ww in enumerate((300, 280, 304, 214)):
            rr(c, x + 54, y + 168 + i * 66, ww, 24, 12); c.set_source_rgba(*hexc("#A9BFE3")); c.fill()
    elif APP == "xlsx":
        x, y, cw, ch, g = W / 2 - 306, H / 2 - 208, 144, 100, 12
        for i in range(4):
            for j in range(4):
                px, py = x + j * (cw + g), y + i * (ch + g)
                rr(c, px, py, cw, ch, 10)
                if i == 0 or j == 0: lin(c, py, py + ch, "#BFEBD3", "#9FDDBC")
                else: lin(c, py, py + ch, "#FFFFFF", "#F1FBF5")
                c.fill()
                if i and j and (i, j) != (2, 2):
                    rr(c, px + 28, py + ch / 2 - 9, 88 if (i + j) % 2 else 62, 18, 9); c.set_source_rgba(*hexc("#8CC7A8")); c.fill()
    else:
        x, y, w, h = W / 2 - 330, H / 2 - 178, 660, 412
        rr(c, x, y, w, h, 44); lin(c, y, y + h, "#FFFFFF", "#FFF1E8"); c.fill()
        cx, cy, r = x + 196, y + h / 2, 122
        for a, b, col in ((-90, 150, "#D9532B"), (150, 230, "#FFB27F"), (230, 270, "#8A2D16")):
            c.move_to(cx, cy); c.arc(cx, cy, r, math.radians(a + 2), math.radians(b - 2)); c.close_path(); c.set_source_rgba(*hexc(col)); c.fill()
        rr(c, x + 372, y + 92, 216, 38, 19); c.set_source_rgba(*hexc("#8A2D16")); c.fill()
        for i, ww in enumerate((216, 170, 196)): rr(c, x + 372, y + 172 + i * 58, ww, 24, 12); c.set_source_rgba(*hexc("#F2B796")); c.fill()
    im = img(s); o = shadow(im, 16, 14, .42); o.alpha_composite(im); return o

def front():
    s, c = surf()
    if APP == "docx":      # 글 커서
        x, y = W / 2 + 40, H / 2 + 108
        c.set_line_width(18); c.set_line_cap(1); c.set_source_rgba(*hexc("#FF7A5C"))
        c.move_to(x, y - 62); c.line_to(x, y + 62); c.move_to(x - 24, y - 70); c.curve_to(x - 8, y - 70, x, y - 66, x, y - 54); c.curve_to(x, y - 66, x + 8, y - 70, x + 24, y - 70)
        c.move_to(x - 24, y + 70); c.curve_to(x - 8, y + 70, x, y + 66, x, y + 54); c.curve_to(x, y + 66, x + 8, y + 70, x + 24, y + 70); c.stroke()
    elif APP == "xlsx":    # 고른 칸
        px, py = W / 2 - 306 + 2 * 156, H / 2 - 208 + 2 * 112
        rr(c, px - 8, py - 8, 160, 116, 12); lin(c, py, py + 100, "#FFE08A", "#FFC94D"); c.fill_preserve(); c.set_source_rgba(*hexc("#0B4A33")); c.set_line_width(10); c.stroke()
        rr(c, px + 138, py + 94, 26, 26, 4); c.set_source_rgba(*hexc("#0B4A33")); c.fill()
    else:                  # 재생 단추
        x, y = W / 2 + 268, H / 2 + 190
        c.arc(x, y, 78, 0, 2 * math.pi); lin(c, y - 78, y + 78, "#5A1C0C", "#3A1006"); c.fill()
        c.set_line_join(1); c.set_line_width(12); c.move_to(x - 22, y - 34); c.line_to(x + 38, y); c.line_to(x - 22, y + 34); c.close_path(); c.set_source_rgba(1, 1, 1, 1); c.fill_preserve(); c.stroke()
    im = img(s); o = shadow(im, 9, 8, .5); o.alpha_composite(im); return o

layers = dict(back=back(), lower=lower(), middle=middle(), front=front())
flat = layers["back"].convert("RGBA")
for k in ("lower", "middle", "front"): flat.alpha_composite(layers[k])
info = {"author": "xcode", "version": 1}
def js(p, d): os.makedirs(p, exist_ok=True); json.dump(d, open(f"{p}/Contents.json", "w"))
shutil.rmtree(OUT, ignore_errors=True); js(OUT, {"info": info})
B = f"{OUT}/App Icon & Top Shelf Image.brandassets"
def imageset(p, stem, sizes, im):
    js(p, {"info": info, "images": [{"idiom": "tv", "filename": f"{stem}-{w}x{h}.png", "scale": f"{i + 1}x"} for i, (w, h) in enumerate(sizes)]})
    for w, h in sizes: im.resize((w, h), Image.LANCZOS).save(f"{p}/{stem}-{w}x{h}.png")
def stack(name, sizes):
    js(f"{B}/{name}.imagestack", {"info": info, "layers": [{"filename": f"{k}.imagestacklayer"} for k in ("Front", "Middle", "Lower", "Back")]})
    for k in ("Front", "Middle", "Lower", "Back"):
        js(f"{B}/{name}.imagestack/{k}.imagestacklayer", {"info": info})
        imageset(f"{B}/{name}.imagestack/{k}.imagestacklayer/Content.imageset", k.lower(), sizes, layers[k.lower()])
stack("App Icon", [(400, 240), (800, 480)]); stack("App Icon - App Store", [(1280, 768)])
def shelf(name, w, h):
    s, c = surf(w * 2, h * 2); g = C.LinearGradient(0, 0, w, h * 2); g.add_color_stop_rgba(0, *hexc(BG[1])); g.add_color_stop_rgba(1, *hexc(BG[0])); c.set_source(g); c.paint()
    im = img(s); art = Image.new("RGBA", (W, H))
    for k in ("lower", "middle", "front"): art.alpha_composite(layers[k])
    k = h * 2 * 1.02 / H; art = art.resize((int(W * k), int(H * k)), Image.LANCZOS); im.alpha_composite(art, ((w * 2 - art.width) // 2, max(0, (h * 2 - art.height) // 2)) if art.height <= h * 2 else (int((w * 2 - art.width) / 2), 0), (0, max(0, (art.height - h * 2) // 2)))
    imageset(f"{B}/{name}.imageset", name.lower().replace(" ", "-"), [(w, h), (w * 2, h * 2)], im.convert("RGB"))
shelf("Top Shelf Image", 1920, 720); shelf("Top Shelf Image Wide", 2320, 720)
js(B, {"info": info, "assets": [
    {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
    {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
    {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"},
    {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"}]})
flat.convert("RGB").resize((640, 384), Image.LANCZOS).save(f"/tmp/icon-{APP}.png")
