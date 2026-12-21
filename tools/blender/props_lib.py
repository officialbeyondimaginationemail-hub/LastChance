"""Hard-surface modelling kit for props/equipment/doors.

Parts are bevelled primitives (applied bevel + smooth-by-angle + weighted normals) joined into a
single object per asset. UVs are world-scale box projections so the procedural tileable
textures (generated with numpy, packed into the .glb) have a consistent texel density.
"""
import math
import os
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler
import bl

TEX_N = 512
_TEX = {}


# ------------------------------------------------------------------ procedural textures
def fbm(n, beta=2.0, seed=0, aniso=(1.0, 1.0)):
    """Tileable fractal noise via FFT filtering, normalised to [0, 1]."""
    rng = np.random.default_rng(seed)
    w = rng.standard_normal((n, n))
    F = np.fft.fft2(w)
    fy = np.fft.fftfreq(n)[:, None] * aniso[1]
    fx = np.fft.fftfreq(n)[None, :] * aniso[0]
    f = np.sqrt(fx * fx + fy * fy)
    f[0, 0] = 1.0
    F *= 1.0 / f ** (beta / 2.0)
    F[0, 0] = 0
    out = np.real(np.fft.ifft2(F))
    out -= out.min()
    out /= out.max()
    return out


def image_from(name, rgb, alpha=None, noncolor=False):
    n = rgb.shape[0]
    img = bpy.data.images.new(name, rgb.shape[1], n, alpha=alpha is not None)
    a = np.ones((n, rgb.shape[1], 1)) if alpha is None else alpha[..., None]
    px = np.concatenate([np.clip(rgb, 0, 1), a], axis=2).astype(np.float32)
    img.pixels.foreach_set(px.ravel())
    if noncolor:
        img.colorspace_settings.name = 'Non-Color'
    img.pack()
    return img


