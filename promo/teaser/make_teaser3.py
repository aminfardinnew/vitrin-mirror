#!/usr/bin/env python3
"""Teaser v3: energetic VO (ElevenLabs v3, Liam), the real iPhone in a hand on the LEFT for the whole explanation,
its exact live mirror on the Mac desktop on the right (green-screen keyed, finger-tracked: swipe → page swipe, tap → app opens, drag → scroll)."""
import os, sys, subprocess
import numpy as np
T = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, T); sys.path.insert(0, os.path.join(T, ".."))
import make_teaser2 as m2
import desk, greenkey
from desk import Image, ImageDraw, ImageFilter, W, H, font, ease
from make_teaser2 import card, center, bg, fade, fit, ov, ICON, TEAL, MINT, FF, CABLES, RELIEF
FPS = 30; VO0 = 0.25
VO = os.path.join(T, "vo", "liam3.mp3"); MUSIC = os.path.join(T, "vo", "music2.mp3")
def V(v): return VO0 + v

# ---------- hand footage + finger tracks ----------
G = {}
for n in ["green1", "green2"]:
    fr, fps = greenkey.load(os.path.join(T, "grok", n + ".mp4")); q = greenkey.track(fr); tr = greenkey.finger_track(fr, q)
    cx = float(np.mean([qq.mean(0)[0] for qq in q])); G[n] = dict(fr=fr, q=q, tr=tr, cx=cx)
def pingpong(x, a, b):
    n = b - a; k = int(x) % (2 * n); return a + (k if k < n else 2 * n - k)

G1_0 = 11.275      # v where green1 frame 0 plays (its swipe starts at frame 99 ↔ «swipes» 15.4)
G2_0 = 15.325      # v where green2 frame 0 plays (its tap releases at frame 57 ↔ «boom» 17.7)
CUT = 16.3; G2_END = G2_0 + 240 / 24
def footage(v):
    """(clip name, frame index) of the hand video at voice time v"""
    if v < G1_0: return "green1", pingpong((v - 7.8) * 24, 0, 55)
    if v < CUT: return "green1", min(240, int((v - G1_0) * 24))
    if v < G2_END: return "green2", min(240, int((v - G2_0) * 24))
    return "green2", pingpong((v - G2_END) * 24, 198, 240)

# page swipe progress from the green1 thumb (drag left from x≈0.92 to 0.61 → page 1 → page 2)
def _page_curve():
    tr = G["green1"]["tr"]; out = []; p = 0.0; last_on = None
    for i, t in enumerate(tr):
        if t is not None and i >= 96: p = max(p, min(1, (0.92 - t[0]) / 0.31)); last_on = i
        elif last_on is not None and i > last_on: p = min(1, p + (1 - p) * 0.35 + 0.02)
        out.append(p)
    return out
PAGE = _page_curve()
# list scroll from the green2 finger (only after the app is open)
OPEN_F, DETAIL_F = 58, 196
def _scroll_curve():
    tr = G["green2"]["tr"]; out = []; s = 0.0; prev = None
    for i, t in enumerate(tr):
        if i >= OPEN_F + 6 and t is not None and prev is not None and i < DETAIL_F - 30:
            s = max(0.0, min(0.9, s - (t[1] - prev[1]) * 0.95))
        prev = t if t is not None else None
        out.append(s)
    return out
SCROLL = _scroll_curve()

def phone_screen(v):
    if v < CUT:
        if v < G1_0: return desk.HOME
        return desk.home_pages(PAGE[min(240, int((v - G1_0) * 24))])
    f = min(240, int((v - G2_0) * 24))
    if f < OPEN_F: return desk.HOME2
    if f < OPEN_F + 10:                                 # app zooms open from its icon on page 2
        e = ease((f - OPEN_F) / 10); ix, iy, s = desk.ICON_POS2["VitrinCar"]
        sc = desk.HOME2.copy(); w = int(s + (desk.SW - s) * e); h = int(s + (desk.SH - s) * e)
        x = int((ix - s / 2) * (1 - e)); y = int((iy - s / 2) * (1 - e))
        app = desk.SCR1.resize((max(w, 1), max(h, 1)), Image.LANCZOS); app.putalpha(desk.rmask(app.size, int(30 * (1 - e) + 8))); sc.alpha_composite(app, (x, y)); return sc
    if f < DETAIL_F: return desk.screen1(SCROLL[f])
    if f < DETAIL_F + 8:                                # car details open
        e = ease((f - DETAIL_F) / 8); sc = desk.screen1(SCROLL[DETAIL_F - 1]).copy()
        dt = desk.DETAIL.copy(); dt.putalpha(int(255 * e)); sc.alpha_composite(dt); return sc
    return desk.DETAIL

