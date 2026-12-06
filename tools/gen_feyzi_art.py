# Feyzi art: the duotone tab icon sheet (white, 64 px cells, 10 per row: a soft 35 % fill + a crisp 100 % stroke, drawn at 8x and
# downsampled) and the Feyzi logo mark (rounded square, pink -> orange gradient, a bold geometric F). Writes PNG previews and the
# base64 into src/core/icons.lua and src/core/logo.lua (only the DATA line is replaced).
#   python tools/gen_feyzi_art.py
import base64, io, math, os, re
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CELL, SS = 64, 8
S = CELL * SS
W = int(3.6 * SS)
SOFT = (255, 255, 255, 92)
FULL = (255, 255, 255, 255)

def P(x, y): return (x * SS, y * SS)
def B(*box): return [c * SS for c in box]
class Pen:
    def __init__(self):
        self.im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        self.fill = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)
        self.f = ImageDraw.Draw(self.fill)
    def line(self, pts, w=W):
        pts = [P(*p) for p in pts]
        self.d.line(pts, fill=FULL, width=w, joint="curve")
        for p in (pts[0], pts[-1]): self.d.ellipse([p[0]-w/2, p[1]-w/2, p[0]+w/2, p[1]+w/2], fill=FULL)
    def poly(self, pts, soft=True, w=W):
        if soft: self.f.polygon([P(*p) for p in pts], fill=SOFT)
        self.line(list(pts) + [pts[0]], w)
    def ring(self, cx, cy, r, soft=False, w=W):
        if soft: self.f.ellipse(B(cx-r, cy-r, cx+r, cy+r), fill=SOFT)
        self.d.ellipse(B(cx-r, cy-r, cx+r, cy+r), outline=FULL, width=w)
    def disc(self, cx, cy, r, soft=False): (self.f if soft else self.d).ellipse(B(cx-r, cy-r, cx+r, cy+r), fill=SOFT if soft else FULL)
    def rrect(self, box, r, soft=False, w=W, solid=False):
        if soft: self.f.rounded_rectangle(B(*box), r*SS, fill=SOFT)
        if solid: self.d.rounded_rectangle(B(*box), r*SS, fill=FULL)
        else: self.d.rounded_rectangle(B(*box), r*SS, outline=FULL, width=w)
    def arc(self, box, a0, a1, w=W): self.d.arc(B(*box), a0, a1, fill=FULL, width=w)
    def out(self):
        base = self.fill.copy(); base.alpha_composite(self.im)
        return base.resize((CELL, CELL), Image.LANCZOS)

def car(p):
    p.poly([(10, 30), (17, 16), (47, 16), (54, 30), (56, 44), (8, 44)])
    p.line([(8, 30), (56, 30)]); p.disc(20, 46, 6); p.disc(44, 46, 6)
def person(p):
    p.ring(32, 20, 10, soft=True); p.poly([(12, 56), (16, 40), (48, 40), (52, 56)])
def eye(p):
    p.poly([(4, 32), (18, 18), (46, 18), (60, 32), (46, 46), (18, 46)]); p.disc(32, 32, 8)
def crosshair(p):
    p.ring(32, 32, 17, soft=True); p.disc(32, 32, 3.5)
    for a, b in (((32, 5), (32, 20)), ((32, 44), (32, 59)), ((5, 32), (20, 32)), ((44, 32), (59, 32))): p.line([a, b])
def pin(p):
    p.poly([(32, 58), (14, 32), (14, 22), (22, 10), (42, 10), (50, 22), (50, 32)]); p.disc(32, 25, 5)
def coin(p):
    p.ring(32, 32, 23, soft=True); p.line([(32, 18), (32, 46)]); p.line([(24, 24), (40, 24)]); p.line([(24, 40), (40, 40)])
def bolt(p):
    p.poly([(38, 6), (14, 36), (30, 36), (24, 58), (50, 26), (34, 26)])
def folder(p):
    p.poly([(8, 16), (26, 16), (31, 22), (56, 22), (56, 50), (8, 50)]); p.line([(8, 30), (56, 30)])
def gear(p):
    pts = []
    for i in range(16):
        a = math.radians(i * 22.5 + 11.25); r = 26 if i % 2 == 0 else 19
        pts.append((32 + r * math.cos(a), 32 + r * math.sin(a)))
    p.poly(pts); p.ring(32, 32, 7)
def shield(p):
    p.poly([(32, 6), (53, 14), (51, 36), (32, 58), (13, 36), (11, 14)]); p.line([(23, 32), (30, 39), (42, 25)])
def store(p):
    p.poly([(10, 26), (14, 10), (50, 10), (54, 26)]); p.line([(14, 30), (14, 54), (50, 54), (50, 30)]); p.rrect((26, 38, 38, 54), 2, soft=True)
def bomb(p):
    p.ring(28, 38, 17, soft=True); p.line([(40, 26), (48, 18)]); p.disc(52, 12, 4)
