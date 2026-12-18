"""Replace a chroma-green phone screen in a Grok clip with our own phone screen (tracked per frame, perspective-warped, fingers kept)."""
import numpy as np, cv2, imageio_ffmpeg

def load(path):
    r = imageio_ffmpeg.read_frames(path); meta = next(r); w, h = meta["size"]
    fr = [np.frombuffer(f, np.uint8).reshape(h, w, 3).copy() for f in r]; return fr, meta.get("fps", 24)

def green_mask(f):
    hsv = cv2.cvtColor(f, cv2.COLOR_RGB2HSV)
    m = cv2.inRange(hsv, (40, 90, 70), (85, 255, 255))
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8)); return m

def quad(m):
    cnts, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    if not cnts: return None
    c = max(cnts, key=cv2.contourArea)
    if cv2.contourArea(c) < 2000: return None
    hull = cv2.convexHull(c).reshape(-1, 2).astype(np.float32)   # the hull ignores the thumb notch
    s = hull.sum(1); d = hull[:, 0] - hull[:, 1]
    return np.array([hull[s.argmin()], hull[d.argmax()], hull[s.argmax()], hull[d.argmin()]], np.float32)  # tl tr br bl

def track(frames):
    qs = [quad(green_mask(f)) for f in frames]
    last = next((q for q in qs if q is not None), None); out = []
    for q in qs:
        if q is None: q = last
        last = q; out.append(q)
    a = np.array(out); k = 5; sm = a.copy()
    for i in range(len(a)): sm[i] = a[max(0, i - k // 2): i + k // 2 + 1].mean(0)
    return sm

def composite(f, q, screen_rgb, grow=1.035):
    """f: RGB frame, q: 4 corners, screen_rgb: HxWx3 uint8 of our screen"""
    h, w = f.shape[:2]; c = q.mean(0); q2 = (q - c) * grow + c          # the hull sits inside the rounded corners
    sh, sw = screen_rgb.shape[:2]
    M = cv2.getPerspectiveTransform(np.float32([[0, 0], [sw, 0], [sw, sh], [0, sh]]), q2)
    warp = cv2.warpPerspective(screen_rgb, M, (w, h), flags=cv2.INTER_LINEAR)
    area = cv2.warpPerspective(np.full((sh, sw), 255, np.uint8), M, (w, h))
    g = green_mask(f).astype(np.float32) / 255
    # soft key: green-ness inside the screen area; fingers (not green) stay on top
    hsv = cv2.cvtColor(f, cv2.COLOR_RGB2HSV).astype(np.float32)
    rgb = f.astype(np.float32); gx = np.clip((rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])) / 60, 0, 1)
    a = np.maximum(g, gx) * (area.astype(np.float32) / 255)
    a = cv2.dilate(a, np.ones((3, 3), np.uint8)); a = cv2.GaussianBlur(a, (5, 5), 0)[..., None]
    near = cv2.dilate(area, np.ones((25, 25), np.uint8)) > 0
    lim = np.maximum(rgb[..., 0], rgb[..., 2]) * 1.08 + 8; rgb[..., 1] = np.where(near, np.minimum(rgb[..., 1], lim), rgb[..., 1])
    out = rgb * (1 - a) + warp.astype(np.float32) * a
    return np.clip(out, 0, 255).astype(np.uint8)
