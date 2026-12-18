"""Mac-like desktop with windows, dock and the floating Vitrin Mirror iPhone (live screen)."""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
W, H = 1920, 1080
HN = "/System/Library/Fonts/HelveticaNeue.ttc"; MENLO = "/System/Library/Fonts/Menlo.ttc"
def font(sz, bold=True): return ImageFont.truetype(HN, int(sz), index=1 if bold else 0)
def mono(sz): return ImageFont.truetype(MENLO, int(sz), index=0)
R = "/Users/aminfardin/BezelClone/promo/raw/"
def ease(t): t = max(0, min(1, t)); return t * t * (3 - 2 * t)

def rmask(size, r):
    m = Image.new("L", size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), r, fill=255); return m

# ---------- wallpaper ----------
def _wall():
    y, x = np.mgrid[0:H, 0:W] / np.array([H, W]).reshape(2, 1, 1) if False else (np.mgrid[0:H, 0:W][0] / H, np.mgrid[0:H, 0:W][1] / W)
    img = np.zeros((H, W, 3)) + np.array([10, 18, 38])
    for cx, cy, r, col in [(0.15, 0.85, 0.55, (14, 150, 150)), (0.8, 0.2, 0.5, (95, 60, 175)), (0.55, 0.65, 0.45, (35, 85, 190)), (0.95, 0.95, 0.4, (20, 120, 140))]:
        d = np.exp(-(((x - cx) * 1.6) ** 2 + (y - cy) ** 2) / (r ** 2 * 0.35))
        img += d[..., None] * np.array(col) * 0.9
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert("RGBA")
WALL = _wall()
WALL_BLUR = WALL.filter(ImageFilter.GaussianBlur(30))

def menubar(c, app):
    bar = WALL_BLUR.crop((0, 0, W, 34)); bar.alpha_composite(Image.new("RGBA", (W, 34), (18, 22, 30, 140)))
    c.alpha_composite(bar); d = ImageDraw.Draw(c)
    d.ellipse((22, 10, 36, 24), fill=(255, 255, 255, 255))
    d.text((54, 8), app, font=font(18), fill=(255, 255, 255, 255))
    x = 54 + d.textlength(app, font=font(18)) + 26
    for m in ["File", "Edit", "View", "Window", "Help"]:
        d.text((x, 8), m, font=font(18, False), fill=(255, 255, 255, 235)); x += d.textlength(m, font=font(18, False)) + 24
    d.text((W - 190, 8), "Thu 18 Dec  9:41", font=font(18, False), fill=(255, 255, 255, 255))

DOCK_COLS = [(52, 120, 246), (52, 199, 89), (255, 149, 0), (255, 59, 48), (175, 82, 222), (90, 200, 250), (255, 204, 0), (40, 40, 46), (11, 184, 179), (142, 142, 147)]
def dock(c, icon):
    n = len(DOCK_COLS) + 1; s = 72; gap = 14; w = n * s + (n + 1) * gap; x0 = (W - w) // 2; y0 = H - s - 2 * gap - 6
    bg = WALL_BLUR.crop((x0, y0, x0 + w, y0 + s + 2 * gap)); bg.alpha_composite(Image.new("RGBA", bg.size, (255, 255, 255, 50)))
    bg.putalpha(rmask(bg.size, 26)); c.alpha_composite(bg, (x0, y0)); d = ImageDraw.Draw(c)
    for i in range(n):
        x = x0 + gap + i * (s + gap); y = y0 + gap
        if i == n - 1:
            ic = icon.resize((s, s), Image.LANCZOS); c.alpha_composite(ic, (x, y)); d.ellipse((x + s / 2 - 3, y + s + 4, x + s / 2 + 3, y + s + 10), fill=(255, 255, 255, 230)); continue
        col = DOCK_COLS[i]; d.rounded_rectangle((x, y, x + s, y + s), 17, fill=col + (255,))
        k = i % 4
        if k == 0: d.ellipse((x + 20, y + 20, x + s - 20, y + s - 20), outline=(255, 255, 255, 255), width=5)
        elif k == 1: d.rounded_rectangle((x + 18, y + 22, x + s - 18, y + s - 22), 6, outline=(255, 255, 255, 255), width=5)
        elif k == 2: [d.line((x + 20, y + 24 + j * 12, x + s - 20, y + 24 + j * 12), fill=(255, 255, 255, 255), width=4) for j in range(3)]
        else: d.polygon([(x + 22, y + s - 20), (x + s / 2, y + 18), (x + s - 22, y + s - 20)], outline=(255, 255, 255, 255), width=5)

