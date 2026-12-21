"""Tiny signed-distance-field toolkit (numpy) + surface-nets mesher.

Used by the character generator: organic shapes (body, head, hands, clothes, hair)
are authored as smooth unions of analytic primitives, polygonised with surface nets,
projected back onto the exact surface, then decimated in Blender.
All coordinates are metres, Blender axes (Z up, character front = -Y).
"""
import math
import numpy as np

BIG = 1.0e3


def _v(x):
    return np.asarray(x, dtype=np.float64)


def rot_matrix(rx=0.0, ry=0.0, rz=0.0):
    """Rotation (degrees, applied X then Y then Z) as 3x3 local->world matrix."""
    rx, ry, rz = math.radians(rx), math.radians(ry), math.radians(rz)
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Rz @ Ry @ Rx


def frame_from(u, v):
    """Orthonormal local->world matrix whose local X = u, local Y ~ v (Gram-Schmidt)."""
    u = _v(u) / np.linalg.norm(u)
    v = _v(v) - np.dot(v, u) * u
    v /= np.linalg.norm(v)
    w = np.cross(u, v)
    return np.stack([u, v, w], axis=1)


class Shape:
    """A primitive: fn(local_points)->distance, with a world AABB (None = unbounded)."""

    def __init__(self, fn, bmin=None, bmax=None, tag=None):
        self.fn = fn
        self.bmin = None if bmin is None else _v(bmin)
        self.bmax = None if bmax is None else _v(bmax)
        self.tag = tag

    def __call__(self, P):
        return self.fn(P)


def _xform(c, R):
    c = _v(c)
    Rt = None if R is None else np.asarray(R, dtype=np.float64).T  # world->local

    def to_local(P):
        Q = P - c
        return Q if Rt is None else Q @ Rt.T

    return to_local


def _aabb_from_local(c, R, ext):
    c = _v(c)
    ext = _v(ext)
    if R is None:
        return c - ext, c + ext
    R = np.asarray(R)
    e = np.abs(R) @ ext
    return c - e, c + e


def sphere(c, r, tag=None):
    c = _v(c)
    return Shape(lambda P: np.linalg.norm(P - c, axis=1) - r, c - r, c + r, tag)


def ellipsoid(c, radii, R=None, tag=None):
    radii = _v(radii)
    tl = _xform(c, R)

    def fn(P):
        q = tl(P)
        k0 = np.linalg.norm(q / radii, axis=1)
        k1 = np.linalg.norm(q / (radii * radii), axis=1)
        k1 = np.maximum(k1, 1e-9)
        return k0 * (k0 - 1.0) / k1

    lo, hi = _aabb_from_local(c, R, radii)
    return Shape(fn, lo, hi, tag)


def round_cone(a, b, r1, r2, tag=None):
    """Inigo Quilez round cone between points a (radius r1) and b (radius r2)."""
    a = _v(a)
    b = _v(b)
    ba = b - a
    l2 = float(np.dot(ba, ba))
    rr = r1 - r2
    a2 = l2 - rr * rr
    il2 = 1.0 / l2

    def fn(P):
        pa = P - a
        y = pa @ ba
        z = y - l2
        xv = pa * l2 - np.outer(y, ba)
        x2 = np.einsum('ij,ij->i', xv, xv)
        y2 = y * y * l2
        z2 = z * z * l2
        k = math.copysign(1.0, rr) * rr * rr * x2
        out = np.empty(len(P))
        c1 = np.sign(z) * a2 * z2 > k
        c2 = np.sign(y) * a2 * y2 < k
        c3 = ~(c1 | c2)
        out[c1] = np.sqrt(x2[c1] + z2[c1]) * il2 - r2
        out[c2] = np.sqrt(x2[c2] + y2[c2]) * il2 - r1
        out[c3] = (np.sqrt(x2[c3] * a2 * il2) + y[c3] * rr) * il2 - r1
        return out

    rm = max(r1, r2)
    lo = np.minimum(a, b) - rm
    hi = np.maximum(a, b) + rm
    return Shape(fn, lo, hi, tag)


