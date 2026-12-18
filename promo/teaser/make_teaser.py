#!/usr/bin/env python3
"""Vitrin Mirror 30 s teaser: Grok clips (teaser/grok) + app screens + ElevenLabs VO/music → teaser/out/"""
import os, sys, subprocess
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import make_video as mv
from make_video import Image, ImageDraw, ImageFilter, W, H, FPS, TEAL, font, ease, fit, bg, paste_shadow, center_text, RAW, ICON, FF
T = os.path.dirname(os.path.abspath(__file__))

class GClip(mv.Clip):
    def __init__(self, name):
        import imageio_ffmpeg
        self.frames = []
        r = imageio_ffmpeg.read_frames(os.path.join(T, "grok", name + ".mp4"), output_params=["-vf", "scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d" % (W, H, W, H)])
        meta = next(r); self.fps = meta.get("fps", 24)
        for fr in r: self.frames.append(fr)
CL = {n: GClip(n) for n in ["struggle", "relief", "share"]}
SITE = Image.open(os.path.join(T, "site.png")).convert("RGBA").crop((0, 0, 1440, 724))
VO0 = 0.25  # voice starts here; word times below are VO times

def pill(d, x, y, txt, sz=44, fill=(4, 34, 38, 220), col=(255, 255, 255, 255)):
    f = font(sz); tw = d.textlength(txt, font=f)
    d.rounded_rectangle((x, y, x + tw + 64, y + sz + 44), (sz + 44) // 2, fill=fill)
    d.text((x + 32, y + 20), txt, font=f, fill=col); return tw + 64

def lower(c, big, small, a, tag=None):
    if a <= 0: return
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    f1, f2 = font(60), font(32, False)
    tw = max(d.textlength(big, font=f1), d.textlength(small or "", font=f2)) + 96
    x, y = 90, H - 270; h = 176 if small else 124
    d.rounded_rectangle((x, y, x + tw, y + h), 28, fill=(4, 34, 38, int(215 * a)))
    if tag:
        tf = font(26); d.rounded_rectangle((x + 44, y - 26, x + 44 + d.textlength(tag, font=tf) + 38, y + 20), 23, fill=TEAL + (int(255 * a),))
        d.text((x + 63, y - 19), tag, font=tf, fill=(255, 255, 255, int(255 * a)))
    d.text((x + 48, y + 30), big, font=f1, fill=(255, 255, 255, int(255 * a)))
    if small: d.text((x + 49, y + 110), small, font=f2, fill=(190, 235, 232, int(255 * a)))
    c.alpha_composite(ov)

def fade(t, a, b, fi=0.35, fo=0.35): return max(0, min(1, (t - a) / fi, (b - t) / fo))

# ---------- scenes on the absolute timeline ----------
def s_struggle(t):
    c = CL["struggle"].at(t * 1.0)
    g = c.convert("L").convert("RGBA"); c = Image.blend(c, g, 0.35)          # a bit grey = the pain
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    words = [(2.9, "Cables…"), (3.7, "Uploads…"), (5.1, "Sending files back and forth…")]
    y = 120
    for w0, txt in words:
        tt = t - (w0 + VO0)
        if tt > 0: a = ease(tt / 0.25); pill(d, 90 + 40 * (1 - a), y, txt, 58, (0, 0, 0, int(170 * a)), (255, 255, 255, int(255 * a))); y += 134
    tt = t - (7.0 + VO0)
    if tt > 0:
        a = ease(tt / 0.25); f = font(96); txt = "It takes forever."
        tw = d.textlength(txt, font=f); d.text(((W - tw) / 2 + 4, H - 260 + 4), txt, font=f, fill=(0, 0, 0, int(160 * a)))
        d.text(((W - tw) / 2, H - 260), txt, font=f, fill=(255, 255, 255, int(255 * a)))
    c.alpha_composite(ov); return c

def s_logo(t):
    t0 = 8.0 + VO0 - 0.15; tt = t - t0
    c = bg(tt); a = ease(tt / 0.4)
    ic = fit(ICON, 230 * (0.9 + 0.1 * a)); ic.putalpha(ic.split()[3].point(lambda v: int(v * a)))
    c.alpha_composite(ic, ((W - ic.width) // 2, 250))
    center_text(c, [("Meet Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 44, (200, 240, 238))], a, 520)
    return c

def s_download(t):
    t0 = 9.8 + VO0 - 0.15; tt = t - t0
    c = bg(tt + 3); z = 1.06 + 0.04 * ease(tt / 1.6)
    s = SITE.resize((int(1440 * z * 1.0), int(724 * z)), Image.LANCZOS)
    x, y = (W - s.width) / 2, 130
    # browser window
    br = Image.new("RGBA", (s.width, s.height + 54), (0, 0, 0, 0)); d = ImageDraw.Draw(br)
    d.rounded_rectangle((0, 0, br.width, br.height), 22, fill=(236, 240, 240, 255))
    for i, col in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]): d.ellipse((22 + i * 30, 18, 40 + i * 30, 36), fill=col)
    d.rounded_rectangle((br.width / 2 - 220, 12, br.width / 2 + 220, 42), 15, fill=(255, 255, 255, 255))
    d.text((br.width / 2 - 92, 15), "vitrinmirror.com", font=font(22, False), fill=(60, 70, 72, 255))
    br.alpha_composite(s, (0, 54)); paste_shadow(c, br, x, y)
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    bx, by = x + 338 * z, y + 54 + 480 * z                                # «Download — try free» button
    cx = bx + (1 - ease(tt / 0.5)) * 500; cy = by + (1 - ease(tt / 0.5)) * 260
    if 0.5 < tt < 0.75: d.ellipse((bx - 40, by - 40, bx + 40, by + 40), outline=(255, 255, 255, 200), width=5)
    d.polygon([(cx, cy), (cx, cy + 46), (cx + 12, cy + 34), (cx + 22, cy + 56), (cx + 30, cy + 52), (cx + 20, cy + 31), (cx + 36, cy + 31)], fill=(20, 20, 20, 255), outline=(255, 255, 255, 255))
    if tt > 0.6:                                                           # download chip
        p = ease((tt - 0.6) / 0.7); a = ease((tt - 0.6) / 0.2)
        X, Y = W - 560, 170; d.rounded_rectangle((X, Y, X + 440, Y + 116), 24, fill=(4, 34, 38, int(235 * a)))
        d.text((X + 30, Y + 20), "VitrinMirror.dmg", font=font(30), fill=(255, 255, 255, int(255 * a)))
        d.rounded_rectangle((X + 30, Y + 74, X + 410, Y + 88), 7, fill=(60, 88, 92, int(255 * a)))
        d.rounded_rectangle((X + 30, Y + 74, X + 30 + 380 * p, Y + 88), 7, fill=(120, 236, 226, int(255 * a)))
        if p >= 1: d.text((X + 330, Y + 22), "Done", font=font(26), fill=(120, 236, 226, 255))
    c.alpha_composite(ov)
    lower(c, "Download in under a minute", "5 minutes free · no account, no card", fade(t, t0 + 0.2, 11.2 + VO0, 0.3, 0.2), "STEP 1")
    return c

PH = fit(RAW["f-black-1"], 900)
def _sheet_bg():
    w, h = PH.size; box = (int(w * 0.034), int(h * 0.015), int(w * 0.966), int(h * 0.985))
    scr = PH.crop(box).filter(ImageFilter.GaussianBlur(22)); scr.alpha_composite(Image.new("RGBA", scr.size, (0, 0, 0, 150)))
    m = Image.new("L", scr.size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, scr.width, scr.height), int(w * 0.12), fill=255)
    scr.putalpha(m); out = Image.new("RGBA", PH.size, (0, 0, 0, 0)); out.alpha_composite(scr, box[:2]); return out
SHEET_BG = _sheet_bg()
def s_screen_mirroring(t):
    t0 = 11.2 + VO0 - 0.15; tt = t - t0
    c = bg(tt + 6); k = ease(tt / 0.5); ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ph = PH.copy(); x = W * 0.66 - ph.width / 2; y = (H - ph.height) / 2 + 40 * (1 - k)
    # «Screen Mirroring» sheet over the phone screen
    pw = ph.width; ph = ph.copy(); ph.alpha_composite(SHEET_BG)
    po = Image.new("RGBA", ph.size, (0, 0, 0, 0)); d = ImageDraw.Draw(po)
    sx0, sx1 = pw * 0.12, pw * 0.88; sy0 = ph.height * 0.30
    d.rounded_rectangle((sx0, sy0, sx1, sy0 + 250), 34, fill=(40, 44, 46, 245))
    d.text((sx0 + 30, sy0 + 26), "Screen Mirroring", font=font(34), fill=(255, 255, 255, 255))
    sel = tt > 2.3
    d.rounded_rectangle((sx0 + 20, sy0 + 96, sx1 - 20, sy0 + 196), 22, fill=(11, 184, 179, 255) if sel else (70, 76, 78, 255))
    d.rounded_rectangle((sx0 + 44, sy0 + 124, sx0 + 98, sy0 + 166), 6, outline=(255, 255, 255, 255), width=4)
    d.text((sx0 + 118, sy0 + 112), "Vitrin Mirror", font=font(30), fill=(255, 255, 255, 255))
    d.text((sx0 + 118, sy0 + 150), "MacBook Pro", font=font(22, False), fill=(225, 235, 235, 255))
    ph.alpha_composite(po)
    ph.putalpha(ph.split()[3].point(lambda v: int(v * k)))
    paste_shadow(c, ph, x, y)
    if 1.8 < tt < 2.6:                                                   # finger tap
        e = (tt - 1.8) / 0.8; cx, cy = x + (sx0 + sx1) / 2, y + sy0 + 146
        dd = ImageDraw.Draw(ov); r = 30 + 40 * e
        dd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255, int(120 * (1 - e))), outline=(255, 255, 255, int(230 * (1 - e))), width=4)
    d = ImageDraw.Draw(ov); a = int(255 * fade(t, t0 + 0.1, 14.6 + VO0))
    d.text((150, 330), "On your iPhone:", font=font(40, False), fill=(205, 235, 233, a))
    d.text((150, 400), "Screen Mirroring", font=font(76), fill=(255, 255, 255, a))
    d.text((150, 492), "› Vitrin Mirror", font=font(76), fill=(120, 236, 226, a))
    d.text((152, 618), "Same Wi-Fi. That's it. Or plug in a cable.", font=font(34, False), fill=(205, 235, 233, a))
    c.alpha_composite(ov); return c

def s_relief(t):
    t0 = 14.6 + VO0 - 0.15; tt = t - t0
    c = CL["relief"].at(tt + 3.1)
    lower(c, "Your iPhone is live on your Mac", "Real time · wireless or cable", fade(t, t0 + 0.3, 17.2 + VO0, 0.3, 0.2))
    return c

MI = fit(RAW["mirror"], 900)
def s_tools(t):
    t0 = 17.2 + VO0 - 0.15; tt = t - t0
    c = bg(tt + 12); mi = MI; x = W * 0.64 - mi.width / 2; y = (H - mi.height) / 2
    paste_shadow(c, mi, x, y); sc = mi.width / RAW["mirror"].width
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    def ring(cx, on):
        if on: d.ellipse((x + cx * sc - 24, y + 34 * sc - 24, x + cx * sc + 24, y + 34 * sc + 24), outline=(120, 236, 226, 255), width=4)
    ring(441, 0.1 < tt < 0.8); ring(501, 1.0 < tt < 1.7)
    if 0.35 < tt < 0.75:
        e = (tt - 0.35) / 0.4
        fl = Image.new("RGBA", mi.size, (255, 255, 255, 0)); fl.putalpha(Image.eval(mi.split()[3], lambda v: int(v * (1 - e) * 0.8)))
        ov.alpha_composite(fl, (int(x), int(y)))
    if tt > 1.2:
        e = tt - 1.2; yy = y - 12
        d.rounded_rectangle((x + mi.width + 20, yy + 10, x + mi.width + 210, yy + 58), 24, fill=(200, 30, 40, 235))
        d.ellipse((x + mi.width + 40, yy + 24, x + mi.width + 60, yy + 44), fill=(255, 255, 255, 255 if int(e * 2) % 2 == 0 else 120))
        d.text((x + mi.width + 72, yy + 18), "REC 00:%02d" % int(e), font=font(28), fill=(255, 255, 255, 255))
    a1 = int(255 * ease((tt - 0.15) / 0.3)); a2 = int(255 * ease((tt - 1.0) / 0.3))
    d.text((150, 380), "Screenshots.", font=font(76), fill=(255, 255, 255, a1))
    d.text((150, 476), "Screen recording.", font=font(76), fill=(120, 236, 226, a2))
    d.text((152, 600), "One click, right in the mirror window.", font=font(34, False), fill=(205, 235, 233, a1))
    c.alpha_composite(ov); return c

def s_share(t):
    t0 = 19.6 + VO0 - 0.15; tt = t - t0
    c = CL["share"].at(tt + 4.1)
    lower(c, "Meetings · demos · videos", "Show any app, live, to anyone in the room", fade(t, t0 + 0.3, 22.1 + VO0, 0.3, 0.2))
    return c

def s_free(t):
    t0 = 22.1 + VO0 - 0.15; tt = t - t0
    c = bg(tt + 20); a = ease(tt / 0.4); ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov)
    center_text(c, [("Try it free", 120, (255, 255, 255))], a, 250)
    e = ease((tt - 0.4) / 0.5); f = font(170); txt = "5 minutes"; tw = d.textlength(txt, font=f)
    d.text(((W - tw) / 2, 430 + 30 * (1 - e)), txt, font=f, fill=(120, 236, 226, int(255 * e))); c.alpha_composite(ov)
    center_text(c, [("No account. No card. Then Pro from $5.", 40, (205, 235, 233))], ease((tt - 0.8) / 0.4), 700)
    return c