# ---------- windows ----------
def window(w, h, title, dark, body):
    im = Image.new("RGBA", (w, h), (34, 36, 42, 255) if dark else (246, 247, 248, 255)); d = ImageDraw.Draw(im)
    d.rectangle((0, 0, w, 40), fill=(44, 46, 54, 255) if dark else (232, 234, 236, 255))
    for i, col in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]): d.ellipse((16 + i * 22, 13, 30 + i * 22, 27), fill=col)
    f = font(16); tw = d.textlength(title, font=f); d.text(((w - tw) / 2, 11), title, font=f, fill=(210, 212, 218, 255) if dark else (70, 74, 80, 255))
    body(im, d); im.putalpha(rmask((w, h), 14)); return im

CODE = [("import", " SwiftUI", ""), ("", "", ""), ("struct", " CarListView", ": View {"), ("    @State", " var", " cars: [Car] = []"), ("    @State", " var", " query = \"\""), ("", "", ""),
        ("    var", " body", ": some View {"), ("        NavigationStack", " {", ""), ("            List", "(filtered) { car in", ""), ("                CarRow", "(car: car)", ""), ("            }", "", ""),
        ("            .searchable", "(text: $query)", ""), ("            .navigationTitle", "(\"Search\")", ""), ("            .task", " { await load() }", ""), ("        }", "", ""), ("    }", "", ""), ("", "", ""),
        ("    var", " filtered", ": [Car] {"), ("        query.isEmpty", " ? cars :", ""), ("            cars.filter", " { $0.name.contains(query) }", ""), ("    }", "", ""), ("}", "", "")]
def code_body(n_lines):
    def b(im, d):
        w, h = im.size; d.rectangle((0, 40, 230, h), fill=(28, 30, 35, 255))
        for i, fn in enumerate(["MyApp", "  App.swift", "  CarListView.swift", "  CarRow.swift", "  Car.swift", "  API.swift", "  Assets"]):
            d.text((18, 62 + i * 30), fn, font=font(16, i == 0 or i == 2), fill=(230, 232, 236, 255) if i == 2 else (150, 155, 165, 255))
        d.rectangle((230, 40, w, 74), fill=(38, 40, 46, 255)); d.text((250, 49), "CarListView.swift", font=font(15), fill=(220, 220, 225, 255))
        f = mono(19)
        for i, (a, bb, cc) in enumerate(CODE[:n_lines]):
            y = 92 + i * 27; d.text((248, y), "%2d" % (i + 1), font=f, fill=(90, 95, 105, 255)); x = 300
            for txt, col in [(a, (252, 95, 163)), (bb, (103, 183, 164) if bb.strip()[:1].isupper() else (208, 191, 105)), (cc, (220, 220, 225))]:
                d.text((x, y), txt, font=f, fill=col + (255,)); x += d.textlength(txt, font=f)
    return b

SITE = Image.open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "site.png")).convert("RGBA")
def browser_body(im, d):
    w, h = im.size; d.rounded_rectangle((w / 2 - 230, 7, w / 2 + 230, 33), 8, fill=(255, 255, 255, 255))
    d.text((w / 2 - 70, 10), "vitrinmirror.com", font=font(15, False), fill=(80, 84, 90, 255))
    s = SITE.resize((w, int(SITE.height * w / SITE.width)), Image.LANCZOS); im.alpha_composite(s.crop((0, 0, w, h - 40)), (0, 40))