def tex(kind):
    """Return a cached packed image of the given kind."""
    if kind in _TEX:
        return _TEX[kind]
    n = TEX_N
    if kind == 'grime':
        a = fbm(n, 2.2, 1)
        b = fbm(n, 1.6, 2)
        streak = fbm(n, 2.4, 3, aniso=(6.0, 0.4))
        v = 0.86 + 0.10 * a + 0.04 * b - 0.10 * np.clip(streak - 0.55, 0, 1)
        rgb = np.repeat(v[..., None], 3, axis=2)
        img = image_from('T_Grime', rgb)
    elif kind == 'rust':
        a = fbm(n, 2.0, 11)
        b = fbm(n, 1.4, 12)
        c = fbm(n, 2.6, 13, aniso=(0.5, 5.0))
        m = np.clip((a * 0.7 + c * 0.5 - 0.48) * 4.0, 0, 1)
        steel = np.array([0.42, 0.42, 0.42]) * (0.85 + 0.15 * b[..., None])
        rust1 = np.array([0.30, 0.12, 0.04])
        rust2 = np.array([0.50, 0.24, 0.08])
        rust = rust1 * (1 - b[..., None]) + rust2 * b[..., None]
        rgb = steel * (1 - m[..., None]) + rust * m[..., None]
        rgb *= (0.8 + 0.2 * fbm(n, 1.2, 14))[..., None]
        img = image_from('T_Rust', rgb)
    elif kind == 'rustpaint':
        # painted steel with chipped paint revealing rust (multiplied by the material colour)
        a = fbm(n, 2.1, 21)
        b = fbm(n, 1.5, 22)
        chip = np.clip((a - 0.62) * 8.0, 0, 1)
        dirt = 0.80 + 0.2 * b
        rust = np.array([0.55, 0.28, 0.12]) / 0.6
        rgb = np.ones((n, n, 3)) * dirt[..., None]
        rgb = rgb * (1 - chip[..., None]) + rust[None, None, :] * chip[..., None] * 0.9
        streak = fbm(n, 2.4, 23, aniso=(8.0, 0.3))
        rgb *= (1.0 - 0.35 * np.clip(streak - 0.5, 0, 1) * 2)[..., None]
        img = image_from('T_RustPaint', np.clip(rgb, 0, 1.6) / 1.6 * 1.25)
    elif kind == 'fabric':
        x = np.arange(n)
        X, Y = np.meshgrid(x, x)
        weave = 0.5 + 0.25 * np.sin(X * 2 * math.pi / 4.0) * np.sign(np.sin(Y * 2 * math.pi / 8.0)) \
            + 0.25 * np.sin(Y * 2 * math.pi / 4.0) * np.sign(np.sin(X * 2 * math.pi / 8.0 + 1))
        v = 0.82 + 0.10 * weave + 0.08 * fbm(n, 1.8, 31)
        img = image_from('T_Fabric', np.repeat(v[..., None], 3, axis=2))
    elif kind == 'wood':
        x = np.arange(n) / n
        X, Y = np.meshgrid(x, x)
        warp = fbm(n, 2.0, 41, aniso=(0.3, 6.0))
        rings = 0.5 + 0.5 * np.sin((X * 18.0 + warp * 3.0) * 2 * math.pi)
        base = np.array([0.42, 0.25, 0.13])
        rgb = base * (0.75 + 0.25 * rings[..., None]) * (0.85 + 0.15 * fbm(n, 1.5, 42))[..., None]
        img = image_from('T_Wood', rgb / 0.42)
    elif kind == 'concrete':
        v = 0.78 + 0.14 * fbm(n, 1.9, 51) + 0.08 * fbm(n, 1.1, 52)
        img = image_from('T_Concrete', np.repeat(v[..., None], 3, axis=2))
    elif kind == 'chainlink':
        # diamond wire mesh, alpha-tested
        x = np.arange(n) / n
        X, Y = np.meshgrid(x, x)
        k = 8.0
        u = (X + Y) * k
        v = (X - Y) * k
        du = np.abs(u - np.round(u))
        dv = np.abs(v - np.round(v))
        wire = (du < 0.045) | (dv < 0.045)
        rgb = np.ones((n, n, 3)) * 0.85
        img = image_from('T_ChainLink', rgb, alpha=wire.astype(np.float64))
    elif kind == 'wiredglass':
        x = np.arange(n) / n
        X, Y = np.meshgrid(x, x)
        g = ((np.abs((X * 16) % 1 - 0.5) > 0.47) | (np.abs((Y * 16) % 1 - 0.5) > 0.47))
        rgb = np.ones((n, n, 3)) * 0.85
        rgb[g] = 0.25
        img = image_from('T_WiredGlass', rgb)
    elif kind == 'screen':
        x = np.arange(n) / n
        X, Y = np.meshgrid(x, x)
        lines = 0.85 + 0.15 * np.sin(Y * n * math.pi / 2)
        rgb = np.zeros((n, n, 3))
        rgb[..., 1] = 0.35 * lines
        rgb[..., 0] = 0.05
        rgb[..., 2] = 0.08
        # some text-like blocks
        rng = np.random.default_rng(7)
        for i in range(18):
            y0 = 40 + i * 24
            x1 = 40 + int(rng.integers(80, 400))
            rgb[y0:y0 + 10, 40:x1, 1] = 0.9 * lines[y0:y0 + 10, 40:x1]
        img = image_from('T_Screen', rgb)
    elif kind == 'monitor':
        rng = np.random.default_rng(9)
        rgb = np.zeros((n, n, 3)) + np.array([0.08, 0.12, 0.2])
        for i in range(6):
            x0, y0 = int(rng.integers(0, 300)), int(rng.integers(0, 380))
            rgb[y0:y0 + 120, x0:x0 + 200] = rng.uniform(0.15, 0.6, 3)
        rgb[460:512] = [0.1, 0.1, 0.12]
        img = image_from('T_Monitor', rgb)
    else:
        raise KeyError(kind)
    _TEX[kind] = img
    return img


# ------------------------------------------------------------------ materials
def mat(name, color, rough=0.5, metal=0.0, texture=None, emission=None, alpha_clip=False, spec=0.5):
    if name in bpy.data.materials and bpy.data.materials[name].get('_kit'):
        return bpy.data.materials[name]
    img = tex(texture) if texture else None
    m = bl.material(name, color, rough=rough, metal=metal, image=img, emission=emission, spec=spec)
    m['_kit'] = True
    if alpha_clip and img is not None:
        nt = m.node_tree
        ti = [n for n in nt.nodes if n.type == 'TEX_IMAGE'][0]
        nt.links.new(ti.outputs['Alpha'], nt.nodes['Principled BSDF'].inputs['Alpha'])
        try:
            m.surface_render_method = 'DITHERED'
        except Exception:
            pass
        m.blend_method = 'CLIP' if hasattr(m, 'blend_method') else None
        m.alpha_threshold = 0.5 if hasattr(m, 'alpha_threshold') else None
    return m


