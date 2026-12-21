"""Furniture / prop generator for Last Chance (prison).

Run:  blender -b --factory-startup --python build_props.py -- [--nopreview] [asset ...]

Conventions: metres, Blender Z up, front of every asset faces -Y, origin at floor level (Z=0) in the
centre of the footprint. Wall-mounted items (shower, phone, camera) are modelled against the wall:
shower/phone -> wall plane y = +0.75 (back edge of the 1.5 m tile), origin = tile floor centre;
camera -> origin at the wall mount, body sticks out towards -Y.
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
import sdf as S
from props_lib import Kit

SCR = os.environ.get('LC_SCRATCH', os.path.join(os.environ.get('TEMP', '/tmp'), 'lc_blender'))
os.makedirs(SCR, exist_ok=True)
WALL_Y = 0.75
REPORT = {}

# ------------------------------------------------------------------ materials
MATS = {
    # name: (color, rough, metal, texture)
    'Stainless': ((0.62, 0.63, 0.64), 0.30, 1.0, 'grime'),
    'BrushedSteel': ((0.55, 0.56, 0.57), 0.40, 1.0, 'grime'),
    'Chrome': ((0.80, 0.80, 0.82), 0.12, 1.0, None),
    'PaintedSteel': ((0.26, 0.31, 0.34), 0.52, 0.15, 'grime'),
    'PaintedGrey': ((0.42, 0.43, 0.43), 0.55, 0.1, 'grime'),
    'PaintedBeige': ((0.62, 0.58, 0.50), 0.55, 0.0, 'grime'),
    'DarkSteel': ((0.09, 0.09, 0.095), 0.45, 0.8, None),
    'CastIron': ((0.05, 0.05, 0.05), 0.75, 0.6, 'grime'),
    'Rust': ((0.95, 0.95, 0.95), 0.88, 0.35, 'rust'),
    'Mattress': ((0.17, 0.24, 0.34), 0.62, 0.0, 'fabric'),
    'MattressStained': ((0.30, 0.36, 0.42), 0.8, 0.0, 'stain'),
    'Foam': ((0.72, 0.60, 0.30), 0.95, 0.0, 'grime'),
    'Blanket': ((0.30, 0.30, 0.29), 0.95, 0.0, 'fabric'),
    'Pillow': ((0.74, 0.73, 0.68), 0.85, 0.0, 'fabric'),
    'Rubber': ((0.025, 0.025, 0.027), 0.80, 0.0, 'grime'),
    'Plastic': ((0.035, 0.035, 0.04), 0.45, 0.0, 'grime'),
    'PlasticGrey': ((0.22, 0.22, 0.23), 0.5, 0.0, 'grime'),
    'PlasticBeige': ((0.64, 0.60, 0.50), 0.5, 0.0, 'grime'),
    'Wood': ((0.52, 0.60, 0.74), 0.55, 0.0, 'wood'),
    'WoodDark': ((0.30, 0.32, 0.38), 0.5, 0.0, 'wood'),
    'Laminate': ((0.55, 0.80, 1.25), 0.45, 0.0, 'wood'),
    'Glass': ((0.10, 0.12, 0.13), 0.05, 0.0, None),
    'Screen': ((0.015, 0.016, 0.018), 0.12, 0.0, None),
    'Water': ((0.10, 0.13, 0.14), 0.03, 0.0, None),
    'Paper': ((0.86, 0.85, 0.80), 0.85, 0.0, 'grime'),
    'Cardboard': ((0.55, 0.42, 0.27), 0.9, 0.0, 'grime'),
    'Concrete': ((0.55, 0.54, 0.52), 0.92, 0.0, 'concrete'),
    'Brass': ((0.78, 0.60, 0.30), 0.35, 1.0, 'grime'),
    'Copper': ((0.75, 0.42, 0.28), 0.4, 1.0, 'grime'),
    'Fabric': ((0.10, 0.11, 0.13), 0.9, 0.0, 'fabric'),
    'Vinyl': ((0.10, 0.18, 0.28), 0.5, 0.0, 'fabric'),
    'RedPaint': ((0.50, 0.06, 0.04), 0.5, 0.1, 'grime'),
    'YellowPaint': ((0.80, 0.58, 0.04), 0.5, 0.1, 'grime'),
    'GreenPaint': ((0.16, 0.30, 0.20), 0.5, 0.1, 'grime'),
    'LED_Green': ((0.1, 0.9, 0.2), 0.3, 0.0, None),
    'LED_Red': ((0.9, 0.1, 0.05), 0.3, 0.0, None),
    'LED_Amber': ((1.0, 0.55, 0.05), 0.3, 0.0, None),
}
EMIT = {'LED_Green': (0.1, 1.0, 0.2, 4.0), 'LED_Red': (1.0, 0.1, 0.05, 4.0), 'LED_Amber': (1.0, 0.55, 0.05, 4.0)}


def M(name, color=None, rough=None, metal=None, texture='__', emission=None):
    """Material by name from MATS (overrides allowed, cached per scene)."""
    if name in bpy.data.materials and bpy.data.materials[name].get('_kit'):
        return bpy.data.materials[name]
    c, r, m, t = MATS.get(name, ((0.5, 0.5, 0.5), 0.5, 0.0, 'grime'))
    c = c if color is None else color
    r = r if rough is None else rough
    m = m if metal is None else metal
    t = t if texture == '__' else texture
    em = emission if emission is not None else EMIT.get(name)
    if t in CUSTOM_TEX:
        custom_tex(t)
    return K.mat(name, c, rough=r, metal=m, texture=t, emission=em)


CUSTOM_TEX = ('pegboard', 'grille', 'fur', 'dirtysteel', 'stain', 'nest')


def RP(name, color, rough=0.7):
    """Rusty / chipped paint in the given colour."""
    return M(name, color=tuple(min(1.0, c * 1.35) for c in color), rough=rough, metal=0.2, texture='rustpaint')


# ------------------------------------------------------------------ helpers
def cut(ob, cutters, solver='EXACT'):
    for c in cutters:
        m = ob.modifiers.new('cut', 'BOOLEAN')
        m.operation = 'DIFFERENCE'
        m.object = c
        try:
            m.solver = solver
        except Exception:
            pass
        bl.apply_mod(ob, m)
        bpy.data.objects.remove(c, do_unlink=True)


def cutter_box(size, loc, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    ob = K._obj_from_bm(bm, 'cutter')
    K._place(ob, loc, rot, Vector(size))
    return ob


def cutter_cyl(r, h, loc, rot=(0, 0, 0), n=16):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=r, radius2=r, depth=h)
    ob = K._obj_from_bm(bm, 'cutter')
    K._place(ob, loc, rot)
    return ob


def cutter_sphere(r, loc, scale=(1, 1, 1), n=24, rings=12):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=n, v_segments=rings, radius=r)
    ob = K._obj_from_bm(bm, 'cutter')
    K._place(ob, loc, (0, 0, 0), Vector(scale))
    return ob


def oval_lathe(k, profile, loc, material, sx=1.0, sy=1.0, n=24, rot=(0, 0, 0)):
    """Lathe with elliptical cross-section (profile [(r, z)], r scaled by sx/sy)."""
    verts, faces = [], []
    m = len(profile)
    for i in range(n):
        a = 2 * math.pi * i / n
        for r, z in profile:
            verts.append((r * math.cos(a) * sx, r * math.sin(a) * sy, z))
    for i in range(n):
        i1 = (i + 1) % n
        for j in range(m - 1):
            faces.append((i * m + j, i1 * m + j, i1 * m + j + 1, i * m + j + 1))
    return k.mesh(verts, faces, material, loc, rot)


def taper_tube(k, pts, radii, material, n=8, cap=True):
    """Tube along polyline with per-point radius."""
    pts = [Vector(p) for p in pts]
    verts, faces = [], []
    prev_n = None
    for i, p in enumerate(pts):
        if i == 0:
            t = (pts[1] - pts[0]).normalized()
        elif i == len(pts) - 1:
            t = (pts[-1] - pts[-2]).normalized()
        else:
            t = ((pts[i] - pts[i - 1]).normalized() + (pts[i + 1] - pts[i]).normalized()).normalized()
        if prev_n is None:
            a = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
            nrm = t.cross(a).normalized()
        else:
            nrm = (prev_n - t * prev_n.dot(t)).normalized()
        prev_n = nrm
        bnm = t.cross(nrm)
        for j in range(n):
            a = 2 * math.pi * j / n
            verts.append(tuple(p + (nrm * math.cos(a) + bnm * math.sin(a)) * radii[i]))
    for i in range(len(pts) - 1):
        for j in range(n):
            j1 = (j + 1) % n
            faces.append((i * n + j, i * n + j1, (i + 1) * n + j1, (i + 1) * n + j))
    if cap:
        faces.append(tuple(range(n))[::-1])
        last = (len(pts) - 1) * n
        faces.append(tuple(range(last, last + n)))
    return k.mesh(verts, faces, material)


def arc_pts(c, r, a0, a1, n, plane='xz'):
    """Points on an arc (degrees) in the given plane around centre c."""
    out = []
    for i in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * i / n)
        u, v = r * math.cos(a), r * math.sin(a)
        if plane == 'xz':
            out.append((c[0] + u, c[1], c[2] + v))
        elif plane == 'yz':
            out.append((c[0], c[1] + u, c[2] + v))
        else:
            out.append((c[0] + u, c[1] + v, c[2]))
    return out


def bend_path(pts, r=0.04, n=4):
    """Round the corners of a polyline (pipe bends)."""
    P = [Vector(p) for p in pts]
    out = [P[0]]
    for i in range(1, len(P) - 1):
        a, b, c = P[i - 1], P[i], P[i + 1]
        d1 = (b - a)
        d2 = (c - b)
        rr = min(r, d1.length * 0.45, d2.length * 0.45)
        p0 = b - d1.normalized() * rr
        p1 = b + d2.normalized() * rr
        for j in range(n + 1):
            t = j / n
            q = (1 - t) ** 2 * p0 + 2 * (1 - t) * t * b + t * t * p1
            out.append(q)
    out.append(P[-1])
    return [tuple(p) for p in out]


def rrect_path(hx, hy, r, z, cx=0.0, cy=0.0, nseg=3):
    pts = []
    for (sx, sy, a0) in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        ccx, ccy = cx + sx * (hx - r), cy + sy * (hy - r)
        for i in range(nseg + 1):
            a = math.radians(a0 + 90 * i / nseg)
            pts.append((ccx + r * math.cos(a), ccy + r * math.sin(a), z))
    pts.append(pts[0])
    return pts


def bolt(k, loc, axis='z', r=0.008, h=0.006, mat=None, n=6):
    rot = {'z': (0, 0, 0), 'y': (90, 0, 0), 'x': (0, 90, 0), '-y': (90, 0, 0)}[axis]
    return k.cyl(r, h, loc, mat, rot=rot, n=n, bevel=0.0012, seg=1)


def sdf_part(k, fn, bmin, bmax, h, tris, material, name='sdf', sym=True):
    field = S.FnField(fn)
    V, Q = S.mesh_program(field, bmin, bmax, h)
    ob = bl.mesh_from_np(name, V, Q)
    bl.clean_mesh(ob, merge=h * 0.05)
    bl.decimate(ob, tris, symmetric=sym)
    return k._add(ob, material)


def noise3(P, seed=0, freq=20.0, octaves=3, amp=1.0):
    rng = np.random.default_rng(seed)
    out = np.zeros(len(P))
    f, a = freq, amp
    for o in range(octaves):
        for _ in range(3):
            kv = rng.normal(size=3)
            kv = kv / np.linalg.norm(kv) * f
            out += np.sin(P @ kv + rng.uniform(0, 6.283)) * a / 3
        f *= 2.1
        a *= 0.5
    return out


TRI_LOG = []


class PKit(Kit):
    """Kit with cheaper default bevel segments for small bevels (keeps the tri budget down)."""

    def _add(self, ob, material):
        if os.environ.get('LC_TRIDEBUG'):
            f = sys._getframe(1)
            while f is not None and (f.f_code.co_filename != __file__ or f.f_code.co_name in (
                    'box', 'cyl', 'sphere', 'torus', 'tube', 'mesh', 'lathe', 'plane', '_add', 'sdf_part', 'oval_lathe',
                    'taper_tube', 'bolt')):
                f = f.f_back
            TRI_LOG.append((f.f_lineno if f else -1, bl.tri_count(ob)))
        return Kit._add(self, ob, material)

    def box(self, size, loc, material, rot=(0, 0, 0), bevel=0.004, seg=None, taper=None):
        if seg is None:
            seg = 1 if bevel < 0.006 else 2
        return Kit.box(self, size, loc, material, rot=rot, bevel=bevel, seg=seg, taper=taper)

    def cyl(self, r, h, loc, material, rot=(0, 0, 0), n=16, bevel=0.002, seg=None, r2=None, caps=True):
        if seg is None:
            seg = 1 if bevel < 0.004 else 2
        return Kit.cyl(self, r, h, loc, material, rot=rot, n=n, bevel=bevel, seg=seg, r2=r2, caps=caps)


def custom_tex(kind):
    """Extra tileable textures registered into the props_lib texture cache."""
    if kind in K._TEX:
        return K._TEX[kind]
    n = K.TEX_N
    x = np.arange(n)
    X, Y = np.meshgrid(x, x)
    if kind == 'pegboard':
        per = 32
        dx = (X % per) - per / 2 + 0.5
        dy = (Y % per) - per / 2 + 0.5
        hole = np.sqrt(dx * dx + dy * dy) < 5.0
        v = 0.85 + 0.15 * K.fbm(n, 1.8, 61)
        rgb = np.repeat(v[..., None], 3, axis=2) * np.array([1.0, 0.82, 0.62])
        rgb[hole] = 0.05
        img = K.image_from('T_Pegboard', rgb)
    elif kind == 'grille':
        per = 16
        hole = ((X % per) < 10) & ((Y % per) < 10)
        rgb = np.ones((n, n, 3)) * 0.85
        rgb[hole] = 0.03
        img = K.image_from('T_Grille', rgb)
    elif kind == 'dirtysteel':
        # grimy steel: vertical drip streaks, blotches and rust spots (multiplied by the material colour)
        streak = K.fbm(n, 2.2, 81, aniso=(0.25, 9.0))
        blot = K.fbm(n, 2.0, 82)
        spots = np.clip((K.fbm(n, 2.4, 83) - 0.70) * 8.0, 0, 1) * 0.85
        v = 0.95 - 0.35 * np.clip(streak - 0.45, 0, 1) * 2 - 0.15 * blot
        rgb = np.repeat(v[..., None], 3, axis=2)
        rust = np.array([0.52, 0.28, 0.13])
        rgb = rgb * (1 - spots[..., None]) + rust * spots[..., None]
        img = K.image_from('T_DirtySteel', np.clip(rgb, 0, 1))
    elif kind == 'stain':
        # fabric with yellow-brown water/sweat stains
        x_ = np.arange(n)
        Xs, Ys = np.meshgrid(x_, x_)
        weave = 0.5 + 0.25 * np.sin(Xs * 2 * math.pi / 4.0) * np.sign(np.sin(Ys * 2 * math.pi / 8.0))
        base = 0.85 + 0.08 * weave + 0.07 * K.fbm(n, 1.8, 91)
        st_ = K.fbm(n, 2.3, 92)
        ring = np.clip((st_ - 0.55) * 6, 0, 1) - 0.6 * np.clip((st_ - 0.68) * 6, 0, 1)
        stain = np.array([0.80, 0.62, 0.32])
        rgb = base[..., None] * (1 - 0.55 * ring[..., None]) + stain * 0.55 * ring[..., None] * base[..., None]
        img = K.image_from('T_Stain', np.clip(rgb, 0, 1))
    elif kind == 'nest':
        a = K.fbm(n, 1.0, 95, aniso=(1.0, 0.2))
        b = K.fbm(n, 1.0, 96, aniso=(0.2, 1.0))
        c = K.fbm(n, 1.6, 97)
        v = 0.55 + 0.45 * np.maximum(a, b) * 0.9
        rgb = np.stack([v, v * 0.88, v * 0.70], axis=2) * (0.75 + 0.25 * c[..., None])
        img = K.image_from('T_Nest', np.clip(rgb, 0, 1))
    elif kind == 'fur':
        a = K.fbm(n, 1.2, 71, aniso=(0.25, 6.0))
        b = K.fbm(n, 2.0, 72)
        v = 0.70 + 0.30 * a * 0.7 + 0.15 * b
        img = K.image_from('T_Fur', np.repeat(v[..., None], 3, axis=2))
    else:
        raise KeyError(kind)
    K._TEX[kind] = img
    return img


def recentre(ob, keep_y=False):
    """Translate geometry so the footprint centre is at the origin and min z = 0."""
    V = bl.get_verts(ob)
    lo, hi = V.min(axis=0), V.max(axis=0)
    c = Vector(((lo[0] + hi[0]) / 2, 0.0 if keep_y else (lo[1] + hi[1]) / 2, lo[2]))
    ob.data.transform(Matrix.Translation(-c))
    ob.data.update()
    return ob


def dent_fn(amount, seed, scale=0.2):
    def f(ob):
        K.jitter(ob, amount, seed=seed, scale=scale, mask=lambda V: np.clip(V[:, 2] / 0.05, 0, 1))
    return f


# ================================================================== BUNK
def bunk(junk=False):
    k = PKit('BunkRusty' if junk else 'Bunk')
    if junk:
        frame = RP('RustyPaint', (0.30, 0.34, 0.36))
        deck = M('Rust')
        mat_m = M('MattressStained')
        bolt_m = M('Rust')
    else:
        frame = M('PaintedSteel')
        deck = M('PaintedSteel')
        mat_m = M('Mattress')
        bolt_m = M('DarkSteel')
    HX, HY = 0.71, 0.35
    # legs (square tube) + floor plates
    for sx in (1, -1):
        for sy in (1, -1):
            lx, ly = sx * (HX - 0.025), sy * (HY - 0.025)
            tilt = (0, 0, 0)
            if junk and sx == 1 and sy == -1:
                tilt = (0, -4, 0)
            k.box((0.05, 0.05, 0.392), (lx, ly, 0.204), frame, rot=tilt, bevel=0.004)
            px, py = lx - sx * 0.02, ly - sy * 0.02
            k.box((0.10, 0.10, 0.008), (px, py, 0.004), frame, bevel=0.002, seg=1)
            for (bx, by) in ((0.03, -0.03), (-0.03, 0.03)):
                bolt(k, (px + bx * sx, py + by * sy, 0.010), 'z', mat=bolt_m)
    # perimeter rails (angle iron look: outer flat + lip)
    for sy in (1, -1):
        k.box((2 * HX, 0.05, 0.05), (0, sy * (HY - 0.025), 0.375), frame, bevel=0.004)
        k.box((2 * HX - 0.1, 0.03, 0.03), (0, sy * (HY - 0.025), 0.12), frame, bevel=0.003)   # lower stretcher
    for sx in (1, -1):
        k.box((0.05, 2 * HY - 0.1, 0.05), (sx * (HX - 0.025), 0, 0.375), frame, bevel=0.004)
        k.box((0.03, 2 * HY - 0.1, 0.03), (sx * (HX - 0.025), 0, 0.12), frame, bevel=0.003)
    # cross straps under the deck
    for x in (-0.35, 0.0, 0.35):
        k.box((0.04, 2 * HY - 0.1, 0.02), (x, 0, 0.383), frame, bevel=0.003)
    # deck sheet
    k.box((2 * HX - 0.02, 2 * HY - 0.02, 0.006), (0, 0, 0.397), deck, bevel=0.002, seg=1)
    # wall brackets at the back (flush with the back face), bolted to the wall
    for sx in (1, -1):
        k.box((0.14, 0.008, 0.16), (sx * (HX - 0.07), HY + 0.004, 0.33), frame, bevel=0.002, seg=1)
        for bx in (-0.045, 0.045):
            for bz in (0.28, 0.38):
                bolt(k, (sx * (HX - 0.07) + bx, HY - 0.001, bz), 'y', mat=bolt_m)
    # mattress: top surface exactly z = 0.50
    T = 0.10
    mx, my = 2 * HX - 0.06, 2 * HY - 0.06
    mz0 = 0.40 if not junk else 0.40
    mt = k.box((mx, my, T), (0, 0, mz0 + T / 2), mat_m, bevel=0.034, seg=3)
    # piping cords along top and bottom edges
    for z in (mz0 + T - 0.0103,):
        k.tube(rrect_path(mx / 2 - 0.0103, my / 2 - 0.0103, 0.026, z, nseg=3), 0.0045, mat_m, n=6)
    if junk:
        # torn patch exposing foam, sagged
        K.jitter(mt, 0.012, seed=5, scale=0.25, mask=lambda V: np.clip((V[:, 2] - 0.42) / 0.08, 0, 1))
        cut(mt, [cutter_box((0.28, 0.15, 0.10), (0.25, -0.06, 0.53), rot=(0, 0, 14)),
                 cutter_box((0.12, 0.10, 0.10), (0.36, 0.02, 0.535), rot=(0, 0, -25))])
        k.box((0.30, 0.17, 0.05), (0.26, -0.05, 0.455), M('Foam'), rot=(0, 0, 10), bevel=0.012)
        k.box((0.22, 0.05, 0.006), (0.24, -0.155, 0.505), mat_m, rot=(25, 0, 14), bevel=0.002, seg=1)  # torn flap
        # crumpled blanket heap
        def heap(P):
            c = np.array([-0.42, 0.02, 0.53])
            q = (P - c) / np.array([0.26, 0.24, 0.05])
            return (np.linalg.norm(q, axis=1) - 1.0) * 0.05 + noise3(P, 3, 14.0, 3, 0.02)
        sdf_part(k, heap, (-0.72, -0.26, 0.47), (-0.12, 0.30, 0.62), 0.008, 500, M('Blanket', color=(0.24, 0.23, 0.21)))
    else:
        # folded blanket at the foot (-X) end: three stacked folds
        bm_ = M('Blanket')
        z = 0.50
        for i, (w, d, t, rz) in enumerate(((0.40, 0.60, 0.024, 0.0), (0.39, 0.585, 0.023, 1.2), (0.38, 0.58, 0.022, -0.8))):
            k.box((w, d, t), (-0.46 + i * 0.004, 0.0, z + t / 2 - 0.002), bm_, rot=(0, 0, rz), bevel=0.0105, seg=2)
            z += t - 0.002
        # rolled fold edge on the front of the stack
        k.cyl(0.026, 0.585, (-0.46 + 0.19, 0.0, 0.5 + 0.034), bm_, rot=(90, 0, 0), n=10, bevel=0.0)
        # pillow at the +X end (superellipsoid)
        a, b, c = 0.17, 0.27, 0.06
        cen = np.array([0.50, 0.0, 0.5 + c - 0.012])

        def pillow(P):
            q = (P - cen)
            v = np.abs(q[:, 0] / a) ** 4 + np.abs(q[:, 1] / b) ** 4
            return (np.sqrt(v + (q[:, 2] / c) ** 2 * (1 + 0.6 * v)) - 1.0) * c + noise3(P, 7, 25.0, 1, 0.002)
        sdf_part(k, pillow, cen - [a + 0.01, b + 0.01, c + 0.01], cen + [a + 0.01, b + 0.01, c + 0.01], 0.006, 420,
                 M('Pillow'))
    return k.finish(uv_scale=2.0)


# ================================================================== TOILET (combo unit)
def toilet(junk=False):
    k = PKit('ToiletBroken' if junk else 'Toilet')
    st = M('Stainless') if not junk else M('StainlessDirty', color=(0.58, 0.56, 0.52), rough=0.55, metal=0.9,
                                           texture='dirtysteel')
    rust = M('Rust')
    water = M('Water') if not junk else M('WaterDirty', color=(0.16, 0.12, 0.06), rough=0.08, metal=0.0, texture=None)
    BY = 0.36   # back face (footprint centred: y in [-0.36, 0.36])
    # rear chase cabinet
    cab = k.box((0.60, 0.30, 0.88), (0, BY - 0.15, 0.44), st, bevel=0.015, seg=3)
    # sink deck (cantilevers forward over the toilet)
    deck = k.box((0.60, 0.40, 0.10), (0, BY - 0.20, 0.93), st, bevel=0.02, seg=3)
    cut(deck, [cutter_sphere(0.16, (0, BY - 0.20, 0.985), scale=(1.15, 0.85, 0.75))])
    k.cyl(0.018, 0.003, (0, BY - 0.20, 0.866), M('DarkSteel'), n=12, bevel=0.0)   # basin drain
    # rear riser with push buttons + spout
    k.box((0.60, 0.06, 0.12), (0, BY - 0.03, 1.04), st, bevel=0.012, seg=3)
    for x in (-0.09, 0.09):
        if junk and x > 0:
            k.cyl(0.016, 0.004, (x, BY - 0.061, 1.04), M('DarkSteel'), rot=(90, 0, 0), n=12, bevel=0.0)  # missing
            continue
        k.cyl(0.019, 0.012, (x, BY - 0.064, 1.04), st, rot=(90, 0, 0), n=16, bevel=0.003)
        k.cyl(0.013, 0.008, (x, BY - 0.072, 1.04), M('Chrome') if not junk else rust, rot=(90, 0, 0), n=14, bevel=0.003)
    k.box((0.03, 0.06, 0.02), (0, BY - 0.085, 1.07), st, bevel=0.008)      # spout
    k.cyl(0.006, 0.006, (0, BY - 0.11, 1.062), M('DarkSteel'), n=8, bevel=0.0)
    # toilet bowl: oval lathe, outer skirt down to the floor, integral rim, bowl interior
    prof = [(0.155, 0.0), (0.158, 0.01), (0.150, 0.06), (0.140, 0.20), (0.160, 0.30), (0.195, 0.365), (0.212, 0.395),
            (0.214, 0.410), (0.205, 0.421), (0.185, 0.424), (0.160, 0.418), (0.145, 0.405), (0.130, 0.360),
            (0.100, 0.300), (0.070, 0.255), (0.055, 0.240)]
    oval_lathe(k, prof, (0, -0.12, 0), st, sx=0.86, sy=1.12, n=28)
    k.cyl(0.075, 0.004, (0, -0.105, 0.262), water, n=16, bevel=0.0, rot=(0, 0, 0))  # water surface
    # bridge between bowl and cabinet
    k.box((0.26, 0.06, 0.34), (0, 0.055, 0.17), st, bevel=0.02, seg=2)
    # flush button on the cabinet face
    k.cyl(0.028, 0.01, (0.20, BY - 0.305, 0.70), st, rot=(90, 0, 0), n=16, bevel=0.003)
    k.cyl(0.018, 0.008, (0.20, BY - 0.312, 0.70), M('Chrome') if not junk else rust, rot=(90, 0, 0), n=14, bevel=0.003)
    # security screws on the front panel
    for x in (-0.26, 0.26):
        for z in (0.08, 0.80):
            k.cyl(0.006, 0.003, (x, BY - 0.301, z), M('DarkSteel'), rot=(90, 0, 0), n=8, bevel=0.0)
    if junk:
        # stains, cracked pipe stub, debris
        k.cyl(0.11, 0.002, (0, BY - 0.20, 0.872), M('Rust'), n=16, bevel=0.0)
        k.tube(bend_path([(-0.24, BY - 0.02, 0.04), (-0.24, BY - 0.02, 0.18), (-0.33, BY - 0.12, 0.25)], 0.03), 0.014,
               rust, n=8)
        k.box((0.07, 0.05, 0.02), (0.18, -0.48, 0.01), st, rot=(0, 0, 30), bevel=0.006)     # broken off button
        return k.finish(uv_scale=2.0, dent=dent_fn(0.012, 11))
    return k.finish(uv_scale=2.0)


# ================================================================== TABLE (canteen, 4 stools)
def table():
    k = PKit('Table')
    st = M('Stainless')
    fr = M('PaintedSteel', color=(0.20, 0.28, 0.36))
    blt = M('DarkSteel')
    # tabletop: rolled-edge disc
    prof = [(0.0, 0.725), (0.40, 0.725), (0.412, 0.718), (0.425, 0.725), (0.430, 0.738), (0.425, 0.748),
            (0.410, 0.750), (0.0, 0.750)]
    k.lathe(prof, (0, 0, 0), st, n=32)
    k.cyl(0.32, 0.02, (0, 0, 0.715), fr, n=32, bevel=0.003)       # under-plate
    # central column + flange
    k.cyl(0.055, 0.66, (0, 0, 0.385), fr, n=20, bevel=0.003)
    k.cyl(0.10, 0.03, (0, 0, 0.70), fr, n=20, r2=0.06, bevel=0.003)
    k.cyl(0.11, 0.06, (0, 0, 0.03), fr, n=20, r2=0.07, bevel=0.004)
    R = 0.555
    for ang in (0, 90, 180, 270):
        a = math.radians(ang)
        dx, dy = math.cos(a), math.sin(a)
        # arm: square tube from column to stool post near the floor
        L = R - 0.04
        k.box((L, 0.06, 0.05), (dx * (0.04 + L / 2), dy * (0.04 + L / 2), 0.045), fr, rot=(0, 0, ang), bevel=0.005)
        # floor plate under the stool post
        k.box((0.12, 0.12, 0.008), (dx * R, dy * R, 0.004), fr, rot=(0, 0, ang), bevel=0.002, seg=1)
        for o in (-1, 1):
            bolt(k, (dx * R - dy * o * 0.045 + dx * 0.045, dy * R + dx * o * 0.045 + dy * 0.045, 0.010), 'z', mat=blt)
        # post
        k.cyl(0.032, 0.36, (dx * R, dy * R, 0.25), fr, n=12, bevel=0.002)
        k.cyl(0.075, 0.02, (dx * R, dy * R, 0.42), fr, n=14, r2=0.035, bevel=0.002, rot=(180, 0, 0))
        # seat: top at z = 0.45
        sp = [(0.0, 0.415), (0.145, 0.415), (0.155, 0.420), (0.160, 0.432), (0.156, 0.445), (0.145, 0.450),
              (0.0, 0.450)]
        k.lathe(sp, (dx * R, dy * R, 0), st, n=20)
    return k.finish(uv_scale=2.0)


# ================================================================== DESK (+ monitor, keyboard, papers, chair)
def office_chair(k, cx, cy, face=90.0):
    """Swivel chair at (cx, cy) facing direction `face` (deg, 90 = +Y)."""
    pl = M('Plastic')
    fab = M('Fabric')
    chrome = M('Chrome')
    f = math.radians(face)
    fx, fy = math.cos(f), math.sin(f)
    for i in range(5):
        a = math.radians(i * 72 + 18)
        dx, dy = math.cos(a), math.sin(a)
        k.box((0.27, 0.045, 0.03), (cx + dx * 0.15, cy + dy * 0.15, 0.085), pl, rot=(0, 6, i * 72 + 18), bevel=0.005,
              taper=(0.8, 0.8))
        # caster: fork + wheel
        ex, ey = cx + dx * 0.285, cy + dy * 0.285
        k.box((0.03, 0.03, 0.03), (ex, ey, 0.058), pl, rot=(0, 0, i * 72 + 18), bevel=0.004)
        k.cyl(0.024, 0.022, (ex + dx * 0.012, ey + dy * 0.012, 0.024), pl, rot=(90, 0, i * 72 + 18 + 90), n=10,
              bevel=0.0)
    k.cyl(0.045, 0.06, (cx, cy, 0.095), pl, n=14, bevel=0.006)
    k.cyl(0.028, 0.20, (cx, cy, 0.22), pl, n=12, bevel=0.002)
    k.cyl(0.020, 0.14, (cx, cy, 0.37), chrome, n=12, bevel=0.002)
    k.box((0.22, 0.20, 0.035), (cx, cy, 0.445), pl, rot=(0, 0, face - 90), bevel=0.006)
    # seat (top ~0.50)
    k.box((0.48, 0.46, 0.07), (cx, cy, 0.485), fab, rot=(0, 0, face - 90), bevel=0.03, seg=1)
    # back support spine + backrest (behind the seat, opposite the facing)
    bx, by = cx - fx * 0.27, cy - fy * 0.27
    k.box((0.06, 0.03, 0.30), (cx - fx * 0.25, cy - fy * 0.25, 0.56), pl, rot=(-8 * 0, 0, face - 90), bevel=0.008)
    k.box((0.06, 0.20, 0.025), (cx - fx * 0.17, cy - fy * 0.17, 0.44), pl, rot=(0, 0, face - 90), bevel=0.006)
    k.box((0.45, 0.065, 0.50), (bx, by, 0.86), fab, rot=(-10, 0, face - 90), bevel=0.03, seg=1, taper=(0.88, 0.8))
    # armrests
    for s in (1, -1):
        sx, sy = -fy * s * 0.255, fx * s * 0.255
        k.box((0.025, 0.04, 0.20), (cx + sx - fx * 0.02, cy + sy - fy * 0.02, 0.56), pl, rot=(0, 0, face - 90), bevel=0.006)
        k.box((0.06, 0.25, 0.03), (cx + sx + fx * 0.01, cy + sy + fy * 0.01, 0.67), pl, rot=(0, 0, face - 90),
              bevel=0.012, seg=1)


def desk():
    k = PKit('Desk')
    top_m = M('Laminate')
    body = M('PaintedGrey', color=(0.36, 0.38, 0.38))
    pl = M('Plastic')
    W, D, H = 1.30, 0.65, 0.75
    cy = 0.30   # desk centre (chair sits at -Y), recentred at the end
    k.box((W, D, 0.03), (0, cy, H - 0.015), top_m, bevel=0.004)
    k.box((W - 0.01, D - 0.01, 0.012), (0, cy, H - 0.036), pl, bevel=0.002, seg=1)    # edge banding / sub-top
    # right pedestal with 3 drawers
    px = W / 2 - 0.21
    k.box((0.40, D - 0.04, H - 0.06), (px, cy + 0.01, (H - 0.04) / 2 + 0.0), body, bevel=0.005)
    for i, (z0, z1) in enumerate(((0.05, 0.32), (0.34, 0.52), (0.54, 0.70))):
        k.box((0.37, 0.02, z1 - z0 - 0.01), (px, cy - D / 2 + 0.015, (z0 + z1) / 2), body, bevel=0.004)
        hz = z1 - 0.05
        k.box((0.12, 0.012, 0.012), (px, cy - D / 2 - 0.012, hz), M('BrushedSteel'), bevel=0.004)
        k.box((0.05, 0.004, 0.018), (px, cy - D / 2 + 0.004, z1 - 0.025 - 0.035), M('PaintedBeige'), bevel=0.001,
              seg=1)  # label holder
    # left panel leg + modesty panel
    k.box((0.03, D - 0.04, H - 0.04), (-W / 2 + 0.03, cy + 0.01, (H - 0.04) / 2), body, bevel=0.005)
    k.box((W - 0.46, 0.02, 0.40), (-0.18, cy + D / 2 - 0.05, 0.47), body, bevel=0.004)
    for x in (-W / 2 + 0.03, px - 0.15, px + 0.15):
        k.box((0.05, 0.05, 0.01), (x, cy - D / 2 + 0.06, 0.005), pl, bevel=0.003, seg=1)   # glides
        k.box((0.05, 0.05, 0.01), (x, cy + D / 2 - 0.06, 0.005), pl, bevel=0.003, seg=1)
    # monitor
    mx, my = -0.12, cy + 0.17
    k.box((0.22, 0.17, 0.012), (mx, my + 0.02, H + 0.006), pl, bevel=0.005)
    k.box((0.05, 0.025, 0.20), (mx, my + 0.05, H + 0.11), pl, bevel=0.008)
    k.box((0.54, 0.035, 0.33), (mx, my, H + 0.30), pl, rot=(-6, 0, 0), bevel=0.008)
    k.box((0.51, 0.004, 0.29), (mx, my - 0.0185, H + 0.31), M('Screen'), rot=(-6, 0, 0), bevel=0.001, seg=1)
    k.cyl(0.003, 0.003, (mx + 0.24, my - 0.02, H + 0.148), M('LED_Green'), rot=(90 - 6, 0, 0), n=8, bevel=0.0)
    # keyboard (base + key rows) and mouse
    kx, ky = -0.12, cy - 0.12
    k.box((0.44, 0.15, 0.018), (kx, ky, H + 0.009), pl, rot=(3, 0, 0), bevel=0.004)
    for r in range(5):
        y = ky - 0.055 + r * 0.026
        k.box((0.41, 0.020, 0.008), (kx, y, H + 0.020 + r * 0.0014), M('PlasticGrey'), rot=(3, 0, 0), bevel=0.0)
    k.sphere(0.03, (0.18, cy - 0.12, H + 0.008), pl, n=12, rings=6, scale=(0.65, 1.0, 0.45))
    k.box((0.22, 0.19, 0.003), (0.18, cy - 0.11, H + 0.0015), M('Fabric'), bevel=0.001, seg=1)  # mouse pad
    # paper stack + loose sheets, a mug, a pen
    paper = M('Paper')
    for i in range(4):
        k.box((0.21, 0.297, 0.004), (-0.48 + i * 0.002, cy - 0.02, H + 0.002 + i * 0.004), paper, rot=(0, 0, 4 - i * 2.2),
              bevel=0.0)
    k.box((0.21, 0.297, 0.002), (0.38, cy - 0.12 + 0.18, H + 0.001), paper, rot=(0, 0, -14), bevel=0.0, seg=1)
    k.box((0.21, 0.297, 0.002), (0.45, cy + 0.10, H + 0.003), paper, rot=(0, 0, 7), bevel=0.0, seg=1)
    mug = M('PlasticBeige', color=(0.75, 0.73, 0.68), rough=0.25)
    k.lathe([(0.0, 0.0), (0.036, 0.0), (0.04, 0.005), (0.041, 0.095), (0.037, 0.095), (0.036, 0.012), (0.0, 0.012)],
            (0.42, cy + 0.24, H), mug, n=12)
    k.torus(0.025, 0.006, (0.465, cy + 0.24, H + 0.05), mug, rot=(90, 0, 0), n=10, m=6)
    k.cyl(0.004, 0.14, (0.30, cy - 0.02, H + 0.004), M('BluePlastic', color=(0.05, 0.15, 0.55), rough=0.4,
                                                       texture=None), rot=(0, 90, 30), n=6, bevel=0.0)
    # office chair in front (faces the desk, +Y)
    office_chair(k, -0.12, -0.33, face=90)
    ob = k.finish(uv_scale=2.0)
    return recentre(ob)


# ================================================================== SHOWER (wall at y = +0.75)
def shower(junk=False):
    k = PKit('ShowerBroken' if junk else 'Shower')
    pipe = M('Chrome') if not junk else M('Rust')
    st = M('Stainless') if not junk else M('StainlessDirty', color=(0.58, 0.56, 0.52), rough=0.55, metal=0.9,
                                           texture='dirtysteel')
    dark = M('DarkSteel')
    Wy = WALL_Y
    py = Wy - 0.045      # pipe centreline (45 mm off the wall)
    R = 0.013
    # valve: stainless back plate + push-button metering valve
    k.box((0.20, 0.008, 0.28), (0, Wy - 0.004, 1.15), st, bevel=0.003, seg=1)
    for x in (-0.08, 0.08):
        for z in (1.03, 1.27):
            k.cyl(0.006, 0.003, (x, Wy - 0.009, z), dark, rot=(90, 0, 0), n=8, bevel=0.0)
    k.cyl(0.045, 0.03, (0, Wy - 0.023, 1.12), st, rot=(90, 0, 0), n=20, bevel=0.006)
    if not junk:
        k.cyl(0.028, 0.03, (0, Wy - 0.05, 1.12), pipe, rot=(90, 0, 0), n=18, bevel=0.006)
    else:
        k.cyl(0.020, 0.01, (0, Wy - 0.041, 1.12), M('Rust'), rot=(90, 0, 0), n=12, bevel=0.0)
    # supply pipe: valve body -> up the wall -> arm -> head
    k.box((0.05, 0.05, 0.05), (0, py, 1.22), pipe if not junk else M('Rust'), bevel=0.008)
    if not junk:
        path = bend_path([(0, py, 1.24), (0, py, 2.02), (0, Wy - 0.30, 2.02), (0, Wy - 0.33, 1.97)], 0.05, 5)
        k.tube(path, R, pipe, n=10)
        hx, hy, hz = 0, Wy - 0.335, 1.955
    else:
        # bent pipe, head torn off and lying on the floor
        path = bend_path([(0, py, 1.24), (0, py, 1.90), (0.02, Wy - 0.14, 2.0), (0.08, Wy - 0.22, 1.93)], 0.05, 5)
        k.tube(path, R, pipe, n=10)
        k.cyl(R * 1.25, 0.02, (0.08, Wy - 0.225, 1.925), M('Rust'), rot=(40, 0, 30), n=10, bevel=0.0)
        hx, hy, hz = 0.25, 0.35, 0.105
    # wall clamps
    for z in (1.55, 1.92):
        k.box((0.06, 0.012, 0.03), (0, Wy - 0.006, z), st, bevel=0.003)
        k.box((0.035, 0.05, 0.025), (0, py + 0.005, z), st, bevel=0.006)
    k.cyl(0.03, 0.01, (0, Wy - 0.005, 1.24), st, rot=(90, 0, 0), n=16, bevel=0.003)
    # vandal-resistant shower head
    head_rot = (0, 0, 0) if not junk else (80, 0, 30)
    hp = [(0.0, 0.05), (0.018, 0.05), (0.020, 0.035), (0.040, 0.012), (0.050, 0.004), (0.050, 0.0), (0.0, 0.0)]
    hd = k.lathe(hp, (hx, hy, hz - 0.05), pipe if not junk else st, n=20, rot=head_rot)
    if not junk:
        for i in range(12):
            a = 2 * math.pi * i / 12
            for rr in (0.018, 0.034):
                if rr < 0.02 and i % 2:
                    continue
                k.cyl(0.0025, 0.002, (hx + rr * math.cos(a), hy + rr * math.sin(a), hz - 0.0505), dark, n=6, bevel=0.0)
    # soap shelf
    k.box((0.16, 0.10, 0.012), (0.32, Wy - 0.05, 1.05), st, bevel=0.004)
    k.box((0.16, 0.012, 0.05), (0.32, Wy - 0.006, 1.065), st, bevel=0.003)
    # floor drain (square grate, nearly flush with the floor)
    dy = 0.25
    k.box((0.18, 0.18, 0.004), (0, dy, 0.002), st, bevel=0.0015, seg=1)
    k.box((0.14, 0.14, 0.002), (0, dy, 0.004), dark if not junk else M('Rust'), bevel=0.0, seg=1)
    for i in range(7):
        k.box((0.012, 0.14, 0.003), (-0.06 + i * 0.02, dy, 0.0055), st, bevel=0.001, seg=1)
    if junk:
        # clog of hair/sludge, puddle stain, broken valve plate screw
        k.cyl(0.10, 0.0015, (0.02, dy + 0.02, 0.006), M('Sludge', color=(0.07, 0.06, 0.04), rough=0.15,
                                                       texture='grime'), n=16, bevel=0.0)
        return k.finish(uv_scale=2.0, dent=dent_fn(0.006, 3, 0.15))
    return k.finish(uv_scale=2.0)


# ================================================================== STOVE (industrial 4-burner range)
def stove(junk=False):
    k = PKit('StoveBroken' if junk else 'Stove')
    if junk:
        st = M('StainlessDirty', color=(0.58, 0.56, 0.52), rough=0.55, metal=0.85, texture='dirtysteel')
        ci = M('Rust')
    else:
        st = M('Stainless')
        ci = M('CastIron')
    pl = M('Plastic')
    W, D = 0.90, 0.78
    fy = -D / 2
    # main body on legs
    body = k.box((W, D - 0.06, 0.70), (0, 0.03, 0.15 + 0.35), st, bevel=0.006)
    if junk:
        cut(body, [cutter_box((0.74, 0.62, 0.42), (0, fy + 0.06 + 0.31 - 0.04, 0.45))])
    # front control manifold (slanted)
    k.box((W, 0.08, 0.13), (0, fy + 0.04, 0.80), st, rot=(-8, 0, 0), bevel=0.006)
    knobs = [-0.33, -0.165, 0.0, 0.165, 0.33]
    for i, x in enumerate(knobs):
        if junk and i in (1, 4):
            k.cyl(0.006, 0.02, (x, fy - 0.005, 0.80), M('Rust'), rot=(98, 0, 0), n=6, bevel=0.0)
            continue
        k.cyl(0.026, 0.030, (x, fy - 0.012, 0.80), pl, rot=(98, 0, 0), n=14, bevel=0.003)
        k.box((0.006, 0.012, 0.03), (x, fy - 0.028, 0.81), pl, rot=(-8, 0, 0), bevel=0.002, seg=1)
        k.cyl(0.032, 0.002, (x, fy - 0.0005, 0.80), M('Chrome'), rot=(98, 0, 0), n=16, bevel=0.0)
    # cooktop: drip tray + raised burner box
    k.box((W, D, 0.03), (0, 0, 0.875), st, bevel=0.006)
    k.box((W - 0.04, D - 0.12, 0.012), (0, 0.02, 0.892), M('DarkSteel'), bevel=0.003, seg=1)
    # burners
    for bx in (-0.21, 0.21):
        for by in (-0.15, 0.17):
            if junk and bx > 0 and by > 0:
                continue
            k.cyl(0.075, 0.012, (bx, by, 0.902), ci, n=16, bevel=0.0)
            k.cyl(0.055, 0.016, (bx, by, 0.912), ci, n=14, bevel=0.0)
            k.cyl(0.032, 0.008, (bx, by, 0.922), M('Brass') if not junk else ci, n=12, bevel=0.0)
    # cast iron grates (2 sections)
    for i, gx in enumerate((-0.21, 0.21)):
        if junk and i == 1:
            # one grate knocked off, lying tilted against the side
            g_rot, gloc = (0, 70, 0), (W / 2 + 0.06, 0.0, 0.25)
        else:
            g_rot, gloc = (0, 0, 0), (gx, 0.01, 0.94)
        parts = []
        for j in range(4):
            parts.append(k.box((0.42, 0.018, 0.022), (0, -0.27 + j * 0.18, 0), ci, bevel=0.003, seg=1))
        for j in range(4):
            parts.append(k.box((0.018, 0.56, 0.022), (-0.195 + j * 0.13, 0, 0), ci, bevel=0.003, seg=1))
        for p in parts:
            p.data.transform(Matrix.Translation(gloc) @ Euler([math.radians(a) for a in g_rot], 'XYZ').to_matrix().to_4x4())
    # back riser + high shelf
    k.box((W, 0.10, 0.35), (0, D / 2 - 0.05, 0.89 + 0.175), st, bevel=0.006)
    k.box((W, 0.26, 0.025), (0, D / 2 - 0.13, 1.25), st, bevel=0.005)
    k.box((W - 0.06, 0.004, 0.04), (0, D / 2 - 0.10 - 0.002, 1.10), M('DarkSteel'), bevel=0.001, seg=1)  # vent slot
    # oven door
    door_rot = (0, 0, 0)
    dpiv = Vector((0, fy - 0.015, 0.20))
    door_parts = []
    door_parts.append(k.box((0.82, 0.03, 0.50), (0, fy - 0.015, 0.45), st, bevel=0.008))
    door_parts.append(k.box((0.46, 0.006, 0.20), (0, fy - 0.031, 0.50), M('Glass'), bevel=0.003, seg=1))
    door_parts.append(k.tube(bend_path([(-0.33, fy - 0.03, 0.66), (-0.33, fy - 0.075, 0.66), (0.33, fy - 0.075, 0.66),
                                        (0.33, fy - 0.03, 0.66)], 0.02, 3), 0.011, M('Chrome') if not junk else ci, n=10))
    if junk:
        # door hanging open on one hinge
        R = (Matrix.Translation(dpiv) @ Euler((math.radians(32), math.radians(-4), 0), 'XYZ').to_matrix().to_4x4()
             @ Matrix.Translation(-dpiv))
        for p in door_parts:
            p.data.transform(R)
        k.box((0.80, 0.60, 0.012), (0, 0.04, 0.24), M('DarkSteel'), bevel=0.002, seg=1)   # oven floor visible
    # kick plate + legs with bullet feet
    k.box((W - 0.04, 0.02, 0.06), (0, fy + 0.03, 0.175), st, bevel=0.003, seg=1)
    for sx in (-1, 1):
        for sy in (-1, 1):
            lx, ly = sx * (W / 2 - 0.06), sy * (D / 2 - 0.08)
            if junk and sx == 1 and sy == -1:
                k.cyl(0.022, 0.07, (lx, ly, 0.035), st, n=12, bevel=0.003)   # broken shorter leg -> tilts
                k.box((0.05, 0.05, 0.08), (lx, ly, 0.11), M('Brick', color=(0.45, 0.20, 0.13), rough=0.9,
                                                          texture='concrete'), bevel=0.004)
                continue
            k.cyl(0.022, 0.15, (lx, ly, 0.075), st, n=10, bevel=0.0)
            k.cyl(0.028, 0.02, (lx, ly, 0.01), st, n=12, r2=0.02, bevel=0.003)
    if junk:
        return k.finish(uv_scale=2.0, dent=dent_fn(0.01, 21))
    return k.finish(uv_scale=2.0)


# ================================================================== FRIDGE (2-door reach-in, ~1.93 m)
def fridge():
    k = PKit('Fridge')
    st = M('Stainless')
    dk = M('DarkSteel')
    W, D = 1.30, 0.78
    fy = -D / 2
    z0, z1 = 0.12, 1.76
    k.box((W, D - 0.02, z1 - z0), (0, 0.01, (z0 + z1) / 2), st, bevel=0.006)
    # top compressor housing with louvre grille
    k.box((W, D - 0.04, 0.17), (0, 0.02, z1 + 0.085), st, bevel=0.006)
    k.box((W - 0.30, 0.01, 0.11), (-0.10, fy + 0.01, z1 + 0.085), dk, bevel=0.002, seg=1)
    for i in range(7):
        k.box((W - 0.31, 0.02, 0.008), (-0.10, fy + 0.002, z1 + 0.04 + i * 0.015), st, rot=(30, 0, 0), bevel=0.002,
              seg=1)
    # digital thermometer display
    k.box((0.14, 0.012, 0.06), (W / 2 - 0.12, fy + 0.008, z1 + 0.085), dk, bevel=0.003, seg=1)
    k.box((0.07, 0.004, 0.025), (W / 2 - 0.13, fy + 0.001, z1 + 0.09), M('LED_Red'), bevel=0.0, seg=1)
    k.cyl(0.004, 0.004, (W / 2 - 0.075, fy + 0.001, z1 + 0.09), M('LED_Green'), rot=(90, 0, 0), n=8, bevel=0.0)
    # doors
    dw = (W - 0.03) / 2
    for s in (-1, 1):
        cx = s * (dw / 2 + 0.005)
        k.box((dw - 0.01, 0.045, z1 - z0 - 0.08), (cx, fy - 0.02, (z0 + z1) / 2 + 0.01), st, bevel=0.008)
        k.box((dw - 0.05, 0.004, z1 - z0 - 0.12), (cx, fy - 0.043, (z0 + z1) / 2 + 0.01), st, bevel=0.002, seg=1)  # gasket line
        # vertical pull handle near the centre seam
        hx = cx - s * (dw / 2 - 0.06)
        k.tube(bend_path([(hx, fy - 0.045, 1.25), (hx, fy - 0.09, 1.25), (hx, fy - 0.09, 0.85), (hx, fy - 0.045, 0.85)],
                         0.025, 3), 0.013, M('Chrome'), n=10)
        # hinges at the outer edge
        for z in (z0 + 0.12, z1 - 0.12):
            k.box((0.03, 0.05, 0.09), (s * (W / 2 - 0.012), fy - 0.015, z), dk, bevel=0.005)
        # lock cylinder
        k.cyl(0.011, 0.01, (cx - s * (dw / 2 - 0.06), fy - 0.045, 1.38), M('Chrome'), rot=(90, 0, 0), n=10, bevel=0.002)
    # kick plate + casters
    k.box((W - 0.04, 0.02, 0.08), (0, fy + 0.04, z0 + 0.04), dk, bevel=0.002, seg=1)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (W / 2 - 0.07), sy * (D / 2 - 0.08)
            k.box((0.08, 0.08, 0.012), (x, y, 0.114), dk, bevel=0.002, seg=1)
            k.box((0.05, 0.035, 0.05), (x, y, 0.08), dk, bevel=0.004)
            k.cyl(0.04, 0.03, (x, y, 0.04), M('Rubber'), rot=(0, 90, 0), n=14, bevel=0.006)
    return k.finish(uv_scale=2.0)


# ================================================================== MEDBED (hospital bed, long axis X)
def medbed():
    k = PKit('MedBed')
    fr = M('PaintedSteel', color=(0.70, 0.71, 0.72), rough=0.4)
    shroud = M('PlasticBeige', color=(0.78, 0.77, 0.74))
    chrome = M('Chrome')
    vinyl = M('Vinyl', color=(0.20, 0.36, 0.48))
    sheet = M('Sheet', color=(0.82, 0.84, 0.84), rough=0.9, texture='fabric')
    blanket = M('Blanket', color=(0.42, 0.55, 0.58))
    L, Wd = 1.38, 0.80
    # casters
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (L / 2 - 0.10), sy * (Wd / 2 - 0.12)
            k.cyl(0.05, 0.035, (x, y, 0.05), M('PlasticGrey'), rot=(90, 0, 0), n=14, bevel=0.005, seg=1)
            k.box((0.06, 0.05, 0.07), (x - 0.02 * sx, y, 0.09), M('PlasticGrey'), bevel=0.005)
            k.cyl(0.012, 0.06, (x - 0.02 * sx, y, 0.15), chrome, n=8)
    # base frame + shroud
    for sy in (-1, 1):
        k.box((L - 0.16, 0.05, 0.05), (0, sy * (Wd / 2 - 0.12), 0.20), fr, bevel=0.005)
    for sx in (-1, 1):
        k.box((0.05, Wd - 0.20, 0.05), (sx * (L / 2 - 0.10), 0, 0.20), fr, bevel=0.005)
    k.box((L - 0.40, Wd - 0.34, 0.10), (0, 0, 0.26), shroud, bevel=0.03, seg=2)
    # lift columns
    for sx in (-1, 1):
        k.box((0.09, 0.22, 0.24), (sx * 0.40, 0, 0.40), shroud, bevel=0.02, seg=2)
    # upper frame
    for sy in (-1, 1):
        k.box((L - 0.04, 0.04, 0.05), (0, sy * (Wd / 2 - 0.04), 0.50), fr, bevel=0.005)
    for sx in (-1, 1):
        k.box((0.04, Wd - 0.08, 0.05), (sx * (L / 2 - 0.02), 0, 0.50), fr, bevel=0.005)
    k.box((L - 0.08, Wd - 0.10, 0.01), (0, 0, 0.53), fr, bevel=0.002)
    # mattress: flat foot/seat part + raised backrest (head at +X)
    hinge = 0.10
    T = 0.12
    k.box((hinge + L / 2 - 0.06, Wd - 0.10, T), ((hinge - L / 2 + 0.06) / 2, 0, 0.535 + T / 2), vinyl, bevel=0.035,
          seg=2)
    bl_ = L / 2 - 0.08 - hinge
    piv = Vector((hinge, 0, 0.535))
    Rb = Matrix.Translation(piv) @ Euler((0, math.radians(-28), 0), 'XYZ').to_matrix().to_4x4() @ Matrix.Translation(-piv)
    back_parts = [
        k.box((bl_, Wd - 0.10, T), (hinge + bl_ / 2 + 0.005, 0, 0.535 + T / 2), vinyl, bevel=0.035, seg=2),
        k.box((bl_, Wd - 0.12, 0.012), (hinge + bl_ / 2 + 0.005, 0, 0.53), fr, bevel=0.003),
        k.box((0.30, 0.50, 0.09), (hinge + bl_ - 0.17, 0, 0.535 + T + 0.04), M('Pillow'), bevel=0.04, seg=2),
    ]
    for p in back_parts:
        p.data.transform(Rb)
    # sheet + folded blanket on the foot part
    k.box((0.80, Wd - 0.08, 0.012), (-0.30, 0, 0.535 + T + 0.004), sheet, bevel=0.005)
    k.box((0.34, Wd - 0.06, 0.05), (-0.48, 0, 0.535 + T + 0.03), blanket, bevel=0.02, seg=2)
    # head board (+X) and foot board (-X)
    k.box((0.045, Wd + 0.02, 0.50), (L / 2 - 0.02, 0, 0.78), shroud, bevel=0.02, seg=2)
    k.box((0.05, Wd - 0.08, 0.06), (L / 2 - 0.02, 0, 1.02), shroud, bevel=0.025, seg=2)
    k.box((0.045, Wd + 0.02, 0.32), (-L / 2 + 0.02, 0, 0.70), shroud, bevel=0.02, seg=2)
    k.box((0.012, 0.22, 0.28), (-L / 2 - 0.008, 0.18, 0.70), M('Clipboard', color=(0.40, 0.45, 0.55), rough=0.6,
                                                              texture='wood'), bevel=0.003)
    k.box((0.004, 0.19, 0.24), (-L / 2 - 0.015, 0.18, 0.69), M('Paper'), bevel=0.0)
    # side rails (head half, tube frames) on both sides
    for sy in (-1, 1):
        y = sy * (Wd / 2 + 0.015)
        x0, x1 = 0.05, L / 2 - 0.10
        k.tube(bend_path([(x0, y, 0.56), (x0, y, 0.86), (x1, y, 0.86), (x1, y, 0.56)], 0.05, 4), 0.012, chrome, n=8)
        k.tube([(x0, y, 0.72), (x1, y, 0.72)], 0.009, chrome, n=8)
        for x in (x0 + 0.18, x0 + 0.36):
            k.tube([(x, y, 0.56), (x, y, 0.86)], 0.008, chrome, n=6)
        k.box((0.06, 0.03, 0.06), (x0 + 0.03, y - sy * 0.02, 0.53), fr, bevel=0.005)
        k.box((0.06, 0.03, 0.06), (x1 - 0.03, y - sy * 0.02, 0.53), fr, bevel=0.005)
    # IV pole at the head corner
    px, py = L / 2 - 0.05, -(Wd / 2 - 0.02)
    k.cyl(0.011, 1.40, (px, py, 0.52 + 0.70), chrome, n=8)
    k.cyl(0.018, 0.08, (px, py, 0.53), fr, n=10, bevel=0.004)
    for a in (0, 90, 180, 270):
        ar = math.radians(a)
        k.tube([(px, py, 1.90), (px + 0.06 * math.cos(ar), py + 0.06 * math.sin(ar), 1.90),
                (px + 0.07 * math.cos(ar), py + 0.07 * math.sin(ar), 1.93)], 0.005, chrome, n=6)
    ob = k.finish(uv_scale=2.0)
    return recentre(ob)


# ================================================================== GENERATOR (diesel genset)
def generator(junk=False):
    k = PKit('GeneratorBroken' if junk else 'Generator')
    if junk:
        paint = RP('RustyYellow', (0.55, 0.40, 0.06))
        dark = M('Rust')
        base = RP('RustyBase', (0.12, 0.12, 0.12))
        alt = RP('RustyGrey', (0.25, 0.26, 0.27))
    else:
        paint = M('YellowPaint')
        dark = M('DarkSteel')
        base = M('PaintedSteel', color=(0.08, 0.08, 0.085), rough=0.5)
        alt = M('PaintedGrey', color=(0.22, 0.23, 0.24))
    blk = M('CastIron')
    rub = M('Rubber')
    muff = M('Muffler', color=(0.20, 0.17, 0.15), rough=0.8, metal=0.5, texture='rust') if not junk else M('Rust')
    L, Dp = 1.40, 0.72
    # skid rails + fuel tank base
    for sy in (-1, 1):
        k.box((L, 0.08, 0.10), (0, sy * (Dp / 2 - 0.04), 0.05), base, bevel=0.004)
    k.box((L - 0.10, Dp - 0.12, 0.20), (0, 0, 0.12), base, bevel=0.012, seg=1)
    k.cyl(0.04, 0.03, (0.50, -0.18, 0.235), M('Chrome') if not junk else dark, n=12, bevel=0.004)
    for x in (-0.55, 0.55):
        k.box((0.12, 0.03, 0.02), (x, -Dp / 2 + 0.005, 0.12), paint, bevel=0.002)  # lift lugs
    # anti-vibration mounts
    for x in (-0.45, -0.05, 0.25, 0.55):
        for sy in (-1, 1):
            k.cyl(0.03, 0.04, (x, sy * 0.22, 0.24), rub, n=6, bevel=0.0)
    # radiator (-X end) with fan guard
    rx = -L / 2 + 0.07
    k.box((0.10, Dp - 0.10, 0.70), (rx, 0, 0.62), dark, bevel=0.008)
    custom_tex('grille')
    k.box((0.012, Dp - 0.18, 0.60), (rx - 0.052, 0, 0.62), M('Radiator', color=(0.12, 0.12, 0.12), rough=0.6, metal=0.6,
                                                             texture='grille'), bevel=0.0)
    k.cyl(0.04, 0.10, (rx + 0.06, 0, 0.98), dark, n=12, bevel=0.004)          # filler neck
    k.cyl(0.05, 0.02, (rx + 0.06, 0, 1.03), M('Chrome') if not junk else dark, n=12, bevel=0.004)
    k.torus(0.26, 0.008, (rx + 0.08, 0, 0.62), dark, rot=(0, 90, 0), n=20, m=4)
    # engine block + oil pan + head + valve cover
    ex0, ex1 = -0.56, 0.12
    ecx = (ex0 + ex1) / 2
    k.box((ex1 - ex0, 0.36, 0.36), (ecx, 0, 0.48), paint, bevel=0.015, seg=1)
    k.box((ex1 - ex0 - 0.04, 0.42, 0.12), (ecx, 0, 0.30), paint, bevel=0.015, seg=1)
    k.box((ex1 - ex0 - 0.04, 0.30, 0.12), (ecx, 0, 0.72), paint, bevel=0.012, seg=1)
    k.box((ex1 - ex0 - 0.10, 0.22, 0.08), (ecx, 0, 0.82), paint if junk else M('RedPaint'), bevel=0.03, seg=1)
    # pulleys + belt on the radiator side
    k.cyl(0.08, 0.03, (ex0 - 0.02, 0, 0.62), dark, rot=(0, 90, 0), n=16, bevel=0.0)
    k.cyl(0.05, 0.03, (ex0 - 0.02, 0, 0.36), dark, rot=(0, 90, 0), n=12, bevel=0.0)
    k.tube([(ex0 - 0.02, 0.08, 0.62), (ex0 - 0.02, 0.05, 0.36)], 0.008, rub, n=6)
    k.tube([(ex0 - 0.02, -0.08, 0.62), (ex0 - 0.02, -0.05, 0.36)], 0.008, rub, n=6)
    # intake side (-Y): manifold, air filter canister, oil filter, fuel filter, dipstick
    k.box((ex1 - ex0 - 0.12, 0.06, 0.08), (ecx, -0.21, 0.70), dark, bevel=0.01)
    if not junk:
        k.cyl(0.10, 0.28, (ecx + 0.05, -0.24, 0.98), M('DarkSteel'), rot=(0, 90, 0), n=16, bevel=0.008, seg=1)
        k.tube(bend_path([(ecx - 0.08, -0.24, 0.98), (ecx - 0.16, -0.24, 0.98), (ecx - 0.16, -0.22, 0.74)], 0.05),
               0.035, rub, n=10)
    else:
        k.cyl(0.10, 0.28, (0.25, -0.50, 0.10), M('Rust'), rot=(0, 90, 20), n=18, bevel=0.01)   # fallen off
    k.cyl(0.045, 0.12, (ecx - 0.10, -0.22, 0.40), M('Chrome') if not junk else dark, rot=(90, 0, 0), n=12, bevel=0.006)
    k.cyl(0.035, 0.10, (ecx + 0.15, -0.21, 0.45), M('RedPaint') if not junk else dark, rot=(90, 0, 0), n=12, bevel=0.005)
    k.tube([(ecx + 0.22, -0.18, 0.54), (ecx + 0.22, -0.20, 0.66), (ecx + 0.24, -0.20, 0.70)], 0.006, paint, n=6)
    # exhaust side (+Y): manifold -> turbo -> pipe -> muffler on top
    k.box((ex1 - ex0 - 0.12, 0.06, 0.07), (ecx, 0.21, 0.66), blk, bevel=0.01)
    k.cyl(0.07, 0.10, (ex1 - 0.05, 0.27, 0.70), blk, rot=(90, 0, 0), n=12, bevel=0.008, seg=1)       # turbo
    mz = 1.05
    if not junk:
        k.tube(bend_path([(ex1 - 0.05, 0.27, 0.77), (ex1 - 0.05, 0.27, mz), (0.0, 0.27, mz)], 0.06), 0.04, blk, n=10)
    else:
        k.tube(bend_path([(ex1 - 0.05, 0.27, 0.77), (ex1 - 0.05, 0.27, 0.92), (0.0, 0.30, 0.84)], 0.06), 0.04, muff, n=10)
    k.cyl(0.11, 0.50, (-0.25, 0.25, mz), muff, rot=(0, 90, 0), n=16, bevel=0.015, seg=1)
    for x in (-0.40, -0.10):
        k.box((0.04, 0.04, mz - 0.78), (x, 0.25, (mz + 0.78) / 2 - 0.08), dark, bevel=0.004)
    k.tube(bend_path([(-0.52, 0.25, mz), (-0.58, 0.25, mz), (-0.58, 0.25, mz + 0.12)], 0.04), 0.035, muff, n=10)
    # alternator (+X end)
    ax0, ax1 = 0.14, 0.62
    k.cyl(0.25, ax1 - ax0, ((ax0 + ax1) / 2, 0, 0.50), alt, rot=(0, 90, 0), n=20, bevel=0.015, seg=1)
    k.cyl(0.27, 0.05, (ax0 + 0.02, 0, 0.50), alt, rot=(0, 90, 0), n=20, bevel=0.008, seg=1)
    for i in range(6):
        k.box((0.30, 0.012, 0.03), ((ax0 + ax1) / 2 + 0.03, -0.25, 0.42 + i * 0.03), dark, bevel=0.0)  # vents
    k.box((0.10, 0.36, 0.12), (ax1 - 0.08, 0, 0.30), alt, bevel=0.01)
    # control panel on top of the alternator, facing front
    cpx = (ax0 + ax1) / 2
    k.box((0.40, 0.18, 0.30), (cpx, 0.02, 0.92), alt, bevel=0.01)
    k.box((0.04, 0.10, 0.16), (cpx, 0.02, 0.70), alt, bevel=0.006)
    k.box((0.36, 0.01, 0.26), (cpx, -0.075, 0.92), M('PanelFace', color=(0.15, 0.16, 0.17), rough=0.5), bevel=0.003)
    if not junk:
        for gx in (-0.11, 0.0, 0.11):
            k.cyl(0.035, 0.012, (cpx + gx, -0.083, 0.98), M('Chrome'), rot=(90, 0, 0), n=14, bevel=0.0)
            k.cyl(0.028, 0.004, (cpx + gx, -0.090, 0.98), M('GaugeFace', color=(0.92, 0.92, 0.88), rough=0.3,
                                                             texture=None), rot=(90, 0, 0), n=16, bevel=0.0)
        k.box((0.09, 0.006, 0.03), (cpx - 0.08, -0.083, 0.88), M('LED_Green'), bevel=0.0)
        k.cyl(0.022, 0.02, (cpx + 0.10, -0.088, 0.87), M('RedPaint'), rot=(90, 0, 0), n=12, bevel=0.0)   # E-stop
        k.cyl(0.010, 0.03, (cpx + 0.02, -0.088, 0.87), M('Plastic'), rot=(90, 0, 0), n=10, bevel=0.003)
    else:
        k.box((0.36, 0.012, 0.26), (cpx - 0.02, -0.16, 0.86), alt, rot=(55, 0, 8), bevel=0.003)   # door hanging open
        for i, cm in enumerate(('RedPaint', 'YellowPaint', 'Plastic')):
            x = cpx - 0.08 + i * 0.07
            k.tube([(x, -0.07, 0.86), (x + 0.01, -0.12, 0.80), (x - 0.02, -0.15, 0.70), (x + 0.02, -0.16, 0.62)], 0.004,
                   M(cm), n=5)
        k.cyl(0.25, 0.002, (-0.15, -0.20, 0.001), M('Oil', color=(0.01, 0.01, 0.01), rough=0.05, metal=0.0,
                                                     texture=None), n=20, bevel=0.0)
        return k.finish(uv_scale=2.0, dent=dent_fn(0.01, 31))
    return k.finish(uv_scale=2.0)


# ================================================================== TV on a low stand
def tv():
    k = PKit('TV')
    wood = M('WoodDark')
    pl = M('Plastic')
    W, D, H = 1.20, 0.40, 0.45
    k.box((W, D, 0.03), (0, 0, H - 0.015), wood, bevel=0.004)
    k.box((W, D, 0.025), (0, 0, 0.06), wood, bevel=0.004)
    for x in (-W / 2 + 0.0125, W / 2 - 0.0125, -0.20, 0.20):
        k.box((0.025, D, H - 0.06), (x, 0, (H + 0.05) / 2), wood, bevel=0.003)
    k.box((W, 0.015, H - 0.06), (0, D / 2 - 0.008, (H + 0.05) / 2), wood, bevel=0.002)
    for x in (-W / 2 + 0.04, W / 2 - 0.04):
        for y in (-D / 2 + 0.04, D / 2 - 0.04):
            k.cyl(0.02, 0.05, (x, y, 0.025), pl, n=10, bevel=0.003)
    # media box + a row of DVD cases
    k.box((0.36, 0.25, 0.06), (0, 0.02, 0.10), pl, bevel=0.006)
    k.box((0.08, 0.002, 0.01), (0.10, -0.106, 0.10), M('LED_Green'), bevel=0.0)
    cols = [('BookRed', (0.4, 0.06, 0.05)), ('BookBlue', (0.06, 0.12, 0.35)), ('Plastic', None),
            ('BookGreen', (0.08, 0.25, 0.12)), ('Plastic', None), ('BookRed', None), ('BookBlue', None)]
    for i, (cn, cc) in enumerate(cols):
        k.box((0.016, 0.17, 0.19), (-0.54 + i * 0.019, 0.05, 0.0725 + 0.095), M(cn, color=cc), bevel=0.002)
    # TV: 43" panel on a centre pedestal
    tw, th = 0.97, 0.565
    tz = H + 0.09 + th / 2
    k.box((0.30, 0.20, 0.012), (0, 0.0, H + 0.006), pl, bevel=0.005)
    k.box((0.08, 0.03, 0.12), (0, 0.04, H + 0.06), pl, bevel=0.008)
    k.box((tw, 0.014, th), (0, 0.0, tz), pl, bevel=0.004)
    k.box((tw * 0.6, 0.045, th * 0.55), (0, 0.025, tz - 0.03), pl, bevel=0.015, seg=2)     # rear bulge
    k.box((tw - 0.016, 0.002, th - 0.016), (0, -0.0075, tz + 0.002), M('Screen'), bevel=0.0)
    k.box((0.10, 0.004, 0.01), (0, -0.007, tz - th / 2 + 0.004), M('PlasticGrey'), bevel=0.0)
    k.cyl(0.002, 0.003, (0.40, -0.008, tz - th / 2 + 0.004), M('LED_Red'), rot=(90, 0, 0), n=6, bevel=0.0)
    return k.finish(uv_scale=2.0)


# ================================================================== WORKBENCH (vice, pegboard + tools)
def workbench():
    k = PKit('Workbench')
    custom_tex('pegboard')
    wood = M('Wood')
    steel = M('PaintedSteel', color=(0.18, 0.30, 0.22))
    dk = M('DarkSteel')
    red = M('RedPaint')
    W, D, H = 1.40, 0.62, 0.90
    y0 = -0.05
    # butcher-block top
    k.box((W, D, 0.05), (0, y0, H - 0.025), wood, bevel=0.006)
    # steel legs + rails + lower shelf
    for sx in (-1, 1):
        for sy in (-1, 1):
            k.box((0.05, 0.05, H - 0.05), (sx * (W / 2 - 0.05), y0 + sy * (D / 2 - 0.05), (H - 0.05) / 2), steel,
                  bevel=0.004)
            k.box((0.08, 0.08, 0.008), (sx * (W / 2 - 0.05), y0 + sy * (D / 2 - 0.05), 0.004), steel, bevel=0.002)
    for sy in (-1, 1):
        k.box((W - 0.10, 0.04, 0.06), (0, y0 + sy * (D / 2 - 0.05), H - 0.08), steel, bevel=0.004)
    k.box((W - 0.06, D - 0.06, 0.02), (0, y0, 0.18), wood, bevel=0.004)
    # drawer under the top (right)
    k.box((0.45, 0.02, 0.11), (0.35, y0 - D / 2 + 0.04, H - 0.11), steel, bevel=0.004)
    k.box((0.14, 0.02, 0.02), (0.35, y0 - D / 2 + 0.025, H - 0.11), M('Chrome'), bevel=0.005)
    # pegboard on uprights at the back
    py = y0 + D / 2 - 0.02
    for sx in (-1, 1):
        k.box((0.04, 0.04, 1.00), (sx * (W / 2 - 0.05), py + 0.03, H + 0.50), steel, bevel=0.004)
    k.box((W - 0.06, 0.012, 0.85), (0, py, H + 0.50), M('Pegboard', color=(0.75, 0.70, 0.62), rough=0.8,
                                                         texture='pegboard'), bevel=0.002)
    k.box((W - 0.06, 0.03, 0.03), (0, py, H + 0.935), steel, bevel=0.004)
    fy = py - 0.006

    def hook(x, z):
        k.tube([(x, py, z), (x, fy - 0.03, z), (x, fy - 0.04, z + 0.015)], 0.0025, M('Chrome'), n=5)
    # hammer
    hook(-0.55, 1.62)
    k.box((0.028, 0.02, 0.30), (-0.55, fy - 0.022, 1.45), wood, bevel=0.006)
    k.box((0.11, 0.025, 0.028), (-0.55, fy - 0.022, 1.60), dk, bevel=0.005)
    # wrenches (graduated)
    for i, s_ in enumerate((0.16, 0.19, 0.22, 0.25)):
        x = -0.38 + i * 0.05
        hook(x, 1.70)
        k.box((0.016, 0.006, s_), (x, fy - 0.012, 1.69 - s_ / 2), M('Chrome'), bevel=0.002)
        k.torus(0.014, 0.004, (x, fy - 0.012, 1.69 - s_ + 0.005), M('Chrome'), rot=(90, 0, 0), n=10, m=5)
    # screwdrivers in a rack
    k.box((0.20, 0.04, 0.012), (-0.03, fy - 0.02, 1.60), dk, bevel=0.002)
    for i, col in enumerate(('RedPaint', 'YellowPaint', 'GreenPaint', 'RedPaint')):
        x = -0.10 + i * 0.045
        k.cyl(0.012, 0.10, (x, fy - 0.03, 1.66), M(col), n=8, bevel=0.003)
        k.cyl(0.003, 0.12, (x, fy - 0.03, 1.555), M('Chrome'), n=6, bevel=0.0)
    # saw
    hook(0.25, 1.68)
    k.mesh([(0.12, 0, 1.66), (0.42, 0, 1.62), (0.42, 0, 1.56), (0.12, 0, 1.52)], [(0, 1, 2, 3)], M('Chrome'),
           loc=(0, fy - 0.006, 0))
    k.box((0.10, 0.025, 0.10), (0.08, fy - 0.014, 1.59), red, bevel=0.012)
    # pliers
    for a in (-12, 12):
        k.box((0.016, 0.01, 0.20), (0.55, fy - 0.01, 1.52), M('Chrome'), rot=(0, a, 0), bevel=0.003)
    hook(0.55, 1.64)
    # tape measure + coil of wire
    k.box((0.07, 0.04, 0.07), (0.45, fy - 0.02, 1.32), M('YellowPaint'), bevel=0.012, seg=2)
    k.torus(0.07, 0.008, (-0.25, fy - 0.01, 1.30), M('Copper'), rot=(90, 0, 0), n=18, m=6)
    hook(-0.25, 1.37)
    # bench vice (front-left)
    vx, vy = -0.45, y0 - D / 2 + 0.03
    vm = M('BlueVice', color=(0.08, 0.20, 0.45), rough=0.5, metal=0.4)
    k.box((0.16, 0.20, 0.03), (vx, vy + 0.08, H + 0.015), dk, bevel=0.004)
    k.box((0.14, 0.10, 0.10), (vx, vy + 0.08, H + 0.08), vm, bevel=0.01, seg=2)
    k.box((0.16, 0.04, 0.06), (vx, vy - 0.02, H + 0.11), vm, bevel=0.008)
    k.box((0.16, 0.012, 0.05), (vx, vy + 0.026, H + 0.115), dk, bevel=0.002)
    k.box((0.16, 0.012, 0.05), (vx, vy + 0.004, H + 0.115), dk, bevel=0.002)
    k.cyl(0.012, 0.12, (vx, vy - 0.06, H + 0.10), M('Chrome'), rot=(90, 0, 0), n=10)
    k.cyl(0.007, 0.20, (vx, vy - 0.12, H + 0.10), M('Chrome'), rot=(0, 90, 0), n=8)
    for s in (-1, 1):
        k.sphere(0.012, (vx + s * 0.10, vy - 0.12, H + 0.10), M('Chrome'), n=8, rings=5)
    # toolbox + offcuts + paint can on the bench
    k.box((0.40, 0.20, 0.17), (0.38, y0 + 0.08, H + 0.085), red, bevel=0.01, seg=2)
    k.box((0.40, 0.205, 0.01), (0.38, y0 + 0.08, H + 0.14), dk, bevel=0.002)
    k.tube(bend_path([(0.28, y0 + 0.08, H + 0.17), (0.28, y0 + 0.08, H + 0.21), (0.48, y0 + 0.08, H + 0.21),
                      (0.48, y0 + 0.08, H + 0.17)], 0.02), 0.008, dk, n=6)
    raw = M('WoodRaw', color=(0.85, 1.0, 1.25), texture='wood')
    k.box((0.35, 0.07, 0.04), (-0.05, y0 - 0.10, H + 0.02), raw, rot=(0, 0, 18), bevel=0.003)
    k.box((0.28, 0.05, 0.03), (0.0, y0 + 0.05, H + 0.015), raw, rot=(0, 0, -7), bevel=0.003)
    k.cyl(0.04, 0.10, (0.05, y0 + 0.18, H + 0.05), M('PaintCan', color=(0.6, 0.6, 0.62), rough=0.3, metal=1.0), n=14)
    # crate on the lower shelf
    k.box((0.40, 0.35, 0.22), (-0.35, y0, 0.30), M('Cardboard'), bevel=0.006)
    ob = k.finish(uv_scale=2.0)
    return recentre(ob)


# ================================================================== BOOKSHELF
BOOK_COLS = [('BookRed', (0.42, 0.06, 0.05)), ('BookBlue', (0.06, 0.12, 0.35)), ('BookGreen', (0.08, 0.25, 0.12)),
             ('BookBrown', (0.28, 0.16, 0.08)), ('BookBlack', (0.03, 0.03, 0.035)), ('BookCream', (0.72, 0.66, 0.52)),
             ('BookOrange', (0.70, 0.32, 0.06)), ('BookGrey', (0.35, 0.36, 0.38))]


def bookshelf():
    k = PKit('Bookshelf')
    wood = M('Wood', color=(0.50, 0.55, 0.66))
    bmats = [M(n, color=c, rough=0.6, texture='grime') for n, c in BOOK_COLS]
    paper = M('Paper', color=(0.80, 0.77, 0.68))
    W, D, H = 1.00, 0.32, 1.90
    t = 0.022
    for sx in (-1, 1):
        k.box((t, D, H), (sx * (W / 2 - t / 2), 0, H / 2), wood, bevel=0.003)
    k.box((W, D, t), (0, 0, H - t / 2), wood, bevel=0.003)
    k.box((W - 2 * t, 0.006, H - 0.08), (0, D / 2 - 0.003, H / 2 + 0.03), wood, bevel=0.0)
    k.box((W - 2 * t, 0.02, 0.07), (0, -D / 2 + 0.02, 0.035), wood, bevel=0.003)   # plinth
    shelves = [0.07, 0.43, 0.79, 1.15, 1.51]
    for z in shelves:
        k.box((W - 2 * t, D - 0.01, t), (0, -0.005, z + t / 2), wood, bevel=0.003)
    rng = np.random.default_rng(42)
    x_lo, x_hi = -W / 2 + t + 0.005, W / 2 - t - 0.005
    for si, z in enumerate(shelves):
        zb = z + t
        space = (shelves[si + 1] if si + 1 < len(shelves) else H - t) - zb
        x = x_lo + rng.uniform(0, 0.04)
        gap_at = rng.uniform(0.2, 0.7)
        stack_at = rng.uniform(0.5, 0.85) if si % 2 == 0 else -1
        while x < x_hi - 0.02:
            frac = (x - x_lo) / (x_hi - x_lo)
            if stack_at > 0 and frac >= stack_at:
                # horizontal stack of books
                sw = 0.24
                if x + sw > x_hi:
                    stack_at = -1
                    continue
                zz = zb
                for j in range(int(rng.integers(3, 6))):
                    th = rng.uniform(0.025, 0.045)
                    bw, bd = rng.uniform(0.17, 0.23), rng.uniform(0.15, 0.23)
                    k.box((bw, bd, th), (x + sw / 2 + rng.uniform(-0.008, 0.008), -D / 2 + 0.02 + bd / 2 + 0.01,
                                         zz + th / 2), bmats[int(rng.integers(len(bmats)))],
                          rot=(0, 0, rng.uniform(-4, 4)), bevel=0.0)
                    zz += th
                x += sw + 0.01
                stack_at = -1
                continue
            if gap_at > 0 and frac >= gap_at and si != 2:
                # two books leaning over into a gap
                for j in range(2):
                    bh = rng.uniform(0.20, min(0.28, space - 0.04))
                    bw = rng.uniform(0.025, 0.035)
                    bd = rng.uniform(0.15, 0.22)
                    lean = 20
                    cx = x + 0.07 + j * (bw + 0.002) / math.cos(math.radians(lean))
                    k.box((bw, bd, bh), (cx + math.sin(math.radians(lean)) * bh / 2 - 0.03, -D / 2 + 0.02 + bd / 2,
                                         zb + math.cos(math.radians(lean)) * bh / 2 + math.sin(math.radians(lean)) * bw / 2),
                          bmats[int(rng.integers(len(bmats)))], rot=(0, lean, 0), bevel=0.0)
                x += 0.20
                gap_at = -1
                continue
            bh = rng.uniform(0.18, min(0.31, space - 0.03))
            bw = rng.uniform(0.018, 0.05)
            bd = rng.uniform(0.15, 0.24)
            if x + bw > x_hi:
                break
            mi = int(rng.integers(len(bmats)))
            k.box((bw, bd, bh), (x + bw / 2, -D / 2 + 0.02 + bd / 2, zb + bh / 2), bmats[mi], bevel=0.0)
            if bw > 0.03 and rng.uniform() < 0.5:   # spine label band
                k.box((bw + 0.001, 0.002, 0.03), (x + bw / 2, -D / 2 + 0.019, zb + bh * 0.72), paper, bevel=0.0)
            x += bw + rng.uniform(0.0, 0.004)
    return k.finish(uv_scale=3.0)


# ================================================================== WEIGHTS (bench press)
def weights():
    k = PKit('Weights')
    fr = M('PaintedSteel', color=(0.06, 0.06, 0.065), rough=0.45)
    pad = M('Vinyl', color=(0.05, 0.05, 0.055), rough=0.45)
    chrome = M('Chrome')
    iron = M('CastIron', color=(0.04, 0.04, 0.045), rough=0.6, metal=0.5)
    # bench pad along Y (head towards +Y)
    k.box((0.28, 1.05, 0.07), (0, -0.10, 0.43), pad, bevel=0.025, seg=2)
    k.box((0.22, 1.00, 0.02), (0, -0.10, 0.385), M('WoodDark'), bevel=0.003)
    # frame: centre beam, front + rear feet, posts
    k.box((0.06, 0.95, 0.06), (0, -0.10, 0.345), fr, bevel=0.005)
    k.box((0.45, 0.06, 0.06), (0, -0.55, 0.03), fr, bevel=0.005)
    for s in (-1, 1):
        k.box((0.06, 0.06, 0.01), (s * 0.20, -0.55, 0.005), M('Rubber'), bevel=0.003)
    k.box((0.06, 0.06, 0.32), (0, -0.55, 0.19), fr, bevel=0.005)
    k.box((0.06, 0.06, 0.30), (0, 0.22, 0.18), fr, bevel=0.005)
    k.box((0.86, 0.06, 0.06), (0, 0.22, 0.03), fr, bevel=0.005)
    # uprights with J-hooks at +Y end
    bz = 1.05
    for s in (-1, 1):
        x = s * 0.40
        k.box((0.06, 0.06, 1.10), (x, 0.30, 0.55), fr, bevel=0.005)
        k.box((0.06, 0.40, 0.06), (x, 0.25, 0.03), fr, bevel=0.005)
        for yy in (0.06, 0.44):
            k.box((0.07, 0.07, 0.01), (x, yy, 0.005), M('Rubber'), bevel=0.003)
        k.box((0.06, 0.06, 0.45), (x, 0.20, 0.25), fr, rot=(-28, 0, 0), bevel=0.005)
        k.box((0.07, 0.09, 0.02), (x, 0.245, bz - 0.03), fr, bevel=0.004)
        k.box((0.07, 0.02, 0.05), (x, 0.205, bz - 0.005), fr, bevel=0.004)
    k.box((0.86, 0.05, 0.05), (0, 0.30, 1.08), fr, bevel=0.005)
    # barbell along X resting in the hooks (1.40 m bar)
    by = 0.25
    k.cyl(0.0125, 1.00, (0, by, bz), chrome, rot=(0, 90, 0), n=10)
    for s in (-1, 1):
        k.cyl(0.026, 0.20, (s * 0.60, by, bz), chrome, rot=(0, 90, 0), n=14, bevel=0.003)
        k.cyl(0.036, 0.025, (s * 0.495, by, bz), chrome, rot=(0, 90, 0), n=12, bevel=0.003)
        for (r, t, x) in ((0.225, 0.035, 0.53), (0.225, 0.035, 0.567), (0.16, 0.03, 0.60)):
            k.cyl(r, t, (s * x, by, bz), iron, rot=(0, 90, 0), n=24, bevel=0.005, seg=1)
            k.cyl(r * 0.55, t + 0.006, (s * x, by, bz), iron, rot=(0, 90, 0), n=16, bevel=0.0)
        k.cyl(0.035, 0.03, (s * 0.635, by, bz), chrome, rot=(0, 90, 0), n=12, bevel=0.0)
    # pair of dumbbells on the floor beside the bench
    for y in (-0.42, -0.24):
        x = -0.45
        k.cyl(0.014, 0.30, (x, y, 0.065), chrome, rot=(0, 90, 0), n=6, bevel=0.0)
        for s in (-1, 1):
            k.cyl(0.065, 0.035, (x + s * 0.10, y, 0.065), iron, rot=(0, 90, 0), n=12, bevel=0.0)
            k.cyl(0.05, 0.02, (x + s * 0.13, y, 0.065), iron, rot=(0, 90, 0), n=12, bevel=0.0)
    ob = k.finish(uv_scale=2.0)
    return recentre(ob)


# ================================================================== LAUNDRY (industrial washer-extractor)
def laundry():
    k = PKit('Laundry')
    st = M('Stainless')
    grey = M('PaintedGrey', color=(0.55, 0.56, 0.57))
    dk = M('DarkSteel')
    chrome = M('Chrome')
    W, D, H = 0.80, 0.86, 1.20
    fy = -D / 2
    k.box((W, D - 0.02, 0.10), (0, 0.01, 0.05), dk, bevel=0.006)                   # base plinth
    k.box((W, D - 0.04, H - 0.10), (0, 0.02, 0.10 + (H - 0.10) / 2), grey, bevel=0.008)
    k.box((W - 0.02, 0.02, 0.88), (0, fy + 0.03, 0.10 + 0.44), st, bevel=0.006)    # front panel
    # sloped control panel at the top
    k.box((W, 0.16, 0.20), (0, fy + 0.10, H - 0.08), st, rot=(-20, 0, 0), bevel=0.008)
    cz = H - 0.08
    k.box((0.20, 0.005, 0.07), (-0.18, fy + 0.012, cz + 0.01), dk, rot=(-20, 0, 0), bevel=0.002)
    k.box((0.12, 0.004, 0.035), (-0.18, fy + 0.008, cz + 0.012), M('Display', color=(0.1, 0.5, 0.6), rough=0.2,
                                                                    texture=None, emission=(0.2, 0.8, 1.0, 1.5)),
          rot=(-20, 0, 0), bevel=0.0)
    for i, cm in enumerate(('LED_Green', 'Plastic', 'Plastic', 'RedPaint')):
        k.cyl(0.016, 0.014, (0.06 + i * 0.07, fy + 0.012, cz), M(cm), rot=(70, 0, 0), n=12, bevel=0.003)
    # porthole door (hinge left)
    dz = 0.58
    dyf = fy - 0.005
    k.torus(0.235, 0.028, (0, dyf - 0.01, dz), chrome, rot=(90, 0, 0), n=32, m=8)
    k.cyl(0.24, 0.03, (0, dyf + 0.005, dz), st, rot=(90, 0, 0), n=32, bevel=0.006)
    k.lathe([(0.0, -0.06), (0.16, -0.06), (0.19, -0.01), (0.205, 0.0)], (0, dyf - 0.015, dz), M('Glass'), rot=(90, 0, 0),
            n=24)
    k.box((0.06, 0.04, 0.12), (-0.27, dyf - 0.01, dz), chrome, bevel=0.01)       # hinge block
    k.box((0.05, 0.06, 0.10), (0.25, dyf - 0.02, dz), chrome, bevel=0.012)        # latch handle
    k.box((0.03, 0.08, 0.025), (0.28, dyf - 0.05, dz), chrome, bevel=0.008)
    # detergent dispenser box on the right side with hoses
    k.box((0.04, 0.30, 0.30), (W / 2 + 0.02, 0.10, 0.85), M('PlasticGrey', color=(0.8, 0.8, 0.78)), bevel=0.008)
    for i, (cm, cc) in enumerate((('BlueHose', (0.1, 0.2, 0.6)), ('YellowPaint', None), ('RedPaint', None))):
        z = 0.80 + i * 0.05
        k.tube(bend_path([(W / 2 + 0.04, 0.0 + i * 0.01, z), (W / 2 + 0.06, -0.06 + i * 0.01, z),
                          (W / 2 + 0.06, -0.06 + i * 0.01, 0.08)], 0.04), 0.006, M(cm, color=cc), n=6)
    # front panel bolts and warning label
    for x in (-0.36, 0.36):
        for z in (0.16, 0.95):
            k.cyl(0.007, 0.004, (x, fy + 0.019, z), chrome, rot=(90, 0, 0), n=8, bevel=0.0)
    k.box((0.10, 0.002, 0.06), (0.25, fy + 0.019, 0.25), M('YellowPaint'), bevel=0.0)
    return recentre(k.finish(uv_scale=2.0))


# ================================================================== CAMERA (origin at the wall mount)
def camera(junk=False):
    k = PKit('CameraBroken' if junk else 'Camera')
    wh = M('PlasticWhite', color=(0.80, 0.80, 0.78), rough=0.4) if not junk else \
        M('PlasticDirty', color=(0.62, 0.60, 0.55), rough=0.7, texture='dirtysteel')
    dk = M('Plastic')
    gl = M('Glass')
    # wall plate (back face at y = 0) + bracket arm
    k.cyl(0.055, 0.012, (0, -0.006, 0), wh, rot=(90, 0, 0), n=20, bevel=0.003)
    for a in (45, 135, 225, 315):
        r = math.radians(a)
        k.cyl(0.005, 0.004, (0.038 * math.cos(r), -0.013, 0.038 * math.sin(r)), M('DarkSteel'), rot=(90, 0, 0), n=6,
              bevel=0.0)
    k.cyl(0.025, 0.03, (0, -0.025, 0), wh, rot=(90, 0, 0), n=14, r2=0.018, bevel=0.003)
    k.tube(bend_path([(0, -0.03, 0), (0, -0.14, 0), (0, -0.17, 0.03)], 0.04), 0.016, wh, n=10)
    k.sphere(0.024, (0, -0.17, 0.035), wh, n=12, rings=8)
    # camera housing tilted down
    piv = Vector((0, -0.17, 0.06))
    tilt = -22 if not junk else -75
    yaw = 0 if not junk else 25
    parts = []
    parts.append(k.box((0.095, 0.30, 0.09), (0, -0.20, 0.06), wh, bevel=0.015, seg=2))
    parts.append(k.box((0.12, 0.34, 0.006), (0, -0.215, 0.110), wh, bevel=0.003))                  # sun shield
    parts.append(k.box((0.006, 0.34, 0.02), (0.06, -0.215, 0.10), wh, bevel=0.002))
    parts.append(k.box((0.006, 0.34, 0.02), (-0.06, -0.215, 0.10), wh, bevel=0.002))
    parts.append(k.box((0.08, 0.01, 0.075), (0, -0.348, 0.06), dk, bevel=0.003))
    if not junk:
        parts.append(k.cyl(0.026, 0.006, (0, -0.354, 0.06), gl, rot=(90, 0, 0), n=16, bevel=0.0))
        for a in range(8):
            r = math.radians(a * 45)
            parts.append(k.cyl(0.004, 0.004, (0.033 * math.cos(r), -0.354, 0.06 + 0.03 * math.sin(r)),
                               M('IRLed', color=(0.25, 0.05, 0.05), rough=0.2, texture=None), rot=(90, 0, 0), n=6,
                               bevel=0.0))
    else:
        parts.append(k.cyl(0.026, 0.004, (0, -0.352, 0.06), M('Rust'), rot=(90, 0, 0), n=10, bevel=0.0))
        parts.append(k.mesh([(-0.03, -0.356, 0.04), (0.02, -0.356, 0.03), (0.005, -0.356, 0.085)], [(0, 1, 2)], gl))
    parts.append(k.cyl(0.010, 0.03, (0, -0.045, 0.05), dk, rot=(90, 0, 0), n=8, bevel=0.002))  # cable gland
    R = (Matrix.Translation(piv) @ Euler((math.radians(tilt), 0, math.radians(yaw)), 'XYZ').to_matrix().to_4x4()
         @ Matrix.Translation(-piv))
    for p in parts:
        p.data.transform(R)
    g = R @ Vector((0, -0.045, 0.05))
    if not junk:
        k.tube(bend_path([tuple(g), (0, -0.04, 0.05), (0, -0.02, 0.03)], 0.02), 0.005, dk, n=6)
        return k.finish(uv_scale=4.0)
    for i, (cm, cc, off) in enumerate((('RedPaint', None, 0.0), ('BlueHose', (0.1, 0.2, 0.6), 0.01),
                                       ('Plastic', None, -0.01))):
        k.tube([(off, -0.015, 0.0), (off + 0.01, -0.06, -0.06), (off - 0.01, -0.07, -0.14), (off + 0.02, -0.06, -0.20)],
               0.003, M(cm, color=cc), n=5)
    return k.finish(uv_scale=4.0, dent=lambda ob: K.jitter(ob, 0.004, seed=5, scale=0.05))


# ================================================================== PHONE (prison wall payphone, wall y = +0.75)
def phone():
    k = PKit('Phone')
    st = M('Stainless')
    dk = M('DarkSteel')
    chrome = M('Chrome')
    Wy = WALL_Y
    bw, bd, bh = 0.20, 0.11, 0.46
    bz = 1.20
    cy = Wy - bd / 2
    k.box((bw + 0.04, 0.006, bh + 0.04), (0, Wy - 0.003, bz), st, bevel=0.002)          # back plate
    k.box((bw, bd, bh), (0, cy, bz), st, bevel=0.012, seg=2)
    for x in (-0.11, 0.11):
        for z in (bz - 0.24, bz + 0.24):
            k.cyl(0.006, 0.003, (x, Wy - 0.007, z), dk, rot=(90, 0, 0), n=8, bevel=0.0)
    fy = Wy - bd
    # instruction card window
    k.box((0.15, 0.004, 0.08), (0.02, fy - 0.001, bz + 0.15), M('Paper', color=(0.85, 0.82, 0.70)), bevel=0.001)
    k.box((0.16, 0.003, 0.09), (0.02, fy - 0.003, bz + 0.15), M('Glass'), bevel=0.001)
    # keypad 4x3
    k.box((0.14, 0.004, 0.16), (0.02, fy - 0.001, bz - 0.025), dk, bevel=0.002)
    for r in range(4):
        for c in range(3):
            k.box((0.03, 0.012, 0.024), (0.02 + (c - 1) * 0.042, fy - 0.006, bz + 0.03 - r * 0.036), chrome, bevel=0.004)
    k.cyl(0.012, 0.01, (0.07, fy - 0.004, bz - 0.17), chrome, rot=(90, 0, 0), n=12, bevel=0.003)   # volume button
    for i in range(5):
        k.box((0.06, 0.004, 0.004), (-0.04, fy - 0.001, bz - 0.15 - i * 0.012), dk, bevel=0.0)       # speaker slots
    # hook switch cradle on the left side
    hx = -bw / 2 - 0.02
    k.box((0.04, 0.06, 0.20), (hx, cy - 0.005, bz + 0.08), st, bevel=0.008)
    # handset hanging vertically in the cradle (earpiece up)
    hs = M('Plastic')
    hxx = hx - 0.03
    hyy = cy - 0.035
    k.box((0.038, 0.05, 0.16), (hxx, hyy, bz + 0.03), hs, bevel=0.014, seg=2)
    k.box((0.055, 0.065, 0.06), (hxx, hyy - 0.004, bz + 0.13), hs, bevel=0.02, seg=2)
    k.box((0.055, 0.065, 0.06), (hxx, hyy - 0.004, bz - 0.07), hs, bevel=0.02, seg=2)
    # armoured cord (ribbed steel) from the handset bottom into the box bottom
    cord = bend_path([(hxx, hyy, bz - 0.10), (hxx, hyy, bz - 0.25), (-0.05, cy - 0.01, bz - 0.30),
                      (-0.05, cy - 0.01, bz - bh / 2 + 0.005)], 0.05, 5)
    k.tube(cord, 0.0062, chrome, n=6)
    P = [Vector(p) for p in cord]
    dist = 0.0
    nxt = 0.012
    for i in range(1, len(P)):
        seg = P[i] - P[i - 1]
        L = seg.length
        while dist + L >= nxt:
            q = P[i - 1] + seg * ((nxt - dist) / L)
            e = seg.normalized().to_track_quat('Z', 'Y').to_euler()
            k.torus(0.0064, 0.0022, tuple(q), chrome, rot=tuple(math.degrees(a) for a in e), n=6, m=4)
            nxt += 0.016
        dist += L
    # shelf under the phone
    k.box((0.30, 0.18, 0.012), (0, Wy - 0.09, bz - 0.36), st, bevel=0.003)
    k.box((0.012, 0.012, 0.15), (0, Wy - 0.06, bz - 0.42), st, bevel=0.002, rot=(-45, 0, 0))
    return k.finish(uv_scale=4.0)

# ================================================================== DEBRIS (rubble + broken boxes pile)
def debris():
    k = PKit('Debris')
    conc = M('Concrete', color=(0.36, 0.355, 0.34))
    brick = M('Brick', color=(0.30, 0.12, 0.075), rough=0.9, texture='concrete')
    card = M('Cardboard', color=(0.42, 0.31, 0.19), texture='grime')
    plank = M('WoodRaw', color=(0.45, 0.50, 0.58), texture='wood')
    rust = M('Rust')
    rng = np.random.default_rng(3)
    chunks = []
    for i in range(30):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.0, 0.45) ** 0.8
        cx, cy = 0.06 + r * math.cos(a), 0.03 + r * math.sin(a) * 0.85
        h = 0.26 * max(0.0, 1 - (r / 0.55) ** 2)
        half = rng.uniform(0.035, 0.11, 3) * np.array([1.0, 1.0, 0.55])
        R = S.rot_matrix(*rng.uniform(-40, 40, 3))
        chunks.append(S.round_box((cx, cy, h + half[2] * 0.2), half, 0.005, R=R))
    mound = S.ellipsoid((0.06, 0.03, -0.04), (0.46, 0.38, 0.24))

    def rubble(P):
        d = mound(P) + noise3(P, 9, 14.0, 2, 0.02)
        for c in chunks:
            lo, hi = c.bmin - 0.02, c.bmax + 0.02
            m = np.all((P >= lo) & (P <= hi), axis=1)
            if m.any():
                d[m] = S.smin(d[m], c(P[m]), 0.006)
        d = d + noise3(P, 19, 45.0, 2, 0.003)
        return np.maximum(d, -P[:, 2])          # flat bottom at z = 0
    sdf_part(k, rubble, (-0.48, -0.42, 0.0), (0.62, 0.50, 0.40), 0.009, 1700, conc, sym=False)
    for i in range(6):   # angular broken concrete lumps
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.45, 0.58)
        lump = k.box(tuple(rng.uniform(0.07, 0.15, 3) * [1, 1, 0.6]), (0.05 + r * math.cos(a), 0.02 + r * math.sin(a) * 0.8,
                                                                       0.03), conc, rot=tuple(rng.uniform(-15, 15, 3)),
                     bevel=0.006)
        K.jitter(lump, 0.012, seed=i, scale=0.05)
    # loose bricks / concrete lumps around the pile
    for i in range(7):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.40, 0.60)
        x, y = 0.05 + r * math.cos(a), 0.02 + r * math.sin(a) * 0.8
        mat_ = brick
        sz = (0.20, 0.10, 0.065) if i % 2 == 0 else (0.11, 0.10, 0.065)
        k.box(sz, (x, y, sz[2] / 2 - 0.005), mat_, rot=(0, 0, rng.uniform(0, 180)), bevel=0.008)
    # half-broken bricks on the pile
    k.box((0.13, 0.10, 0.065), (0.15, -0.10, 0.30), brick, rot=(12, -18, 40), bevel=0.008)
    k.box((0.20, 0.10, 0.065), (-0.10, 0.15, 0.24), brick, rot=(-20, 10, 75), bevel=0.008)
    # crushed cardboard box leaning on the pile (+ flap) and an intact one
    cb = k.box((0.40, 0.32, 0.26), (-0.42, -0.22, 0.15), card, rot=(8, -14, 22), bevel=0.006)
    K.jitter(cb, 0.025, seed=4, scale=0.12)
    k.box((0.38, 0.14, 0.004), (-0.46, -0.40, 0.29), card, rot=(55, -10, 22), bevel=0.0)
    k.box((0.34, 0.30, 0.24), (0.42, 0.32, 0.12), card, rot=(0, 0, -12), bevel=0.006)
    k.box((0.34, 0.012, 0.13), (0.39, 0.16, 0.30), card, rot=(-35, 0, -12), bevel=0.0)
    # planks across the pile
    k.box((1.10, 0.10, 0.025), (0.05, -0.05, 0.24), plank, rot=(0, -14, 28), bevel=0.004)
    k.box((0.85, 0.08, 0.022), (0.10, 0.28, 0.20), plank, rot=(8, 10, -40), bevel=0.004)
    # rebar sticking out + pipe section
    k.tube(bend_path([(0.20, 0.05, 0.25), (0.30, 0.0, 0.48), (0.42, -0.05, 0.55)], 0.05), 0.006, rust, n=6)
    k.tube(bend_path([(0.0, -0.10, 0.25), (-0.06, -0.12, 0.50), (-0.02, -0.20, 0.62)], 0.05), 0.006, rust, n=6)
    k.cyl(0.05, 0.55, (0.30, -0.40, 0.05), rust, rot=(0, 90, -20), n=12, bevel=0.0, caps=False)
    ob = k.finish(uv_scale=2.0, smooth_angle=50)
    return recentre(ob)


# ================================================================== SERVER (old 42U rack)
def server():
    k = PKit('Server')
    frame = M('RackSteel', color=(0.16, 0.16, 0.17), rough=0.6, metal=0.5, texture='dirtysteel')
    unit = M('UnitGrey', color=(0.40, 0.40, 0.41), rough=0.5, metal=0.5, texture='grime')
    face = M('UnitFace', color=(0.55, 0.55, 0.56), rough=0.5, metal=0.4, texture='grille')
    blk = M('Plastic')
    W, D, H = 0.60, 0.80, 2.00
    # frame: side panels, top, base, front posts
    for sx in (-1, 1):
        k.box((0.02, D, H - 0.06), (sx * (W / 2 - 0.01), 0, 0.06 + (H - 0.06) / 2), frame, bevel=0.004)
    k.box((W, D, 0.04), (0, 0, H - 0.02), frame, bevel=0.004)
    k.box((W, D, 0.06), (0, 0, 0.03), frame, bevel=0.004)
    k.box((W - 0.04, 0.02, H - 0.10), (0, D / 2 - 0.01, H / 2), frame, bevel=0.002)       # back panel
    for sx in (-1, 1):
        k.box((0.025, 0.03, H - 0.10), (sx * (W / 2 - 0.035), -D / 2 + 0.045, H / 2), frame, bevel=0.003)   # rails
    # top fan grille
    for x in (-0.12, 0.12):
        k.cyl(0.06, 0.004, (x, 0.0, H + 0.002), face, n=16, bevel=0.0)
    # rack units (1U = 44.5 mm)
    U = 0.0445
    rng = np.random.default_rng(11)
    z = 0.10
    leds = [M('LED_Green'), M('LED_Amber'), M('LED_Red')]
    layout = [3, 2, 1, 1, 4, 0, 2, 2, 1, 0, 0, 3, 1, 1, 2, 0, 0, 0, 2, 1, 1, 4, 0, 2, 1, 2, 0, 1]
    for nu in layout:
        if z + max(nu, 1) * U > H - 0.12:
            break
        if nu == 0:   # empty slot (missing blanking panel)
            z += U
            continue
        h = nu * U - 0.003
        uy = -D / 2 + 0.06
        k.box((W - 0.10, 0.65, h), (0, uy + 0.325, z + h / 2), unit, bevel=0.0)
        k.box((W - 0.085, 0.012, h), (0, uy - 0.004, z + h / 2), face if nu >= 2 else unit, bevel=0.002)
        for sx in (-1, 1):   # rack ears + handles
            k.box((0.02, 0.006, h), (sx * (W / 2 - 0.045), uy - 0.008, z + h / 2), unit, bevel=0.0)
            k.box((0.008, 0.02, min(h - 0.01, 0.06)), (sx * (W / 2 - 0.065), uy - 0.02, z + h / 2), blk, bevel=0.0)
        if nu >= 2:   # drive bays
            for i in range(int(rng.integers(3, 7))):
                k.box((0.045, 0.004, min(h - 0.012, 0.03)), (-0.16 + i * 0.055, uy - 0.012, z + h / 2), blk, bevel=0.0)
        for i in range(int(rng.integers(1, 4))):
            if rng.uniform() < 0.75:
                k.box((0.006, 0.004, 0.004), (0.17 + i * 0.012, uy - 0.012, z + h - 0.012), leds[int(rng.integers(3))],
                      bevel=0.0)
        z += nu * U
    # dangling network cables from an empty slot
    for i, (cm, cc) in enumerate((('CableBlue', (0.05, 0.25, 0.65)), ('CableYellow', (0.8, 0.6, 0.05)),
                                  ('CableBlue', None))):
        x = -0.12 + i * 0.08
        k.tube(bend_path([(x, -D / 2 + 0.06, 0.98), (x + 0.02, -D / 2 - 0.02, 0.96), (x - 0.03, -D / 2 - 0.05, 0.70),
                          (x + 0.05, -D / 2 - 0.04, 0.45)], 0.05, 3), 0.0035, M(cm, color=cc, rough=0.5, texture=None),
               n=5)
    # feet
    for sx in (-1, 1):
        for sy in (-1, 1):
            k.cyl(0.02, 0.012, (sx * (W / 2 - 0.05), sy * (D / 2 - 0.05), -0.006 + 0.006), blk, n=8, bevel=0.0)
    # front door removed and leaning against the side (perforated)
    door = M('DoorMesh', color=(0.22, 0.22, 0.23), rough=0.6, metal=0.5, texture='grille')
    k.box((0.02, 0.58, 1.85), (W / 2 + 0.125, -0.05, 0.93), door, rot=(0, -7, 0), bevel=0.004)
    ob = k.finish(uv_scale=3.0)
    return recentre(ob)


# ================================================================== CRT (old terminal on a small table)
def crt():
    k = PKit('CRT')
    beige = M('PlasticYellowed', color=(0.70, 0.64, 0.50), rough=0.55, texture='grime')
    dark = M('PlasticGrey', color=(0.15, 0.15, 0.16))
    top = M('Laminate')
    leg = M('PaintedGrey', color=(0.30, 0.31, 0.32))
    TW, TD, TH = 0.70, 0.55, 0.72
    # table
    k.box((TW, TD, 0.025), (0, 0, TH - 0.0125), top, bevel=0.004)
    for sx in (-1, 1):
        for sy in (-1, 1):
            k.box((0.035, 0.035, TH - 0.025), (sx * (TW / 2 - 0.04), sy * (TD / 2 - 0.04), (TH - 0.025) / 2), leg,
                  bevel=0.004)
    for sy in (-1, 1):
        k.box((TW - 0.08, 0.02, 0.06), (0, sy * (TD / 2 - 0.04), TH - 0.06), leg, bevel=0.003)
    for sx in (-1, 1):
        k.box((0.02, TD - 0.08, 0.06), (sx * (TW / 2 - 0.04), 0, TH - 0.06), leg, bevel=0.003)
    k.box((TW - 0.08, TD - 0.08, 0.015), (0, 0, 0.15), leg, bevel=0.003)             # lower shelf
    # CRT monitor: bezel + tapered tube housing + swivel base
    my = 0.06
    bz = TH + 0.05
    k.box((0.22, 0.20, 0.025), (0, my + 0.05, TH + 0.0125), beige, bevel=0.008)
    k.box((0.14, 0.12, 0.03), (0, my + 0.05, TH + 0.04), beige, bevel=0.01)
    k.box((0.40, 0.06, 0.34), (0, my - 0.15, bz + 0.17), beige, bevel=0.012, seg=2)
    k.box((0.36, 0.30, 0.30), (0, my + 0.03, bz + 0.165), beige, bevel=0.02, seg=2, taper=(0.65, 0.75))
    # rear neck (taper flips along Y, so do it as a rotated tapered box)
    k.box((0.22, 0.22, 0.14), (0, my + 0.22, bz + 0.17), beige, rot=(-90, 0, 0), bevel=0.015, seg=2, taper=(0.7, 0.7))
    # screen: slightly bulged glass inside the bezel
    scr = M('CRTScreen', color=(0.9, 0.9, 0.9), rough=0.08, texture='screen')
    k.box((0.31, 0.01, 0.24), (0, my - 0.181, bz + 0.18), M('Plastic'), bevel=0.004)
    gv, gf = [], []
    nx_, nz_ = 10, 8
    for j in range(nz_ + 1):
        for i in range(nx_ + 1):
            u, v = -1 + 2 * i / nx_, -1 + 2 * j / nz_
            bulge = 0.012 * (1 - 0.6 * u * u) * (1 - 0.6 * v * v)
            gv.append((u * 0.145, my - 0.184 - bulge, bz + 0.18 + v * 0.11))
    for j in range(nz_):
        for i in range(nx_):
            a0 = j * (nx_ + 1) + i
            gf.append((a0, a0 + 1, a0 + nx_ + 2, a0 + nx_ + 1))
    k.mesh(gv, gf, scr)
    # controls + vents
    for i in range(3):
        k.cyl(0.006, 0.008, (0.12 + i * 0.022, my - 0.183, bz + 0.03), dark, rot=(90, 0, 0), n=8, bevel=0.0)
    k.box((0.012, 0.004, 0.006), (-0.15, my - 0.181, bz + 0.03), M('LED_Amber'), bevel=0.0)
    for i in range(6):
        k.box((0.20, 0.006, 0.006), (0, my + 0.05 + i * 0.022, bz + 0.312), dark, rot=(0, 0, 0), bevel=0.0)
    # keyboard (beige, chunky)
    ky = -0.16
    k.box((0.46, 0.17, 0.03), (0, ky, TH + 0.015), beige, rot=(4, 0, 0), bevel=0.006)
    for r in range(5):
        k.box((0.42, 0.022, 0.012), (0, ky - 0.056 + r * 0.028, TH + 0.032 + r * 0.002), M('KeyCaps', color=(0.70, 0.66,
                                                                                                         0.55),
                                                                                         rough=0.5, texture='grime'),
              rot=(4, 0, 0), bevel=0.0)
    k.tube(bend_path([(0, ky + 0.085, TH + 0.02), (0.02, ky + 0.15, TH + 0.005), (0.10, my + 0.05, TH + 0.005),
                      (0.12, my + 0.15, TH + 0.01)], 0.04), 0.004, dark, n=5)
    # old manuals / floppy box on the shelf
    k.box((0.22, 0.28, 0.04), (-0.12, 0.0, 0.18), M('BookBlue', color=(0.08, 0.14, 0.35)), bevel=0.003)
    k.box((0.20, 0.26, 0.03), (-0.12, 0.0, 0.215), M('BookCream', color=(0.72, 0.66, 0.52)), rot=(0, 0, 8),
          bevel=0.003)
    k.box((0.10, 0.14, 0.08), (0.18, 0.05, 0.20), M('Plastic'), bevel=0.004)
    ob = k.finish(uv_scale=2.0)
    return recentre(ob)


# ================================================================== RAT NEST
def rat_nest():
    k = PKit('RatNest')
    fib = M('NestFibre', color=(0.50, 0.47, 0.42), rough=0.95, texture='nest')
    fab = M('NestFabric', color=(0.30, 0.33, 0.38), rough=0.95, texture='nest')
    paper = M('Paper', color=(0.80, 0.78, 0.70))
    card = M('Cardboard', color=(0.42, 0.31, 0.19), texture='grime')
    twig = M('Twig', color=(0.16, 0.12, 0.085), rough=0.9, texture='grime')
    rag = M('Rag', color=(0.38, 0.12, 0.10), rough=0.95, texture='stain')
    drop = M('Droppings', color=(0.05, 0.04, 0.03), rough=0.6, texture=None)
    rs = np.random.default_rng(5)

    def strands(n, seed_r):
        out = []
        for i in range(n):
            a = rs.uniform(0, 2 * math.pi)
            r = rs.uniform(0.07, 0.23)
            z = 0.012 + 0.085 * max(0.0, 1 - ((r - 0.13) / 0.12) ** 2) * rs.uniform(0.5, 1.0)
            c = np.array([r * math.cos(a), r * math.sin(a) * 0.88, z])
            tang = np.array([-math.sin(a), math.cos(a), 0.0])
            d = tang + rs.normal(size=3) * np.array([0.7, 0.7, 0.35])
            d /= np.linalg.norm(d)
            L = rs.uniform(0.04, 0.11)
            out.append(S.capsule(c - d * L / 2, c + d * L / 2, rs.uniform(0.010, 0.018)))
        return out
    sa = strands(80, 0)
    sb = strands(30, 1)
    base = S.ellipsoid((0, 0, -0.01), (0.22, 0.19, 0.05))

    def field(caps, with_base):
        def f(P):
            d = base(P) if with_base else np.full(len(P), 1.0)
            for c in caps:
                lo, hi = c.bmin - 0.01, c.bmax + 0.01
                m = np.all((P >= lo) & (P <= hi), axis=1)
                if m.any():
                    d[m] = S.smin(d[m], c(P[m]), 0.008)
            d = d + noise3(P, 21, 60.0, 2, 0.002)
            return np.maximum(d, -P[:, 2])
        return f
    sdf_part(k, field(sa, True), (-0.30, -0.27, 0.0), (0.30, 0.27, 0.16), 0.006, 1900, fib, sym=False)
    sdf_part(k, field(sb, False), (-0.30, -0.27, 0.0), (0.30, 0.27, 0.16), 0.006, 600, fab, sym=False)
    rng = np.random.default_rng(8)
    # shredded paper scraps around and on the nest
    for i in range(30):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.05, 0.34)
        x, y = r * math.cos(a), r * math.sin(a)
        z = 0.004 + max(0.0, 0.10 * (1 - ((r - 0.13) / 0.13) ** 2))
        k.box((rng.uniform(0.02, 0.06), rng.uniform(0.01, 0.03), 0.0015), (x, y, z), paper,
              rot=(rng.uniform(-25, 25), rng.uniform(-25, 25), rng.uniform(0, 180)), bevel=0.0)
    # twigs
    for i in range(7):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.10, 0.28)
        x, y = r * math.cos(a), r * math.sin(a)
        L = rng.uniform(0.08, 0.18)
        b = a + rng.uniform(-1.2, 1.2)
        z = 0.006 + max(0.0, 0.10 * (1 - ((r - 0.13) / 0.13) ** 2))
        k.tube([(x, y, z), (x + L / 2 * math.cos(b), y + L / 2 * math.sin(b), z + 0.006),
                (x + L * math.cos(b + 0.3), y + L * math.sin(b + 0.3), max(0.004, z - 0.02))], 0.003, twig, n=5)
    # rag draped at the side
    def ragf(P):
        c = np.array([0.22, 0.12, 0.02])
        q = (P - c) / np.array([0.12, 0.09, 0.02])
        return (np.linalg.norm(q, axis=1) - 1) * 0.02 + noise3(P, 31, 35.0, 2, 0.006)
    sdf_part(k, ragf, (0.08, 0.0, 0.0), (0.36, 0.24, 0.06), 0.008, 300, rag, sym=False)
    # chewed cardboard piece
    k.mesh([(-0.30, -0.10, 0.003), (-0.18, -0.16, 0.003), (-0.14, -0.08, 0.003), (-0.20, -0.02, 0.003),
            (-0.27, -0.03, 0.003)], [(0, 1, 2, 3, 4)], card)
    k.box((0.16, 0.10, 0.004), (-0.24, 0.12, 0.06), card, rot=(0, 60, 20), bevel=0.0)
    # droppings
    for i in range(12):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.24, 0.36)
        k.sphere(0.004, (r * math.cos(a), r * math.sin(a), 0.003), drop, n=6, rings=4, scale=(1.0, 2.2, 0.8),
                 rot=(0, 0, rng.uniform(0, 180)))
    ob = k.finish(uv_scale=4.0, smooth_angle=60)
    return recentre(ob)


# ================================================================== RAT (rigged, 'Scurry' action)
def rat():
    k = PKit('Rat')
    custom_tex('fur')
    fur = M('RatFur', color=(0.20, 0.17, 0.14), rough=0.85, texture='fur')
    skin = M('RatSkin', color=(0.78, 0.52, 0.50), rough=0.55, texture='grime')
    eye = M('RatEye', color=(0.005, 0.005, 0.006), rough=0.04, texture=None)
    body_shapes = [
        S.ellipsoid((0, 0.012, 0.034), (0.026, 0.050, 0.026)),
        S.ellipsoid((0, 0.040, 0.031), (0.030, 0.034, 0.028)),
        S.ellipsoid((0, -0.034, 0.038), (0.017, 0.024, 0.016), R=S.rot_matrix(-12, 0, 0)),
        S.round_cone((0, -0.040, 0.036), (0, -0.070, 0.026), 0.013, 0.005),
    ]
    legs = []
    for s in (1, -1):
        legs.append(S.round_cone((s * 0.014, -0.018, 0.024), (s * 0.015, -0.026, 0.006), 0.007, 0.004))   # fore
        legs.append(S.ellipsoid((s * 0.021, 0.040, 0.024), (0.011, 0.020, 0.016)))                          # thigh
        legs.append(S.round_cone((s * 0.022, 0.048, 0.018), (s * 0.022, 0.044, 0.006), 0.007, 0.004))

    def body(P):
        d = body_shapes[0](P)
        for sh in body_shapes[1:]:
            d = S.smin(d, sh(P), 0.012)
        for sh in legs:
            d = S.smin(d, sh(P), 0.006)
        d = d + noise3(P, 41, 180.0, 1, 0.0008)
        return np.maximum(d, -P[:, 2] + 0.002)
    sdf_part(k, body, (-0.04, -0.08, 0.0), (0.04, 0.08, 0.07), 0.0022, 1400, fur)
    # feet (pink)
    feet = [S.ellipsoid((s * 0.015, -0.030, 0.0035), (0.0055, 0.008, 0.003)) for s in (1, -1)] + \
           [S.ellipsoid((s * 0.022, 0.036, 0.0035), (0.0065, 0.016, 0.003)) for s in (1, -1)]

    def feetf(P):
        d = feet[0](P)
        for f in feet[1:]:
            d = np.minimum(d, f(P))
        return d
    sdf_part(k, feetf, (-0.03, -0.04, 0.0), (0.03, 0.055, 0.008), 0.0015, 220, skin)
    # ears
    ears = [S.ellipsoid((s * 0.0135, -0.028, 0.051), (0.0085, 0.0028, 0.0095), R=S.rot_matrix(-15, 0, s * 25))
            for s in (1, -1)]
    sdf_part(k, lambda P: np.minimum(ears[0](P), ears[1](P)), (-0.026, -0.036, 0.038), (0.026, -0.018, 0.064), 0.0012,
             260, skin)
    # nose + eyes
    k.sphere(0.0035, (0, -0.0735, 0.026), skin, n=8, rings=5)
    for s in (1, -1):
        k.sphere(0.0036, (s * 0.0125, -0.047, 0.042), eye, n=10, rings=6)
    # tail: tapered tube along +Y curling slightly
    tail_pts = [(0, 0.066, 0.024), (0, 0.082, 0.017), (0.002, 0.098, 0.011), (0.006, 0.114, 0.007),
                (0.011, 0.130, 0.005), (0.016, 0.146, 0.004), (0.019, 0.162, 0.0035), (0.020, 0.178, 0.003),
                (0.018, 0.194, 0.0028)]
    radii = [0.0058, 0.0050, 0.0043, 0.0037, 0.0031, 0.0026, 0.0021, 0.0017, 0.0012]
    taper_tube(k, tail_pts, radii, skin, n=7)
    # whiskers
    wh = M('Whisker', color=(0.85, 0.85, 0.82), rough=0.4, texture=None)
    for s in (1, -1):
        for j in range(2):
            k.tube([(s * 0.004, -0.068, 0.027 + j * 0.003), (s * 0.030, -0.060 + j * 0.006, 0.030 + j * 0.006)], 0.0004,
                   wh, n=3)
    ob = k.finish(uv_scale=20.0, smooth_angle=80)
    Vb = bl.get_verts(ob)
    oy = float(Vb[:, 1].min() + Vb[:, 1].max()) / 2
    ox = float(Vb[:, 0].min() + Vb[:, 0].max()) / 2
    oz = float(Vb[:, 2].min())
    ob.data.transform(Matrix.Translation((-ox, -oy, -oz)))
    off = np.array([ox, oy, oz])

    def sh(p):
        return tuple(np.array(p) - off)
    # --- armature
    arm = bpy.data.armatures.new('RatArmature')
    aob = bpy.data.objects.new('RatArmature', arm)
    bpy.context.scene.collection.objects.link(aob)
    bl.activate(aob)
    bpy.ops.object.mode_set(mode='EDIT')
    eb = arm.edit_bones
    bones = [('Body', (0, 0.050, 0.030), (0, -0.010, 0.032), None),
             ('Head', (0, -0.010, 0.032), (0, -0.070, 0.028), 'Body'),
             ('Tail1', (0, 0.066, 0.024), (0.002, 0.098, 0.011), 'Body'),
             ('Tail2', (0.002, 0.098, 0.011), (0.011, 0.130, 0.005), 'Tail1'),
             ('Tail3', (0.011, 0.130, 0.005), (0.018, 0.194, 0.0028), 'Tail2')]
    for name, h, t, par in bones:
        b = eb.new(name)
        b.head = Vector(sh(h))
        b.tail = Vector(sh(t))
        b.align_roll(Vector((0, 0, 1)))
        if par:
            b.parent = eb[par]
            b.use_connect = (Vector(eb[par].tail) - Vector(sh(h))).length < 1e-6
    bpy.ops.object.mode_set(mode='OBJECT')
    for pb in aob.pose.bones:
        pb.rotation_mode = 'QUATERNION'
    # --- skin weights: tail by arc length, head by y, rest body
    V = bl.get_verts(ob) + off
    tp = np.array(tail_pts)
    seg_len = np.linalg.norm(np.diff(tp, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg_len)])
    # nearest point parameter on the tail polyline
    best_d = np.full(len(V), 1e9)
    best_s = np.zeros(len(V))
    for i in range(len(tp) - 1):
        a, b_ = tp[i], tp[i + 1]
        ab = b_ - a
        t = np.clip(((V - a) @ ab) / (ab @ ab), 0, 1)
        P = a + t[:, None] * ab
        d = np.linalg.norm(V - P, axis=1)
        m = d < best_d
        best_d[m] = d[m]
        best_s[m] = cum[i] + t[m] * seg_len[i]
    is_tail = (best_d < 0.0075) & (V[:, 1] > 0.064)
    W = {n: np.zeros(len(V)) for n in ('Body', 'Head', 'Tail1', 'Tail2', 'Tail3')}
    knots = [0.0, cum[2], cum[4], cum[-1]]   # Tail1 start, Tail2 start, Tail3 start

    def tri(x, a, b, c):
        return np.clip(np.minimum((x - a) / max(b - a, 1e-6), (c - x) / max(c - b, 1e-6)), 0, 1)
    s_ = best_s
    w1 = np.where(s_ < knots[1], 1.0, tri(s_, knots[0], knots[1], knots[2]))
    w2 = tri(s_, knots[1], knots[2], knots[3])
    w3 = np.where(s_ > knots[2], np.clip((s_ - knots[2]) / max(knots[3] - knots[2], 1e-6) * 2.0, 0, 1), 0.0)
    wsum = w1 + w2 + w3 + 1e-9
    W['Tail1'][is_tail] = (w1 / wsum)[is_tail]
    W['Tail2'][is_tail] = (w2 / wsum)[is_tail]
    W['Tail3'][is_tail] = (w3 / wsum)[is_tail]
    head_w = np.clip((-V[:, 1] - 0.012) / 0.02, 0, 1)
    W['Head'][~is_tail] = head_w[~is_tail]
    W['Body'][~is_tail] = 1 - head_w[~is_tail]
    for n_, w in W.items():
        vg = ob.vertex_groups.new(name=n_)
        for val in np.unique(np.round(w[w > 0.001], 3)):
            idx = np.nonzero(np.abs(np.round(w, 3) - val) < 1e-9)[0].tolist()
            vg.add(idx, float(val), 'REPLACE')
    ob.parent = aob
    m = ob.modifiers.new('Armature', 'ARMATURE')
    m.object = aob
    # --- 'Scurry' action: looping tail wiggle + body bob, 30 fps, 16 frames
    N = 16
    if aob.animation_data is None:
        aob.animation_data_create()
    from mathutils import Quaternion
    for f in range(N + 1):
        ph = 2 * math.pi * (f % N) / N
        pb = aob.pose.bones
        pb['Body'].location = (0, 0, 0.0035 * abs(math.sin(ph)))          # bone-local; Y = along body
        pb['Body'].rotation_quaternion = Quaternion((1, 0, 0), math.radians(4 * math.sin(2 * ph)))
        pb['Head'].rotation_quaternion = Quaternion((1, 0, 0), math.radians(-5 * math.sin(2 * ph + 0.6))) @ \
            Quaternion((0, 0, 1), math.radians(6 * math.sin(ph)))
        for i, bn in enumerate(('Tail1', 'Tail2', 'Tail3')):
            amp = (10, 16, 22)[i]
            pb[bn].rotation_quaternion = Quaternion((0, 0, 1), math.radians(amp * math.sin(ph - 0.9 * (i + 1)))) @ \
                Quaternion((1, 0, 0), math.radians(3 * math.sin(2 * ph - i)))
        pb['Body'].keyframe_insert('location', frame=f)
        for bn in ('Body', 'Head', 'Tail1', 'Tail2', 'Tail3'):
            pb[bn].keyframe_insert('rotation_quaternion', frame=f)
    act = aob.animation_data.action
    act.name = 'Scurry'
    act.use_fake_user = True
    act.use_frame_range = True
    act.frame_range = (0, N)
    act.use_cyclic = True
    try:
        for fc in act.fcurves:
            for kp in fc.keyframe_points:
                kp.interpolation = 'LINEAR'
    except Exception:
        try:
            for layer in act.layers:
                for strip in layer.strips:
                    for cb in strip.channelbags:
                        for fc in cb.fcurves:
                            for kp in fc.keyframe_points:
                                kp.interpolation = 'LINEAR'
        except Exception:
            pass
    tr = aob.animation_data.nla_tracks.new()
    tr.name = 'Scurry'
    st = tr.strips.new('Scurry', 0, act)
    st.name = 'Scurry'
    tr.mute = True
    aob.animation_data.action = None
    for pb in aob.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = N
    return [ob, aob]

# ================================================================== render / main
def render(ob, name, wall=None, yaw=-35, pitch=20, extra=None, frame=None):
    bl.setup_render(700, 20)
    bpy.context.scene.view_settings.exposure = -0.9
    V = np.concatenate([bl.get_verts(o) @ np.array(o.matrix_world.to_3x3()).T + np.array(o.matrix_world.translation)
                        for o in [ob] + [c for c in ob.children if c.type == 'MESH']])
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
    out = os.path.join(SCR, 'pr_%s.png' % name)
    bl.render_view(out, target=tuple(ctr), dist=size * 2.0, yaw=yaw, pitch=pitch, lens=50)
    if extra:
        for (suffix, y2, p2) in extra:
            bl.render_view(os.path.join(SCR, 'pr_%s_%s.png' % (name, suffix)), target=tuple(ctr), dist=size * 2.0,
                           yaw=y2, pitch=p2, lens=50)
    bl.clear_stage()
    return out


ASSETS = {}


def reg(name, fn, **kw):
    ASSETS[name] = (fn, kw)


reg('bunk', bunk)
reg('bunk_rusty', lambda: bunk(junk=True))
reg('toilet', toilet)
reg('toilet_broken', lambda: toilet(junk=True))
reg('table', table)
reg('desk', desk)
reg('shower', shower, wall=WALL_Y)
reg('shower_broken', lambda: shower(junk=True), wall=WALL_Y)
reg('stove', stove)
reg('stove_broken', lambda: stove(junk=True))
reg('fridge', fridge)

reg('medbed', medbed)
reg('generator', generator)
reg('generator_broken', lambda: generator(junk=True))
reg('tv', tv)
reg('workbench', workbench)
reg('bookshelf', bookshelf)
reg('weights', weights)
reg('laundry', laundry)
reg('camera', camera, wall=0.0, lift=2.2, yaw=-60, pitch=10)
reg('camera_broken', lambda: camera(junk=True), wall=0.0, lift=2.2, yaw=-60, pitch=10)
reg('phone', phone, wall=WALL_Y)
reg('debris', debris)
reg('server', server)
reg('crt', crt)
reg('rat_nest', rat_nest)
reg('rat', rat, anim=True)

def build(name, preview=True):
    fn, kw = ASSETS[name]
    K.new_scene()
    K._TEX.clear()
    ob = fn()
    objs = [ob] if not isinstance(ob, (list, tuple)) else list(ob)
    main_ob = objs[0]
    path = os.path.join(bl.MODELS, name + '.glb')
    if len(objs) == 1:
        K.export(main_ob, path)
    else:
        bl.export_glb(path, objects=objs, animations=kw.get('anim', False))
    mesh_obs = [o for o in bpy.data.objects if o.type == 'MESH' and o.users_collection and
                o.users_collection[0].name != 'PreviewStage']
    tris = sum(bl.tri_count(o) for o in mesh_obs)
    V = np.concatenate([bl.get_verts(o) @ np.array(o.matrix_world.to_3x3()).T + np.array(o.matrix_world.translation)
                        for o in mesh_obs])
    lo, hi = V.min(axis=0), V.max(axis=0)
    mats = sorted({m.name for o in mesh_obs for m in o.data.materials if m})
    REPORT[name] = dict(tris=tris, lo=np.round(lo, 3).tolist(), hi=np.round(hi, 3).tolist(), mats=mats)
    print('[props] %-15s tris %5d  min %s  max %s  size %s\n         mats %s' % (
        name, tris, np.round(lo, 3), np.round(hi, 3), np.round(hi - lo, 3), ', '.join(mats)), flush=True)
    if TRI_LOG:
        agg = {}
        for ln, t in TRI_LOG:
            agg[ln] = agg.get(ln, 0) + t
        print('   tri hotspots:', sorted(agg.items(), key=lambda a: -a[1])[:12], flush=True)
        TRI_LOG.clear()
    if preview:
        if kw.get('lift'):
            for o in objs:
                if o.parent is None:
                    o.location.z += kw['lift']
            bpy.context.view_layer.update()
        wall = kw.get('wall')
        render(main_ob if main_ob.type == 'MESH' else mesh_obs[0], name, wall=wall, yaw=kw.get('yaw', -35),
               pitch=kw.get('pitch', 20), extra=kw.get('extra'))
        arm = next((o for o in objs if o.type == 'ARMATURE'), None)
        if arm is not None and kw.get('anim'):
            # preview a mid-cycle pose of the first action
            act = bpy.data.actions[0]
            arm.animation_data.action = act
            try:
                arm.animation_data.action_slot = act.slots[0]
            except Exception:
                pass
            bpy.context.scene.frame_set(5)
            render(main_ob, name + '_pose', yaw=-120, pitch=35)
            arm.animation_data.action = None
            bpy.context.scene.frame_set(0)


def contact_sheet(names, cols=6, cell=350):
    """Tile the preview renders into one overview image."""
    tiles = []
    for n in names:
        f = os.path.join(SCR, 'pr_%s.png' % n)
        if not os.path.exists(f):
            continue
        img = bpy.data.images.load(f)
        w, h = img.size
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(h, w, 4)
        step = max(1, w // cell)
        tiles.append(px[::step, ::step][:cell, :cell])
        bpy.data.images.remove(img)
    if not tiles:
        return
    rows = (len(tiles) + cols - 1) // cols
    sheet = np.ones((rows * cell, cols * cell, 4), dtype=np.float32)
    for i, t in enumerate(tiles):
        r, c = divmod(i, cols)
        r = rows - 1 - r          # image rows are bottom-up
        sheet[r * cell:r * cell + t.shape[0], c * cell:c * cell + t.shape[1]] = t
    out = bpy.data.images.new('ContactSheet', cols * cell, rows * cell, alpha=True)
    out.pixels.foreach_set(sheet.ravel())
    out.filepath_raw = os.path.join(SCR, 'props_contact_sheet.png')
    out.file_format = 'PNG'
    out.save()
    print('[props] contact sheet:', out.filepath_raw, flush=True)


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