def design_body(im, d):
    w, h = im.size; d.rectangle((0, 40, 220, h), fill=(255, 255, 255, 255)); d.rectangle((w - 260, 40, w, h), fill=(255, 255, 255, 255))
    for i, n in enumerate(["Pages", "  Home", "  Search", "  Details", "Layers", "  Header", "  Card", "  Tab bar"]):
        d.text((18, 60 + i * 30), n, font=font(15, n.strip() in ("Pages", "Layers")), fill=(60, 64, 70, 255))
    for i, n in enumerate(["Frame", "W 393   H 852", "Fill", "Corner radius 24", "Shadow"]):
        d.text((w - 240, 60 + i * 34), n, font=font(15, i in (0, 2, 4)), fill=(60, 64, 70, 255))
    d.rectangle((w - 240, 240, w - 30, 270), fill=(11, 184, 179, 255))
    d.rectangle((220, 40, w - 260, h), fill=(229, 231, 234, 255))
    for i in range(3):
        x = 270 + i * 230; y = 110; d.text((x, y - 26), ["Home", "Search", "Details"][i], font=font(14), fill=(100, 104, 110, 255))
        d.rounded_rectangle((x, y, x + 200, y + 420), 22, fill=(255, 255, 255, 255))
        d.rounded_rectangle((x + 14, y + 20, x + 186, y + 60), 10, fill=(236, 246, 245, 255))
        for j in range(3):
            d.rounded_rectangle((x + 14, y + 76 + j * 104, x + 186, y + 166 + j * 104), 12, fill=[(11, 184, 179), (120, 150, 240), (250, 180, 90)][(i + j) % 3] + (255,))
    d.rounded_rectangle((268 + 230, 108, 268 + 230 + 204, 108 + 424), 23, outline=(11, 140, 255, 255), width=3)

def slides_body(im, d):
    w, h = im.size; d.rectangle((0, 40, 200, h), fill=(236, 237, 240, 255))
    for i in range(4):
        d.rounded_rectangle((24, 62 + i * 110, 176, 152 + i * 110), 6, fill=(255, 255, 255, 255), outline=(11, 184, 179, 255) if i == 1 else (210, 212, 216, 255), width=3 if i == 1 else 1)
    d.rectangle((200, 40, w, h), fill=(64, 66, 72, 255))
    x0, y0, x1, y1 = 250, 90, w - 50, h - 50; d.rectangle((x0, y0, x1, y1), fill=(8, 40, 46, 255))
    d.text((x0 + 60, y0 + 50), "Live app demo", font=font(52), fill=(255, 255, 255, 255))
    d.text((x0 + 62, y0 + 120), "New search · Q1 release", font=font(26, False), fill=(150, 225, 220, 255))
    for i, v in enumerate([0.35, 0.5, 0.45, 0.7, 0.9]):
        bh = (y1 - y0 - 260) * v; d.rounded_rectangle((x0 + 70 + i * 110, y1 - 50 - bh, x0 + 140 + i * 110, y1 - 50), 8, fill=(11, 184, 179, 255) if i == 4 else (60, 120, 125, 255))

WW, WH = 1400, 740
BROWSER = window(1160, 660, "Vitrin Mirror — Your iPhone, live on your Mac", False, browser_body)
DESIGN = window(WW, WH, "Car app — Design", False, design_body)
SLIDES = window(WW, WH, "App demo — Slides", False, slides_body)
CODE_W = {n: window(WW, WH, "MyApp — CarListView.swift", True, code_body(n)) for n in range(14, len(CODE) + 1)}

SHADOWS = {}
def shadow_paste(c, im, x, y, blur=30, op=120):
    k = (im.size, blur, op)
    if k not in SHADOWS:
        s = Image.new("RGBA", (im.width + blur * 4, im.height + blur * 4), (0, 0, 0, 0)); sh = Image.new("RGBA", im.size, (0, 0, 0, op)); sh.putalpha(im.split()[3].point(lambda v: op if v > 10 else 0))
        s.alpha_composite(sh, (blur * 2, blur * 2)); SHADOWS[k] = s.filter(ImageFilter.GaussianBlur(blur))
    c.alpha_composite(SHADOWS[k], (int(x - blur * 2), int(y - blur * 2 + 14))); c.alpha_composite(im, (int(x), int(y)))