# ------------------------------------------------------------------ geometry
def _obj_from_bm(bm, name):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def _place(ob, loc, rot, scale=None):
    ob.location = Vector(loc)
    ob.rotation_euler = Euler([math.radians(a) for a in rot], 'XYZ')
    if scale is not None:
        ob.scale = scale
    bl.activate(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def _bevel(ob, width, seg, angle=40):
    if width <= 0:
        return
    m = ob.modifiers.new('bev', 'BEVEL')
    m.width = width
    m.segments = seg
    m.limit_method = 'ANGLE'
    m.angle_limit = math.radians(angle)
    m.use_clamp_overlap = True
    m.harden_normals = False
    bl.apply_mod(ob, m)


class Kit:
    def __init__(self, name):
        self.name = name
        self.parts = []
        self.empties = []

    def _add(self, ob, material):
        if material is not None:
            ob.data.materials.append(material)
        self.parts.append(ob)
        return ob

    def box(self, size, loc, material, rot=(0, 0, 0), bevel=0.004, seg=2, taper=None):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        if taper is not None:  # scale the top face (x, y)
            for v in bm.verts:
                if v.co.z > 0:
                    v.co.x *= taper[0]
                    v.co.y *= taper[1]
        ob = _obj_from_bm(bm, 'box')
        _place(ob, loc, rot, Vector(size))
        _bevel(ob, min(bevel, min(size) * 0.45), seg)
        return self._add(ob, material)

    def cyl(self, r, h, loc, material, rot=(0, 0, 0), n=24, bevel=0.002, seg=2, r2=None, caps=True):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=caps, cap_tris=False, segments=n, radius1=r, radius2=r if r2 is None else r2,
                              depth=h)
        ob = _obj_from_bm(bm, 'cyl')
        _place(ob, loc, rot)
        _bevel(ob, min(bevel, r * 0.4, h * 0.4), seg, angle=50)
        return self._add(ob, material)

    def sphere(self, r, loc, material, n=16, rings=10, scale=(1, 1, 1), rot=(0, 0, 0)):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=n, v_segments=rings, radius=r)
        ob = _obj_from_bm(bm, 'sph')
        _place(ob, loc, rot, Vector(scale))
        return self._add(ob, material)

    def torus(self, R, r, loc, material, rot=(0, 0, 0), n=24, m=8, arc=360.0):
        verts = []
        faces = []
        nn = n if arc >= 360 else n + 1
        for i in range(nn):
            a = math.radians(arc) * i / n
            for j in range(m):
                b = 2 * math.pi * j / m
                verts.append(((R + r * math.cos(b)) * math.cos(a), (R + r * math.cos(b)) * math.sin(a), r * math.sin(b)))
        for i in range(n):
            i1 = (i + 1) % nn
            for j in range(m):
                j1 = (j + 1) % m
                faces.append((i * m + j, i1 * m + j, i1 * m + j1, i * m + j1))
        return self.mesh(verts, faces, material, loc, rot)

    def tube(self, pts, r, material, n=10, closed=False):
        """Sweep a circle along a polyline (pipes, bars, wires, handles)."""
        pts = [Vector(p) for p in pts]
        verts = []
        faces = []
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
                verts.append(tuple(p + (nrm * math.cos(a) + bnm * math.sin(a)) * r))
        for i in range(len(pts) - 1):
            for j in range(n):
                j1 = (j + 1) % n
                faces.append((i * n + j, i * n + j1, (i + 1) * n + j1, (i + 1) * n + j))
        if not closed:
            faces.append(tuple(range(n))[::-1])
            last = (len(pts) - 1) * n
            faces.append(tuple(range(last, last + n)))
        return self.mesh(verts, faces, material)

    def mesh(self, verts, faces, material, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.0):
        me = bpy.data.meshes.new('m')
        me.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
        me.validate()
        ob = bpy.data.objects.new('m', me)
        bpy.context.scene.collection.objects.link(ob)
        _place(ob, loc, rot)
        if bevel:
            _bevel(ob, bevel, 2)
        return self._add(ob, material)

    def plane(self, size, loc, material, rot=(0, 0, 0)):
        sx, sy = size
        v = [(-sx / 2, -sy / 2, 0), (sx / 2, -sy / 2, 0), (sx / 2, sy / 2, 0), (-sx / 2, sy / 2, 0)]
        return self.mesh(v, [(0, 1, 2, 3)], material, loc, rot)

    def lathe(self, profile, loc, material, rot=(0, 0, 0), n=24):
        """profile: [(r, z)] revolved around local Z."""
        verts = []
        faces = []
        m = len(profile)
        for i in range(n):
            a = 2 * math.pi * i / n
            for r, z in profile:
                verts.append((r * math.cos(a), r * math.sin(a), z))
        for i in range(n):
            i1 = (i + 1) % n
            for j in range(m - 1):
                faces.append((i * m + j, i1 * m + j, i1 * m + j + 1, i * m + j + 1))
        return self.mesh(verts, faces, material, loc, rot)

    def empty(self, name, loc, rot=(0, 0, 0)):
        self.empties.append((name, Vector(loc), rot))

    def finish(self, smooth_angle=42, uv_scale=1.0, dent=None, keep_parts=False):
        parts = [p for p in self.parts]
        bl.activate(parts[0])
        for p in parts[1:]:
            p.select_set(True)
        bpy.ops.object.join()
        ob = bpy.context.view_layer.objects.active
        ob.name = self.name
        ob.data.name = self.name
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bm.to_mesh(ob.data)
        bm.free()
        if dent is not None:
            dent(ob)
        bl.shade_smooth(ob, smooth_angle)
        try:
            bl.weighted_normals(ob)
        except Exception:
            pass
        box_uv(ob, uv_scale)
        for name, loc, rot in self.empties:
            e = bpy.data.objects.new(name, None)
            e.empty_display_size = 0.02
            bpy.context.scene.collection.objects.link(e)
            e.location = loc
            e.rotation_euler = Euler([math.radians(a) for a in rot], 'XYZ')
            e.parent = ob
        return ob


