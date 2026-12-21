"""Prop overhaul set for Last Chance: shelf, crate, school_desk, chalkboard, metal_detector, cctv_console,
bench, pool_table, truck.

Run:  blender -b --factory-startup --python build_props2.py -- [--nopreview] [asset ...]

Same conventions as build_props.py (whose helpers this reuses): metres, Blender Z up, the front of every asset
faces Blender -Y (= Godot +Z), origin at floor level. Wall props (shelf, chalkboard) are modelled against the wall
plane y = +0.75 (= Godot z = -0.75, the back edge of the 1.5 m tile) with the origin at the tile floor centre.

Text (crate stencils, truck panel, chalk writing, CCTV overlays) comes from a tiny 5x7 pixel font rendered into
packed textures; every face of a 'decal' material gets its own 0..1 UV square (see map_decals).
"""
import sys
import os
import math

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler
import bl
import props_lib as K
import build_props as P
from build_props import PKit, M, RP, cut, cutter_box, cutter_cyl, bend_path, recentre, taper_tube

SCR = os.environ.get('LC_SCRATCH', os.path.join(os.environ.get('TEMP', '/tmp'), 'lc_blender'))
os.makedirs(SCR, exist_ok=True)
WALL_Y = 0.75
REPORT = {}
NOTES = {}
DECALS = {}      # material name -> None (whole 0..1 square per face) or list of uv rects (assigned top-left first)

# ------------------------------------------------------------------ 5x7 pixel font
_F = {
    'A': ".###.|#...#|#...#|#####|#...#|#...#|#...#", 'B': "####.|#...#|#...#|####.|#...#|#...#|####.",
    'C': ".###.|#...#|#....|#....|#....|#...#|.###.", 'D': "####.|#...#|#...#|#...#|#...#|#...#|####.",
    'E': "#####|#....|#....|####.|#....|#....|#####", 'F': "#####|#....|#....|####.|#....|#....|#....",
    'G': ".###.|#...#|#....|#.###|#...#|#...#|.####", 'H': "#...#|#...#|#...#|#####|#...#|#...#|#...#",
    'I': "#####|..#..|..#..|..#..|..#..|..#..|#####", 'J': "..###|...#.|...#.|...#.|...#.|#..#.|.##..",
    'K': "#...#|#..#.|#.#..|##...|#.#..|#..#.|#...#", 'L': "#....|#....|#....|#....|#....|#....|#####",
    'M': "#...#|##.##|#.#.#|#.#.#|#...#|#...#|#...#", 'N': "#...#|##..#|#.#.#|#..##|#...#|#...#|#...#",
    'O': ".###.|#...#|#...#|#...#|#...#|#...#|.###.", 'P': "####.|#...#|#...#|####.|#....|#....|#....",
    'Q': ".###.|#...#|#...#|#...#|#.#.#|#..#.|.##.#", 'R': "####.|#...#|#...#|####.|#.#..|#..#.|#...#",
    'S': ".####|#....|#....|.###.|....#|....#|####.", 'T': "#####|..#..|..#..|..#..|..#..|..#..|..#..",
    'U': "#...#|#...#|#...#|#...#|#...#|#...#|.###.", 'V': "#...#|#...#|#...#|#...#|#...#|.#.#.|..#..",
    'W': "#...#|#...#|#...#|#.#.#|#.#.#|##.##|#...#", 'X': "#...#|#...#|.#.#.|..#..|.#.#.|#...#|#...#",
    'Y': "#...#|#...#|.#.#.|..#..|..#..|..#..|..#..", 'Z': "#####|....#|...#.|..#..|.#...|#....|#####",
    '0': ".###.|#...#|#..##|#.#.#|##..#|#...#|.###.", '1': "..#..|.##..|..#..|..#..|..#..|..#..|.###.",
    '2': ".###.|#...#|....#|...#.|..#..|.#...|#####", '3': "#####|...#.|..#..|...#.|....#|#...#|.###.",
    '4': "...#.|..##.|.#.#.|#..#.|#####|...#.|...#.", '5': "#####|#....|####.|....#|....#|#...#|.###.",
    '6': "..##.|.#...|#....|####.|#...#|#...#|.###.", '7': "#####|....#|...#.|..#..|.#...|.#...|.#...",
    '8': ".###.|#...#|#...#|.###.|#...#|#...#|.###.", '9': ".###.|#...#|#...#|.####|....#|...#.|.##..",
    ':': ".....|..#..|..#..|.....|..#..|..#..|.....", '/': "....#|....#|...#.|..#..|.#...|#....|#....",
    '-': ".....|.....|.....|#####|.....|.....|.....", '+': ".....|..#..|..#..|#####|..#..|..#..|.....",
    '=': ".....|.....|#####|.....|#####|.....|.....", '.': ".....|.....|.....|.....|.....|..#..|..#..",
    ' ': ".....|.....|.....|.....|.....|.....|.....", '#': ".#.#.|#####|.#.#.|.#.#.|#####|.#.#.|.....",
}
FONT = {c: [r for r in s.split('|')] for c, s in _F.items()}


def draw_text(mask, text, x0, y0, s, value=1.0):
    """Stamp `text` into mask (row 0 = top) at pixel (x0, y0) with integer pixel scale s."""
    Hm, Wm = mask.shape
    x = int(x0)
    for ch in text.upper():
        rows = FONT.get(ch, FONT[' '])
        for r, row in enumerate(rows):
            for c, bit in enumerate(row):
                if bit == '#':
                    ya, yb = int(y0 + r * s), int(y0 + (r + 1) * s)
                    xa, xb = x + c * s, x + (c + 1) * s
                    if yb <= 0 or xb <= 0 or ya >= Hm or xa >= Wm:
                        continue
                    mask[max(ya, 0):min(yb, Hm), max(xa, 0):min(xb, Wm)] = value
        x += 6 * s
    return mask


def text_width(text, s):
    return (6 * len(text) - 1) * s