# ---------- the iPhone ----------
FRAME = Image.open(R + "f-black-1.png").convert("RGBA")
PH_H = 820; PH_W = round(PH_H * FRAME.width / FRAME.height)
FR = FRAME.resize((PH_W, PH_H), Image.LANCZOS)
SB = (round(PH_W * 0.034), round(PH_H * 0.015), round(PH_W * 0.966), round(PH_H * 0.985)); SW, SH = SB[2] - SB[0], SB[3] - SB[1]
SMASK = rmask((SW, SH), round(PH_W * 0.12))
S1 = Image.open("/tmp/scr-f-black-1.png").convert("RGBA"); S2 = Image.open("/tmp/scr-f-black-2.png").convert("RGBA")
K = 3  # render phone screens at 3x then shrink
def shrink(im): return im.resize((SW, SH), Image.LANCZOS)
SCR1, SCR2 = shrink(S1), shrink(S2)
# scrolling list for screen 1: fixed header (0..28.5 %) + tab bar (90.5 %..), middle repeats
def _s1_long():
    hdr, mid, tab = int(S1.height * 0.285), int(S1.height * 0.905), S1.height
    body = S1.crop((0, hdr, S1.width, mid)); long = Image.new("RGBA", (S1.width, body.height * 3), (255, 255, 255, 255))
    for i in range(3): long.alpha_composite(body, (0, i * body.height))
    return S1.crop((0, 0, S1.width, hdr)), long, S1.crop((0, mid, S1.width, tab)), hdr, mid
S1_HDR, S1_LONG, S1_TAB, S1_H0, S1_H1 = _s1_long()
def screen1(scroll):  # scroll in fraction of screen height
    im = S1.copy(); off = int(scroll * S1.height)
    im.alpha_composite(S1_LONG.crop((0, off, S1.width, off + S1_H1 - S1_H0)), (0, S1_H0)); im.alpha_composite(S1_TAB, (0, S1_H1))
    return shrink(im)

