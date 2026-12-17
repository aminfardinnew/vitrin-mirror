#!/usr/bin/env python3
"""Vitrin Mirror "how it works" video: Grok clips (promo/grok) + real app screens (promo/raw) → promo/out/vitrin-mirror-how-it-works.mp4"""
import os, math, subprocess
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import imageio_ffmpeg

D = os.path.dirname(os.path.abspath(__file__))
FF = imageio_ffmpeg.get_ffmpeg_exe()
W, H, FPS = 1920, 1080, 30
TEAL, TEAL2 = (11, 184, 179), (5, 122, 132)
HN = "/System/Library/Fonts/HelveticaNeue.ttc"
def font(sz, bold=True): return ImageFont.truetype(HN, sz, index=1 if bold else 0)

def load(p): return Image.open(os.path.join(D, p)).convert("RGBA")
RAW = {k: load("raw/%s.png" % k) for k in ["welcome", "mirror", "f-black-1", "f-black-2", "f-silver", "f-titan"]}
ICON = load("../site-assets/icon-1024.png")

def ease(t): t = max(0, min(1, t)); return t * t * (3 - 2 * t)
def fit(im, h): return im.resize((int(im.width * h / im.height), int(h)), Image.LANCZOS)

def grad_bg(t=0):
    """deep teal gradient desktop with a slow glow"""
    y = np.linspace(0, 1, H)[:, None]; x = np.linspace(0, 1, W)[None, :]
    g = 0.5 + 0.5 * np.sin(x * 3 + t * 0.4) * np.cos(y * 2 - t * 0.3)
    r = (6 + 10 * g + 8 * y).astype(np.uint8); gg = (40 + 60 * g + 30 * (1 - y)).astype(np.uint8); b = (48 + 55 * g + 25 * (1 - y)).astype(np.uint8)
    a = np.dstack([np.broadcast_to(r, (H, W)), np.broadcast_to(gg, (H, W)), np.broadcast_to(b, (H, W)), np.full((H, W), 255, np.uint8)])
    return Image.fromarray(a, "RGBA")
BG_CACHE = {}
def bg(t):
    k = int(t * 6)
    if k not in BG_CACHE: BG_CACHE[k] = grad_bg(k / 6)
    return BG_CACHE[k].copy()