def text_block(W, H, lines, margin=0.08, gap=0.45):
    """lines: [(text, relative line height)] -> float mask (H, W), row 0 = top, block centred."""
    mask = np.zeros((H, W))
    sizes = []
    for t, rel in lines:
        s = max(1, int(min(rel * H / 7.0, W * (1 - 2 * margin) / max(1, 6 * len(t) - 1))))
        sizes.append(s)
    hs = [7 * s for s in sizes]
    g = int(gap * np.mean(hs))
    total = sum(hs) + g * (len(lines) - 1)
    y = (H - total) // 2
    for (t, _), s, h in zip(lines, sizes, hs):
        draw_text(mask, t, (W - text_width(t, s)) // 2, y, s)
        y += h + g
    return mask


def noise2(W, H, beta, seed, aniso=(1.0, 1.0)):
    n = 1 << int(math.ceil(math.log2(max(W, H))))
    return K.fbm(n, beta, seed, aniso=aniso)[:H, :W]


def blur(a, it=1):
    for _ in range(it):
        a = (a * 2 + np.roll(a, 1, 0) + np.roll(a, -1, 0) + np.roll(a, 1, 1) + np.roll(a, -1, 1)) / 6.0
    return a


def register_img(kind, rgb, alpha=None):
    """rgb (H, W, 3) with row 0 = top -> packed image cached in props_lib's texture table."""
    img = K.image_from('T_' + kind, rgb[::-1].copy(), alpha=None if alpha is None else alpha[::-1].copy())
    K._TEX[kind] = img
    return img


def text_tex(kind, lines, W, H, fg, bg=None, worn=0.0, seed=0, border=0):
    if kind in K._TEX:
        return K._TEX[kind]
    m = text_block(W, H, lines)
    if border:
        b = border
        m[b:2 * b, b:W - b] = 1
        m[H - 2 * b:H - b, b:W - b] = 1
        m[b:H - b, b:2 * b] = 1
        m[b:H - b, W - 2 * b:W - b] = 1
    if worn > 0:
        m = m * (noise2(W, H, 1.6, seed + 7) > worn)
    fg = np.array(fg, dtype=float)
    if bg is None:
        rgb = np.ones((H, W, 3)) * fg
        return register_img(kind, rgb, alpha=m)
    bgc = np.array(bg, dtype=float) * (0.92 + 0.08 * noise2(W, H, 2.0, seed + 3))[..., None]
    rgb = bgc * (1 - m[..., None]) + fg * m[..., None]
    return register_img(kind, rgb)


# ------------------------------------------------------------------ special textures
def perf_tex():
    """Slotted-angle steel: columns of punched slots (dark) on grimy paint."""
    if 'perf' in K._TEX:
        return
    n = K.TEX_N
    x = np.arange(n)
    X, Y = np.meshgrid(x, x)
    v = 0.85 + 0.15 * K.fbm(n, 1.8, 501)
    slot = ((X % 32) >= 14) & ((X % 32) < 18) & ((Y % 24) < 13)
    rgb = np.repeat(v[..., None], 3, axis=2)
    rgb[slot] = 0.04
    K._TEX['perf'] = K.image_from('T_Perf', rgb)


def felt_tex():
    if 'felt' in K._TEX:
        return
    n = K.TEX_N
    a = K.fbm(n, 1.1, 401)
    b = K.fbm(n, 2.6, 402)
    c = K.fbm(n, 2.3, 403)
    v = 0.70 + 0.10 * a
    wear = np.clip((b - 0.55) * 3.0, 0, 1)
    rgb = v[..., None] * (1 + wear[..., None] * np.array([0.24, 0.12, 0.16]))
    stain = np.clip((c - 0.80) * 6, 0, 1)
    rgb *= (1 - 0.40 * stain)[..., None]
    K._TEX['felt'] = K.image_from('T_Felt', np.clip(rgb, 0, 1))


def chalk_tex():
    kind = 'chalkboard'
    if kind in K._TEX:
        return
    W, H = 1024, 683
    base = np.array([0.105, 0.19, 0.145]) * (0.88 + 0.16 * noise2(W, H, 1.8, 311))[..., None]
    smear = np.clip((noise2(W, H, 2.3, 312, aniso=(7.0, 0.6)) - 0.45) * 1.8, 0, 1) * 0.22
    ghost = np.zeros((H, W))
    draw_text(ghost, 'NOUNS AND VERBS', 90, 120, 7)
    draw_text(ghost, '7 X 8 = 56', 540, 420, 8)
    ghost = blur(ghost, 6) * 0.20
    m = np.zeros((H, W))

    def hand(text, x, y, s, slant=0.22):
        """Chalk handwriting: italic slant + a little row wobble."""
        tmp = np.zeros((H, W))
        draw_text(tmp, text, x, y, s)
        for row in range(max(0, y), min(H, y + 7 * s)):
            sh = int(slant * (y + 7 * s - row) + 1.5 * math.sin(row / 4.0))
            tmp[row] = np.roll(tmp[row], sh)
        np.maximum(m, tmp, out=m)
    hand('LESSON 12', 60, 60, 9)
    hand('READING + WRITING', 60, 175, 6)
    m[246:250, 60:690] = 1          # underline
    m[250:252, 80:640] = 1
    hand('1. READ PAGE 40', 90, 300, 5)
    hand('2. WRITE 1 PAGE', 90, 370, 5)
    hand('2 X 6 = 12', 560, 520, 7)
    hand('GED TEST - FRI', 80, 570, 5)
    m = blur(m, 1) * (noise2(W, H, 1.2, 313) > 0.22) * 0.85
    chalk = np.clip(smear + ghost + m, 0, 1)
    dust = np.clip((np.arange(H)[:, None] - (H - 40)) / 40.0, 0, 1) * 0.25 * noise2(W, H, 1.5, 314)
    chalk = np.clip(chalk + dust, 0, 1)
    white = np.array([0.82, 0.84, 0.80])
    rgb = base * (1 - chalk[..., None]) + white * chalk[..., None]
    register_img(kind, rgb)


def cctv_tex():
    """3 x 2 atlas of fake security-camera feeds (blue-grey, grain, scanlines, overlays)."""
    kind = 'cctv'
    if kind in K._TEX:
        return
    cw, ch, cols, rows = 256, 192, 3, 2
    v, u = np.mgrid[0:ch, 0:cw].astype(float)
    u /= cw
    v /= ch
    rng = np.random.default_rng(17)

    def blob(img, cx, cy, s, val=0.10):
        head = ((u - cx) ** 2 + (v - cy) ** 2) < (0.018 * s) ** 2
        body = (np.abs(u - cx) < 0.024 * s) & (v > cy + 0.012 * s) & (v < cy + 0.13 * s)
        img[head | body] = val

    def corridor():
        img = np.full((ch, cw), 0.42)
        back = (np.abs(u - 0.5) < 0.09) & (v > 0.30) & (v < 0.52)
        floor = (v >= 0.52) & (np.abs(u - 0.5) < 0.09 + (v - 0.52) * 1.0)
        ceil = (v <= 0.30) & (np.abs(u - 0.5) < 0.09 + (0.30 - v) * 1.4)
        img[floor] = 0.30
        img[ceil] = 0.17
        img[back] = 0.36
        for d in (0.55, 0.60, 0.68, 0.80, 0.97):
            img[floor & (np.abs(v - d) < 0.005)] = 0.22
        for d, w in ((0.27, 0.025), (0.21, 0.045), (0.08, 0.09)):
            img[(np.abs(v - d) < max(0.008, w * 0.22)) & (np.abs(u - 0.5) < w)] = 0.95
        for x0, x1, t, b in ((0.08, 0.20, 0.16, 0.86), (0.80, 0.92, 0.16, 0.86), (0.31, 0.36, 0.30, 0.62),
                             (0.64, 0.69, 0.30, 0.62)):
            img[(u > x0) & (u < x1) & (v > t) & (v < b)] = 0.24
        blob(img, 0.56, 0.40, 1.0)
        return img

    def yard():
        img = 0.38 + 0.12 * noise2(cw, ch, 1.6, 41)
        court = (np.abs(u - 0.55) < 0.30) & (np.abs(v - 0.62) < 0.22)
        inner = (np.abs(u - 0.55) < 0.29) & (np.abs(v - 0.62) < 0.21)
        img[court & ~inner] = 0.80
        fence = v < 0.16
        img[fence] = 0.20
        img[fence & ((((u * 60 + v * 60) % 1) < 0.18) | (((u * 60 - v * 60) % 1) < 0.18))] = 0.45
        img[(v > 0.155) & (v < 0.17)] = 0.55
        for cx, cy in ((0.30, 0.45), (0.36, 0.52), (0.70, 0.60), (0.62, 0.35)):
            blob(img, cx, cy, 0.7, 0.08)
        return img

    def cellblock():
        img = np.full((ch, cw), 0.40)
        img[v > 0.82] = 0.28
        img[(v > 0.44) & (v < 0.50)] = 0.30                 # upper walkway
        img[(np.abs(v - 0.40) < 0.006)] = 0.62             # railing
        for tier, (t, b) in enumerate(((0.10, 0.42), (0.52, 0.82))):
            x = 0.04
            w = 0.12
            while x < 0.98:
                door = (u > x) & (u < x + w) & (v > t) & (v < b)
                img[door] = 0.16
                bars = door & (((u - x) / w * 6) % 1 < 0.35)
                img[bars] = 0.50
                x += w + 0.05
        blob(img, 0.45, 0.66, 0.9)
        return img

    def canteen():
        img = np.full((ch, cw), 0.34)
        img[v < 0.30] = 0.46
        for r_, (vy, sc) in enumerate(((0.40, 0.6), (0.55, 0.8), (0.74, 1.0))):
            for cx in np.arange(0.12, 1.0, 0.25 * sc):
                img[(np.abs(u - cx) < 0.08 * sc) & (np.abs(v - vy) < 0.03 * sc)] = 0.62
        for cx, cy in ((0.22, 0.30), (0.50, 0.46), (0.80, 0.62), (0.33, 0.62)):
            blob(img, cx, cy, 0.9)
        return img

    def gate():
        img = np.full((ch, cw), 0.30)
        img[v < 0.38] = 0.52 + 0.06 * (0.38 - v[v < 0.38])
        post = (((u * 10) % 1) < 0.06) & (v > 0.18) & (v < 0.62)
        img[post] = 0.18
        img[(np.abs(v - 0.22) < 0.01) | (np.abs(v - 0.58) < 0.01)] = 0.20
        img[(u > 0.20) & (u < 0.55) & (v > 0.42) & (v < 0.70)] = 0.72      # delivery truck
        img[(u > 0.55) & (u < 0.68) & (v > 0.50) & (v < 0.70)] = 0.60
        for cx in (0.28, 0.48, 0.62):
            img[((u - cx) ** 2 * 3 + (v - 0.71) ** 2 * 3) < 0.0016] = 0.05
        return img

    scenes = [('CAM 01', corridor), ('CAM 02', yard), ('CAM 03', cellblock), ('CAM 04', canteen),
              ('CAM 05', gate), ('CAM 06', None)]
    atlas = np.zeros((rows * ch, cols * cw, 3))
    for i, (label, fn) in enumerate(scenes):
        r, c = divmod(i, cols)
        if fn is None:
            rgb = np.ones((ch, cw, 3)) * np.array([0.06, 0.12, 0.42])
            m = np.zeros((ch, cw))
            draw_text(m, 'NO SIGNAL', (cw - text_width('NO SIGNAL', 3)) // 2, 82, 3)
            rgb = rgb * (1 - m[..., None]) + 0.9 * m[..., None]
        else:
            img = fn()
            img = img + rng.normal(0, 0.035, img.shape)
            img = blur(img, 1)
            img *= np.where((np.arange(ch) % 3) == 0, 0.86, 1.0)[:, None]
            img *= 1 - 0.45 * ((u - 0.5) ** 2 + (v - 0.5) ** 2)
            rgb = np.clip(img, 0, 1)[..., None] * np.array([0.72, 0.84, 1.0]) + np.array([0.0, 0.01, 0.035])
        m = np.zeros((ch, cw))
        draw_text(m, label, 8, 8, 2)
        draw_text(m, '02:4%d:17' % (i + 1), cw - 8 - text_width('02:41:17', 2), ch - 22, 2)
        rgb = rgb * (1 - m[..., None]) + 0.92 * m[..., None]
        if fn is not None and i % 2 == 0:
            rec = ((u - 0.80) ** 2 + (v - 0.08) ** 2) < 0.0004
            rgb[rec] = (0.9, 0.08, 0.05)
        atlas[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw] = np.clip(rgb, 0, 1)
    register_img(kind, atlas)
    DECALS['CCTVFeed'] = [(c / cols, 1 - (r + 1) / rows, (c + 1) / cols, 1 - r / rows)
                          for r in range(rows) for c in range(cols)]


# ------------------------------------------------------------------ materials / decals
def decal_mat(name, kind, color=(1, 1, 1), rough=0.6, alpha=False, emission=None, metal=0.0):
    """Material sampling a text/atlas texture on faces whose UVs map_decals() resets to 0..1."""
    if name in bpy.data.materials and bpy.data.materials[name].get('_kit'):
        return bpy.data.materials[name]
    m = K.mat(name, color, rough=rough, metal=metal, texture=kind)
    nt = m.node_tree
    ti = [n for n in nt.nodes if n.type == 'TEX_IMAGE'][0]
    ti.extension = 'EXTEND'
    bsdf = nt.nodes['Principled BSDF']
    if alpha:
        gt = nt.nodes.new('ShaderNodeMath')
        gt.operation = 'GREATER_THAN'
        gt.inputs[1].default_value = 0.5
        nt.links.new(ti.outputs['Alpha'], gt.inputs[0])
        nt.links.new(gt.outputs[0], bsdf.inputs['Alpha'])
        try:
            m.surface_render_method = 'DITHERED'
        except Exception:
            pass
    if emission is not None:
        nt.links.new(ti.outputs['Color'], bsdf.inputs['Emission Color'])
        bsdf.inputs['Emission Strength'].default_value = emission
    DECALS.setdefault(name, None)
    return m


def map_decals(ob):
    """Give each face of a decal material a 0..1 UV square (or the next atlas rect), upright and readable from the
    side its normal points to (up = +Z for vertical faces, +Y for horizontal ones)."""
    me = ob.data
    names = {i: m.name for i, m in enumerate(me.materials) if m and m.name in DECALS}
    if not names:
        return
    uv = me.uv_layers.active.data
    per = {}
    for p in me.polygons:
        if p.material_index in names:
            per.setdefault(names[p.material_index], []).append(p)
    for name, polys in per.items():
        rects = DECALS[name]
        if rects:
            polys = sorted(polys, key=lambda p: (-round(p.center.z, 2), p.center.x))
        for i, p in enumerate(polys):
            n = Vector(p.normal)
            up_ref = Vector((0, 1, 0)) if abs(n.z) > 0.7 else Vector((0, 0, 1))
            right_ref = up_ref.cross(n).normalized()
            vs = [Vector(me.vertices[me.loops[li].vertex_index].co) for li in p.loop_indices]
            best = None
            for j in range(len(vs)):
                e = vs[(j + 1) % len(vs)] - vs[j]
                if e.length < 1e-9:
                    continue
                e.normalize()
                d = e.dot(right_ref)
                if best is None or abs(d) > abs(best[1]):
                    best = (e, d)
            right = best[0] * (1 if best[1] > 0 else -1)
            up = n.cross(right)
            us = [v.dot(right) for v in vs]
            ws = [v.dot(up) for v in vs]
            u0, u1, w0, w1 = min(us), max(us), min(ws), max(ws)
            r = rects[i % len(rects)] if rects else (0, 0, 1, 1)
            for li, a, b in zip(p.loop_indices, us, ws):
                fa, fb = (a - u0) / max(u1 - u0, 1e-9), (b - w0) / max(w1 - w0, 1e-9)
                uv[li].uv = (r[0] + fa * (r[2] - r[0]), r[1] + fb * (r[3] - r[1]))


def centre_y(ob):
    V = bl.get_verts(ob)
    return float((V[:, 1].min() + V[:, 1].max()) / 2)


def finish(k, uv_scale=2.0, **kw):
    if os.environ.get('LC_TRIDEBUG2'):
        agg = {}
        for p in k.parts:
            nm = p.data.materials[0].name if p.data.materials else '-'
            agg[nm] = agg.get(nm, 0) + bl.tri_count(p)
        print('   tris/material:', sorted(agg.items(), key=lambda a: -a[1]), flush=True)
    ob = k.finish(uv_scale=uv_scale, **kw)
    map_decals(ob)
    return ob


# ------------------------------------------------------------------ geometry helpers
FRONT, BACK, RIGHT, LEFT, UP = (90, 0, 0), (90, 0, 180), (90, 0, 90), (90, 0, -90), (0, 0, 0)


def decal(k, size, loc, facing, material):
    """Flat quad (w, h) facing FRONT (-Y), BACK, RIGHT (+X), LEFT (-X) or UP; or a custom euler."""
    return k.plane(size, loc, material, rot=facing)


def group(k, n0, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Rotate (degrees, XYZ about the local origin) then move every part added since index n0."""
    R = Euler([math.radians(a) for a in rot], 'XYZ').to_matrix().to_4x4()
    Mx = Matrix.Translation(Vector(loc)) @ R
    for p in k.parts[n0:]:
        p.data.transform(Mx)
        p.data.update()


def prism(k, prof, x0, x1, material, bevel=0.0, seg=2):
    """Extrude a closed (y, z) polygon along X from x0 to x1."""
    bm = bmesh.new()
    a = [bm.verts.new((x0, y, z)) for y, z in prof]
    b = [bm.verts.new((x1, y, z)) for y, z in prof]
    n = len(prof)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(a[::-1])
    bm.faces.new(b)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = K._obj_from_bm(bm, 'prism')
    K._place(ob, (0, 0, 0), (0, 0, 0))
    if bevel:
        K._bevel(ob, bevel, seg)
    return k._add(ob, material)


def thick_path(pts, t):
    """Closed polygon from a (y, z) polyline (top surface) and its copy offset by t to the right."""
    P_ = [np.array(p, float) for p in pts]
    off = []
    for i in range(len(P_)):
        if i == 0:
            d = P_[1] - P_[0]
        elif i == len(P_) - 1:
            d = P_[-1] - P_[-2]
        else:
            d = (P_[i + 1] - P_[i - 1])
        d = d / np.linalg.norm(d)
        nrm = np.array([-d[1], d[0]])
        off.append(P_[i] - nrm * t)
    return [tuple(p) for p in P_] + [tuple(p) for p in off[::-1]]


def shell_strip(k, pts, t, x0, x1, material, bevel=0.0):
    """Thick curved panel: (y, z) polyline (top surface) offset by t, extruded along X, built only from quads."""
    poly = thick_path(pts, t)
    n = len(pts)
    top, bot = poly[:n], poly[n:][::-1]
    bm = bmesh.new()
    V = {}
    for i in range(n):
        for j, x in enumerate((x0, x1)):
            V[('t', i, j)] = bm.verts.new((x, top[i][0], top[i][1]))
            V[('b', i, j)] = bm.verts.new((x, bot[i][0], bot[i][1]))
    for i in range(n - 1):
        bm.faces.new((V['t', i, 0], V['t', i + 1, 0], V['t', i + 1, 1], V['t', i, 1]))
        bm.faces.new((V['b', i, 1], V['b', i + 1, 1], V['b', i + 1, 0], V['b', i, 0]))
        for j in (0, 1):
            bm.faces.new((V['t', i, j], V['b', i, j], V['b', i + 1, j], V['t', i + 1, j]))
    for i in (0, n - 1):
        bm.faces.new((V['t', i, 0], V['t', i, 1], V['b', i, 1], V['b', i, 0]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = K._obj_from_bm(bm, 'shell')
    K._place(ob, (0, 0, 0), (0, 0, 0))
    if bevel:
        K._bevel(ob, bevel, 2)
    return k._add(ob, material)


def stud(k, loc, axis='z', r=0.008, h=0.006, mat=None, n=6):
    """Bolt head / rivet without bevel (bolt() from build_props costs ~66 tris each)."""
    rot = {'z': (0, 0, 0), 'y': (90, 0, 0), 'x': (0, 90, 0)}[axis]
    return k.cyl(r, h, loc, mat, rot=rot, n=n, bevel=0.0)


def cbox(k, size, loc, rotz=0.0, label=True, tape=True, card=None):
    """Taped cardboard carton, size (x, y, z), loc = bottom centre."""
    n0 = len(k.parts)
    sx, sy, sz = size
    card = card or M('Cardboard')
    k.box((sx, sy, sz), (0, 0, sz / 2), card, bevel=0.006)
    if tape:
        tp = M('Tape', color=(0.62, 0.50, 0.33), rough=0.3, texture='grime')
        k.box((sx + 0.003, 0.05, 0.0015), (0, 0, sz + 0.0003), tp, bevel=0.0)
        for s in (-1, 1):
            k.box((0.0015, 0.05, 0.07), (s * (sx / 2 + 0.0003), 0, sz - 0.035), tp, bevel=0.0)
    if label:
        k.box((min(0.12, sx * 0.4), 0.0015, min(0.08, sz * 0.35)), (-sx * 0.18, -sy / 2 - 0.0003, sz * 0.55),
              M('Paper'), bevel=0.0)
    group(k, n0, loc, (0, 0, rotz))


def can(k, r, h, loc, label_mat):
    tin = M('Tin', color=(0.66, 0.66, 0.64), rough=0.35, metal=0.9, texture='grime')
    x, y, z = loc
    n = 12 if r > 0.06 else 10
    k.cyl(r, h, (x, y, z + h / 2), tin, n=n, bevel=0.0)
    k.cyl(r + 0.0012, h * 0.78, (x, y, z + h / 2), label_mat, n=n, bevel=0.0, caps=False)


# ================================================================== SHELF (wall at y = +0.75)
def shelf():
    k = PKit('Shelf')
    perf_tex()
    post = K.mat('ShelfPost', (0.20, 0.27, 0.33), rough=0.5, metal=0.3, texture='perf')
    deck = M('PaintedGrey', color=(0.50, 0.51, 0.50))
    rub = M('Rubber')
    dk = M('DarkSteel')
    W, D, H = 1.40, 0.48, 1.90
    y0, y1 = WALL_Y - 0.01 - D, WALL_Y - 0.01        # front / back faces
    yc = (y0 + y1) / 2
    a, t = 0.040, 0.0028
    for sx in (-1, 1):
        for py, sy in ((y0, 1), (y1, -1)):
            k.box((a, t, H - 0.012), (sx * (W / 2 - a / 2), py + sy * t / 2, 0.012 + (H - 0.012) / 2), post,
                  bevel=0.001)
            k.box((t, a, H - 0.012), (sx * (W / 2 - t / 2), py + sy * a / 2, 0.012 + (H - 0.012) / 2), post,
                  bevel=0.001)
            k.box((0.046, 0.046, 0.012), (sx * (W / 2 - 0.023), py + sy * 0.023, 0.006), rub, bevel=0.002)
    levels = [0.16, 0.73, 1.30, H - 0.004]
    for z in levels:
        k.box((W - 2 * t - 0.002, D - 2 * t, 0.006), (0, yc, z - 0.003), deck, bevel=0.0015)
        for py, sy in ((y0, 1), (y1, -1)):       # step beams front/back
            k.box((W - 2 * t, 0.016, 0.036), (0, py + sy * (t + 0.008), z - 0.006 - 0.018), deck, bevel=0.0)
        for sx in (-1, 1):                         # side beams
            k.box((0.014, D - 2 * t - 0.034, 0.03), (sx * (W / 2 - t - 0.007), yc, z - 0.006 - 0.015), deck,
                  bevel=0.0)
        for sx in (-1, 1):                         # rivets on the front posts
            stud(k, (sx * (W / 2 - a / 2), y0 - 0.0012, z - 0.022), 'y', r=0.005, h=0.003, mat=dk)
    # X-braces on the back between the lower two and the upper two shelves
    for za, zb in ((levels[0] - 0.04, levels[1] - 0.05), (levels[2] - 0.04, levels[3] - 0.05)):
        L = math.hypot(W - 2 * a, zb - za)
        ang = math.degrees(math.atan2(zb - za, W - 2 * a))
        for i, s in enumerate((1, -1)):
            k.box((L, 0.0025, 0.022), (0, y1 - t - 0.002 - i * 0.003, (za + zb) / 2), post, rot=(0, -s * ang, 0),
                  bevel=0.0)
    # --- contents
    lab = [M('LabelRed', color=(0.55, 0.10, 0.06), rough=0.6, texture='grime'),
           M('LabelGreen', color=(0.20, 0.38, 0.14), rough=0.6, texture='grime'),
           M('LabelOrange', color=(0.80, 0.45, 0.10), rough=0.6, texture='grime')]
    # bottom: two big cartons
    cbox(k, (0.50, 0.40, 0.34), (-0.36, yc + 0.01, levels[0]), rotz=2)
    cbox(k, (0.44, 0.38, 0.28), (0.20, yc + 0.02, levels[0]), rotz=-4)
    cbox(k, (0.30, 0.30, 0.22), (0.52, yc + 0.04, levels[0]), rotz=6, tape=False)
    # second: institutional #10 cans (2 x 3) and a carton
    for i in range(3):
        for j in range(2):
            can(k, 0.078, 0.178, (-0.50 + i * 0.165, yc - 0.08 + j * 0.165, levels[1]), lab[(i + j) % 2])
    can(k, 0.078, 0.178, (-0.42, yc - 0.0, levels[1] + 0.178), lab[0])
    cbox(k, (0.42, 0.36, 0.30), (0.30, yc + 0.02, levels[1]), rotz=-3)
    # third: small cartons stacked + smaller cans
    cbox(k, (0.36, 0.30, 0.20), (-0.40, yc + 0.03, levels[2]), rotz=-2)
    cbox(k, (0.32, 0.27, 0.18), (-0.38, yc + 0.03, levels[2] + 0.20), rotz=5, label=False)
    for i in range(4):
        can(k, 0.042, 0.115, (0.08 + i * 0.09, yc - 0.10, levels[2]), lab[2 if i % 2 else 1])
    for i in range(3):
        can(k, 0.042, 0.115, (0.125 + i * 0.09, yc - 0.10, levels[2] + 0.115), lab[2])
    cbox(k, (0.26, 0.30, 0.16), (0.50, yc + 0.06, levels[2]), rotz=9, tape=False)
    # top: flat carton + a folded tarp
    cbox(k, (0.56, 0.42, 0.12), (-0.20, yc, levels[3]), rotz=-3)
    k.box((0.36, 0.30, 0.07), (0.38, yc + 0.02, levels[3] + 0.035), M('Tarp', color=(0.16, 0.25, 0.34), rough=0.8,
                                                                       texture='fabric'), bevel=0.02, seg=2)
    return finish(k)


# ================================================================== CRATE (2 wooden crates + plastic tote)
def wood_crate(k, L, W, H, wood, cleat, stencils, hidden=None):
    """Planked crate at the origin (floor centre); L along X, W along Y. stencils: {facing: material}."""
    rope = M('Rope', color=(0.55, 0.48, 0.34), rough=0.9, texture='fabric')
    sk = 0.05
    hb = H - sk - 0.04
    zt = sk + hb
    t = 0.018
    for sy in (-1, 1):
        k.box((L - 0.02, 0.07, sk), (0, sy * (W / 2 - 0.07), sk / 2), cleat, bevel=0.004)
    k.box((L - 0.01, W - 0.01, t), (0, 0, sk + t / 2), wood, bevel=0.002)
    npl = 3
    ph = hb / npl
    for i in range(npl):
        zc = sk + ph * (i + 0.5)
        for sy in (-1, 1):
            k.box((L, t, ph - 0.006), (0, sy * (W / 2 - t / 2), zc), wood, bevel=0.003)
        for sx in (-1, 1):
            k.box((t, W - 2 * t, ph - 0.006), (sx * (L / 2 - t / 2), 0, zc), wood, bevel=0.003)
    # cleats on the long faces (frame) and the ends (verticals) + rope handles
    c = 0.02
    for sy in (-1, 1):
        if (sy < 0 and hidden == 'front') or (sy > 0 and hidden == 'back'):
            continue
        y = sy * (W / 2 + c / 2)
        for z in (sk + 0.035, zt - 0.035):
            k.box((L, c, 0.07), (0, y, z), cleat, bevel=0.004)
        for sx in (-1, 1):
            k.box((0.07, c, hb - 0.14), (sx * (L / 2 - 0.035), y, sk + hb / 2), cleat, bevel=0.004)
    for sx in (-1, 1):
        x = sx * (L / 2 + c / 2)
        for sy in (-1, 1):
            k.box((c, 0.07, hb), (x, sy * (W / 2 - 0.035), sk + hb / 2), cleat, bevel=0.004)
        zh = sk + hb * 0.70
        for sy in (-1, 1):
            k.box((0.03, 0.04, 0.05), (sx * (L / 2 + 0.015), sy * 0.08, zh), cleat, bevel=0.004)
        k.tube(bend_path([(sx * (L / 2 + 0.02), -0.08, zh), (sx * (L / 2 + 0.05), -0.07, zh - 0.05),
                          (sx * (L / 2 + 0.05), 0.07, zh - 0.05), (sx * (L / 2 + 0.02), 0.08, zh)], 0.03, 2),
               0.008, rope, n=5)
    # lid: 3 planks along X + 2 end battens
    pw = W / 3
    for i in range(3):
        k.box((L, pw - 0.006, 0.02), (0, -W / 2 + pw * (i + 0.5), zt + 0.01), wood, bevel=0.003)
    for sx in (-1, 1):
        k.box((0.07, W - 0.02, 0.02), (sx * (L / 2 - 0.05), 0, zt + 0.03), cleat, bevel=0.004)
    for i in range(3):
        for sx in (-1, 1):
            k.cyl(0.006, 0.002, (sx * (L / 2 - 0.05), -W / 2 + pw * (i + 0.5), zt + 0.041), M('DarkSteel'), n=6,
                  bevel=0.0)
    for facing, mat_ in stencils.items():
        if facing in ('front', 'back'):
            s = -1 if facing == 'front' else 1
            decal(k, (L - 0.20, hb - 0.16), (0, s * (W / 2 + 0.0012), sk + hb / 2), FRONT if s < 0 else BACK, mat_)
        else:
            s = 1 if facing == 'right' else -1
            decal(k, (W - 0.16, hb * 0.34), (s * (L / 2 + 0.0012), 0, sk + hb * 0.30), RIGHT if s > 0 else LEFT, mat_)


def tote(k, L, W, H, body, label_mat):
    """Lidded plastic food tote at the origin (bottom centre), tapered sides."""
    hb = H - 0.03
    k.box((L - 0.04, W - 0.04, hb), (0, 0, hb / 2), body, bevel=0.012, taper=(L / (L - 0.04), W / (W - 0.04)))
    k.box((L + 0.012, W + 0.012, 0.028), (0, 0, hb - 0.014), body, bevel=0.008)            # stacking rim
    for sx in (-1, 1):                                                                      # handle recesses
        k.box((0.004, 0.14, 0.035), (sx * (L / 2 - 0.004), 0, hb - 0.06), M('Plastic'), bevel=0.0)
    k.box((L + 0.02, W + 0.02, 0.022), (0, 0, hb + 0.011), body, bevel=0.008)              # lid
    k.box((L - 0.10, W - 0.10, 0.008), (0, 0, hb + 0.026), body, bevel=0.003)
    for sy in (-1, 1):                                                                      # bottom ribs
        k.box((L - 0.06, 0.012, 0.02), (0, sy * (W / 2 - 0.05), 0.01), body, bevel=0.0)
    ang = math.degrees(math.atan2(0.02, hb))
    decal(k, (0.20, 0.10), (0, -(W / 2 - 0.01) - 0.0035, hb * 0.52), (90 + ang, 0, 0), label_mat)


def crate():
    k = PKit('Crate')
    wood = M('CrateWood', color=(0.50, 0.72, 1.05), rough=0.9, texture='wood')
    cleat = M('CrateCleat', color=(0.40, 0.55, 0.78), rough=0.9, texture='wood')
    text_tex('st_food', [('FOOD', 0.42), ('RATIONS', 0.20), ('LOT 0425 - 24 X 1KG', 0.08)], 512, 256,
             (0.06, 0.06, 0.05), worn=0.22, seed=1)
    text_tex('st_rice', [('RICE', 0.42), ('2 X 25 KG', 0.20), ('KEEP DRY', 0.08)], 512, 256, (0.30, 0.04, 0.03),
             worn=0.22, seed=2)
    text_tex('st_end', [('THIS SIDE UP', 0.5)], 512, 128, (0.06, 0.06, 0.05), worn=0.25, seed=3)
    text_tex('lbl_beans', [('BEANS', 0.40), ('USE BY 03/27', 0.16)], 256, 128, (0.05, 0.05, 0.05),
             bg=(0.90, 0.89, 0.84), border=4)
    s_food = decal_mat('StencilFood', 'st_food', alpha=True, rough=0.8)
    s_rice = decal_mat('StencilRice', 'st_rice', alpha=True, rough=0.8)
    s_end = decal_mat('StencilEnd', 'st_end', alpha=True, rough=0.8)
    lbl = decal_mat('ToteLabel', 'lbl_beans', rough=0.5)
    L, W, H = 0.88, 0.43, 0.42
    n0 = len(k.parts)
    wood_crate(k, L, W, H, wood, cleat, {'front': s_food, 'right': s_end, 'left': s_end}, hidden='back')
    group(k, n0, (0.0, -0.225, 0), (0, 0, -1.0))
    n0 = len(k.parts)
    wood_crate(k, L, W, H, wood, cleat, {'back': s_rice, 'right': s_end, 'left': s_end}, hidden='front')
    group(k, n0, (0.01, 0.228, 0), (0, 0, 1.5))
    n0 = len(k.parts)
    tote(k, 0.62, 0.42, 0.36, M('PlasticBlue', color=(0.16, 0.25, 0.36), rough=0.45, texture='grime'), lbl)
    group(k, n0, (0.03, 0.0, H - 0.02), (0, 0, 8))
    return finish(k)


# ================================================================== SCHOOL DESK (one-piece desk + chair)
def school_desk():
    """Student faces -Y (Godot +Z), the writing surface is in front of the seat."""
    k = PKit('SchoolDesk')
    tube = M('ChromeTube', color=(0.62, 0.63, 0.64), rough=0.25, metal=1.0, texture='grime')
    shell = M('PlasticSeat', color=(0.14, 0.22, 0.36), rough=0.45, texture='grime')
    top = M('Laminate', color=(0.62, 0.86, 1.25))
    edge = M('Plastic')
    rub = M('Rubber')
    SY = 0.17                 # seat centre (Blender y); student faces -Y
    r = 0.011
    # side frames: closed loop each side (floor runner, rear upright, seat rail, front leg up to the desk)
    for sx in (-1, 1):
        x = sx * 0.265
        loop = [(x, -0.39, 0.700), (x, -0.39, 0.020), (x, 0.36, 0.020), (x, 0.36, 0.405), (x, -0.39, 0.405)]
        k.tube(bend_path(loop[:4], 0.05, 4), r, tube, n=8)
        k.tube([(x, 0.36, 0.405), (x, -0.39 + r, 0.405)], r * 0.9, tube, n=8)
        for y in (-0.39, 0.36):
            k.box((0.03, 0.05, 0.012), (x, y, 0.006), rub, bevel=0.003)          # glides
    # seat support cross tubes + seat pan brackets
    for y in (0.0, 0.34):
        k.tube([(-0.265, y, 0.405), (0.265, y, 0.405)], r * 0.9, tube, n=8)
    for sx in (-1, 1):
        k.box((0.025, 0.34, 0.02), (sx * 0.15, SY, 0.425), tube, bevel=0.002)
    # backrest uprights
    for sx in (-1, 1):
        x = sx * 0.15
        k.tube(bend_path([(x, 0.34, 0.405), (x, 0.40, 0.48), (x, 0.43, 0.80)], 0.05, 4), r * 0.9, tube, n=8)
    # one-piece moulded seat shell (seat + back), extruded profile across X
    path = [(-0.035, 0.425), (-0.02, 0.446), (0.03, 0.448), (0.17, 0.447), (0.31, 0.448), (0.36, 0.475),
            (0.385, 0.56), (0.405, 0.70), (0.415, 0.79), (0.41, 0.84)]
    shell_strip(k, path, 0.012, -0.20, 0.20, shell, bevel=0.005)
    # book rack under the seat (wire grid)
    for y in (0.04, 0.12, 0.20, 0.28):
        k.tube([(-0.255, y, 0.16), (0.255, y, 0.16)], 0.004, tube, n=6)
    for sx in (-1, 1):
        k.tube([(sx * 0.255, 0.0, 0.16), (sx * 0.255, 0.34, 0.16)], 0.005, tube, n=6)
        k.tube([(sx * 0.255, 0.0, 0.16), (sx * 0.265, 0.0, 0.405)], 0.005, tube, n=6)
        k.tube([(sx * 0.255, 0.34, 0.16), (sx * 0.265, 0.34, 0.405)], 0.005, tube, n=6)
    # desk top (writing surface) on two flat brackets over the front legs
    DT, DY0, DY1 = 0.72, -0.455, -0.02
    dyc = (DY0 + DY1) / 2
    k.box((0.60, DY1 - DY0, 0.022), (0, dyc, DT - 0.011), top, bevel=0.003)
    k.box((0.606, DY1 - DY0 + 0.006, 0.016), (0, dyc, DT - 0.012), edge, bevel=0.004)
    k.box((0.30, 0.012, 0.0012), (0.05, DY0 + 0.035, DT + 0.0004), edge, bevel=0.0)          # pencil groove
    for sx in (-1, 1):
        k.box((0.03, DY1 - DY0 - 0.04, 0.012), (sx * 0.265, dyc, DT - 0.028), tube, bevel=0.002)
        k.box((0.03, 0.03, 0.02), (sx * 0.265, -0.39, DT - 0.03 - 0.008), tube, bevel=0.003)
    # a closed exercise book + pencil on the desk
    k.box((0.17, 0.23, 0.006), (-0.12, dyc + 0.02, DT + 0.003), M('BookBlue', color=(0.10, 0.20, 0.45), rough=0.7),
          rot=(0, 0, 8), bevel=0.0015)
    k.cyl(0.0035, 0.17, (0.12, dyc - 0.02, DT + 0.0035), M('YellowPaint'), rot=(0, 90, -20), n=6, bevel=0.0)
    ob = finish(k)
    NOTES['school_desk'] = 'seat centre (Godot) x=0, z=%.3f, seat top y=0.45; desk top y=0.72 spans z %.3f..%.3f' % (
        -SY, -DY1, -DY0)
    return ob


# ================================================================== CHALKBOARD (wall at y = +0.75)
def chalkboard():
    k = PKit('Chalkboard')
    chalk_tex()
    alu = M('Aluminium', color=(0.70, 0.71, 0.72), rough=0.35, metal=0.9, texture='grime')
    surf = decal_mat('ChalkSurface', 'chalkboard', rough=0.85)
    back = M('BoardBack', color=(0.10, 0.12, 0.11), rough=0.8)
    Wy = WALL_Y
    W, Hh, z0 = 1.40, 0.95, 0.90
    zc = z0 + Hh / 2
    k.box((W - 0.03, 0.016, Hh - 0.03), (0, Wy - 0.008 - 0.001, zc), back, bevel=0.002)
    for z in (z0 + 0.0125, z0 + Hh - 0.0125):
        k.box((W, 0.03, 0.025), (0, Wy - 0.015, z), alu, bevel=0.004)
    for sx in (-1, 1):
        k.box((0.025, 0.03, Hh - 0.05), (sx * (W / 2 - 0.0125), Wy - 0.015, zc), alu, bevel=0.004)
    for sx in (-1, 1):
        for z in (z0 + 0.0125, z0 + Hh - 0.0125):
            stud(k, (sx * (W / 2 - 0.0125), Wy - 0.0305, z), 'y', r=0.005, h=0.002, mat=M('DarkSteel'))
    decal(k, (W - 0.05, Hh - 0.05), (0, Wy - 0.017 - 0.0015, zc), FRONT, surf)
    # chalk tray
    tz = z0 - 0.004
    k.box((W - 0.10, 0.075, 0.006), (0, Wy - 0.0375, tz), alu, bevel=0.002)
    k.box((W - 0.10, 0.006, 0.025), (0, Wy - 0.072, tz + 0.0095), alu, bevel=0.002)
    for sx in (-1, 1):
        k.box((0.006, 0.075, 0.025), (sx * (W / 2 - 0.053), Wy - 0.0375, tz + 0.0095), alu, bevel=0.002)
        k.box((0.02, 0.06, 0.05), (sx * 0.45, Wy - 0.03, tz - 0.028), alu, rot=(0, 0, 0), bevel=0.003)
    k.box((0.40, 0.05, 0.001), (-0.15, Wy - 0.04, tz + 0.0035), M('ChalkDust', color=(0.75, 0.76, 0.72), rough=0.95),
          bevel=0.0)
    cz = tz + 0.003 + 0.0055
    chalk_w = M('Chalk', color=(0.90, 0.90, 0.86), rough=0.95, texture='grime')
    for i, (x, l, mm) in enumerate(((-0.42, 0.08, chalk_w), (-0.30, 0.08, chalk_w), (-0.26, 0.05, chalk_w),
                                    (0.05, 0.08, M('ChalkYellow', color=(0.90, 0.80, 0.35), rough=0.95)))):
        k.cyl(0.0055, l, (x, Wy - 0.045 + (i % 2) * 0.01, cz), mm, rot=(0, 90, 6 * i), n=8, bevel=0.001)
    # felt eraser
    ex = 0.38
    k.box((0.13, 0.05, 0.012), (ex, Wy - 0.04, tz + 0.009), M('Felt', color=(0.30, 0.30, 0.31), rough=1.0,
                                                               texture='fabric'), bevel=0.002)
    k.box((0.13, 0.05, 0.02), (ex, Wy - 0.04, tz + 0.025), M('WoodDark'), bevel=0.004)
    return finish(k)


# ================================================================== METAL DETECTOR (walk-through arch)
def metal_detector():
    k = PKit('MetalDetector')
    panel = M('PanelGrey', color=(0.62, 0.62, 0.60), rough=0.45, texture='grime')
    pdark = M('PanelDark', color=(0.14, 0.15, 0.16), rough=0.5, texture='grime')
    dk = M('DarkSteel')
    text_tex('md_ready', [('READY', 0.6)], 256, 64, (0.35, 1.0, 0.45), bg=(0.01, 0.03, 0.02))
    disp = decal_mat('DetectorDisplay', 'md_ready', rough=0.2, emission=2.0)
    text_tex('md_sticker', [('WALK', 0.18), ('THROUGH', 0.18), ('SLOWLY', 0.18)], 256, 320, (0.03, 0.03, 0.03),
             bg=(0.85, 0.66, 0.06), border=6)
    sticker = decal_mat('DetectorSticker', 'md_sticker', rough=0.4)
    IN, PW, PD, PH = 0.90, 0.12, 0.56, 1.98
    px = IN / 2 + PW / 2
    for sx in (-1, 1):
        k.box((0.16, 0.62, 0.012), (sx * px, 0, 0.006), dk, bevel=0.002)
        for bx in (-0.05, 0.05):
            for by in (-0.26, 0.26):
                stud(k, (sx * px + bx, by, 0.0135), 'z', r=0.007, h=0.004, mat=M('Chrome'))
        k.box((PW, PD, PH - 0.012), (sx * px, 0, 0.012 + (PH - 0.012) / 2), panel, bevel=0.02, seg=2)
        k.box((0.004, PD - 0.14, PH - 0.30), (sx * (IN / 2 - 0.001), 0, 0.17 + (PH - 0.30) / 2), pdark, bevel=0.0)
        k.box((PW - 0.03, 0.004, PH - 0.30), (sx * px, -PD / 2 - 0.0015, 0.17 + (PH - 0.30) / 2), pdark, bevel=0.0)
        # zone indicator LEDs (front face, inner edge)
        for i in range(10):
            z = 0.32 + i * 0.15
            mm = M('LED_Green') if i < 7 else (M('LED_Amber') if i < 9 else M('LED_Red'))
            k.box((0.03, 0.004, 0.05), (sx * px, -PD / 2 - 0.004, z), mm, bevel=0.0)
    for sx in (-1, 1):       # warning stickers on the outer side faces
        decal(k, (0.22, 0.28), (sx * (px + PW / 2 + 0.0012), 0, 1.40), RIGHT if sx > 0 else LEFT, sticker)
    # header
    hz0, hz1 = PH, PH + 0.16
    k.box((IN + 2 * PW + 0.04, PD + 0.04, hz1 - hz0), (0, 0, (hz0 + hz1) / 2), panel, bevel=0.02, seg=2)
    k.box((0.52, 0.006, 0.11), (0, -(PD + 0.04) / 2 - 0.002, (hz0 + hz1) / 2), pdark, bevel=0.002)
    decal(k, (0.20, 0.05), (-0.10, -(PD + 0.04) / 2 - 0.0055, (hz0 + hz1) / 2 + 0.01), FRONT, disp)
    for i in range(3):
        for j in range(2):
            k.box((0.022, 0.006, 0.018), (0.10 + i * 0.034, -(PD + 0.04) / 2 - 0.006, (hz0 + hz1) / 2 + 0.02 - j * 0.03),
                  M('PlasticGrey'), bevel=0.002)
    for i, mm in enumerate((M('LED_Green'), M('LED_Amber'), M('LED_Red'))):
        k.box((0.05, 0.004, 0.008), (-0.15 + i * 0.055, -(PD + 0.04) / 2 - 0.006, (hz0 + hz1) / 2 - 0.035), mm,
              bevel=0.0)
    P.custom_tex('grille')
    grille = M('Radiator', color=(0.12, 0.12, 0.12), rough=0.6, metal=0.6, texture='grille')
    for sx in (-1, 1):
        k.box((0.10, 0.004, 0.08), (sx * 0.42, -(PD + 0.04) / 2 - 0.002, (hz0 + hz1) / 2), grille, bevel=0.0)
    # beacon domes on top
    for x, mm in ((-0.45, 'LED_Green'), (0.45, 'LED_Red')):
        k.cyl(0.035, 0.02, (x, -0.18, hz1 + 0.01), dk, n=12, bevel=0.003)
        k.lathe([(0.0, 0.045), (0.012, 0.044), (0.024, 0.036), (0.03, 0.022), (0.03, 0.0)], (x, -0.18, hz1 + 0.02),
                M(mm), n=12)
    # power cable from the right pillar base along the floor towards the back
    k.tube(bend_path([(px, PD / 2 - 0.03, 0.10), (px, PD / 2 + 0.01, 0.10), (px, PD / 2 + 0.03, 0.012),
                      (px - 0.10, PD / 2 + 0.03, 0.006)], 0.03, 3), 0.006, M('Plastic'), n=6)
    return finish(k)


# ================================================================== CCTV CONSOLE (security desk + 6 monitors)
def monitor(k, loc, tilt, feed):
    n0 = len(k.parts)
    pl = M('Plastic')
    k.box((0.40, 0.035, 0.32), (0, 0, 0), pl, bevel=0.006, seg=1)
    k.box((0.26, 0.05, 0.18), (0, 0.035, 0.0), pl, bevel=0.012, seg=1)
    k.box((0.10, 0.03, 0.10), (0, 0.072, 0.0), M('DarkSteel'), bevel=0.0)            # VESA arm block
    decal(k, (0.365, 0.274), (0, -0.0176, 0.012), FRONT, feed)
    k.box((0.006, 0.003, 0.006), (0.17, -0.0178, -0.145), M('LED_Green'), bevel=0.0)
    group(k, n0, loc, (tilt, 0, 0))


def lean_chair(k, cx, cy):
    """Low-poly swivel office chair at (cx, cy) facing +Y (seat top 0.46)."""
    pl = M('Plastic')
    fab = M('Fabric')
    chrome = M('Chrome')
    for i in range(5):
        a = i * 72 + 18
        dx, dy = math.cos(math.radians(a)), math.sin(math.radians(a))
        k.box((0.29, 0.04, 0.03), (cx + dx * 0.145, cy + dy * 0.145, 0.075), pl, rot=(0, 0, a), bevel=0.0)
        k.box((0.025, 0.025, 0.02), (cx + dx * 0.275, cy + dy * 0.275, 0.055), pl, bevel=0.0)
        k.cyl(0.025, 0.02, (cx + dx * 0.275, cy + dy * 0.275, 0.025), pl, rot=(90, 0, a), n=8, bevel=0.0)
    k.cyl(0.045, 0.05, (cx, cy, 0.09), pl, n=10, bevel=0.0)
    k.cyl(0.028, 0.22, (cx, cy, 0.22), pl, n=10, bevel=0.0)
    dz = -0.06               # seat top at 0.46 (the character's Sit pose expects ~0.45)
    k.cyl(0.019, 0.12, (cx, cy, 0.37 + dz), chrome, n=10, bevel=0.0)
    k.box((0.22, 0.20, 0.03), (cx, cy, 0.435 + dz), pl, bevel=0.0)
    k.box((0.48, 0.46, 0.07), (cx, cy, 0.485 + dz), fab, bevel=0.025, seg=1)
    k.box((0.06, 0.20, 0.025), (cx, cy - 0.17, 0.44 + dz), pl, bevel=0.0)
    k.box((0.06, 0.03, 0.32), (cx, cy - 0.255, 0.58 + dz), pl, bevel=0.0)
    k.box((0.45, 0.065, 0.50), (cx, cy - 0.28, 0.86 + dz), fab, rot=(10, 0, 0), bevel=0.03, seg=1, taper=(0.88, 0.8))
    for s in (-1, 1):
        k.box((0.025, 0.04, 0.17), (cx + s * 0.255, cy - 0.02, 0.585 + dz), pl, bevel=0.0)
        k.box((0.06, 0.25, 0.03), (cx + s * 0.255, cy + 0.01, 0.685 + dz), pl, bevel=0.01, seg=1)


def cctv_console():
    k = PKit('CCTVConsole')
    cctv_tex()
    feed = decal_mat('CCTVFeed', 'cctv', color=(0.25, 0.25, 0.25), rough=0.15, emission=1.6)
    topm = M('ConsoleTop', color=(0.17, 0.18, 0.19), rough=0.5, texture='grime')
    body = M('PaintedGrey', color=(0.30, 0.31, 0.32))
    dk = M('DarkSteel')
    pl = M('Plastic')
    W, D, H = 1.40, 0.70, 0.76
    cy = 0.30
    k.box((W, D, 0.035), (0, cy, H - 0.0175), topm, bevel=0.012, seg=2)
    # left: equipment pedestal with 3 recorder units; right: drawer pedestal; modesty panel
    lx = -W / 2 + 0.26
    k.box((0.48, D - 0.06, H - 0.05), (lx, cy + 0.02, (H - 0.035) / 2 - 0.007), body, bevel=0.005)
    for i in range(3):
        z = 0.16 + i * 0.16
        k.box((0.44, 0.02, 0.10), (lx, cy - D / 2 + 0.03, z), pl, bevel=0.004)
        for j in range(4):
            k.box((0.007, 0.004, 0.005), (lx + 0.12 + j * 0.016, cy - D / 2 + 0.019, z + 0.03),
                  M('LED_Green') if (i + j) % 3 else M('LED_Amber'), bevel=0.0)
        k.box((0.18, 0.004, 0.012), (lx - 0.10, cy - D / 2 + 0.019, z), M('PlasticGrey'), bevel=0.0)
    rx = W / 2 - 0.21
    k.box((0.40, D - 0.06, H - 0.05), (rx, cy + 0.02, (H - 0.035) / 2 - 0.007), body, bevel=0.005)
    for i, (z0, z1) in enumerate(((0.06, 0.34), (0.36, 0.53), (0.55, 0.70))):
        k.box((0.37, 0.02, z1 - z0 - 0.01), (rx, cy - D / 2 + 0.035, (z0 + z1) / 2), body, bevel=0.004)
        k.box((0.12, 0.012, 0.012), (rx, cy - D / 2 + 0.018, z1 - 0.05), M('BrushedSteel'), bevel=0.004)
    k.box((W - 0.90, 0.02, 0.42), (-0.05, cy + D / 2 - 0.05, 0.47), body, bevel=0.004)
    # monitor mount: 2 posts + 2 cross bars at the back of the desk
    my = cy + D / 2 - 0.08
    for sx in (-1, 1):
        k.box((0.12, 0.10, 0.012), (sx * 0.30, my + 0.02, H + 0.006), dk, bevel=0.003)
        k.box((0.05, 0.05, 0.84), (sx * 0.30, my + 0.02, H + 0.42), dk, bevel=0.004)
    for z in (0.965, 1.305):
        k.box((1.28, 0.03, 0.04), (0, my - 0.02, z), dk, bevel=0.004)
    for row, (z, tilt) in enumerate(((0.965, 0.0), (1.305, 8.0))):
        for c in range(3):
            monitor(k, ((c - 1) * 0.415, my - 0.115, z), tilt, feed)
    # desk kit: keyboard, mouse, PTZ joystick controller, gooseneck PA mic, log binder, mug
    kx, ky = -0.05, cy - 0.20
    k.box((0.44, 0.15, 0.018), (kx, ky, H + 0.009), pl, rot=(3, 0, 0), bevel=0.004)
    for r in range(5):
        k.box((0.41, 0.020, 0.008), (kx, ky - 0.055 + r * 0.026, H + 0.020 + r * 0.0014), M('PlasticGrey'),
              rot=(3, 0, 0), bevel=0.0)
    k.sphere(0.03, (0.24, ky, H + 0.008), pl, n=10, rings=6, scale=(0.65, 1.0, 0.45))
    jx, jy = 0.46, cy - 0.12
    k.box((0.30, 0.17, 0.06), (jx, jy, H + 0.03), pl, rot=(-6, 0, 0), bevel=0.01, taper=(1.0, 0.8))
    k.cyl(0.022, 0.012, (jx + 0.07, jy, H + 0.066), M('Rubber'), n=12, bevel=0.003)
    k.cyl(0.008, 0.07, (jx + 0.07, jy, H + 0.105), dk, n=8, bevel=0.0)
    k.sphere(0.016, (jx + 0.07, jy, H + 0.145), pl, n=10, rings=6)
    for i in range(3):
        k.cyl(0.01, 0.008, (jx - 0.09 + i * 0.03, jy - 0.03, H + 0.063), M('RedPaint') if i == 0 else M('PlasticGrey'),
              n=8, bevel=0.002)
    mx_, my_ = -0.50, cy - 0.05
    k.cyl(0.05, 0.02, (mx_, my_, H + 0.01), pl, n=14, bevel=0.005)
    k.tube(bend_path([(mx_, my_, H + 0.02), (mx_, my_, H + 0.18), (mx_ + 0.04, my_ - 0.10, H + 0.30)], 0.08, 5),
           0.005, dk, n=6)
    k.cyl(0.013, 0.05, (mx_ + 0.05, my_ - 0.12, H + 0.31), pl, rot=(60, 0, 20), n=8, bevel=0.003)
    k.box((0.24, 0.31, 0.03), (-0.40, cy + 0.10, H + 0.015), M('Binder', color=(0.10, 0.18, 0.35), rough=0.6),
          rot=(0, 0, -12), bevel=0.004)
    k.box((0.21, 0.28, 0.002), (-0.40, cy + 0.10, H + 0.031), M('Paper'), rot=(0, 0, -12), bevel=0.0)
    mug = M('PlasticBeige', color=(0.75, 0.73, 0.68), rough=0.25)
    k.lathe([(0.0, 0.0), (0.036, 0.0), (0.04, 0.005), (0.041, 0.095), (0.037, 0.095), (0.036, 0.012), (0.0, 0.012)],
            (0.25, cy + 0.12, H), mug, n=10)
    k.torus(0.025, 0.006, (0.295, cy + 0.12, H + 0.05), mug, rot=(90, 0, 0), n=8, m=4)
    lean_chair(k, -0.05, -0.38)
    ob = finish(k)
    c = centre_y(ob)
    NOTES['cctv_console'] = ('chair seat centre (Godot) x=-0.05, z=%.3f (seat top y=0.46, faces -Z towards the desk); '
                             'desk top y=0.76, front edge z=%.3f, back edge z=%.3f; monitors face +Z' % (
                                 -(-0.38 - c), -(cy - D / 2 - c), -(cy + D / 2 - c)))
    return recentre(ob)


# ================================================================== BENCH (concrete legs, steel slats)
def bench():
    k = PKit('Bench')
    conc = M('Concrete', color=(0.52, 0.51, 0.49))
    steel = RP('BenchPaint', (0.12, 0.22, 0.16))
    dk = M('DarkSteel')
    galv = M('Galvanized', color=(0.55, 0.56, 0.56), rough=0.45, metal=0.9, texture='grime')
    L = 1.40
    for sx in (-1, 1):
        x = sx * 0.53
        k.box((0.15, 0.48, 0.40), (x, 0, 0.20), conc, bevel=0.018, seg=2, taper=(0.82, 0.80))
        # steel bearer plate on top of the concrete, bolted down
        k.box((0.09, 0.40, 0.01), (x, -0.01, 0.405), steel, bevel=0.002)
        for y in (-0.15, 0.13):
            stud(k, (x, y, 0.411), 'z', r=0.009, h=0.004, mat=galv)
        # back support bar welded to the plate, leaning back 10 deg
        k.box((0.06, 0.012, 0.47), (x, 0.235, 0.63), steel, rot=(-10, 0, 0), bevel=0.002)
        k.box((0.06, 0.05, 0.05), (x, 0.19, 0.425), steel, bevel=0.004)
        # floor anchor cleats at the concrete base (front and back)
        for sy in (-1, 1):
            k.box((0.10, 0.004, 0.06), (x, sy * 0.242, 0.03), galv, rot=(sy * 6, 0, 0), bevel=0.0)
            k.box((0.10, 0.06, 0.004), (x, sy * 0.275, 0.002), galv, bevel=0.0)
            stud(k, (x, sy * 0.285, 0.006), 'z', r=0.009, h=0.006, mat=galv)
    # seat slats: 5 rectangular tubes, top at 0.45
    ys = [-0.18, -0.095, -0.01, 0.075, 0.16]
    for y in ys:
        k.box((L, 0.07, 0.04), (0, y, 0.43), steel, bevel=0.005)
        for sx in (-1, 1):
            stud(k, (sx * 0.53, y, 0.452), 'z', r=0.008, h=0.004, mat=galv)
    # back slats on the leaning bars
    a = math.radians(10)
    for z in (0.60, 0.70, 0.80):
        y = 0.19 + (z - 0.41) * math.tan(a) - 0.006 - 0.0125
        k.box((L, 0.025, 0.07), (0, y + 0.045 * 0 + 0.002, z), steel, rot=(-10, 0, 0), bevel=0.005)
        for sx in (-1, 1):
            stud(k, (sx * 0.53, y - 0.014, z), 'y', r=0.008, h=0.004, mat=galv)
    ob = finish(k)
    V = bl.get_verts(ob)
    lo, hi = V.min(axis=0), V.max(axis=0)
    cy_ = (lo[1] + hi[1]) / 2
    recentre(ob)
    seat_y = (ys[0] - 0.035 + ys[-1] + 0.035) / 2 - cy_
    NOTES['bench'] = 'seat centre (Godot) x=0, z=%.3f, seat top y=0.45, sitter faces +Z' % (-seat_y)
    return ob


# ================================================================== POOL TABLE (5 ft, long axis X)
def pool_table():
    k = PKit('PoolTable')
    felt_tex()
    wood = M('TableWood', color=(0.30, 0.28, 0.32), rough=0.45, texture='wood')
    dark = M('WoodDark', color=(0.22, 0.24, 0.30))
    felt = K.mat('Felt', (0.07, 0.36, 0.17), rough=0.95, texture='felt')
    pocket = M('PocketRubber', color=(0.02, 0.02, 0.022), rough=0.7)
    rub = M('Rubber')
    PL, PWd = 1.40, 0.70                    # playing surface between cushion noses
    OL, OW = 1.62, 0.92                     # outer rail size
    BED, RAIL = 0.745, 0.79
    corners = [(sx * (PL / 2 + 0.012), sy * (PWd / 2 + 0.012)) for sx in (-1, 1) for sy in (-1, 1)]
    sides = [(0.0, sy * (PWd / 2 + 0.03)) for sy in (-1, 1)]
    # legs + apron
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 0.66, sy * 0.32
            k.box((0.10, 0.10, 0.53), (x, y, 0.02 + 0.265), dark, bevel=0.008, taper=(1.25, 1.25))
            k.cyl(0.035, 0.02, (x, y, 0.01), rub, n=10, bevel=0.0)
    k.box((1.56, 0.88, 0.17), (0, 0, 0.545 + 0.085), wood, bevel=0.012, seg=2)
    k.box((1.58, 0.90, 0.025), (0, 0, 0.545), dark, bevel=0.006)
    # slate bed with felt (pocket holes cut)
    bed = k.box((1.50, 0.80, 0.03), (0, 0, BED - 0.015), felt, bevel=0.0)
    cut(bed, [cutter_cyl(0.054, 0.2, (x, y, BED), n=16) for x, y in corners] +
        [cutter_cyl(0.050, 0.2, (x, y, BED), n=16) for x, y in sides])
    # wooden rail frame
    rail = k.box((OL, OW, RAIL - 0.715), (0, 0, (RAIL + 0.715) / 2), wood, bevel=0.012, seg=2)
    cut(rail, [cutter_box((PL + 0.08, PWd + 0.08, 0.3), (0, 0, RAIL))] +
        [cutter_cyl(0.058, 0.3, (x, y, RAIL), n=16) for x, y in corners] +
        [cutter_cyl(0.052, 0.3, (x, y, RAIL), n=16) for x, y in sides])
    # cushions (felt), mouths opened at the pockets
    cush = k.box((PL + 0.08, PWd + 0.08, 0.038), (0, 0, BED + 0.019), felt, bevel=0.004)
    cut(cush, [cutter_box((PL, PWd, 0.3), (0, 0, BED))] +
        [cutter_cyl(0.075, 0.3, (x, y, BED), n=16) for x, y in corners] +
        [cutter_cyl(0.064, 0.3, (x, y, BED), n=16) for x, y in sides])
    # pocket cups + rubber rims on the rail
    # pocket cups below the bed, liner walls hiding the cut rail on the outer side, rubber rims on the rail
    for (x, y), rb, rr, cen, arc in [(c, 0.054, 0.058, math.degrees(math.atan2(c[1], c[0])), 230) for c in corners] + \
            [(s_, 0.050, 0.052, 90 if s_[1] > 0 else -90, 180) for s_ in sides]:
        k.lathe([(0.0, BED - 0.10), (rb - 0.008, BED - 0.10), (rb - 0.002, BED - 0.04), (rb - 0.0005, BED + 0.001)],
                (x, y, 0), pocket, n=12)
        nseg = 10
        a0 = math.radians(cen - arc / 2)
        vs, fs = [], []
        for i in range(nseg + 1):
            a = a0 + math.radians(arc) * i / nseg
            vs += [(x + (rr - 0.0008) * math.cos(a), y + (rr - 0.0008) * math.sin(a), BED - 0.002),
                   (x + (rr - 0.0008) * math.cos(a), y + (rr - 0.0008) * math.sin(a), RAIL + 0.001)]
        fs = [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(nseg)]
        k.mesh(vs, fs, pocket)
        k.torus(rr + 0.004, 0.008, (x, y, RAIL + 0.002), pocket, rot=(0, 0, cen - arc / 2), n=10, m=4, arc=arc)
    # sights (mother-of-pearl diamonds)
    pearl = M('Pearl', color=(0.86, 0.84, 0.76), rough=0.25, texture=None)
    ry = PWd / 2 + 0.04 + (OW - PWd - 0.08) / 4
    rx = PL / 2 + 0.04 + (OL - PL - 0.08) / 4
    dpts = [(x, sy * ry) for x in (-0.525, -0.35, -0.175, 0.175, 0.35, 0.525) for sy in (-1, 1)] + \
           [(sx * rx, y) for y in (-0.175, 0.0, 0.175) for sx in (-1, 1)]
    for x, y in dpts:
        d = 0.009
        k.mesh([(x - d, y, RAIL + 0.0006), (x, y - d * 0.6, RAIL + 0.0006), (x + d, y, RAIL + 0.0006),
                (x, y + d * 0.6, RAIL + 0.0006)], [(0, 1, 2, 3)], pearl)
    # balls
    R = 0.0286
    for (x, y), (nm, col) in zip(((-0.40, 0.08), (0.25, -0.12), (0.47, -0.02), (0.10, 0.23)),
                                 (('BallWhite', (0.85, 0.84, 0.78)), ('BallBlack', (0.02, 0.02, 0.02)),
                                  ('BallRed', (0.55, 0.04, 0.03)), ('BallYellow', (0.85, 0.62, 0.05)))):
        k.sphere(R, (x, y, BED + R), M(nm, color=col, rough=0.12, texture=None), n=12, rings=7)
    # cue lying on the felt (bottom line flat on the cloth)
    p0, p1 = Vector((-0.63, -0.29, 0)), Vector((0.60, 0.30, 0))
    Lc = (p1 - p0).length
    segs = [(0.0, 0.012, 0.0148, 'Rubber'), (0.012, 0.36, 0.0146, 'CueButt'), (0.36, 0.60, 0.0138, 'Plastic'),
            (0.60, 0.74, 0.0130, 'CueButt'), (0.74, Lc - 0.024, 0.0126, 'CueShaft'), (Lc - 0.024, Lc - 0.008, 0.0066,
                                                                                       'Pearl'),
            (Lc - 0.008, Lc, 0.0064, 'CueTip')]
    cm = {'CueButt': M('CueButt', color=(0.12, 0.07, 0.05), rough=0.3, texture='wood'),
          'CueShaft': M('CueShaft', color=(0.95, 1.10, 1.30), rough=0.35, texture='wood'),
          'CueTip': M('CueTip', color=(0.10, 0.20, 0.45), rough=0.8, texture=None)}

    def rad(s):
        return 0.0148 + (0.0064 - 0.0148) * max(0.0, (s - 0.70) / (Lc - 0.70)) - 0.0004 * min(s / 0.70, 1.0)
    d = (p1 - p0) / Lc
    for s0, s1, _, mn in segs:
        mm = cm.get(mn) or M(mn)
        pts, radii = [], []
        for s in (s0, (s0 + s1) / 2, s1):
            q = p0 + d * s
            pts.append((q.x, q.y, BED + rad(s)))
            radii.append(rad(s))
        taper_tube(k, pts, radii, mm, n=10)
    # chalk cube on the rail
    k.box((0.022, 0.022, 0.02), (rx, 0.28, RAIL + 0.01), M('ChalkBlue', color=(0.10, 0.30, 0.65), rough=0.9),
          rot=(0, 0, 12), bevel=0.002)
    return finish(k, uv_scale=0.75)


# ================================================================== TRUCK (box delivery truck, cab at -Y)
TYRE = [(0.28, -0.115), (0.41, -0.12), (0.448, -0.09), (0.457, 0.0), (0.448, 0.09), (0.41, 0.12), (0.28, 0.115)]
TYRE2 = [(0.28, -0.245), (0.41, -0.25), (0.448, -0.22), (0.457, -0.13), (0.448, -0.04), (0.40, 0.0), (0.448, 0.04),
         (0.457, 0.13), (0.448, 0.22), (0.41, 0.25), (0.28, 0.245)]


class TKit(PKit):
    """Single-segment bevels everywhere (keeps the big truck inside its triangle budget)."""

    def box(self, size, loc, material, rot=(0, 0, 0), bevel=0.004, seg=None, taper=None):
        return PKit.box(self, size, loc, material, rot=rot, bevel=bevel, seg=seg or 1, taper=taper)

    def cyl(self, r, h, loc, material, rot=(0, 0, 0), n=16, bevel=0.002, seg=None, r2=None, caps=True):
        return PKit.cyl(self, r, h, loc, material, rot=rot, n=n, bevel=bevel, seg=seg or 1, r2=r2, caps=caps)
RT = 0.457


def wheel(k, x, y, side, dual=False):
    rot = (0, 90 * side, 0)
    k.lathe(TYRE2 if dual else TYRE, (x, y, RT), M('Tyre', color=(0.035, 0.035, 0.037), rough=0.85, texture='grime'),
            rot=rot, n=18)
    w = 0.245 if dual else 0.115
    rim = M('WheelPaint', color=(0.68, 0.68, 0.66), rough=0.4, metal=0.6, texture='grime')
    dish = 0.06 if not dual else 0.03
    k.lathe([(0.0, w - dish + 0.02), (0.10, w - dish + 0.01), (0.21, w - dish - 0.01), (0.27, w - 0.025),
             (0.288, w - 0.005), (0.285, -w + 0.01)], (x, y, RT), rim, rot=rot, n=14)
    hx = x + side * (w - dish + 0.03)
    k.cyl(0.07, 0.03, (hx, y, RT), M('DarkSteel'), rot=(0, 90, 0), n=10, bevel=0.0)
    for i in range(6):
        a = 2 * math.pi * i / 6
        k.cyl(0.012, 0.025, (x + side * (w - dish + 0.03), y + 0.115 * math.cos(a), RT + 0.115 * math.sin(a)),
              M('Chrome'), rot=(0, 90, 0), n=6, bevel=0.0)


def truck():
    k = TKit('Truck')
    cabp = M('CabPaint', color=(0.80, 0.80, 0.78), rough=0.4, metal=0.1, texture='grime')
    boxp = M('BoxPaint', color=(0.80, 0.80, 0.78), rough=0.5, metal=0.05, texture='grime')
    stripe = M('StripeBlue', color=(0.07, 0.16, 0.40), rough=0.45, texture='grime')
    alu = M('Aluminium', color=(0.70, 0.71, 0.72), rough=0.35, metal=0.9, texture='grime')
    glass = M('Glass')
    dk = M('DarkSteel')
    blk = M('Plastic')
    chrome = M('Chrome')
    lens = M('HeadlightLens', color=(0.85, 0.86, 0.84), rough=0.08, texture=None, emission=(1.0, 0.97, 0.9, 0.3))
    tail = M('TailLight', color=(0.60, 0.03, 0.02), rough=0.2, texture=None, emission=(1.0, 0.05, 0.02, 0.6))
    amber = M('LED_Amber')
    text_tex('tr_panel', [('SUPPLIES', 0.50), ('INSTITUTIONAL FOOD SERVICE', 0.12)], 1024, 320, (0.07, 0.16, 0.40),
             bg=(0.86, 0.86, 0.84), border=8)
    text_tex('tr_unit', [('UNIT 07', 0.8)], 256, 64, (0.07, 0.16, 0.40))
    panel = decal_mat('TruckPanel', 'tr_panel', rough=0.5)
    unit = decal_mat('TruckDecal', 'tr_unit', alpha=True, rough=0.5)
    YA_F, YA_R = -2.15, 1.45
    # ---- chassis, axles, springs
    for sx in (-1, 1):
        k.box((0.08, 6.0, 0.22), (sx * 0.45, 0.05, 0.69), dk, bevel=0.006)
        for ya in (YA_F, YA_R):
            k.box((0.07, 1.10, 0.06), (sx * 0.45, ya, 0.555), dk, bevel=0.0)
    for y in (-2.7, -1.0, 0.2, 2.4, 3.0):
        k.box((0.82, 0.07, 0.12), (0, y, 0.70), dk, bevel=0.0)
    k.box((1.52, 0.10, 0.10), (0, YA_F, RT), dk, bevel=0.01)
    k.cyl(0.08, 1.32, (0, YA_R, RT), dk, rot=(0, 90, 0), n=12, bevel=0.006)
    k.sphere(0.17, (0, YA_R, RT), dk, n=12, rings=8, scale=(1.0, 0.8, 0.9))
    for side in (-1, 1):
        wheel(k, side * 0.88, YA_F, side)
        wheel(k, side * 0.91, YA_R, side, dual=True)
    # ---- cab (cab-over), front at y = -3.15
    prof = [(-3.15, 0.75), (-3.15, 1.45), (-2.98, 2.48), (-2.88, 2.55), (-1.45, 2.55), (-1.45, 0.75)]
    cab = prism(k, prof, -1.0, 1.0, cabp, bevel=0.06, seg=3)
    cut(cab, [cutter_cyl(0.565, 2.4, (0, YA_F, RT), rot=(0, 90, 0), n=22)])
    for side in (-1, 1):                                            # fender lips
        k.tube([(side * 1.0, YA_F + 0.565 * math.cos(math.radians(a)), RT + 0.565 * math.sin(math.radians(a)))
                for a in range(-5, 186, 15)], 0.025, blk, n=6)
    # windshield (slanted) + gasket + wipers
    ang = math.degrees(math.atan2(0.17, 1.03))
    ys = -3.15 + 0.17 * (1.97 - 1.45) / 1.03
    k.box((1.84, 0.012, 0.88), (0, ys - 0.002, 1.97), M('Rubber'), rot=(-ang, 0, 0), bevel=0.004)
    k.box((1.78, 0.014, 0.82), (0, ys - 0.007, 1.97), glass, rot=(-ang, 0, 0), bevel=0.004)
    for x in (-0.45, 0.35):
        k.box((0.60, 0.012, 0.015), (x, -3.16, 1.60), blk, rot=(-ang, 0, 12), bevel=0.0)
    # front: grille, headlights, indicators, bumper, blank plate
    k.box((1.10, 0.02, 0.30), (0, -3.16, 1.20), blk, bevel=0.006)
    for i in range(5):
        k.box((1.06, 0.02, 0.018), (0, -3.172, 1.09 + i * 0.055), dk, bevel=0.0)
    for sx in (-1, 1):
        k.box((0.30, 0.03, 0.15), (sx * 0.74, -3.16, 1.20), blk, bevel=0.008)
        k.box((0.27, 0.012, 0.12), (sx * 0.74, -3.177, 1.20), lens, bevel=0.004)
        k.box((0.10, 0.02, 0.06), (sx * 0.74, -3.158, 1.06), amber, bevel=0.0)
    k.box((2.06, 0.16, 0.26), (0, -3.22, 0.62), dk, bevel=0.012, seg=2)
    k.box((0.32, 0.01, 0.16), (0, -3.305, 0.62), M('PlateWhite', color=(0.85, 0.85, 0.82), rough=0.5), bevel=0.002)
    for i in range(5):                                              # roof marker lamps
        k.box((0.08, 0.04, 0.025), ((i - 2) * 0.22, -2.86, 2.56), amber, bevel=0.0)
    # doors, windows, handles, mirrors, steps, grab handles
    for side in (-1, 1):
        sx = side * 1.0
        k.box((0.012, 0.86, 0.60), (sx + side * 0.004, -2.40, 1.98), glass, bevel=0.004)
        for y in (-2.92, -1.84):
            k.box((0.008, 0.006, 1.40), (sx + side * 0.002, y, 1.75), dk, bevel=0.0)
        k.box((0.008, 1.08, 0.006), (sx + side * 0.002, -2.38, 1.05), dk, bevel=0.0)
        k.box((0.03, 0.14, 0.03), (sx + side * 0.014, -1.98, 1.55), blk, bevel=0.006)
        decal(k, (0.36, 0.09), (sx + side * 0.0045, -2.40, 1.52), RIGHT if side > 0 else LEFT, unit)
        k.tube(bend_path([(sx, -2.95, 2.25), (sx + side * 0.24, -2.95, 2.25), (sx + side * 0.24, -2.95, 2.12)], 0.04),
               0.012, blk, n=6)
        k.tube(bend_path([(sx, -2.95, 1.70), (sx + side * 0.24, -2.95, 1.70), (sx + side * 0.24, -2.95, 1.78)], 0.04),
               0.012, blk, n=6)
        k.box((0.06, 0.19, 0.40), (sx + side * 0.25, -2.95, 1.95), blk, bevel=0.015, seg=2)
        k.box((0.004, 0.16, 0.36), (sx + side * 0.25, -2.85, 1.95), chrome, bevel=0.0)
        k.box((0.16, 0.14, 0.035), (sx - side * 0.06, -1.52, 0.60), dk, bevel=0.004)
        k.box((0.02, 0.10, 0.16), (sx - side * 0.10, -1.52, 0.68), dk, bevel=0.0)
        k.tube([(sx + side * 0.04, -1.60, 1.25), (sx + side * 0.04, -1.60, 2.05)], 0.012, chrome, n=8)
        for z in (1.25, 2.05):
            k.box((0.05, 0.02, 0.02), (sx + side * 0.02, -1.60, z), chrome, bevel=0.003)
    # ---- cargo box y -1.35..3.15, z 1.0..3.0
    BX, BY0, BY1, BZ0, BZ1 = 1.18, -1.35, 3.15, 1.0, 3.0
    byc = (BY0 + BY1) / 2
    k.box((2 * BX, BY1 - BY0, BZ1 - BZ0), (0, byc, (BZ0 + BZ1) / 2), boxp, bevel=0.02)
    for y in np.arange(BY0 + 0.25, BY1 - 0.1, 0.45):                  # floor cross members
        k.box((2 * BX - 0.06, 0.07, 0.18), (0, y, 0.89), dk, bevel=0.0)
    k.box((2 * BX + 0.02, BY1 - BY0 + 0.02, 0.06), (0, byc, BZ1 - 0.03), alu, bevel=0.008)          # top rail
    k.box((2 * BX + 0.02, BY1 - BY0 + 0.02, 0.14), (0, byc, BZ0 + 0.07), alu, bevel=0.008)          # bottom rail
    for sx in (-1, 1):
        k.box((0.05, 0.05, BZ1 - BZ0), (sx * (BX - 0.015), BY0 - 0.005, (BZ0 + BZ1) / 2), alu, bevel=0.006)
        for y in np.arange(BY0 + 0.6, BY1 - 0.2, 1.2):                 # rivet seams
            if (sx < 0 and -1.0 < y < 0.05) or 0.25 < y < 2.85:
                continue
            k.box((0.006, 0.04, BZ1 - BZ0 - 0.22), (sx * (BX + 0.003), y, (BZ0 + BZ1) / 2), alu, bevel=0.0)
        k.box((0.006, BY1 - BY0 - 0.10, 0.10), (sx * (BX + 0.003), byc, 1.25), stripe, bevel=0.0)
        k.box((0.006, 1.45, 0.10), (sx * (1.0 + 0.003), -2.30, 1.25), stripe, bevel=0.0)
        decal(k, (2.50, 0.78), (sx * (BX + 0.0045), 1.55, 2.02), RIGHT if sx > 0 else LEFT, panel)
        for y in (-0.6, 0.9, 2.4):                                     # side marker reflectors
            k.box((0.006, 0.06, 0.03), (sx * (BX + 0.012), y, 1.07), amber, bevel=0.0)
    for x in (-0.8, 0.0, 0.8):                                          # front clearance lamps
        k.box((0.08, 0.025, 0.04), (x, BY0 - 0.012, BZ1 - 0.08), amber, bevel=0.0)
    # side cargo door on the curb side (-X)
    dx = -BX - 0.006
    k.box((0.012, 0.90, 1.70), (dx, -0.48, 2.00), boxp, bevel=0.004)
    for z in (1.15, 2.85):
        k.box((0.02, 0.98, 0.04), (dx, -0.48, z), alu, bevel=0.004)
    for y in (-0.95, -0.01):
        k.box((0.02, 0.04, 1.74), (dx, y, 2.00), alu, bevel=0.004)
    for z in (1.40, 2.00, 2.60):
        k.box((0.02, 0.06, 0.10), (dx - 0.012, -0.92, z), chrome, bevel=0.003)
    k.tube([(dx - 0.03, -0.10, 1.25), (dx - 0.03, -0.10, 2.75)], 0.012, chrome, n=8)
    k.box((0.05, 0.10, 0.04), (dx - 0.02, -0.10, 1.70), chrome, bevel=0.006)
    k.box((0.30, 0.40, 0.035), (-BX + 0.08, -0.48, 0.62), dk, bevel=0.004)
    for y in (-0.62, -0.34):
        k.box((0.04, 0.03, 0.18), (-BX + 0.20, y, 0.71), dk, bevel=0.0)
    # rear frame, roll-up door, lights, bumper
    ry = BY1 + 0.025
    for sx in (-1, 1):
        k.box((0.12, 0.05, BZ1 - BZ0), (sx * (BX - 0.06), ry, (BZ0 + BZ1) / 2), alu, bevel=0.006)
        k.box((0.10, 0.02, 0.22), (sx * (BX - 0.06), ry + 0.035, 1.25), tail, bevel=0.006)
        k.box((0.10, 0.02, 0.07), (sx * (BX - 0.06), ry + 0.035, 1.42), amber, bevel=0.0)
    k.box((2 * BX, 0.05, 0.16), (0, ry, BZ1 - 0.08), alu, bevel=0.006)
    k.box((2 * BX, 0.06, 0.12), (0, ry, BZ0 + 0.06), alu, bevel=0.006)
    k.box((2 * BX - 0.24, 0.03, BZ1 - BZ0 - 0.28), (0, ry - 0.005, (BZ0 + BZ1) / 2 + 0.02), M('DoorPaint', color=(
        0.74, 0.74, 0.72), rough=0.5, metal=0.1, texture='grime'), bevel=0.004)
    for z in np.arange(1.30, 2.80, 0.21):
        k.box((2 * BX - 0.24, 0.006, 0.008), (0, ry + 0.012, z), dk, bevel=0.0)
    k.box((0.30, 0.03, 0.05), (0, ry + 0.02, 1.25), chrome, bevel=0.008)
    k.box((2.20, 0.10, 0.14), (0, BY1 + 0.10, 0.52), dk, bevel=0.008)
    for sx in (-1, 1):
        k.box((0.06, 0.06, 0.40), (sx * 0.62, BY1 + 0.07, 0.78), dk, bevel=0.0)
        k.box((0.10, 0.012, 0.05), (sx * 0.95, BY1 + 0.156, 0.52), M('Reflector', color=(0.7, 0.05, 0.03), rough=0.2,
                                                                       texture=None), bevel=0.0)
    # tanks, battery box, mud flaps
    k.cyl(0.24, 0.90, (0.84, -0.55, 0.56), alu, rot=(90, 0, 0), n=16, bevel=0.01)
    for y in (-0.85, -0.25):
        k.cyl(0.245, 0.04, (0.84, y, 0.56), dk, rot=(90, 0, 0), n=16, bevel=0.0)
        k.box((0.14, 0.06, 0.10), (0.55, y, 0.68), dk, bevel=0.0)
    k.cyl(0.05, 0.03, (0.84, -0.40, 0.81), blk, n=10, bevel=0.004)
    k.box((0.42, 0.46, 0.32), (-0.72, 0.45, 0.62), blk, bevel=0.01)
    k.box((0.14, 0.06, 0.08), (-0.53, 0.45, 0.70), dk, bevel=0.0)
    for sx in (-1, 1):
        k.box((0.52, 0.012, 0.42), (sx * 0.91, YA_R + 0.58, 0.39), M('Rubber'), bevel=0.003)
        k.box((0.56, 0.04, 0.04), (sx * 0.91, YA_R + 0.58, 0.61), dk, bevel=0.0)
        k.box((0.04, 0.04, 0.19), (sx * 0.91, YA_R + 0.58, 0.72), dk, bevel=0.0)
    ob = finish(k, uv_scale=1.0)
    c = centre_y(ob)
    NOTES['truck'] = ('front axle z=%.3f, rear axle z=%.3f (Godot), wheel radius %.3f; cab front face z=%.3f; '
                      'box floor y=%.2f, rear roll-up door plane z=%.3f (x +-%.2f, y %.2f..%.2f); '
                      'curb-side cargo door on -X, z %.3f..%.3f' % (
                          -(YA_F - c), -(YA_R - c), RT, -(-3.15 - c), BZ0, -(BY1 + 0.025 - c), BX - 0.12,
                          BZ0 + 0.13, BZ1 - 0.13, -(-0.05 - c), -(-0.95 - c)))
    return recentre(ob)


# ================================================================== render / build
def render(ob, name, wall=None, yaw=-35, pitch=20, extra=None, dist=2.0):
    bl.setup_render(800, 24)
    bpy.context.scene.view_settings.exposure = -0.9
    V = bl.get_verts(ob)
    lo, hi = V.min(axis=0), V.max(axis=0)
    ctr = (lo + hi) / 2
    size = max(float(np.max(hi - lo)), 0.25)
    bl.preview_stage(center=(ctr[0], ctr[1], max(ctr[2], 0.0)), size=max(size, 0.6) * 1.1, floor=True)
    if wall is not None:
        coll = bpy.data.collections['PreviewStage']
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        me = bpy.data.meshes.new('PWall')
        bm.to_mesh(me)
        bm.free()
        w = bpy.data.objects.new('PWall', me)
        w.location = (ctr[0], wall + 0.05, 1.5)
        w.scale = (6, 0.1, 3)
        w.data.materials.append(bl.material('_Wall', (0.55, 0.55, 0.53), rough=0.9))
        coll.objects.link(w)
    out = os.path.join(SCR, 'p2_%s.png' % name)
    bl.render_view(out, target=tuple(ctr), dist=size * dist, yaw=yaw, pitch=pitch, lens=50)
    for (suffix, y2, p2, d2, tgt) in (extra or []):
        t = tuple(ctr) if tgt is None else tgt
        bl.render_view(os.path.join(SCR, 'p2_%s_%s.png' % (name, suffix)), target=t, dist=size * (d2 or dist), yaw=y2,
                       pitch=p2, lens=50)
    bl.clear_stage()
    return out


ASSETS = {}


def reg(name, fn, **kw):
    ASSETS[name] = (fn, kw)


reg('shelf', shelf, wall=WALL_Y, extra=[('close', -15, 10, 1.1, None)])
reg('crate', crate, extra=[('back', 150, 25, None, None)])
reg('school_desk', school_desk, yaw=-55, pitch=22, extra=[('side', -90, 5, None, None), ('back', 140, 25, None, None)])
reg('chalkboard', chalkboard, wall=WALL_Y, yaw=-20, pitch=8, extra=[('close', -10, 5, 1.0, None)])
reg('metal_detector', metal_detector, extra=[('back', 150, 15, None, None), ('close', -15, 5, 0.9, (0, 0, 1.9))])
reg('cctv_console', cctv_console, yaw=-30, pitch=18, extra=[('close', -10, 8, 1.2, None), ('back', 150, 25, None, None)])
reg('bench', bench, extra=[('back', 140, 20, None, None)])
reg('pool_table', pool_table, pitch=35, extra=[('top', -10, 60, 1.4, None)])
reg('truck', truck, yaw=-40, pitch=12, dist=1.5, extra=[('rear', 140, 12, 1.5, None), ('curb', -100, 8, 1.4, None)])


def build(name, preview=True):
    fn, kw = ASSETS[name]
    K.new_scene()
    K._TEX.clear()
    DECALS.clear()
    ob = fn()
    path = os.path.join(bl.MODELS, name + '.glb')
    K.export(ob, path)
    tris = bl.tri_count(ob)
    V = bl.get_verts(ob)
    lo, hi = V.min(axis=0), V.max(axis=0)
    mats = [m.name for m in ob.data.materials if m]
    # Godot coordinates: (x, z, -y)
    glo = (lo[0], lo[2], -hi[1])
    ghi = (hi[0], hi[2], -lo[1])
    REPORT[name] = dict(tris=tris, lo=glo, hi=ghi, mats=mats)
    print('[props2] %-15s tris %5d  godot min %s max %s size %s\n          mats %s' % (
        name, tris, np.round(glo, 3), np.round(ghi, 3), np.round(np.array(ghi) - np.array(glo), 3), ', '.join(mats)),
        flush=True)
    if name in NOTES:
        print('          note:', NOTES[name], flush=True)
    if preview:
        render(ob, name, wall=kw.get('wall'), yaw=kw.get('yaw', -35), pitch=kw.get('pitch', 20), extra=kw.get('extra'),
               dist=kw.get('dist', 2.0))


def contact_sheet(names, cols=3, cell=420):
    tiles = []
    for n in names:
        f = os.path.join(SCR, 'p2_%s.png' % n)
        if not os.path.exists(f):
            continue
        img = bpy.data.images.load(f)
        w, h = img.size
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(h, w, 4)
        idx = (np.arange(cell) * (h / cell)).astype(int)
        tiles.append(px[idx][:, idx])
        bpy.data.images.remove(img)
    if not tiles:
        return
    rows = (len(tiles) + cols - 1) // cols
    sheet = np.ones((rows * cell, cols * cell, 4), dtype=np.float32)
    for i, t in enumerate(tiles):
        r, c = divmod(i, cols)
        r = rows - 1 - r
        sheet[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = t
    out = bpy.data.images.new('ContactSheet2', cols * cell, rows * cell, alpha=True)
    out.pixels.foreach_set(sheet.ravel())
    out.filepath_raw = os.path.join(SCR, 'props2_contact_sheet.png')
    out.file_format = 'PNG'
    out.save()
    print('[props2] contact sheet:', out.filepath_raw, flush=True)


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    preview = '--nopreview' not in argv
    names = [a for a in argv if not a.startswith('--')] or list(ASSETS)
    for n in names:
        build(n, preview)
    if preview and len(names) > 1:
        contact_sheet(names)
    return REPORT


if __name__ == '__main__':
    main()