def finger(v):
    n, i = footage(v); return G[n]["tr"][i]

PIP_W, PIP_H = 440, 553; PIP_X, PIP_Y = 70, 196
_PIP = {}
def pip_img(v):
    n, i = footage(v); key = (n, i, round(v, 2))
    if key not in _PIP:
        g = G[n]; o = greenkey.composite(g["fr"][i], g["q"][i], np.array(phone_screen(v).convert("RGB")))
        x0 = int(max(0, min(1280 - 560, g["cx"] - 280)))
        im = Image.fromarray(o[:, x0:x0 + 560]).resize((PIP_W, PIP_H), Image.LANCZOS).convert("RGBA")
        if len(_PIP) > 6: _PIP.clear()
        _PIP[key] = im
    return _PIP[key]
def pip(v):
    if abs(v - CUT) < 0.12:                             # soft cut between the two hand shots
        a = pip_img(CUT - 0.13); b = pip_img(CUT + 0.13); return Image.blend(a, b, (v - CUT + 0.12) / 0.24)
    return pip_img(v)

# ---------- scenes ----------
def s_cables(t):
    c = CABLES.at(t); c = Image.blend(c, c.convert("L").convert("RGBA"), 0.3); o, d = ov(); y = 110
    for v0, txt in [(0.1, "Want your iPhone screen on your Mac?"), (2.2, "Hunting for the right cable…"), (3.7, "Nope. Wrong one."), (5.1, "Again.")]:
        tt = t - V(v0)
        if tt > 0:
            a = ease(tt / 0.22); f = font(58); tw = d.textlength(txt, font=f)
            d.rounded_rectangle((90 + 40 * (1 - a), y, 90 + 40 * (1 - a) + tw + 64, y + 102), 51, fill=(0, 0, 0, int(175 * a)))
            d.text((122 + 40 * (1 - a), y + 20), txt, font=f, fill=(255, 255, 255, int(255 * a))); y += 128
    c.alpha_composite(o); return c

