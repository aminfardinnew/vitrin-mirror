#!/usr/bin/env python3
"""Vitrin Mirror teaser v2 (≈35 s): cable struggle → real iPhone floating on a Mac desktop next to other apps → live app → screenshot/record → free 5 min."""
import os, sys, subprocess
T = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(T, ".."))
import desk
from desk import Image, ImageDraw, ImageFilter, W, H, font, ease
import imageio_ffmpeg
FF = imageio_ffmpeg.get_ffmpeg_exe(); FPS = 30
TEAL = (11, 184, 179); MINT = (120, 236, 226)
ICON = Image.open(os.path.join(T, "..", "..", "site-assets", "icon-1024.png")).convert("RGBA")
TEMPO, VO0 = 1.08, 0.25
def V(v): return VO0 + v / TEMPO

class Clip:
    def __init__(self, name, size=(W, H)):
        w, h = size; r = imageio_ffmpeg.read_frames(os.path.join(T, "grok", name + ".mp4"), output_params=["-vf", "scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d" % (w, h, w, h)])
        meta = next(r); self.fps = meta.get("fps", 24); self.size = size; self.frames = list(r)
    def at(self, t):
        i = max(0, min(len(self.frames) - 1, int(t * self.fps))); return Image.frombuffer("RGB", self.size, self.frames[i]).convert("RGBA")
CABLES = Clip("usbc"); RELIEF = Clip("relief")
import numpy as np, greenkey
G_FR, G_FPS = greenkey.load(os.path.join(T, "grok", "green1.mp4")); G_Q = greenkey.track(G_FR)
PIP_W, PIP_H = 360, 452; PIP_X, PIP_Y = 90, 300
_PIP = {}
def pip_frame(t):
    """real hand + iPhone 17 Pro Max, screen = exactly what the Mac shows at this moment"""
    ct = (t - V(19.3)) + 4.75; i = max(0, min(len(G_FR) - 1, int(ct * G_FPS)))
    v = (t - VO0) * TEMPO; key = (i, round(v, 2))
    if key not in _PIP:
        scr = np.array(phone_screen(v).convert("RGB"))
        o = greenkey.composite(G_FR[i], G_Q[i], scr)
        im = Image.fromarray(o[:, 360:920]).resize((PIP_W, PIP_H), Image.LANCZOS).convert("RGBA")
        if len(_PIP) > 8: _PIP.clear()
        _PIP[key] = im
    return _PIP[key]

def ov(): o = Image.new("RGBA", (W, H), (0, 0, 0, 0)); return o, ImageDraw.Draw(o)
def fade(t, a, b, fi=0.3, fo=0.3): return max(0, min(1, (t - a) / fi, (b - t) / fo))
def fit(im, h): return im.resize((int(im.width * h / im.height), int(h)), Image.LANCZOS)

def card(c, big, small, a, x=80, y=None):
    if a <= 0: return
    o, d = ov(); f1, f2 = font(50), font(30, False)
    tw = max(d.textlength(big, font=f1), d.textlength(small or "", font=f2)) + 84; h = 150 if small else 104
    y = H - 140 - h if y is None else y
    d.rounded_rectangle((x, y, x + tw, y + h), 26, fill=(6, 22, 30, int(225 * a)))
    d.text((x + 42, y + 26), big, font=f1, fill=(255, 255, 255, int(255 * a)))
    if small: d.text((x + 43, y + 94), small, font=f2, fill=MINT + (int(255 * a),))
    c.alpha_composite(o)

def center(c, lines, a, y):
    o, d = ov()
    for txt, sz, col in lines:
        f = font(sz, sz > 40); tw = d.textlength(txt, font=f); d.text(((W - tw) / 2, y), txt, font=f, fill=col + (int(255 * a),)); y += sz * 1.35
    c.alpha_composite(o)

def bg(t):
    c = desk.WALL_BLUR.copy(); c.alpha_composite(Image.new("RGBA", (W, H), (0, 20, 28, 120))); return c

