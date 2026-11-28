"""Procedural air mattress for Roblox.

Builds a low-poly inflatable mattress (lengthwise tube ridges, rounded rim),
a planar-projected UV atlas, and a painted 1024x1024 vinyl texture.
Dimensions match the reference AirMatress.obj (~17 x 3.55 x 12 studs).

Usage:  python3 generate_airmattress.py [out_dir]
Outputs: AirMattress.obj, AirMattress.mtl, AirMattress_<color>.png
"""
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

# ---------------------------------------------------------------- parameters
LENGTH, WIDTH = 17.0, 12.0       # studs (x, z)
TOP_H, BOT_H = 1.90, 1.65        # height above / below the side seam
CORNER_R = 2.0                   # footprint corner radius
RIM_W = 1.35                     # how far in from the edge the rim rounds over
RIM_SQUARENESS = 2.6             # 2 = round tube edge, higher = flatter side walls
TUBES = 9                        # lengthwise tube count
SEG_PER_TUBE = 4                 # cross-section segments per tube
VALLEY_TOP, VALLEY_BOT = 0.075, 0.025  # valley depth as fraction of height
X_INTERIOR_STEP = 1.4            # studs between interior lengthwise samples
TEX = 1024
GRAIN, BLOTCH = 0.012, 0.015    # texture noise: fine grain / large blotches
WELD_W = 0.12                    # width of the weld lines between tubes (studs)

A, B = LENGTH / 2, WIDTH / 2
TUBE_W = WIDTH / TUBES

COLORS = {  # name: (top flock, side vinyl, bottom vinyl)
    "blue":   ((38, 102, 192), (62, 64, 72), (46, 48, 54)),
    "red":    ((196, 56, 48),  (66, 60, 62), (50, 46, 48)),
    "yellow": ((236, 184, 40), (70, 66, 58), (52, 50, 45)),
    "green":  ((56, 168, 96),  (58, 66, 62), (44, 50, 47)),
}


# ---------------------------------------------------------------- shape math
def sd_round_rect(x, z):
    """Signed distance to the footprint (negative inside)."""
    qx = np.abs(x) - (A - CORNER_R)
    qz = np.abs(z) - (B - CORNER_R)
    out = np.hypot(np.maximum(qx, 0), np.maximum(qz, 0))
    return out + np.minimum(np.maximum(qx, qz), 0) - CORNER_R