def capsule(a, b, r, tag=None):
    a = _v(a)
    b = _v(b)
    ba = b - a
    l2 = float(np.dot(ba, ba))

    def fn(P):
        pa = P - a
        h = np.clip((pa @ ba) / l2, 0.0, 1.0)
        return np.linalg.norm(pa - np.outer(h, ba), axis=1) - r

    return Shape(fn, np.minimum(a, b) - r, np.maximum(a, b) + r, tag)


def tapered_capsule_chain(pts, radii, tag=None):
    """List of round cones joined end to end (hard union)."""
    shapes = [round_cone(pts[i], pts[i + 1], radii[i], radii[i + 1], tag) for i in range(len(pts) - 1)]

    def fn(P):
        d = shapes[0](P)
        for s in shapes[1:]:
            d = np.minimum(d, s(P))
        return d

    lo = np.min([s.bmin for s in shapes], axis=0)
    hi = np.max([s.bmax for s in shapes], axis=0)
    return Shape(fn, lo, hi, tag)


def round_box(c, half, r, R=None, tag=None):
    half = _v(half)
    tl = _xform(c, R)

    def fn(P):
        q = np.abs(tl(P)) - (half - r)
        outside = np.linalg.norm(np.maximum(q, 0.0), axis=1)
        inside = np.minimum(np.max(q, axis=1), 0.0)
        return outside + inside - r

    lo, hi = _aabb_from_local(c, R, half)
    return Shape(fn, lo, hi, tag)


def cyl_y(c, r, half_h, R=None, rounding=0.0, tag=None):
    """Capped cylinder along local Y."""
    tl = _xform(c, R)

    def fn(P):
        q = tl(P)
        dx = np.sqrt(q[:, 0] ** 2 + q[:, 2] ** 2) - (r - rounding)
        dy = np.abs(q[:, 1]) - (half_h - rounding)
        o = np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2)
        return o + np.minimum(np.maximum(dx, dy), 0.0) - rounding

    lo, hi = _aabb_from_local(c, R, (r, half_h, r))
    return Shape(fn, lo, hi, tag)


def torus(c, R_major, r_minor, R=None, tag=None):
    """Torus in local XY plane (axis = local Z)."""
    tl = _xform(c, R)

    def fn(P):
        q = tl(P)
        qx = np.sqrt(q[:, 0] ** 2 + q[:, 1] ** 2) - R_major
        return np.sqrt(qx * qx + q[:, 2] ** 2) - r_minor

    ext = (R_major + r_minor, R_major + r_minor, r_minor)
    lo, hi = _aabb_from_local(c, R, ext)
    return Shape(fn, lo, hi, tag)


def halfspace(n, d0, tag=None):
    """Distance to plane n.p = d0; negative on the side n.p < d0."""
    n = _v(n) / np.linalg.norm(n)
    return Shape(lambda P: P @ n - d0, None, None, tag)


def custom(fn, bmin=None, bmax=None, tag=None):
    return Shape(fn, bmin, bmax, tag)