# ---------- 1. cable struggle ----------
def s_cables(t):
    c = CABLES.at(t); c = Image.blend(c, c.convert("L").convert("RGBA"), 0.3)
    o, d = ov(); y = 110
    for v0, txt in [(0.1, "Just want your iPhone screen on your Mac?"), (3.0, "Hunting for the right cable…"), (5.0, "Wrong one."), (6.0, "Again.")]:
        tt = t - V(v0)
        if tt > 0:
            a = ease(tt / 0.25); f = font(58); tw = d.textlength(txt, font=f)
            d.rounded_rectangle((90 + 40 * (1 - a), y, 90 + 40 * (1 - a) + tw + 64, y + 102), 51, fill=(0, 0, 0, int(175 * a)))
            d.text((122 + 40 * (1 - a), y + 20), txt, font=f, fill=(255, 255, 255, int(255 * a))); y += 128
    c.alpha_composite(o); return c

def s_logo(t):
    tt = t - V(6.8); c = bg(t); a = ease(tt / 0.4)
    ic = fit(ICON, 230 * (0.9 + 0.1 * a)); ic.putalpha(ic.split()[3].point(lambda v: int(v * a))); c.alpha_composite(ic, ((W - ic.width) // 2, 250))
    center(c, [("Meet Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 44, (200, 240, 238))], a, 520); return c

# ---------- 2. the desktop ----------
PX, PY = W - desk.PH_W - 70, 128
TBX, TBY = int(PX + (desk.PH_W - desk.TB.width) / 2), PY - desk.TB.height - 8
BTN = {k: (TBX + x, TBY + 16.5) for k, x in [("close", 22.5), ("shot", 55.5), ("rec", 88.5), ("ctl", 121.5)]}
BASE = {}
def base(front, nl):
    k = (front, nl)
    if k not in BASE:
        c = desk.WALL.copy(); c.alpha_composite(desk.BROWSER, (430, 70))
        win = {"code": desk.CODE_W[nl], "design": desk.DESIGN, "slides": desk.SLIDES}[front]
        desk.shadow_paste(c, win, 70, 100); desk.menubar(c, {"code": "Code", "design": "Design", "slides": "Slides"}[front]); desk.dock(c, ICON)
        if len(BASE) > 40: BASE.clear()
        BASE[k] = c
    return BASE[k].copy()

def phone_screen(v):
    if v < V(19.2) - VO0 + 0 and False: pass
    if v < 19.3: return desk.HOME
    if v < 19.7:                                   # app zooms open from its icon
        e = ease((v - 19.3) / 0.4); ix, iy, s = desk.ICON_POS["VitrinCar"]
        sc = desk.HOME.copy(); w = int(s + (desk.SW - s) * e); h = int(s + (desk.SH - s) * e)
        x = int(ix - s / 2 + (0 - (ix - s / 2)) * e); y = int(iy - s / 2 + (0 - (iy - s / 2)) * e)
        app = desk.SCR1.resize((max(w, 1), max(h, 1)), Image.LANCZOS); app.putalpha(desk.rmask(app.size, int(30 * (1 - e) + 8))); sc.alpha_composite(app, (x, y)); return sc
    if v < 24.4: return desk.screen1(0.45 * ease((v - 20.0) / 2.0))
    if v < 24.8:                                    # switch to the dealer app (slide)
        e = ease((v - 24.4) / 0.4); sc = desk.screen1(0.45).copy(); x = int(desk.SW * (1 - e))
        sc.alpha_composite(desk.SCR2.crop((0, 0, desk.SW - x, desk.SH)), (x, 0)) if x < desk.SW else None; return sc
    return desk.SCR2

def s_desk(t):
    v = (t - VO0) * TEMPO                           # voice time
    front = "code" if v < 23.0 else ("design" if v < 23.8 else "slides")
    nl = min(len(desk.CODE), 14 + max(0, int((v - 10.0) / 6.5 * 8)))
    c = base(front, nl)
    # floating iPhone
    e = ease((v - 9.1) / 0.8); x = PX + (1 - e) * (desk.PH_W + 120)
    flash = max(0, 1 - (v - 29.6) / 0.4) if 29.6 <= v < 30.0 else 0
    p = desk.phone(phone_screen(v), flash)
    desk.shadow_paste(c, p, x, PY, 40, 150)
    c.alpha_composite(desk.TB, (int(x + (desk.PH_W - desk.TB.width) / 2), TBY))
    o, d = ov()
    if 18.85 < v < 19.45:                            # tap ripple on the VitrinCar icon (same moment as the thumb)
        q = (v - 18.85) / 0.6; ix, iy, s = desk.ICON_POS["VitrinCar"]; cx, cy = x + desk.SB[0] + ix, PY + desk.SB[1] + iy; r = 16 + 26 * q
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255, int(110 * (1 - q))), outline=(255, 255, 255, int(220 * (1 - q))), width=3)
    if v >= 31.1:                                    # recording badge
        e2 = v - 31.1; bx = TBX - 172
        d.rounded_rectangle((bx, TBY - 2, bx + 160, TBY + 36), 19, fill=(205, 30, 42, 240))
        d.ellipse((bx + 16, TBY + 10, bx + 30, TBY + 24), fill=(255, 255, 255, 255 if int(e2 * 2) % 2 == 0 else 110))
        d.text((bx + 40, TBY + 5), "REC 00:%02d" % int(e2), font=font(22), fill=(255, 255, 255, 255))
    c.alpha_composite(o)
    if 29.9 <= v < 31.6:                             # screenshot thumbnail flies out
        q = ease((v - 29.9) / 0.5); a = fade(v, 29.9, 31.6, 0.2, 0.3)
        th = fit(p, 210); th.putalpha(th.split()[3].point(lambda u: int(u * a)))
        tx = x - 40 - th.width - 30 * q; ty = PY + 520 + 40 * (1 - q)
        o2, d2 = ov(); d2.rounded_rectangle((tx - 20, ty - 20, tx + th.width + 20, ty + th.height + 58), 18, fill=(255, 255, 255, int(235 * a)))
        d2.text((tx - 4, ty + th.height + 14), "Screenshot.png", font=font(18), fill=(40, 44, 50, int(255 * a))); c.alpha_composite(o2); c.alpha_composite(th, (int(tx), int(ty)))
    # PIP: the real hand on the iPhone
    pa = fade(v, 17.5, 20.7, 0.3, 0.3)
    if pa > 0:
        pip = pip_frame(t).copy(); pip.putalpha(desk.rmask(pip.size, 28).point(lambda u: int(u * pa)))
        o3, d3 = ov(); d3.rounded_rectangle((PIP_X - 5, PIP_Y - 5, PIP_X + PIP_W + 5, PIP_Y + PIP_H + 5), 32, fill=(255, 255, 255, int(235 * pa))); c.alpha_composite(o3)
        c.alpha_composite(pip, (PIP_X, PIP_Y))
        o4, d4 = ov(); d4.rounded_rectangle((PIP_X + 20, PIP_Y - 26, PIP_X + 250, PIP_Y + 20), 23, fill=TEAL + (int(255 * pa),)); d4.text((PIP_X + 42, PIP_Y - 16), "On your iPhone", font=font(24), fill=(255, 255, 255, int(255 * pa)))
        c.alpha_composite(o4)
    # cursor
    if v < 27.8: cx, cy = 820 + 60 * (v - 9) / 18, 520 + 30 * ((v * 0.5) % 1)
    elif v < 29.4: q = ease((v - 27.8) / 1.4); cx, cy = 900 + (BTN["shot"][0] - 900) * q, 545 + (BTN["shot"][1] - 545) * q
    elif v < 30.4: cx, cy = BTN["shot"]
    elif v < 30.9: q = ease((v - 30.4) / 0.5); cx, cy = BTN["shot"][0] + (BTN["rec"][0] - BTN["shot"][0]) * q, BTN["shot"][1]
    else: cx, cy = BTN["rec"]
    desk.cursor(c, cx, cy, press=(29.5 < v < 29.8) or (30.95 < v < 31.25))
    # captions
    for a0, a1, big, small in [(9.3, 14.0, "Your real iPhone, live on your Mac", "Right next to all your other apps"),
                               (14.1, 17.7, "Like a simulator…", "…but it's your actual iPhone"),
                               (17.8, 22.2, "Open an app on your iPhone", "It opens on your Mac. Instantly."),
                               (22.3, 24.9, "Keep coding, designing, presenting", None),
                               (25.0, 28.6, "Always on top", "Your iPhone stays right there"),
                               (28.7, 30.9, "Screenshot in one click", None), (31.0, 33.0, "Record in one more", None)]:
        card(c, big, small, fade(v, a0, a1, 0.25, 0.25), 80, 836 - (46 if small else 0))
    return c

def s_free(t):
    tt = t - V(33.0); c = bg(t); a = ease(tt / 0.35); o, d = ov()
    center(c, [("Try it free", 120, (255, 255, 255))], a, 260)
    e = ease((tt - 0.3) / 0.4); f = font(170); txt = "5 minutes"; tw = d.textlength(txt, font=f)
    d.text(((W - tw) / 2, 440 + 30 * (1 - e)), txt, font=f, fill=MINT + (int(255 * e),)); c.alpha_composite(o)
    center(c, [("No account. No card.", 40, (205, 235, 233))], ease((tt - 0.6) / 0.4), 710); return c

def s_outro(t):
    tt = t - V(34.6); c = RELIEF.at(min(9.5, 6 + tt * 0.5)).filter(ImageFilter.GaussianBlur(18)); c.alpha_composite(Image.new("RGBA", (W, H), (0, 26, 30, 180)))
    a = ease(tt / 0.5); ic = fit(ICON, 200); ic.putalpha(ic.split()[3].point(lambda u: int(u * a))); c.alpha_composite(ic, ((W - ic.width) // 2, 220))
    center(c, [("Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 46, (205, 235, 233))], a, 460)
    e = ease((tt - 0.3) / 0.4); o, d = ov(); f = font(58); txt = "vitrinmirror.com"; tw = d.textlength(txt, font=f)
    d.rounded_rectangle(((W - tw) / 2 - 44, 730, (W + tw) / 2 + 44, 830), 50, fill=TEAL + (int(255 * e),)); d.text(((W - tw) / 2, 747), txt, font=f, fill=(255, 255, 255, int(255 * e)))
    c.alpha_composite(o); return c

TOTAL = round(V(36.2) + 1.8, 2)
SC = [(0, V(6.8), s_cables), (V(6.8), V(9.0), s_logo), (V(9.0), V(33.0), s_desk), (V(33.0), V(34.6), s_free), (V(34.6), TOTAL + 1, s_outro)]
XF = 0.3

def main(only=None):
    os.makedirs(os.path.join(T, "out"), exist_ok=True)
    if only:   # stills for QC
        for s in only:
            t = float(s); fr = None
            for a, b, fn in SC:
                if a - XF / 2 <= t < b + XF / 2:
                    im = fn(t); fr = im if fr is None else Image.blend(fr, im, ease((t - (a - XF / 2)) / XF))
            fr.convert("RGB").save("/tmp/t2-%s.jpg" % s, quality=88)
        return
    silent = os.path.join(T, "out", "_v2.mp4"); out = os.path.join(T, "out", "vitrin-mirror-teaser.mp4")
    p = subprocess.Popen([FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H), "-r", str(FPS), "-i", "-",
                          "-c:v", "libx264", "-preset", "slow", "-crf", "19", "-pix_fmt", "yuv420p", silent], stdin=subprocess.PIPE)
    n = int(TOTAL * FPS)
    for fi in range(n):
        t = fi / FPS; fr = None
        for a, b, fn in SC:
            if a - XF / 2 <= t < b + XF / 2:
                im = fn(t); fr = im if fr is None else Image.blend(fr, im, ease((t - (a - XF / 2)) / XF))
        p.stdin.write(fr.convert("RGB").tobytes())
        if fi % 150 == 0: print("frame", fi, "/", n, flush=True)
    p.stdin.close(); p.wait()
    vo, mu = os.path.join(T, "vo", "eric2.mp3"), os.path.join(T, "vo", "music2.mp3")
    d = int(VO0 * 1000)
    af = (f"[1:a]atempo={TEMPO},asplit=2[v1][v2];[v1]adelay={d}|{d}[vs];[v2]adelay={d}|{d}[vm];"
          f"[2:a]volume=0.24,apad,atrim=0:{TOTAL},afade=t=out:st={TOTAL - 2.2:.2f}:d=2.2[m];"
          "[m][vs]sidechaincompress=threshold=0.05:ratio=6:attack=20:release=400[md];[md][vm]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-15:TP=-1.5:LRA=9[a]")
    subprocess.run([FF, "-y", "-v", "error", "-i", silent, "-i", vo, "-i", mu, "-filter_complex", af, "-map", "0:v", "-map", "[a]",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-t", str(TOTAL), "-movflags", "+faststart", out], check=True)
    os.remove(silent); print("OK", out, TOTAL)

if __name__ == "__main__":
    main(sys.argv[1:] or None)