def smoothstep(e0, e1, v):
    t = np.clip((v - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def rim(s):
    q = np.clip(s / RIM_W, 0, 1)
    p = RIM_SQUARENESS
    return (1 - (1 - q) ** p) ** (1 / p)


def valley(z):
    """0 on tube crest, 1 in the weld valley between tubes."""
    t = ((z + B) % TUBE_W) / TUBE_W * 2 - 1
    return 1 - np.sqrt(np.clip(1 - t * t, 0, 1))


def ridge_fade(s):
    return smoothstep(RIM_W * 0.45, RIM_W * 1.3, s)


def height(x, z, top):
    s = np.maximum(-sd_round_rect(x, z), 0)
    v = valley(z) * ridge_fade(s)
    if top:
        return TOP_H * rim(s) * (1 - VALLEY_TOP * v)
    return -BOT_H * rim(s) * (1 - VALLEY_BOT * v)


# ---------------------------------------------------------------- sampling
def edge_dense_samples(half, interior_pts):
    edge = RIM_W * np.array([0.0, 0.05, 0.17, 0.36, 0.62, 1.0])
    lo = -half + edge
    hi = half - edge[::-1]
    return np.unique(np.round(np.concatenate([lo, interior_pts, hi]), 5))


def x_samples():
    inner = A - RIM_W
    n = max(1, int(round(2 * inner / X_INTERIOR_STEP)))
    return edge_dense_samples(A, np.linspace(-inner, inner, n + 1)[1:-1])


def z_samples():
    pts = []
    for k in range(TUBES):
        c = -B + TUBE_W * (k + 0.5)
        t = -np.cos(np.pi * np.arange(SEG_PER_TUBE + 1) / SEG_PER_TUBE)
        pts.append(c + t * TUBE_W / 2)
    pts = np.concatenate(pts)
    extra = edge_dense_samples(B, np.array([]))
    pts = np.unique(np.round(np.concatenate([pts, extra]), 5))
    # drop near-duplicates (keeps topology clean)
    keep = [pts[0]]
    for p in pts[1:]:
        if p - keep[-1] > 0.04:
            keep.append(p)
    keep[-1] = B
    return np.array(keep)


def corner_map(x, z):
    """Map grid corners onto quarter circles (elliptical square->disc)."""
    ox, oz = A - CORNER_R, B - CORNER_R
    u = (np.abs(x) - ox) / CORNER_R
    v = (np.abs(z) - oz) / CORNER_R
    m = (u > 0) & (v > 0)
    uu, vv = u[m], v[m]
    du = uu * np.sqrt(1 - vv * vv / 2)
    dv = vv * np.sqrt(1 - uu * uu / 2)
    x, z = x.copy(), z.copy()
    x[m] = np.sign(x[m]) * (ox + du * CORNER_R)
    z[m] = np.sign(z[m]) * (oz + dv * CORNER_R)
    return x, z


# ---------------------------------------------------------------- mesh build
def build_mesh():
    xs, zs = x_samples(), z_samples()
    nx, nz = len(xs), len(zs)
    gx, gz = np.meshgrid(xs, zs, indexing="ij")
    px, pz = corner_map(gx.ravel(), gz.ravel())
    boundary = np.zeros((nx, nz), bool)
    boundary[[0, -1], :] = True
    boundary[:, [0, -1]] = True
    boundary = boundary.ravel()

    top_y = height(px, pz, True)
    bot_y = height(px, pz, False)
    top_y[boundary] = 0
    bot_y[boundary] = 0

    # positions: top grid, then bottom interior only (boundary is shared)
    pos = [np.c_[px, top_y, pz]]
    bot_index = np.arange(nx * nz)
    interior = np.where(~boundary)[0]
    bot_index[interior] = nx * nz + np.arange(len(interior))
    pos.append(np.c_[px[interior], bot_y[interior], pz[interior]])
    pos = np.vstack(pos)

    # UVs: planar projection, top in upper half, bottom in lower half
    u = (px + A) / (2 * A)
    w = (pz + B) / (2 * B)
    pad = 4 / TEX
    uvs = np.vstack([
        np.c_[pad + u * (1 - 2 * pad), 0.5 + pad + w * (0.5 - 2 * pad)],
        np.c_[pad + u * (1 - 2 * pad), pad + w * (0.5 - 2 * pad)],
    ])

    faces = []  # (pos idx x3, uv idx x3)
    gid = lambda i, j: i * nz + j
    for i in range(nx - 1):
        for j in range(nz - 1):
            a, b, c, d = gid(i, j), gid(i + 1, j), gid(i + 1, j + 1), gid(i, j + 1)
            if boundary[a] and boundary[c]:
                # corner cell: a diagonal between two rim vertices would make a
                # flat zero-volume sliver, so split along the other diagonal
                a, b, c, d = b, c, d, a
            # top (normal +y): x right, z toward viewer -> a,d,c / a,c,b
            for tri in ((a, d, c), (a, c, b)):
                faces.append((tri, tri))
            ba, bb, bc, bd = (bot_index[k] for k in (a, b, c, d))
            uvb = tuple(k + nx * nz for k in (a, b, c, d))
            faces.append(((ba, bb, bc), (uvb[0], uvb[1], uvb[2])))
            faces.append(((ba, bc, bd), (uvb[0], uvb[2], uvb[3])))
    return pos, uvs, faces


def vertex_normals(pos, faces):
    f = np.array([p for p, _ in faces])
    v = pos[f]
    fn = np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0])  # area weighted
    n = np.zeros_like(pos)
    for k in range(3):
        np.add.at(n, f[:, k], fn)
    return n / np.linalg.norm(n, axis=1, keepdims=True)