def box_uv(ob, scale=1.0):
    """World-space box projection UVs (1 UV unit = 1/scale metres)."""
    me = ob.data
    if not me.uv_layers:
        me.uv_layers.new(name='UVMap')
    uv = me.uv_layers.active.data
    nl = len(me.loops)
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get('co', co)
    co = co.reshape(-1, 3)
    vi = np.empty(nl, dtype=np.int32)
    me.loops.foreach_get('vertex_index', vi)
    pn = np.empty(len(me.polygons) * 3, dtype=np.float32)
    me.polygons.foreach_get('normal', pn)
    pn = np.abs(pn.reshape(-1, 3))
    lt = np.empty(len(me.polygons), dtype=np.int32)
    me.polygons.foreach_get('loop_total', lt)
    ax = np.repeat(np.argmax(pn, axis=1), lt)
    p = co[vi]
    u = np.where(ax == 0, p[:, 1], p[:, 0])
    v = np.where(ax == 2, p[:, 1], p[:, 2])
    uvs = np.stack([u, v], axis=1) * scale
    uv.foreach_set('uv', uvs.astype(np.float32).ravel())


def jitter(ob, amount, seed=0, scale=0.15, mask=None):
    """Low-frequency vertex displacement (dents / warping) for junk variants."""
    V = bl.get_verts(ob)
    rng = np.random.default_rng(seed)
    d = np.zeros_like(V)
    for i in range(4):
        k = rng.normal(size=3) / scale
        ph = rng.uniform(0, 6.28)
        dirv = rng.normal(size=3)
        d += np.sin(V @ k + ph)[:, None] * dirv[None, :] * amount / 2
    if mask is not None:
        d *= mask(V)[:, None]
    bl.set_verts(ob, V + d)


def new_scene():
    bl.reset()


def floor_origin(ob):
    """Move geometry so the origin is at floor centre of the footprint (bbox centre in X/Y, min Z)."""
    V = bl.get_verts(ob)
    c = Vector(((V[:, 0].min() + V[:, 0].max()) / 2, (V[:, 1].min() + V[:, 1].max()) / 2, V[:, 2].min()))
    return c


def dims(ob):
    V = bl.get_verts(ob)
    return V.max(axis=0) - V.min(axis=0), V.min(axis=0), V.max(axis=0)


def export(ob, path):
    objs = [ob] + list(ob.children)
    bl.export_glb(path, objects=objs, animations=False)