# ---------------------------------------------------------------- smooth ops
def smin(a, b, k):
    if k <= 0:
        return np.minimum(a, b)
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b + (a - b) * h - k * h * (1.0 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


class Program:
    """Ordered list of CSG operations applied to an accumulated field."""

    def __init__(self):
        self.ops = []

    def copy(self):
        p = Program()
        p.ops = list(self.ops)
        return p

    def restricted(self, bmin, bmax):
        """Copy without bounded add/sub/disp ops that cannot influence the given box."""
        bmin = _v(bmin)
        bmax = _v(bmax)
        p = Program()
        for op, s, k in self.ops:
            if op in ('add', 'sub', 'disp') and s is not None and s.bmin is not None:
                m = k * 1.5 + 1e-4
                if np.any(s.bmin - m > bmax) or np.any(s.bmax + m < bmin):
                    continue
            p.ops.append((op, s, k))
        return p

    def add(self, s, k=0.0):
        self.ops.append(('add', s, k))
        return self

    def sub(self, s, k=0.0):
        self.ops.append(('sub', s, k))
        return self

    def inter(self, s, k=0.0):
        self.ops.append(('inter', s, k))
        return self

    def offset(self, t):
        """Inflate everything so far by t metres."""
        self.ops.append(('offset', None, t))
        return self

    def disp(self, fn, bmin=None, bmax=None):
        """Add fn(P) (displacement, + = inwards) inside the AABB."""
        self.ops.append(('disp', Shape(fn, bmin, bmax), 0.0))
        return self

    def eval(self, P):
        P = np.asarray(P, dtype=np.float64)
        F = np.full(len(P), BIG)
        for op, s, k in self.ops:
            if op == 'offset':
                F -= k
                continue
            if s is None or s.bmin is None or op == 'inter':
                idx = slice(None)
                Q = P
            else:
                m = k * 1.5 + 1e-4
                lo = s.bmin - m
                hi = s.bmax + m
                mask = ((P[:, 0] >= lo[0]) & (P[:, 0] <= hi[0]) & (P[:, 1] >= lo[1]) & (P[:, 1] <= hi[1])
                        & (P[:, 2] >= lo[2]) & (P[:, 2] <= hi[2]))
                idx = np.nonzero(mask)[0]
                if len(idx) == 0:
                    continue
                Q = P[idx]
            d = s(Q)
            if op == 'add':
                F[idx] = smin(F[idx], d, k)
            elif op == 'sub':
                F[idx] = smax(F[idx], -d, k)
            elif op == 'inter':
                F[idx] = smax(F[idx], d, k)
            elif op == 'disp':
                F[idx] = F[idx] + d
        return F

    def gradient(self, P, h=4e-4):
        g = np.zeros_like(P)
        for i in range(3):
            e = np.zeros(3)
            e[i] = h
            g[:, i] = (self.eval(P + e) - self.eval(P - e)) / (2 * h)
        return g


# ---------------------------------------------------------------- meshing
_CORNERS = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
_EDGES = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]


