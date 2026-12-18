"""The eye of Venom's Stealth button, as two flipbooks of its lids closing
(32 pictures, 8 x 4 of 128 x 128 in 1024 x 512):
eye_stealth.tga: the eye itself (a dark round disc, the lids), in color;
eye_stealth_glow.tga: the light in it (the iris, and the slit as it closes), white,
the light in the alpha: tinted and added in the game.
Run in Blender's Python (numpy): blender --background --python eye_gen.py -- outdir"""
import numpy as np, struct, sys, os, zlib

out = sys.argv[sys.argv.index("--") + 1]
CELL, COLS, ROWS, FRAMES = 128, 8, 4, 32
SS = 3  # supersampling
N = CELL * SS
yy, xx = (np.mgrid[0:N, 0:N].astype(float) + 0.5) / SS
CX, CY = 64.0, 64.0
R = 60.0
W = 50.0  # the eye's half width


def smooth(e0, e1, v):
    t = np.clip((v - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


dx, dy = xx - CX, yy - CY
r = np.hypot(dx, dy)
t = np.clip(dx / W, -1, 1)
f = np.where(np.abs(dx) < W, (1 - t * t) ** 0.85, 0)  # the eye's shape across
seam = CY + 6 - 3 * f  # where the lids meet
open_up = CY - 30 * f
open_lo = CY + 20 * f


def frame(k):
    up = open_up + (seam - open_up) * k
    lo = open_lo + (seam - open_lo) * k ** 1.4
    inside = smooth(-0.6, 0.6, yy - up) * smooth(-0.6, 0.6, lo - yy) * (np.abs(dx) < W)
    # The disc: dark, lighter at the middle, a thin rim of dull metal
    disc = 1 - smooth(R - 1, R + 0.5, r)
    shade = 1 - smooth(0, R, r) * 0.6
    col = np.stack([0.10 * shade, 0.08 * shade, 0.13 * shade], -1)
    rim = np.exp(-((r - (R - 2.5)) / 1.4) ** 2)
    col += rim[..., None] * np.array([0.28, 0.24, 0.34])
    # (the lids: a soft fold above the eye, the lash line dark at its edge)
    near = np.minimum(np.abs(yy - up), np.abs(yy - lo))
    # (a thick dark outline, a few lashes on the upper lid)
    lash = np.exp(-(near / 3.0) ** 2) * (f > 0.02) * (1 - inside)
    col *= (1 - 0.95 * lash)[..., None]
    fold = np.exp(-((yy - (up - 7 * f - 2)) / 2.2) ** 2) * (f > 0.1)
    col += (fold * 0.05)[..., None]
    # Inside: the white of the eye, pale, shaded under the upper lid; the
    # iris dark (its light comes from the glow), the pupil black
    ir = np.hypot(dx, dy + 1)
    under = smooth(0, 14, yy - up)
    white = np.array([0.62, 0.6, 0.68]) * (0.45 + 0.55 * under)[..., None]
    white *= (1 - 0.35 * smooth(0.6, 1.0, np.abs(t)))[..., None]
    iris_in = 1 - smooth(16, 17.5, ir)
    white = white * (1 - iris_in[..., None]) + np.array([0.03, 0.02, 0.05]) * iris_in[..., None]
    col = col * (1 - inside[..., None]) + white * inside[..., None]
    glint = (1 - smooth(2.2, 3.4, np.hypot(dx - 6, dy + 8))) * inside
    col = col * (1 - glint[..., None]) + 0.95 * glint[..., None]
    # The light: the iris, a vertical slit in it, cut by the lids
    ang = np.arctan2(dy + 1, dx)
    streaks = 0.8 + 0.2 * np.sin(ang * 17) * np.sin(ang * 5 + 1)
    iris = (0.55 + 0.45 * smooth(3, 15, ir)) * streaks * (1 - smooth(15, 17, ir))
    # (a dark ring round the iris, a white glint)
    iris *= 1 - 0.6 * np.exp(-((ir - 15.5) / 1.2) ** 2)
    pupil = smooth(0.8, 1.2, np.hypot(dx / 3.4, (dy + 1) / 14))
    glow = np.clip(iris * pupil, 0, 1) * inside
    # (closing: the slit of light where the lids meet)
    if k > 0.55:
        s = (k - 0.55) / 0.45
        d = np.abs(yy - seam)
        line = (np.exp(-(d / 1.3) ** 2) + 0.35 * np.exp(-(d / 5) ** 2)) * f ** 0.6
        glow = np.maximum(glow, np.clip(line * s, 0, 1))
    return col, disc, glow


def down(a):
    # the supersampled picture back to its size
    if a.ndim == 2:
        return a.reshape(CELL, SS, CELL, SS).mean((1, 3))
    return a.reshape(CELL, SS, CELL, SS, a.shape[-1]).mean((1, 3))


SW, SH = COLS * CELL, ROWS * CELL
base = np.zeros((SH, SW, 4))
light = np.zeros((SH, SW))
for i in range(FRAMES):
    k = i / (FRAMES - 1)
    col, disc, glow = frame(k)
    c = down(col * disc[..., None])
    a = down(disc)
    g = down(glow * disc)
    rgb = np.where(a[..., None] > 0, c / np.maximum(a[..., None], 1e-6), 0)
    row, cc = divmod(i, COLS)
    sl = (slice(row * CELL, (row + 1) * CELL), slice(cc * CELL, (cc + 1) * CELL))
    base[sl[0], sl[1], :3] = rgb
    base[sl[0], sl[1], 3] = a
    light[sl] = g


def tga(name, rgba):
    pix = (np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8)
    bgra = pix[..., [2, 1, 0, 3]]
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SW, SH, 32, 8)
    with open(os.path.join(out, name), "wb") as fh:
        fh.write(header + bgra[::-1].tobytes())


tga("eye_stealth.tga", base)
g = np.ones((SH, SW, 4))
g[..., 3] = light
tga("eye_stealth_glow.tga", g)

# A preview: on grey, the glow purple
bg = np.full((SH, SW, 3), 0.35)
a = base[..., 3:4]
prev = bg * (1 - a) + base[..., :3] * a + light[..., None] * np.array([0.4, 0.18, 1])
prev = (np.clip(prev, 0, 1) * 255).astype(np.uint8)
raw = b"".join(b"\x00" + row.tobytes() for row in prev)
def chunk(tag, b):
    return struct.pack(">I", len(b)) + tag + b + struct.pack(">I", zlib.crc32(tag + b) & 0xffffffff)
png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SW, SH, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
with open(os.path.join(out, "eye_preview.png"), "wb") as fh:
    fh.write(png)
print("ok")