def s_outro(t):
    t0 = 23.8 + VO0 - 0.15; tt = t - t0
    c = CL["relief"].at(min(9.5, 6 + tt * 0.5)).filter(ImageFilter.GaussianBlur(18))
    c.alpha_composite(Image.new("RGBA", (W, H), (0, 26, 30, 175)))
    a = ease(tt / 0.6)
    ic = fit(ICON, 200); ic.putalpha(ic.split()[3].point(lambda v: int(v * a)))
    c.alpha_composite(ic, ((W - ic.width) // 2, 230))
    center_text(c, [("Vitrin Mirror", 110, (255, 255, 255)), ("Your iPhone, live on your Mac", 46, (205, 235, 233))], a, 470)
    e = ease((tt - 3.7) / 0.4); ov = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(ov); f = font(58); txt = "vitrinmirror.com"; tw = d.textlength(txt, font=f)
    d.rounded_rectangle(((W - tw) / 2 - 44, 740, (W + tw) / 2 + 44, 840), 50, fill=TEAL + (int(255 * max(e, 0.0)),))
    d.text(((W - tw) / 2, 757), txt, font=f, fill=(255, 255, 255, int(255 * max(e, 0.0))))
    c.alpha_composite(ov); return c

V = VO0 - 0.15
SC = [(0, 8.0 + V, s_struggle), (8.0 + V, 9.8 + V, s_logo), (9.8 + V, 11.2 + V, s_download), (11.2 + V, 14.6 + V, s_screen_mirroring),
      (14.6 + V, 17.2 + V, s_relief), (17.2 + V, 19.6 + V, s_tools), (19.6 + V, 22.1 + V, s_share), (22.1 + V, 23.8 + V, s_free), (23.8 + V, 30.6, s_outro)]
TOTAL, XF = 30.6, 0.3

def main():
    silent = os.path.join(T, "out", "_video.mp4"); out = os.path.join(T, "out", "vitrin-mirror-teaser-30s.mp4")
    p = subprocess.Popen([FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H), "-r", str(FPS), "-i", "-",
                          "-c:v", "libx264", "-preset", "slow", "-crf", "19", "-pix_fmt", "yuv420p", silent], stdin=subprocess.PIPE)
    n = int(TOTAL * FPS)
    for fi in range(n):
        t = fi / FPS; fr = None
        for a, b, fn in SC:
            if a - XF / 2 <= t < b + XF / 2:
                im = fn(t)
                fr = im if fr is None else Image.blend(fr, im, ease((t - (a - XF / 2)) / XF))
        p.stdin.write(fr.convert("RGB").tobytes())
        if fi % 150 == 0: print("frame", fi, "/", n, flush=True)
    p.stdin.close(); p.wait()
    vo, mu = os.path.join(T, "vo", "eric.mp3"), os.path.join(T, "vo", "music.mp3")
    af = ("[1:a]adelay=%d|%d,volume=1.0[v];[2:a]volume=0.22,afade=t=out:st=%.2f:d=2.2[m];"
          "[m][v]sidechaincompress=threshold=0.05:ratio=6:attack=20:release=400[md];[md][v]amix=inputs=2:duration=first:normalize=0,"
          "loudnorm=I=-15:TP=-1.5:LRA=9[a]") % (int(VO0 * 1000), int(VO0 * 1000), TOTAL - 2.2)
    af = af.replace("[2:a]volume=0.22,", "[2:a]volume=0.22,apad,atrim=0:%.2f," % TOTAL)
    af = af.replace("[1:a]adelay", "[1:a]asplit=2[v1][v2];[v1]adelay").replace("[v];", "[vs];[v2]adelay=%d|%d[vm];" % (int(VO0 * 1000), int(VO0 * 1000)))
    af = af.replace("[m][v]sidechaincompress", "[m][vs]sidechaincompress").replace("[md][v]amix", "[md][vm]amix")
    subprocess.run([FF, "-y", "-v", "error", "-i", silent, "-i", vo, "-i", mu, "-filter_complex", af, "-map", "0:v", "-map", "[a]",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-t", str(TOTAL), "-movflags", "+faststart", out], check=True)
    os.remove(silent); print("OK", out)

if __name__ == "__main__":
    main()
