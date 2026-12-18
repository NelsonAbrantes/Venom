"""A wisp of smoke rising and curling, as a flipbook for Venom.
2D smoke simulation (stable fluids) with numpy, run in Blender's Python.
Output: wisp.tga, 8 x 4 frames of 64 x 128 (512 x 512), white, the smoke
in the alpha; plus wisp_preview.png to look at."""
import numpy as np, struct, sys, os, zlib

out = sys.argv[sys.argv.index("--") + 1]
W, H = 64, 128
FRAMES, COLS, ROWS = 32, 8, 4
rng = np.random.default_rng(11)

d = np.zeros((H, W))   # smoke
T = np.zeros((H, W))   # heat: makes it rise
u = np.zeros((H, W))   # velocity x
v = np.zeros((H, W))   # velocity y (rows: down is +)
yy, xx = np.mgrid[0:H, 0:W].astype(float)


def sample(f, x, y):
    x = np.clip(x, 0, W - 1.001)
    y = np.clip(y, 0, H - 1.001)
    x0 = x.astype(int)
    y0 = y.astype(int)
    fx = x - x0
    fy = y - y0
    return (f[y0, x0] * (1 - fx) * (1 - fy) + f[y0, x0 + 1] * fx * (1 - fy)
            + f[y0 + 1, x0] * (1 - fx) * fy + f[y0 + 1, x0 + 1] * fx * fy)


def advect(f, dt=1.0):
    return sample(f, xx - u * dt, yy - v * dt)


def project():
    global u, v
    div = np.zeros((H, W))
    div[1:-1, 1:-1] = -0.5 * (u[1:-1, 2:] - u[1:-1, :-2] + v[2:, 1:-1] - v[:-2, 1:-1])
    p = np.zeros((H, W))
    for _ in range(50):
        p[1:-1, 1:-1] = (div[1:-1, 1:-1] + p[1:-1, 2:] + p[1:-1, :-2] + p[2:, 1:-1] + p[:-2, 1:-1]) / 4
    u[1:-1, 1:-1] -= 0.5 * (p[1:-1, 2:] - p[1:-1, :-2])
    v[1:-1, 1:-1] -= 0.5 * (p[2:, 1:-1] - p[:-2, 1:-1])


def smooth_noise(scale):
    # random field, smooth: low resolution, upsampled
    gh, gw = H // scale + 2, W // scale + 2
    g = rng.standard_normal((gh, gw))
    return sample(g, xx / scale, yy / scale)


def vorticity(eps):
    global u, v
    w = np.zeros((H, W))
    w[1:-1, 1:-1] = 0.5 * (v[1:-1, 2:] - v[1:-1, :-2]) - 0.5 * (u[2:, 1:-1] - u[:-2, 1:-1])
    aw = np.abs(w)
    gx = np.zeros((H, W))
    gy = np.zeros((H, W))
    gx[1:-1, 1:-1] = 0.5 * (aw[1:-1, 2:] - aw[1:-1, :-2])
    gy[1:-1, 1:-1] = 0.5 * (aw[2:, 1:-1] - aw[:-2, 1:-1])
    n = np.sqrt(gx * gx + gy * gy) + 1e-6
    gx /= n
    gy /= n
    u += eps * gy * w
    v -= eps * gx * w


SRC_X, SRC_Y = W / 2, H - 12
frames = []
steps = 0
capture = [12 + i * 4 for i in range(FRAMES)]
while len(frames) < FRAMES:
    steps += 1
    # the source: a thin, short puff at the bottom, for the first steps
    if steps < 75:
        # (a thin stream, wandering a little side to side)
        sx = SRC_X + 2.0 * np.sin(steps * 0.15)
        r2 = ((xx - sx) / 1.6) ** 2 + ((yy - SRC_Y) / 2.0) ** 2
        # (starting gently: no mushroom cap)
        blob = np.exp(-r2) * min(1.0, steps / 20)
        d += 0.35 * blob
        T += 0.3 * blob
        v -= 0.3 * blob
    # rising with the heat, swirling, wandering
    v -= 0.075 * T
    if steps % 8 == 1:
        nu, nv = smooth_noise(14), smooth_noise(14)
    u += 0.022 * nu
    v += 0.008 * nv
    vorticity(0.25)
    project()
    u, v = advect(u), advect(v)
    d, T = advect(d), advect(T)
    project()
    T *= 0.985
    d *= 0.992
    # (thinning out toward the top: it never reaches the cell's edge)
    d *= 1 - 0.06 * np.clip((24 - yy) / 24, 0, 1)
    if steps in capture:
        frames.append(d.copy())

# Each frame to alpha: soft, the edges of the cell faded out
edge = (np.clip(xx / 6, 0, 1) * np.clip((W - 1 - xx) / 6, 0, 1)
        * np.clip(yy / 8, 0, 1) * np.clip((H - 1 - yy) / 4, 0, 1))
peak = max(np.percentile(f, 99.5) for f in frames)
sheet = np.zeros((ROWS * H, COLS * W))
for i, f in enumerate(frames):
    a = np.clip(f / peak, 0, 1) ** 0.75 * edge
    r, c = divmod(i, COLS)
    sheet[r * H:(r + 1) * H, c * W:(c + 1) * W] = a

SW, SH = COLS * W, ROWS * H
alpha = (sheet * 255 + 0.5).astype(np.uint8)
# TGA, 32 bit, rows from the bottom: white, the smoke in the alpha
pix = np.zeros((SH, SW, 4), np.uint8)
pix[..., 0:3] = 255
pix[..., 3] = alpha
header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SW, SH, 32, 8)
with open(os.path.join(out, "wisp.tga"), "wb") as fh:
    fh.write(header + pix[::-1].tobytes())

# A preview: the smoke white on dark grey
g = (40 + sheet * 215).astype(np.uint8)
raw = b"".join(b"\x00" + bytes(np.repeat(row, 3)) for row in g)
def chunk(t, b):
    return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SW, SH, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
with open(os.path.join(out, "wisp_preview.png"), "wb") as fh:
    fh.write(png)
print("ok", steps)
