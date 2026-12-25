#!/usr/bin/env python3
"""Zeichnet das EsroNote-App-Icon (Entwurf A: Helm, Visier = Notizseite).

Reines Python ohne Zusatzpakete. Aufruf:
    python3 tools/make_icon.py Shells/xtool/Support/AppIcon.png
Alle Maße sind in einem 120er-Raster angegeben und werden auf 1024 px skaliert.
"""
import math
import struct
import sys
import zlib

SIZE = 1024
K = SIZE / 120.0
R = [0.0] * (SIZE * SIZE)
G = [0.0] * (SIZE * SIZE)
B = [0.0] * (SIZE * SIZE)


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def gradient(stops, t):
    t = max(0.0, min(1.0, t))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            return lerp(c0, c1, (t - t0) / (t1 - t0) if t1 > t0 else 0)
    return stops[-1][1]


def paint(bbox, sdf, color, alpha=1.0):
    """Füllt eine Form. sdf(x, y) = Abstand zum Rand in Pixeln (innen negativ).
    color(x, y) liefert die Farbe; Kantenglättung über den Abstand."""
    x0, y0, x1, y1 = (max(0, int(v)) for v in bbox)
    x1, y1 = min(SIZE - 1, x1), min(SIZE - 1, y1)
    for y in range(y0, y1 + 1):
        py = y + 0.5
        row = y * SIZE
        for x in range(x0, x1 + 1):
            px = x + 0.5
            cov = 0.5 - sdf(px, py)
            if cov <= 0:
                continue
            a = min(1.0, cov) * alpha
            r, g, b = color(px, py)
            i = row + x
            R[i] += (r - R[i]) * a
            G[i] += (g - G[i]) * a
            B[i] += (b - B[i]) * a


def circle(cx, cy, r):
    cx, cy, r = cx * K, cy * K, r * K
    return (cx - r - 2, cy - r - 2, cx + r + 2, cy + r + 2), lambda x, y: math.hypot(x - cx, y - cy) - r


def rrect(x, y, w, h, rad):
    x, y, w, h, rad = x * K, y * K, w * K, h * K, rad * K
    cx, cy, hx, hy = x + w / 2, y + h / 2, w / 2 - rad, h / 2 - rad

    def sdf(px, py):
        qx, qy = abs(px - cx) - hx, abs(py - cy) - hy
        return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - rad
    return (x - 2, y - 2, x + w + 2, y + h + 2), sdf


def solid(c):
    c = hexrgb(c)
    return lambda x, y: c


# 1. Hintergrund: Tiefraum-Verlauf
top, bottom = hexrgb("#2D2C80"), hexrgb("#090C20")
for y in range(SIZE):
    c = lerp(top, bottom, y / (SIZE - 1))
    for x in range(SIZE):
        i = y * SIZE + x
        R[i], G[i], B[i] = c

# 2. Sterne
for (sx, sy, sr, so) in [(22, 20, 1.1, .85), (98, 16, .9, .7), (104, 98, 1.2, .6), (14, 92, .9, .55), (86, 30, .6, .6), (32, 104, .7, .5)]:
    box, f = circle(sx, sy, sr)
    paint(box, f, solid("#FFFFFF"), so)

# 3. Leuchten hinter dem Helm
gcx, gcy, gr = 60 * K, 62 * K, 50 * K
glow = hexrgb("#7D7BFF")
x0, y0 = int(gcx - gr), int(gcy - gr)
for y in range(max(0, y0), min(SIZE, int(gcy + gr))):
    for x in range(max(0, x0), min(SIZE, int(gcx + gr))):
        d = math.hypot(x + .5 - gcx, y + .5 - gcy) / gr
        if d >= 1:
            continue
        a = 0.35 if d < 0.55 else 0.35 * (1 - (d - 0.55) / 0.45)
        i = y * SIZE + x
        R[i] += (glow[0] - R[i]) * a
        G[i] += (glow[1] - G[i]) * a
        B[i] += (glow[2] - B[i]) * a

# 4. Helm (Kugel mit radialem Verlauf)
hstops = [(0, hexrgb("#FFFFFF")), (.7, hexrgb("#E6E8F3")), (1, hexrgb("#C9CDE0"))]
fx, fy, fr = 52.4 * K, 50.6 * K, 53.2 * K
box, f = circle(60, 62, 38)
paint(box, f, lambda x, y: gradient(hstops, math.hypot(x - fx, y - fy) / fr))

# 5. Visier = Notizseite (mit leichtem Schatten)
box, f = rrect(31, 41, 58, 42, 21)
paint(box, f, solid("#1E2150"), .18)
vtop, vbot = hexrgb("#FFFFFF"), hexrgb("#F3F1EA")
box, f = rrect(32, 42, 56, 40, 20)
paint(box, f, lambda x, y: lerp(vtop, vbot, (y - 42 * K) / (40 * K)))

# 6. Stiftlinie (zwei kubische Bézier-Kurven, runde Enden)
def bezier(p0, p1, p2, p3, n=48):
    pts = []
    for k in range(n + 1):
        t = k / n
        u = 1 - t
        pts.append(tuple(u**3 * p0[i] + 3 * u * u * t * p1[i] + 3 * u * t * t * p2[i] + t**3 * p3[i] for i in (0, 1)))
    return pts

pts = bezier((40, 66), (46, 57), (52, 70), (58, 63)) + bezier((58, 63), (64, 56), (68, 60), (72, 56))[1:]
pts = [(x * K, y * K) for x, y in pts]
half = 3.6 * K / 2
segs = list(zip(pts, pts[1:]))


def stroke_sdf(px, py):
    best = 1e9
    for (ax, ay), (bx, by) in segs:
        dx, dy = bx - ax, by - ay
        t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
        d = math.hypot(px - ax - t * dx, py - ay - t * dy)
        if d < best:
            best = d
    return best - half

xs, ys = [p[0] for p in pts], [p[1] for p in pts]
paint((min(xs) - half - 2, min(ys) - half - 2, max(xs) + half + 2, max(ys) + half + 2), stroke_sdf, solid("#5E5CE6"))

# 7. Goldener Punkt (Visier-Gold)
box, f = circle(78, 51, 3.2)
paint(box, f, solid("#F6A93B"))

# PNG schreiben (RGB, ohne Transparenz – so will Apple App-Icons)
raw = bytearray()
for y in range(SIZE):
    raw.append(0)
    for x in range(SIZE):
        i = y * SIZE + x
        raw += bytes((int(R[i] * 255 + .5), int(G[i] * 255 + .5), int(B[i] * 255 + .5)))


def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

out = sys.argv[1] if len(sys.argv) > 1 else "AppIcon.png"
with open(out, "wb") as fh:
    fh.write(b"\x89PNG\r\n\x1a\n")
    fh.write(chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)))
    fh.write(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
    fh.write(chunk(b"IEND", b""))
print("Icon geschrieben:", out)