# ---------------------------------------------------------------- texture
def value_noise(shape, scale, seed):
    rng = np.random.default_rng(seed)
    small = rng.random((shape[0] // scale + 2, shape[1] // scale + 2))
    img = Image.fromarray((small * 255).astype(np.uint8)).resize(
        (shape[1] + 2 * scale, shape[0] + 2 * scale), Image.BICUBIC)
    return np.asarray(img, float)[scale:scale + shape[0], scale:scale + shape[1]] / 255


def paint(top_rgb, side_rgb, bot_rgb):
    half = TEX // 2
    pad = 4
    yy, xx = np.mgrid[0:half, 0:TEX].astype(float)
    # texel -> world (inverse of the UV mapping, image rows go down)
    u = (xx + 0.5 - pad) / (TEX - 2 * pad)
    w = 1 - (yy + 0.5 - pad) / (half - 2 * pad)
    x = u * 2 * A - A
    z = w * 2 * B - B
    s = -sd_round_rect(x, z)
    px_per_stud = (TEX - 2 * pad) / LENGTH
    aa = 1.0 / px_per_stud

    vl = valley(z)
    fade = ridge_fade(np.maximum(s, 0))
    t = ((z + B) % TUBE_W) / TUBE_W * 2 - 1
    crest = np.clip(1 - t * t, 0, 1)

    def layer(base, flock_edge, valley_ao, top_side):
        base = np.array(base, float)
        c = np.broadcast_to(base, s.shape + (3,)).copy()
        if top_side:
            side = np.array(side_rgb, float)
            k = smoothstep(flock_edge - 3 * aa, flock_edge + 3 * aa, s)[..., None]
            c = side * (1 - k) + c * k
            # crest sheen + weld valley shadow
            c *= (1 + 0.07 * (crest ** 2 * fade)[..., None])
            weld = np.exp(-((1 - np.abs(t)) * TUBE_W / WELD_W) ** 2)
            c *= (1 - valley_ao * (vl ** 4 * fade)[..., None]
                  - 0.14 * (weld * fade)[..., None])
            # stitched border line where the flock meets the vinyl
            seam = np.exp(-((s - flock_edge - 0.10) / 0.06) ** 2)
            c = c * (1 - 0.15 * seam[..., None])
        else:
            weld = np.exp(-((1 - np.abs(t)) * TUBE_W / WELD_W) ** 2)
            c *= (1 - 0.12 * (weld * fade)[..., None])
        # side weld seam at the equator
        eq = np.exp(-(s / 0.10) ** 2)
        c = c * (1 - 0.30 * eq[..., None])
        # fine flock / vinyl grain
        n = value_noise(s.shape, 3, 1 if top_side else 2) - 0.5
        n2 = value_noise(s.shape, 24, 3 if top_side else 4) - 0.5
        c *= (1 + GRAIN * n + BLOTCH * n2)[..., None]
        return c

    top = layer(top_rgb, RIM_W * 0.30, 0.22, True)
    bot = layer(bot_rgb, 0, 0.0, False)

    # valve: on the top, near the -x/-z corner, just inside the flock edge
    vx, vz, r = -A + RIM_W * 1.1, -B + TUBE_W * 1.0, 0.34
    d = np.hypot(x - vx, z - vz)
    ring = smoothstep(r + aa, r - aa, d)
    cap = smoothstep(r * 0.62 + aa, r * 0.62 - aa, d)
    top = top * (1 - ring[..., None]) + np.array([225, 225, 220]) * ring[..., None]
    top = top * (1 - cap[..., None]) + np.array([70, 72, 78]) * cap[..., None]
    lip = np.exp(-((d - r) / 0.04) ** 2) + np.exp(-((d - r * 0.62) / 0.03) ** 2)
    top *= (1 - 0.4 * lip)[..., None]

    img = np.vstack([top, bot])  # top half of image = v in [0.5, 1]
    img = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    return img.filter(ImageFilter.GaussianBlur(0.8))


# ---------------------------------------------------------------- export
def write_obj(path, pos, uvs, nrm, faces, mtl_name, tex_name):
    with open(path, "w") as f:
        f.write("# Procedural air mattress\n")
        f.write(f"mtllib {os.path.basename(mtl_name)}\n")
        f.write("o AirMattress\n")
        for p in pos:
            f.write(f"v {p[0]:.5f} {p[1]:.5f} {p[2]:.5f}\n")
        for t in uvs:
            f.write(f"vt {t[0]:.5f} {t[1]:.5f}\n")
        for n in nrm:
            f.write(f"vn {n[0]:.4f} {n[1]:.4f} {n[2]:.4f}\n")
        f.write("usemtl AirMattressMtl\ns 1\n")
        for p, t in faces:
            f.write("f " + " ".join(f"{p[k]+1}/{t[k]+1}/{p[k]+1}" for k in range(3)) + "\n")
    with open(mtl_name, "w") as f:
        f.write("newmtl AirMattressMtl\nKa 1 1 1\nKd 1 1 1\nKs 0.05 0.05 0.05\n"
                f"Ns 20\nd 1\nmap_Kd {tex_name}\n")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    os.makedirs(out, exist_ok=True)
    pos, uvs, faces = build_mesh()
    nrm = vertex_normals(pos, faces)
    write_obj(os.path.join(out, "AirMattress.obj"), pos, uvs, nrm, faces,
              os.path.join(out, "AirMattress.mtl"), "AirMattress_blue.png")
    for name, cols in COLORS.items():
        paint(*cols).save(os.path.join(out, f"AirMattress_{name}.png"), optimize=True)
    print(f"{len(faces)} triangles, {len(pos)} vertices")


if __name__ == "__main__":
    main()