ICV = Image.open(R + "f-black-2.png").convert("RGBA")
def _icons():
    s2 = S2; teal = s2.crop((172, 40, 292, 160)).resize((240, 240), Image.LANCZOS)
    vc = Image.new("RGBA", (240, 240), (255, 255, 255, 255)); v = S1.crop((56, 34, 112, 118)); v = v.resize((int(v.width * 2.1), int(v.height * 2.1)), Image.LANCZOS)
    vc.alpha_composite(v, ((240 - v.width) // 2, (240 - v.height) // 2))
    return vc, teal
IC_VC, IC_DEALER = _icons()
HOME_APPS = [("Camera", (60, 60, 66), 1), ("Photos", (255, 255, 255), 0), ("Mail", (52, 120, 246), 1), ("Maps", (52, 199, 89), 3),
             ("Music", (255, 59, 92), 0), ("Podcasts", (175, 82, 222), 0), ("Dealer", None, "dealer"), ("Notes", (255, 204, 0), 2),
             ("Weather", (90, 170, 250), 0), ("Clock", (30, 30, 34), 0), ("Wallet", (24, 24, 28), 1), ("Settings", (142, 142, 147), 0),
             ("Calendar", (255, 255, 255), 2), ("Podcasts", (175, 82, 222), 0), ("Health", (255, 255, 255), 3), ("Files", (52, 120, 246), 1)]
def _home(apps=None, seed=0):
    w, h = SW * K, SH * K; y, x = np.mgrid[0:h, 0:w]; y = y / h; x = x / w
    img = np.zeros((h, w, 3)) + np.array([16, 30, 60])
    for cx, cy, r, col in [(0.2, 0.25, 0.5, (14, 170, 165)), (0.9, 0.6, 0.55, (110, 70, 190)), (0.3, 0.95, 0.45, (40, 100, 210))]:
        img += np.exp(-((x - cx) ** 2 + (y - cy) ** 2) / (r ** 2 * 0.4))[..., None] * np.array(col)
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert("RGBA"); d = ImageDraw.Draw(im)
    d.text((int(w * 0.11), int(h * 0.022)), "9:41", font=font(h * 0.024), fill=(255, 255, 255, 255))
    for i in range(4): d.rectangle((w * 0.80 + i * 14, h * 0.038 - i * 7, w * 0.80 + i * 14 + 9, h * 0.042), fill=(255, 255, 255, 255))
    d.rounded_rectangle((w * 0.875, h * 0.027, w * 0.93, h * 0.043), 8, outline=(255, 255, 255, 255), width=3); d.rectangle((w * 0.88, h * 0.031, w * 0.915, h * 0.039), fill=(255, 255, 255, 255))
    s = int(w * 0.17); gx = (w - 4 * s) / 5; pos = {}
    for i, (n, col, g) in enumerate(apps or HOME_APPS):
        r, cl = divmod(i, 4); x0 = int(gx + cl * (s + gx)); y0 = int(h * 0.165 + r * (s + h * 0.055))
        if g == "vc" or g == "dealer":
            ic = (IC_VC if g == "vc" else IC_DEALER).resize((s, s), Image.LANCZOS); ic.putalpha(rmask((s, s), int(s * 0.23))); im.alpha_composite(ic, (x0, y0)); pos[n] = (x0 + s / 2, y0 + s / 2, s)
        else:
            d.rounded_rectangle((x0, y0, x0 + s, y0 + s), int(s * 0.23), fill=col + (255,)); gc = (255, 255, 255, 255) if sum(col) < 600 else (60, 60, 70, 255)
            m = s * 0.28
            if g == 0: d.ellipse((x0 + m, y0 + m, x0 + s - m, y0 + s - m), outline=gc, width=int(s * 0.07))
            elif g == 1: d.rounded_rectangle((x0 + m * 0.8, y0 + m * 1.1, x0 + s - m * 0.8, y0 + s - m * 1.1), int(s * 0.06), outline=gc, width=int(s * 0.07))
            elif g == 2: [d.line((x0 + m, y0 + m + j * s * 0.16, x0 + s - m, y0 + m + j * s * 0.16), fill=gc, width=int(s * 0.06)) for j in range(3)]
            else: d.polygon([(x0 + m, y0 + s - m), (x0 + s / 2, y0 + m), (x0 + s - m, y0 + s - m)], outline=gc, width=int(s * 0.07))
        f = font(h * 0.0145, False); tw = d.textlength(n, font=f); d.text((x0 + (s - tw) / 2, y0 + s + h * 0.008), n, font=f, fill=(255, 255, 255, 255))
    # phone dock
    ov = Image.new("RGBA", im.size, (0, 0, 0, 0)); ImageDraw.Draw(ov).rounded_rectangle((w * 0.04, h * 0.865, w * 0.96, h * 0.975), int(w * 0.09), fill=(255, 255, 255, 55)); im.alpha_composite(ov); d = ImageDraw.Draw(im)
    for i, col in enumerate([(52, 199, 89), (52, 120, 246), (90, 200, 250), (255, 149, 0)]):
        x0 = int(gx + i * (s + gx)); y0 = int(h * 0.885); d.rounded_rectangle((x0, y0, x0 + s, y0 + s), int(s * 0.23), fill=col + (255,))
        d.ellipse((x0 + s * 0.3, y0 + s * 0.3, x0 + s * 0.7, y0 + s * 0.7), outline=(255, 255, 255, 255), width=int(s * 0.07))
    return im.resize((SW, SH), Image.LANCZOS), {k: (v[0] / K, v[1] / K, v[2] / K) for k, v in pos.items()}
HOME, ICON_POS = _home()
HOME_APPS2 = [("Translate", (52, 120, 246), 2), ("Stocks", (24, 24, 28), 3), ("Books", (255, 149, 0), 1), ("VitrinCar", None, "vc"),
              ("Fitness", (40, 40, 46), 0), ("Home", (255, 159, 10), 3), ("Shortcuts", (175, 82, 222), 1), ("Contacts", (142, 142, 147), 0),
              ("News", (255, 59, 48), 2), ("Voice Memos", (30, 30, 34), 2), ("Reminders", (255, 255, 255), 2), ("Tips", (255, 204, 0), 0),
              ("Find", (52, 199, 89), 0), ("Measure", (30, 30, 34), 3), ("Compass", (30, 30, 34), 0), ("Freeform", (255, 255, 255), 1)]
HOME2, ICON_POS2 = _home(HOME_APPS2)
def _dots(im, page):
    im = im.copy(); d = ImageDraw.Draw(im); y = SH * 0.845
    for i in range(2): d.ellipse((SW / 2 - 12 + i * 16 - 3.5, y - 3.5, SW / 2 - 12 + i * 16 + 3.5, y + 3.5), fill=(255, 255, 255, 255 if i == page else 110))
    return im
HOME, HOME2 = _dots(HOME, 0), _dots(HOME2, 1)
def home_pages(x):
    """x = 0 → page 1, 1 → page 2 (in between = mid swipe)"""
    if x <= 0: return HOME
    if x >= 1: return HOME2
    im = Image.new("RGBA", (SW, SH)); o = int(SW * x)
    im.alpha_composite(HOME.crop((o, 0, SW, SH)), (0, 0)); im.alpha_composite(HOME2.crop((0, 0, o, SH)), (SW - o, 0))
    t, b = int(SH * 0.075), int(SH * 0.86)
    im.paste(HOME.crop((0, 0, SW, t)), (0, 0)); im.paste(HOME.crop((0, b, SW, SH)), (0, b)); return im
def _detail():
    w, h = S1.size; im = Image.new("RGBA", (w, h), (255, 255, 255, 255))
    photo = S1.crop((int(w * 0.04), int(h * 0.305), int(w * 0.64), int(h * 0.465)))
    ph = photo.resize((w, int(photo.height * w / photo.width)), Image.LANCZOS); im.alpha_composite(ph, (0, int(h * 0.075)))
    im.alpha_composite(S1.crop((0, 0, w, int(h * 0.075))), (0, 0))
    d = ImageDraw.Draw(im); y = int(h * 0.075) + ph.height + 50
    d.text((60, y), "BMW X4 xDrive 20i xLine", font=font(66), fill=(20, 24, 28, 255)); y += 100
    d.text((60, y), "30.400 €", font=font(80), fill=(214, 40, 40, 255)); y += 140
    for k, v in [("First registration", "2020"), ("Mileage", "88,000 km"), ("Fuel", "Petrol"), ("Gearbox", "Automatic"), ("Warranty", "24 months")]:
        d.text((60, y), k, font=font(44, False), fill=(110, 116, 122, 255)); d.text((w - 60 - d.textlength(v, font=font(44)), y), v, font=font(44), fill=(20, 24, 28, 255))
        y += 86; d.line((60, y - 18, w - 60, y - 18), fill=(230, 233, 235, 255), width=3)
    d.rounded_rectangle((60, h - 330, w - 60, h - 190), 70, fill=(11, 140, 135, 255))
    t = "Contact dealer"; d.text(((w - d.textlength(t, font=font(54))) / 2, h - 296), t, font=font(54), fill=(255, 255, 255, 255))
    return shrink(im)
DETAIL = _detail()

TB = Image.open(R + "mirror.png").convert("RGBA").crop((340, 4, 604, 64)); TB = TB.resize((int(TB.width * 0.55), int(TB.height * 0.55)), Image.LANCZOS)

def phone(screen, flash=0.0):
    p = FR.copy(); sc = screen.copy()
    if flash > 0: sc.alpha_composite(Image.new("RGBA", sc.size, (255, 255, 255, int(230 * flash))))
    sc.putalpha(SMASK); p.alpha_composite(sc, SB[:2])
    d = ImageDraw.Draw(p); d.rounded_rectangle((PH_W * 0.354, PH_H * 0.031, PH_W * 0.643, PH_H * 0.067), PH_H * 0.018, fill=(0, 0, 0, 255))
    return p

def cursor(c, x, y, press=False):
    d = ImageDraw.Draw(c); s = 1.0
    pts = [(0, 0), (0, 30), (8, 23), (14, 36), (19, 34), (13, 21), (24, 21)]
    d.polygon([(x + a * s, y + b * s) for a, b in pts], fill=(10, 10, 10, 255), outline=(255, 255, 255, 255), width=2)
    if press: d.ellipse((x - 18, y - 18, x + 18, y + 18), outline=(255, 255, 255, 200), width=3)