SHADOW = {}
def paste_shadow(c, im, x, y, blur=40, op=150):
    key = (im.size, blur)
    if key not in SHADOW:
        a = im.split()[3].point(lambda v: op if v > 10 else 0)
        s = Image.new("RGBA", (im.width + blur * 4, im.height + blur * 4), (0, 0, 0, 0))
        sh = Image.new("RGBA", im.size, (0, 0, 0, 255)); sh.putalpha(a)
        s.alpha_composite(sh, (blur * 2, blur * 2)); SHADOW[key] = s.filter(ImageFilter.GaussianBlur(blur))
    c.alpha_composite(SHADOW[key], (int(x - blur * 2), int(y - blur * 2 + blur // 2)))
    c.alpha_composite(im, (int(x), int(y)))

def caption(c, step, text, sub, a):
    """lower-left caption card, a = 0..1 opacity"""
    if a <= 0: return
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    f1, f2, f3 = font(54), font(30, False), font(26)
    tw = max(d.textlength(text, font=f1), d.textlength(sub, font=f2) if sub else 0) + 90
    x, y, h = 80, H - 250, 170 if sub else 120
    d.rounded_rectangle((x, y, x + tw, y + h), 26, fill=(4, 34, 38, int(215 * a)))
    if step:
        d.rounded_rectangle((x + 40, y - 26, x + 40 + d.textlength(step, font=f3) + 36, y + 18), 22, fill=TEAL + (int(255 * a),))
        d.text((x + 58, y - 19), step, font=f3, fill=(255, 255, 255, int(255 * a)))
    d.text((x + 45, y + 34), text, font=f1, fill=(255, 255, 255, int(255 * a)))
    if sub: d.text((x + 46, y + 106), sub, font=f2, fill=(190, 235, 232, int(255 * a)))
    c.alpha_composite(ov)

def center_text(c, lines, a, y0=None):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    y = y0 if y0 is not None else H / 2 - sum(s for _, s, _ in lines) / 2
    for txt, sz, col in lines:
        f = font(sz, sz > 40); tw = d.textlength(txt, font=f)
        d.text(((W - tw) / 2, y), txt, font=f, fill=col + (int(255 * a),)); y += sz * 1.35
    c.alpha_composite(ov)

def fade(t, dur, fi=0.5, fo=0.5): return min(1, t / fi if fi else 1, (dur - t) / fo if fo else 1)

class Clip:
    def __init__(self, name):
        self.frames = []
        r = imageio_ffmpeg.read_frames(os.path.join(D, "grok", name + ".mp4"), output_params=["-vf", "scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d" % (W, H, W, H)])
        meta = next(r)
        for fr in r: self.frames.append(fr)
        self.fps = meta.get("fps", 24)
    def at(self, t):
        i = min(len(self.frames) - 1, int(t * self.fps))
        return Image.frombuffer("RGB", (W, H), self.frames[i]).convert("RGBA")

CL = {n: Clip(n) for n in ["intro", "wireless", "cable", "outro"]}

# ---------- scenes: (duration, render(t) -> Image) ----------
def s_intro(t, dur=6.0):
    c = CL["intro"].at(t + 1)
    dark = Image.new("RGBA", (W, H), (0, 20, 24, int(120 * ease(t / 1.5)))); c.alpha_composite(dark)
    a = ease((t - 0.8) / 1.0) * fade(t, dur, 0.01, 0.6)
    ic = fit(ICON, 220); ic.putalpha(ic.split()[3].point(lambda v: int(v * a)))
    c.alpha_composite(ic, ((W - ic.width) // 2, 250))
    center_text(c, [("Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 44, (200, 240, 238))], a, 510)
    return c

def s_welcome(t, dur=6.0):
    c = bg(t); z = 0.92 + 0.06 * ease(t / dur)
    im = RAW["welcome"]; im = im.resize((int(1050 * z), int(1050 * z * im.height / im.width)), Image.LANCZOS)
    y = 70 + 30 * (1 - ease(t / 0.8))
    paste_shadow(c, im, (W - im.width) / 2, y)
    caption(c, "STEP 1", "Open Vitrin Mirror on your Mac", "Free download · works on every Mac with macOS 14 or later", fade(t, dur, 0.6, 0.4))
    return c

def s_wireless(t, dur=6.0):
    c = CL["wireless"].at(t + 1.5)
    caption(c, "STEP 2", "Control Center › Screen Mirroring", "On your iPhone, choose “Vitrin Mirror”", fade(t, dur, 0.6, 0.4))
    return c

def s_mirror(t, dur=8.0):
    c = bg(t + 6)
    k = ease(t / 1.0)
    ph = fit(RAW["f-black-1"], 860); ph2 = fit(RAW["f-black-2"], 860)
    x = W * 0.62 - ph.width / 2; y = (H - ph.height) / 2 + 80 * (1 - k)
    m = ph.copy()
    if t > 4:   # the iPhone screen changes live
        b = ease((t - 4) / 0.6); m = Image.blend(ph, ph2, b)
    m.putalpha(m.split()[3].point(lambda v: int(v * k)))
    paste_shadow(c, m, x, y)
    center_text(c, [], 0)
    ov = ImageDraw.Draw(c, "RGBA"); f = font(64); f2 = font(32, False)
    a = int(255 * fade(t, dur, 0.8, 0.5))
    ov.text((150, 380), "Your iPhone,", font=f, fill=(255, 255, 255, a))
    ov.text((150, 460), "live on your Mac", font=f, fill=(120, 236, 226, a))
    ov.text((152, 570), "In a realistic device frame.", font=f2, fill=(205, 235, 233, a))
    ov.text((152, 616), "Floats on top. Resize from any corner.", font=f2, fill=(205, 235, 233, a))
    return c

def s_cable(t, dur=5.5):
    c = CL["cable"].at(t + 2.5)
    caption(c, "OR", "Plug in a USB cable", "Unlock the iPhone, tap “Trust” — it shows up right away", fade(t, dur, 0.6, 0.4))
    return c

def s_tools(t, dur=8.0):
    c = bg(t + 14)
    mi = fit(RAW["mirror"], 900); x = W * 0.64 - mi.width / 2; y = (H - mi.height) / 2
    paste_shadow(c, mi, x, y)
    sc = mi.width / RAW["mirror"].width
    d = ImageDraw.Draw(c, "RGBA")
    # toolbar buttons (x of each button center in the 944 px snapshot ≈ 381, 441, 501)
    def ring(cx, on):
        if on: d.ellipse((x + cx * sc - 24, y + 34 * sc - 24, x + cx * sc + 24, y + 34 * sc + 24), outline=(120, 236, 226, 255), width=4)
    ring(441, 1.0 < t < 2.4); ring(501, 3.6 < t < 5.0)
    if 1.6 < t < 2.0:   # screenshot flash
        fl = Image.new("RGBA", mi.size, (255, 255, 255, int(200 * (1 - (t - 1.6) / 0.4)))); fl.putalpha(Image.eval(mi.split()[3], lambda v: int(v * (1 - (t - 1.6) / 0.4) * 0.8)))
        c.alpha_composite(fl, (int(x), int(y)))
    if t > 4.2:   # recording badge
        e = t - 4.2; y = y - 12; d.rounded_rectangle((x + mi.width + 20, y + 10, x + mi.width + 210, y + 58), 24, fill=(200, 30, 40, 235))
        d.ellipse((x + mi.width + 40, y + 24, x + mi.width + 60, y + 44), fill=(255, 255, 255, 255 if int(e * 2) % 2 == 0 else 120))
        d.text((x + mi.width + 72, y + 18), "REC %02d:%02d" % (0, int(e)), font=font(28), fill=(255, 255, 255, 255))
    a = int(255 * fade(t, dur, 0.6, 0.5)); f = font(58); f2 = font(30, False)
    d.text((150, 360), "Screenshots &", font=f, fill=(255, 255, 255, a))
    d.text((150, 432), "recordings", font=f, fill=(120, 236, 226, a))
    for i, s in enumerate(["📷  One click: a framed PNG, transparent background", "⏺  Record the screen with the frame (HEVC)", "Shortcuts: Cmd-S screenshot · Cmd-R record"]):
        d.text((152, 540 + i * 48), s.replace("📷  ", "•  ").replace("⏺  ", "•  "), font=f2, fill=(205, 235, 233, a))
    return c

def s_frames(t, dur=6.0):
    c = bg(t + 22); d = ImageDraw.Draw(c, "RGBA")
    names = [("f-black-1", "Black"), ("f-silver", "Silver"), ("f-titan", "Titanium")]
    for i, (k, n) in enumerate(names):
        e = ease((t - 0.25 * i) / 0.8)
        im = fit(RAW[k], 700 * (0.9 + 0.1 * e)); x = W / 2 + (i - 1) * 470 - im.width / 2; y = (H - im.height) / 2 - 30 + 60 * (1 - e)
        im.putalpha(im.split()[3].point(lambda v: int(v * e)))
        paste_shadow(c, im, x, y)
        f = font(34); tw = d.textlength(n, font=f)
        d.text((W / 2 + (i - 1) * 470 - tw / 2, y + im.height + 22), n, font=f, fill=(255, 255, 255, int(255 * e)))
    center_text(c, [("Choose your frame", 56, (255, 255, 255))], fade(t, dur, 0.5, 0.5), 60)
    return c

def s_price(t, dur=6.5):
    c = bg(t + 30); d = ImageDraw.Draw(c, "RGBA"); a = fade(t, dur, 0.5, 0.5)
    center_text(c, [("Try it free for 5 minutes", 70, (255, 255, 255)), ("No account, no card. Then get Vitrin Mirror Pro:", 34, (200, 240, 238))], a, 170)
    cards = [("Monthly", "$5", "/ month"), ("Yearly", "$19", "/ year"), ("Lifetime", "$49", "once")]
    for i, (n, p, per) in enumerate(cards):
        e = ease((t - 0.4 - 0.2 * i) / 0.6) * a; cx = W / 2 + (i - 1) * 380; y = 470 + 40 * (1 - e)
        hl = i == 1
        d.rounded_rectangle((cx - 160, y, cx + 160, y + 300), 34, fill=(TEAL if hl else (8, 52, 58)) + (int(240 * e),), outline=(120, 236, 226, int(255 * e)) if not hl else None, width=2)
        for txt, sz, yy, b in [(n, 34, 36, True), (p, 96, 92, True), (per, 30, 214, False)]:
            f = font(sz, b); tw = d.textlength(txt, font=f)
            d.text((cx - tw / 2, y + yy), txt, font=f, fill=(255, 255, 255, int(255 * e)))
    center_text(c, [("Pro: unlimited mirroring · no mark in the picture · gift codes for your team", 28, (190, 235, 232))], a, 840)
    return c

def s_outro(t, dur=6.0):
    c = CL["outro"].at(t + 1)
    a = ease((t - 0.3) / 1.0) * fade(t, dur, 0.01, 0.8)
    ic = fit(ICON, 200); ic.putalpha(ic.split()[3].point(lambda v: int(v * a)))
    c.alpha_composite(ic, ((W - ic.width) // 2, 280))
    center_text(c, [("Vitrin Mirror", 96, (255, 255, 255)), ("vitrinmirror.com", 48, (120, 236, 226))], a, 520)
    return c

SCENES = [(s_intro, 6.0), (s_welcome, 6.0), (s_wireless, 6.0), (s_mirror, 8.0), (s_cable, 5.5), (s_tools, 8.0), (s_frames, 6.0), (s_price, 6.5), (s_outro, 6.0)]
XF = 0.5   # crossfade between scenes

def main():
    os.makedirs(os.path.join(D, "out"), exist_ok=True)
    out = os.path.join(D, "out", "vitrin-mirror-how-it-works.mp4")
    total = sum(d for _, d in SCENES) - XF * (len(SCENES) - 1)
    p = subprocess.Popen([FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H), "-r", str(FPS), "-i", "-",
                          "-c:v", "libx264", "-preset", "slow", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out], stdin=subprocess.PIPE)
    starts, s = [], 0
    for _, d in SCENES: starts.append(s); s += d - XF
    n = int(total * FPS)
    for fi in range(n):
        t = fi / FPS
        act = [(i, t - starts[i]) for i in range(len(SCENES)) if 0 <= t - starts[i] < SCENES[i][1]]
        fr = None
        for i, lt in act:
            im = SCENES[i][0](lt, SCENES[i][1])
            if fr is None: fr = im
            else: fr = Image.blend(fr, im, ease((t - starts[i]) / XF))
        p.stdin.write(fr.convert("RGB").tobytes())
        if fi % 150 == 0: print("frame", fi, "/", n, flush=True)
    p.stdin.close(); p.wait()
    print("OK", out, round(total, 1), "s")

if __name__ == "__main__":
    main()