def sparkle(p):
    p.poly([(28, 6), (33, 25), (52, 30), (33, 35), (28, 54), (23, 35), (4, 30), (23, 25)]); p.disc(50, 50, 4); p.disc(50, 12, 3)
def hand(p):
    p.rrect((14, 28, 50, 58), 9, soft=True)
    for x, top in ((19, 14), (27, 8), (35, 10), (43, 16)): p.line([(x, 30), (x, top)])
def bell(p):
    p.poly([(14, 44), (16, 22), (24, 12), (40, 12), (48, 22), (50, 44), (56, 48), (8, 48)]); p.arc((26, 46, 38, 58), 0, 180)
def map_(p):
    p.poly([(8, 16), (22, 10), (42, 16), (56, 10), (56, 48), (42, 54), (22, 48), (8, 54)]); p.line([(22, 10), (22, 48)]); p.line([(42, 16), (42, 54)])
def sliders(p):
    for y, x in ((16, 42), (32, 22), (48, 36)):
        p.line([(8, y), (56, y)], int(3 * SS)); p.disc(x, y, 7, soft=True); p.ring(x, y, 6)
def flag(p):
    p.line([(14, 6), (14, 58)]); p.poly([(14, 10), (52, 10), (44, 21), (52, 32), (14, 32)])
def wifi(p):
    p.arc((6, 8, 58, 60), 225, 315); p.arc((16, 18, 48, 50), 225, 315); p.disc(32, 44, 4)
def sun(p):
    p.ring(32, 32, 11, soft=True)
    for k in range(8):
        a = math.radians(k * 45); p.line([(32 + 18 * math.cos(a), 32 + 18 * math.sin(a)), (32 + 25 * math.cos(a), 32 + 25 * math.sin(a))])
def grid(p):
    for x in (9, 35):
        for y in (9, 35): p.rrect((x, y, x + 20, y + 20), 5, soft=(x == 35 and y == 9))
def logs(p):
    p.rrect((6, 10, 58, 54), 8, soft=True); p.line([(16, 24), (23, 31), (16, 38)]); p.line([(29, 40), (46, 40)])

ICONS = [car, person, eye, crosshair, pin, coin, bolt, folder, gear, shield, store, bomb, sparkle, hand, bell, map_, sliders, flag, wifi, sun, grid, logs]
COLS = 10

def sheet():
    sh = Image.new("RGBA", (CELL * COLS, CELL * ((len(ICONS) + COLS - 1) // COLS)), (0, 0, 0, 0))
    for i, fn in enumerate(ICONS):
        p = Pen(); fn(p)
        sh.paste(p.out(), ((i % COLS) * CELL, (i // COLS) * CELL))
    return sh

def logo(size=192):
    s = size * 4
    grad = Image.new("RGBA", (s, s))
    a, b = (255, 77, 128), (255, 154, 84)
    px = grad.load()
    for y in range(s):
        for x in range(s):
            t = (x + y) / (2 * s)
            px[x, y] = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,)
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s - 1, s - 1], int(s * 0.28), fill=255)
    out = Image.new("RGBA", (s, s), (0, 0, 0, 0)); out.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(out)
    u = s / 64
    white = (255, 255, 255, 255)
    # geometric F: a stem and two bars with rounded ends, the lower bar shorter, plus a dot (the "i" of Feyzi)
    d.rounded_rectangle([20 * u, 14 * u, 29 * u, 50 * u], 4.5 * u, fill=white)
    d.rounded_rectangle([20 * u, 14 * u, 46 * u, 23 * u], 4.5 * u, fill=white)
    d.rounded_rectangle([20 * u, 28 * u, 39 * u, 36 * u], 4 * u, fill=white)
    d.ellipse([40 * u, 41 * u, 48 * u, 49 * u], fill=(255, 255, 255, 215))
    return out.resize((size, size), Image.LANCZOS)

def b64(im):
    buf = io.BytesIO(); im.save(buf, "PNG", optimize=True); return base64.b64encode(buf.getvalue()).decode(), len(buf.getvalue())

def put(path, data):
    src = open(path, encoding="utf-8").read()
    src2, n = re.subn(r'local DATA = "[^"]*"', 'local DATA = "' + data + '"', src, count=1)
    assert n == 1, path
    open(path, "w", encoding="utf-8", newline="\n").write(src2)

if __name__ == "__main__":
    img = os.path.join(ROOT, "tools", "images")
    sh = sheet(); sh.save(os.path.join(img, "feyzi_icons.png"))
    prev = Image.new("RGBA", sh.size, (24, 20, 30, 255)); prev.alpha_composite(sh); prev.resize((sh.width * 2, sh.height * 2), Image.NEAREST).save(os.path.join(img, "feyzi_icons_preview.png"))
    lg = logo(); lg.save(os.path.join(img, "feyzi_logo.png"))
    d, n = b64(sh); put(os.path.join(ROOT, "src", "core", "icons.lua"), d); print("icons", len(ICONS), n, "bytes")
    d, n = b64(lg); put(os.path.join(ROOT, "src", "core", "logo.lua"), d); print("logo", n, "bytes")