def sample_grid(prog, bmin, bmax, h, chunk=2_000_000):
    bmin = _v(bmin)
    bmax = _v(bmax)
    n = np.maximum(np.ceil((bmax - bmin) / h).astype(int) + 1, 2)
    xs = bmin[0] + np.arange(n[0]) * h
    ys = bmin[1] + np.arange(n[1]) * h
    zs = bmin[2] + np.arange(n[2]) * h
    F = np.empty((n[0], n[1], n[2]))
    # chunk along x slabs
    per_slab = n[1] * n[2]
    step = max(1, chunk // per_slab)
    Y, Z = np.meshgrid(ys, zs, indexing='ij')
    for i0 in range(0, n[0], step):
        i1 = min(n[0], i0 + step)
        X = np.repeat(xs[i0:i1], per_slab)
        P = np.stack([X, np.tile(Y.ravel(), i1 - i0), np.tile(Z.ravel(), i1 - i0)], axis=1)
        F[i0:i1] = prog.eval(P).reshape(i1 - i0, n[1], n[2])
    return F, bmin


class FnField:
    """Wrap an arbitrary fn(P)->distance so it can be meshed like a Program."""

    def __init__(self, fn):
        self.fn = fn

    def eval(self, P):
        return self.fn(np.asarray(P, dtype=np.float64))

    def gradient(self, P, h=4e-4):
        g = np.zeros_like(P)
        for i in range(3):
            e = np.zeros(3)
            e[i] = h
            g[:, i] = (self.eval(P + e) - self.eval(P - e)) / (2 * h)
        return g


def sample_grid_nb(prog, bmin, bmax, h, factor=4, chunk=1_500_000):
    """Narrow-band sampling: coarse grid first, fine samples only near the surface."""
    bmin = _v(bmin)
    bmax = _v(bmax)
    hc = h * factor
    Fc, _ = sample_grid(prog, bmin, bmax + hc, hc, chunk)
    nc = np.array(Fc.shape)
    n = np.maximum(np.ceil((bmax - bmin) / h).astype(int) + 1, 2)
    # coarse cells near the surface
    near = np.abs(Fc) < hc * 1.9
    cell = near[:-1, :-1, :-1] | near[1:, :-1, :-1] | near[:-1, 1:, :-1] | near[:-1, :-1, 1:] | \
        near[1:, 1:, :-1] | near[1:, :-1, 1:] | near[:-1, 1:, 1:] | near[1:, 1:, 1:]
    sgn = np.repeat(np.repeat(np.repeat(Fc, factor, 0), factor, 1), factor, 2)
    F = np.ascontiguousarray(sgn[:n[0], :n[1], :n[2]])
    F = np.where(F < 0, -BIG, BIG)
    ci, cj, ck = np.nonzero(cell)
    # fine index blocks (inclusive of the far corner)
    off = np.arange(factor + 1)
    oi, oj, ok = np.meshgrid(off, off, off, indexing='ij')
    oi, oj, ok = oi.ravel(), oj.ravel(), ok.ravel()
    fi = (ci[:, None] * factor + oi[None, :]).ravel()
    fj = (cj[:, None] * factor + oj[None, :]).ravel()
    fk = (ck[:, None] * factor + ok[None, :]).ravel()
    m = (fi < n[0]) & (fj < n[1]) & (fk < n[2])
    lin = np.unique(np.ravel_multi_index((fi[m], fj[m], fk[m]), tuple(n)))
    ii, jj, kk = np.unravel_index(lin, tuple(n))
    Pts = np.stack([ii, jj, kk], axis=1) * h + bmin
    vals = np.empty(len(Pts))
    for a in range(0, len(Pts), chunk):
        vals[a:a + chunk] = prog.eval(Pts[a:a + chunk])
    F.ravel()[lin] = vals
    return F, bmin


def polygonise(F, origin, h):
    """Manifold quad mesh of the zero level set (OpenVDB if available, else surface nets)."""
    try:
        import openvdb as vdb
    except ImportError:
        return surface_nets(F, origin, h)
    G = np.clip(F, -h * 3, h * 3).astype(np.float32)
    g = vdb.FloatGrid(float(h * 3))
    g.copyFromArray(G)
    pts, quads = g.convertToQuads(isovalue=0.0)
    V = np.asarray(pts, dtype=np.float64) * h + origin
    Q = np.asarray(quads, dtype=np.int64)
    return V, Q


def surface_nets(F, origin, h):
    """Return (verts (M,3), quads (Q,4)) of the zero level set; outward winding."""
    nx, ny, nz = F.shape
    inside = F < 0
    cv = [F[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k] for (i, j, k) in _CORNERS]
    cin = [inside[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k] for (i, j, k) in _CORNERS]
    cnt_in = np.zeros(cv[0].shape, dtype=np.int8)
    for c in cin:
        cnt_in += c
    active = (cnt_in > 0) & (cnt_in < 8)
    ci, cj, ck = np.nonzero(active)
    M = len(ci)
    acc = np.zeros((M, 3))
    cnt = np.zeros(M)
    vals = [c[active] for c in cv]
    for a, b in _EDGES:
        fa = vals[a]
        fb = vals[b]
        m = (fa < 0) != (fb < 0)
        t = fa[m] / (fa[m] - fb[m])
        pa = np.array(_CORNERS[a], dtype=np.float64)
        pb = np.array(_CORNERS[b], dtype=np.float64)
        acc[m] += pa + t[:, None] * (pb - pa)
        cnt[m] += 1
    verts = (np.stack([ci, cj, ck], axis=1) + acc / cnt[:, None]) * h + origin
    vid = np.full(active.shape, -1, dtype=np.int64)
    vid[ci, cj, ck] = np.arange(M)
    quads = []
    # x edges
    a = inside[:-1, 1:-1, 1:-1]
    b = inside[1:, 1:-1, 1:-1]
    i, j, k = np.nonzero(a != b)
    j += 1
    k += 1
    q = np.stack([vid[i, j - 1, k - 1], vid[i, j, k - 1], vid[i, j, k], vid[i, j - 1, k]], axis=1)
    flip = ~a[i, j - 1, k - 1]
    q[flip] = q[flip][:, ::-1]
    quads.append(q)
    # y edges: plane (z, x)
    a = inside[1:-1, :-1, 1:-1]
    b = inside[1:-1, 1:, 1:-1]
    i, j, k = np.nonzero(a != b)
    i += 1
    k += 1
    q = np.stack([vid[i - 1, j, k - 1], vid[i - 1, j, k], vid[i, j, k], vid[i, j, k - 1]], axis=1)
    flip = ~a[i - 1, j, k - 1]
    q[flip] = q[flip][:, ::-1]
    quads.append(q)
    # z edges: plane (x, y)
    a = inside[1:-1, 1:-1, :-1]
    b = inside[1:-1, 1:-1, 1:]
    i, j, k = np.nonzero(a != b)
    i += 1
    j += 1
    q = np.stack([vid[i - 1, j - 1, k], vid[i, j - 1, k], vid[i, j, k], vid[i - 1, j, k]], axis=1)
    flip = ~a[i - 1, j - 1, k]
    q[flip] = q[flip][:, ::-1]
    quads.append(q)
    quads = np.concatenate(quads, axis=0)
    quads = quads[(quads >= 0).all(axis=1)]
    return verts, quads


def project_to_surface(prog, V, iters=3):
    V = V.copy()
    for _ in range(iters):
        f = prog.eval(V)
        g = prog.gradient(V)
        gl = np.einsum('ij,ij->i', g, g)
        gl = np.maximum(gl, 1e-6)
        step = (f / gl)[:, None] * g
        # clamp step so bad gradients don't explode
        sl = np.linalg.norm(step, axis=1)
        lim = 0.004
        s = np.where(sl > lim, 0.0, 1.0)  # far/ambiguous vertices stay put
        V -= step * s[:, None]
    return V


def mesh_program(prog, bmin, bmax, h, project=True, narrow=True):
    if narrow:
        F, org = sample_grid_nb(prog, bmin, bmax, h)
    else:
        F, org = sample_grid(prog, bmin, bmax, h)
    V, Q = polygonise(F, org, h)
    if project and len(V):
        V = project_to_surface(prog, V, iters=2)
    return V, Q


def sdf_ao(prog, V, N, dist=(0.006, 0.014, 0.028, 0.05), strength=1.0):
    """Classic SDF ambient occlusion at points V with normals N (0=dark, 1=open)."""
    occ = np.zeros(len(V))
    w = 1.0
    tot = 0.0
    for d in dist:
        f = prog.eval(V + N * d)
        occ += w * np.clip(d - f, 0, None) / d
        tot += w
        w *= 0.7
    return np.clip(1.0 - strength * occ / tot, 0.0, 1.0)


def as_shape(field, bmin=None, bmax=None, tag=None):
    return Shape(lambda P: field.eval(P), bmin, bmax, tag)


def march(field, O, D, tmax=1.0, steps=96):
    """Sphere-trace rays (O,D: (N,3)); returns hit points (nan where missed)."""
    O = np.asarray(O, dtype=np.float64)
    D = np.asarray(D, dtype=np.float64)
    D = D / np.linalg.norm(D, axis=1, keepdims=True)
    t = np.zeros(len(O))
    hit = np.zeros(len(O), dtype=bool)
    for _ in range(steps):
        P = O + D * t[:, None]
        f = field.eval(P)
        hit |= np.abs(f) < 2e-4
        t = np.where(hit, t, t + np.maximum(f * 0.8, 2e-4))
        if np.all(hit | (t > tmax)):
            break
    P = O + D * t[:, None]
    P[~hit] = np.nan
    return P


def surface_frame(field, p):
    """Point on surface + outward normal for a single point near the surface."""
    p = np.asarray(p, dtype=np.float64)[None, :]
    p = project_to_surface(field, p, iters=4)
    g = field.gradient(p)[0]
    return p[0], g / np.linalg.norm(g)