def s_logo(t):
    tt = t - V(5.8); c = bg(t); a = ease(tt / 0.35)
    ic = fit(ICON, 230 * (0.85 + 0.15 * a)); ic.putalpha(ic.split()[3].point(lambda u: int(u * a))); c.alpha_composite(ic, ((W - ic.width) // 2, 250))
    center(c, [("Meet Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 44, (200, 240, 238))], a, 520); return c

PX, PY = W - desk.PH_W - 70, 128
TBX, TBY = int(PX + (desk.PH_W - desk.TB.width) / 2), PY - desk.TB.height - 8
BTN = {k: (TBX + x, TBY + 16.5) for k, x in [("close", 22.5), ("shot", 55.5), ("rec", 88.5)]}
BASE = {}
def base(front, nl):
    k = (front, nl)
    if k not in BASE:
        c = desk.WALL.copy(); c.alpha_composite(desk.BROWSER, (430, 70))
        desk.shadow_paste(c, {"code": desk.CODE_W[nl], "design": desk.DESIGN, "slides": desk.SLIDES}[front], 70, 100)
        desk.menubar(c, {"code": "Code", "design": "Design", "slides": "Slides"}[front]); desk.dock(c, ICON)
        if len(BASE) > 30: BASE.clear()
        BASE[k] = c
    return BASE[k].copy()

def s_desk(t):
    v = t - VO0
    front = "code" if v < 24.6 else ("design" if v < 25.3 else "slides")
    c = base(front, min(len(desk.CODE), 14 + max(0, int((v - 8.0) / 12 * 8))))
    e = ease((v - 7.1) / 0.7); x = PX + (1 - e) * (desk.PH_W + 120)
    flash = max(0, 1 - (v - 29.2) / 0.4) if 29.2 <= v < 29.6 else 0
    p = desk.phone(phone_screen(v), flash); desk.shadow_paste(c, p, x, PY, 40, 150)
    c.alpha_composite(desk.TB, (int(x + (desk.PH_W - desk.TB.width) / 2), TBY))
    o, d = ov()
    fg = finger(v) if v >= 7.8 else None
    if fg is not None:                                   # «show touches»: the same finger, live on the Mac
        fx, fy = x + desk.SB[0] + fg[0] * desk.SW, PY + desk.SB[1] + min(0.97, fg[1] + 0.025) * desk.SH
        d.ellipse((fx - 17, fy - 17, fx + 17, fy + 17), fill=(255, 255, 255, 120), outline=(255, 255, 255, 230), width=3)
    if v >= 30.5:
        e2 = v - 30.5; bx = TBX - 172
        d.rounded_rectangle((bx, TBY - 2, bx + 160, TBY + 36), 19, fill=(205, 30, 42, 240))
        d.ellipse((bx + 16, TBY + 10, bx + 30, TBY + 24), fill=(255, 255, 255, 255 if int(e2 * 2) % 2 == 0 else 110))
        d.text((bx + 40, TBY + 5), "REC 00:%02d" % int(e2), font=font(22), fill=(255, 255, 255, 255))
    c.alpha_composite(o)
    if 29.5 <= v < 31.0:
        q = ease((v - 29.5) / 0.45); a = fade(v, 29.5, 31.0, 0.2, 0.3)
        th = fit(p, 210); th.putalpha(th.split()[3].point(lambda u: int(u * a)))
        tx = x - 40 - th.width - 30 * q; ty = PY + 520 + 40 * (1 - q)
        o2, d2 = ov(); d2.rounded_rectangle((tx - 20, ty - 20, tx + th.width + 20, ty + th.height + 58), 18, fill=(255, 255, 255, int(235 * a)))
        d2.text((tx - 4, ty + th.height + 14), "Screenshot.png", font=font(18), fill=(40, 44, 50, int(255 * a))); c.alpha_composite(o2); c.alpha_composite(th, (int(tx), int(ty)))
    # the real iPhone in a hand, left, the whole time
    pa = ease((v - 7.8) / 0.4)
    if pa > 0:
        im = pip(v).copy(); im.putalpha(desk.rmask(im.size, 30).point(lambda u: int(u * pa)))
        o3, d3 = ov(); d3.rounded_rectangle((PIP_X - 6, PIP_Y - 6, PIP_X + PIP_W + 6, PIP_Y + PIP_H + 6), 34, fill=(255, 255, 255, int(235 * pa))); c.alpha_composite(o3)
        c.alpha_composite(im, (PIP_X, PIP_Y))
        o4, d4 = ov(); d4.rounded_rectangle((PIP_X + 22, PIP_Y - 26, PIP_X + 268, PIP_Y + 22), 24, fill=TEAL + (int(255 * pa),))
        d4.text((PIP_X + 44, PIP_Y - 15), "On your iPhone", font=font(25), fill=(255, 255, 255, int(255 * pa)))
        d4.rounded_rectangle((PX - 10, PY + desk.PH_H + 14, PX + desk.PH_W + 10, PY + desk.PH_H + 58), 22, fill=(6, 22, 30, int(215 * pa)))
        lt = "Live on your Mac"; d4.text((PX + (desk.PH_W - d4.textlength(lt, font=font(24))) / 2, PY + desk.PH_H + 22), lt, font=font(24), fill=MINT + (int(255 * pa),))
        c.alpha_composite(o4)
    # cursor
    if v < 27.6: cx, cy = 900 + 60 * (v - 7) / 20, 560 + 30 * ((v * 0.5) % 1)
    elif v < 28.9: q = ease((v - 27.6) / 1.3); cx, cy = 960 + (BTN["shot"][0] - 960) * q, 575 + (BTN["shot"][1] - 575) * q
    elif v < 29.9: cx, cy = BTN["shot"]
    elif v < 30.3: q = ease((v - 29.9) / 0.4); cx, cy = BTN["shot"][0] + (BTN["rec"][0] - BTN["shot"][0]) * q, BTN["shot"][1]
    else: cx, cy = BTN["rec"]
    desk.cursor(c, cx, cy, press=(29.1 < v < 29.4) or (30.35 < v < 30.65))
    for a0, a1, big, small in [(7.2, 11.5, "Your real iPhone, live on your Mac", "Right next to all your other apps"),
                               (11.6, 14.3, "Like a simulator…", "…but it's your actual iPhone"),
                               (14.4, 16.8, "Swipe on your iPhone", "It swipes on your Mac"),
                               (16.9, 19.0, "Open an app. Boom, it's there!", None),
                               (19.1, 23.9, "Scroll, tap, switch apps", "Everything live, in real time"),
                               (24.0, 26.2, "Keep coding, designing, presenting", None),
                               (26.3, 28.2, "Always on top", "Your iPhone stays right there"),
                               (28.3, 29.8, "Screenshot in one click", None), (29.9, 31.1, "Record in one more", None)]:
        card(c, big, small, fade(v, a0, a1, 0.2, 0.2), 70, 840 - (46 if small else 0))
    return c

def s_free(t):
    tt = t - V(31.1); c = bg(t); a = ease(tt / 0.3); o, d = ov()
    center(c, [("Try it free", 120, (255, 255, 255))], a, 260)
    e = ease((tt - 0.4) / 0.35); f = font(170); txt = "5 minutes"; tw = d.textlength(txt, font=f)
    d.text(((W - tw) / 2, 440 + 30 * (1 - e)), txt, font=f, fill=MINT + (int(255 * e),)); c.alpha_composite(o)
    center(c, [("No account. No card.", 40, (205, 235, 233))], ease((tt - 0.7) / 0.3), 710); return c

def s_outro(t):
    tt = t - V(32.8); c = RELIEF.at(min(9.5, 6 + tt * 0.5)).filter(ImageFilter.GaussianBlur(18)); c.alpha_composite(Image.new("RGBA", (W, H), (0, 26, 30, 180)))
    a = ease(tt / 0.4); ic = fit(ICON, 200); ic.putalpha(ic.split()[3].point(lambda u: int(u * a))); c.alpha_composite(ic, ((W - ic.width) // 2, 220))
    center(c, [("Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 46, (205, 235, 233))], a, 460)
    e = ease((tt - 0.15) / 0.35); o, d = ov(); f = font(58); txt = "vitrinmirror.com"; tw = d.textlength(txt, font=f)
    d.rounded_rectangle(((W - tw) / 2 - 44, 730, (W + tw) / 2 + 44, 830), 50, fill=TEAL + (int(255 * e),)); d.text(((W - tw) / 2, 747), txt, font=f, fill=(255, 255, 255, int(255 * e)))
    c.alpha_composite(o); return c

TOTAL = 36.1
SC = [(0, V(5.8), s_cables), (V(5.8), V(7.1), s_logo), (V(7.1), V(31.1), s_desk), (V(31.1), V(32.8), s_free), (V(32.8), TOTAL + 1, s_outro)]
XF = 0.3

def frame(t):
    fr = None
    for a, b, fn in SC:
        if a - XF / 2 <= t < b + XF / 2:
            im = fn(t); fr = im if fr is None else Image.blend(fr, im, ease((t - (a - XF / 2)) / XF))
    return fr

def main(only=None):
    os.makedirs(os.path.join(T, "out"), exist_ok=True)
    if only:
        for s in only: frame(float(s)).convert("RGB").save("/tmp/t3-%s.jpg" % s, quality=88)
        return
    silent = os.path.join(T, "out", "_v3.mp4"); out = os.path.join(T, "out", "vitrin-mirror-teaser.mp4")
    p = subprocess.Popen([FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H), "-r", str(FPS), "-i", "-",
                          "-c:v", "libx264", "-preset", "slow", "-crf", "19", "-pix_fmt", "yuv420p", silent], stdin=subprocess.PIPE)
    n = int(TOTAL * FPS)
    for fi in range(n):
        p.stdin.write(frame(fi / FPS).convert("RGB").tobytes())
        if fi % 150 == 0: print("frame", fi, "/", n, flush=True)
    p.stdin.close(); p.wait()
    d = int(VO0 * 1000)
    af = (f"[1:a]asplit=2[v1][v2];[v1]adelay={d}|{d}[vs];[v2]adelay={d}|{d}[vm];"
          f"[2:a]volume=0.26,apad,atrim=0:{TOTAL},afade=t=out:st={TOTAL - 2.0:.2f}:d=2.0[m];"
          "[m][vs]sidechaincompress=threshold=0.05:ratio=6:attack=20:release=350[md];[md][vm]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-14:TP=-1.5:LRA=9[a]")
    subprocess.run([FF, "-y", "-v", "error", "-i", silent, "-i", VO, "-i", MUSIC, "-filter_complex", af, "-map", "0:v", "-map", "[a]",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-t", str(TOTAL), "-movflags", "+faststart", out], check=True)
    os.remove(silent); print("OK", out, TOTAL)

if __name__ == "__main__":
    main(sys.argv[1:] or None)
