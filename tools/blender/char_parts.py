"""Outfits, shoes, hair, beard, brows and cap for the character, authored as SDF fields
relative to the anatomy (see anatomy.py). Each garment is a list of named parts; the union
is meshed once and every face takes the material of the closest part."""
import math
import numpy as np
import sdf
from sdf import (Program, sphere, ellipsoid, round_cone, capsule, round_box, torus, rot_matrix, frame_from,
                 smin, smax, BIG)
import anatomy as A
from anatomy import V, J, side

# ------------------------------------------------------------------ shared helpers
_BASE = None
_HEAD = None
_SCALP = None


def base_body():
    """Body without head detail / hands / feet: the surface clothes are offset from."""
    global _BASE
    if _BASE is None:
        _BASE = A.body_program(hands=False, feet=False, head=True)
    return _BASE


def head_prog():
    global _HEAD
    if _HEAD is None:
        P = Program()
        A.add_head(P)
        _HEAD = P
    return _HEAD


def scalp_prog():
    global _SCALP
    if _SCALP is None:
        P = Program()
        P.add(ellipsoid(V(0, 0.016, 1.700), V(0.0765, 0.097, 0.081)), 0.0)
        P.add(ellipsoid(V(0, 0.020, 1.728), V(0.0725, 0.084, 0.054)), 0.02)
        P.add(ellipsoid(V(0, -0.040, 1.722), V(0.065, 0.052, 0.056)), 0.02)
        P.add(round_cone(V(0, 0.014, 1.560), V(0, 0.012, 1.640), 0.054, 0.048), 0.02)
        _SCALP = P
    return _SCALP


def ev(shape, P):
    return shape(P)


def seg_t(P, a, b):
    """Normalised position along segment a->b and the axis direction."""
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    d = b - a
    L = np.linalg.norm(d)
    d = d / L
    return (P - a) @ d, d, L


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def rings(P, a, b, center, width, wavelength, amp, phase=0.0):
    """Fold ridges around the segment axis a->b, centred at distance `center` along it."""
    t, d, L = seg_t(P, a, b)
    env = np.exp(-((t - center) / width) ** 2)
    return amp * env * np.sin(2 * math.pi * t / wavelength + phase)


def bounded_cut(P, n, p0, bmin, bmax):
    """Half-space n.(p-p0) <= 0 applied only inside an AABB (returns value for smax)."""
    n = np.asarray(n, float)
    n = n / np.linalg.norm(n)
    inside = np.all((P >= bmin) & (P <= bmax), axis=1)
    return np.where(inside, (P - p0) @ n, -1.0)


def in_box(P, bmin, bmax):
    return np.all((P >= np.asarray(bmin)) & (P <= np.asarray(bmax)), axis=1)


def clumps(P, amp, scale, seed=0.0):
    """Cheap pseudo-noise from summed sines (hair clumps / fabric irregularity)."""
    x, y, z = P[:, 0] / scale, P[:, 1] / scale, P[:, 2] / scale
    n = (np.sin(1.7 * x + 3.1 * y + seed) * np.sin(2.3 * y - 1.3 * z + 0.7 * seed)
         + 0.6 * np.sin(3.7 * z + 2.9 * x - seed) * np.sin(4.1 * x - 3.3 * y + 1.1)
         + 0.35 * np.sin(7.3 * x + 5.9 * z + seed * 2.0))
    return amp * n / 1.95


def arm_pts(s):
    return side(J['shoulder'], s), side(J['elbow'], s), side(J['wrist'], s)


def leg_pts(s):
    return side(J['hip'], s), side(J['knee'], s), side(J['ankle'], s)


class Garment:
    """parts: list of (material_name, fn(P, B) -> distance). B = base body SDF at P."""

    def __init__(self, name, parts, base=None, k_union=0.0, post=None, regions=None):
        self.name = name
        self.parts = parts
        self.regions = regions or []
        self.base = base if base is not None else base_body()
        self.k = k_union
        self.post = post

    def part_dists(self, P):
        P = np.asarray(P, dtype=np.float64)
        B = self.base.eval(P)
        return [fn(P, B) for _, fn in self.parts]

    def eval(self, P):
        ds = self.part_dists(P)
        d = ds[0]
        for e in ds[1:]:
            d = smin(d, e, self.k) if self.k > 0 else np.minimum(d, e)
        if self.post is not None:
            d = self.post(np.asarray(P, dtype=np.float64), d)
        return d

    def gradient(self, P, h=4e-4):
        g = np.zeros_like(P)
        for i in range(3):
            e = np.zeros(3)
            e[i] = h
            g[:, i] = (self.eval(P + e) - self.eval(P - e)) / (2 * h)
        return g

    def classify(self, C):
        ds = np.stack(self.part_dists(C), axis=1)
        idx = np.argmin(ds, axis=1)
        # surface regions (painted areas laid on the main part) override the material
        for j, (_, fn) in enumerate(self.regions):
            m = fn(C) & (idx == 0)
            idx[m] = len(self.parts) + j
        return idx

    def materials(self):
        return [m for m, _ in self.parts] + [m for m, _ in self.regions]


# ------------------------------------------------------------------ common garment pieces
def sleeve_tubes(P, s, r0=0.058, r1=0.044):
    S, E, W = arm_pts(s)
    ad = (W - S) / np.linalg.norm(W - S)
    return round_cone(S + ad * 0.03, W - ad * 0.012, r0, r1)(P)


def trouser_tube(P, s, r0=0.088, r1=0.066, bottom=0.11):
    Hp, K, Ak = leg_pts(s)
    return round_cone(Hp + V(0.004 * s, 0.0, -0.03), V(Ak[0] + 0.002 * s, Ak[1] - 0.012, bottom), r0, r1)(P)


def wrist_cut(P, s, back=0.012):
    S, E, W = arm_pts(s)
    ad = (W - E) / np.linalg.norm(W - E)
    p0 = W - ad * back
    lo = np.minimum(E, W) - 0.15
    hi = np.maximum(E, W) + 0.15
    return bounded_cut(P, ad, p0, lo, hi)


def hollow(P, B, t_in, boxes):
    """Distance used to carve the inside of a garment near its openings (sub)."""
    m = np.zeros(len(P), dtype=bool)
    for lo, hi in boxes:
        m |= in_box(P, lo, hi)
    # cavity = body shrunk by 3 mm: the garment keeps its full thickness (thin shells collapse when
    # decimated), the opening still reads as hollow
    return np.where(m, B + 0.003, BIG)


def opening_boxes(neck=True, wrists=True, ankles=True, waist=None):
    boxes = []
    if wrists:
        for s in (1, -1):
            W = side(J['wrist'], s)
            boxes.append((W - 0.07, W + 0.07))
    if ankles:
        boxes.append((V(-0.25, -0.2, 0.0), V(0.25, 0.2, 0.2)))
    if neck:
        boxes.append((V(-0.12, -0.14, 1.36), V(0.12, 0.06, 1.62)))
    if waist is not None:
        boxes.append((V(-0.3, -0.3, waist - 0.06), V(0.3, 0.3, waist + 0.06)))
    return boxes


def neck_hole(P, r=0.066, v_depth=None, v_slope=1.25, k=0.004):
    c = capsule(V(0, 0.020, 1.40), V(0, 0.012, 1.80), r)(P)
    # nothing of the garment survives above the base of the neck (no turtleneck tubes)
    zc = 1.505 + 0.02 * np.clip(P[:, 1] / 0.08, -1, 1)
    rad = np.sqrt(P[:, 0] ** 2 + (P[:, 1] - 0.016) ** 2)
    # above the neck base: clear within the neck radius and everywhere in front; clear anything above the jaw
    c = smin(c, np.maximum(zc - P[:, 2], np.minimum(rad - 0.088, P[:, 1] + 0.03)), 0.01)
    c = np.minimum(c, 1.56 - P[:, 2])
    if v_depth is not None:
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        wedge = np.maximum((v_depth + v_slope * np.abs(x) - z) * 0.6, y + 0.015)
        c = smin(c, wedge, k)
    return c


def limb_folds(P, amp=0.0022, knees=True, elbows=True, ankles=True, waist=None):
    d = np.zeros(len(P))
    for s in (1, -1):
        S, E, W = arm_pts(s)
        Hp, K, Ak = leg_pts(s)
        if elbows:
            d += rings(P, S, W, np.linalg.norm(E - S), 0.05, 0.028, amp)
            d += rings(P, S, W, np.linalg.norm(W - S) - 0.03, 0.03, 0.022, amp * 0.8, 1.0)
        if knees:
            d += rings(P, Hp, Ak, np.linalg.norm(K - Hp), 0.05, 0.04, amp * 0.9, 0.5)
        if ankles:
            d += rings(P, Hp, V(Ak[0], Ak[1], 0.0), np.linalg.norm(V(Ak[0], Ak[1], 0.0) - Hp) - 0.09, 0.05, 0.032,
                       amp * 1.4, 2.0)
    if waist is not None:
        d += amp * 0.8 * np.exp(-((P[:, 2] - waist) / 0.05) ** 2) * np.sin(P[:, 0] * 160.0 + 1.3)
    return d


def surface_patch(field, center, normal_hint, half, rnd, lift):
    """Round box resting on the surface of `field` near `center`."""
    p, n = sdf.surface_frame(field, center)
    up = V(0, 0, 1)
    # frame: x = tangent horizontal, y = up-ish, z = normal
    x_axis = np.cross(up, n)
    x_axis /= np.linalg.norm(x_axis)
    y_axis = np.cross(n, x_axis)
    M = np.stack([x_axis, y_axis, n], axis=1)
    c = p + n * (lift - half[2])
    return round_box(c, V(*half), rnd, R=M), p, n


# ------------------------------------------------------------------ jumpsuit
def rect(P, cx, cz, hw, hh, e=0.002, front=True):
    """Soft 0..1 mask of a rectangle in the X/Z (front) plane."""
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    m = smoothstep(-e, e, np.minimum(hw - np.abs(x - cx), hh - np.abs(z - cz)))
    if front:
        m = m * (y < -0.03)
    return m


def v_half(z, zb, slope):
    return np.clip((z - zb) * slope, 0.0, None)


def jumpsuit():
    base = base_body()
    boxes = opening_boxes()

    def shell(P, B):
        d = B - 0.013
        for s in (1, -1):
            d = smin(d, trouser_tube(P, s, 0.092, 0.070), 0.04)
            d = smin(d, sleeve_tubes(P, s, 0.060, 0.046), 0.03)
        d = smin(d, ellipsoid(V(0, 0.002, 1.10), V(0.152, 0.112, 0.20))(P), 0.05)
        d = d + limb_folds(P, 0.0024, waist=1.03)
        d = np.maximum(d, 0.108 - P[:, 2])
        for s in (1, -1):
            d = np.maximum(d, wrist_cut(P, s))
        return d

    def opening(P):
        return neck_hole(P, 0.067, v_depth=1.385)

    def main(P, B):
        d = shell(P, B)
        nh = opening(P)
        d = smax(d, -nh, 0.004)
        d = np.maximum(d, -hollow(P, B, 0.004, boxes))
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        # collar / V-neck trim: raised band along the neck opening
        hole = smin(capsule(V(0, 0.020, 1.40), V(0, 0.012, 1.80), 0.067)(P),
                    np.maximum((1.385 + 1.25 * np.abs(x) - z) * 0.6, y + 0.015), 0.004)
        d = d - 0.0030 * smoothstep(0.028, 0.020, hole) * (z > 1.36) * smoothstep(0.115, 0.095, np.abs(x))
        # number patch (left chest) and right breast pocket + flap, laid on the surface
        d = d - 0.0022 * rect(P, 0.075, 1.325, 0.042, 0.024)
        d = d - 0.0018 * rect(P, -0.075, 1.300, 0.044, 0.048)
        d = d - 0.0020 * rect(P, -0.075, 1.352, 0.047, 0.012)
        # front placket seam
        d = d + 0.0012 * np.exp(-(x / 0.0025) ** 2) * (z < 1.385) * (z > 0.84) * (y < 0)
        return d

    def in_patch(C):
        return rect(C, 0.075, 1.325, 0.042, 0.024) > 0.5

    def in_collar(C):
        hole = smin(capsule(V(0, 0.020, 1.40), V(0, 0.012, 1.80), 0.067)(C),
                    np.maximum((1.385 + 1.25 * np.abs(C[:, 0]) - C[:, 2]) * 0.6, C[:, 1] + 0.015), 0.004)
        return (hole < 0.024) & (C[:, 2] > 1.36) & (np.abs(C[:, 0]) < 0.105)

    return Garment('Outfit_Jumpsuit', [('Cloth', main)], regions=[('ClothAccent', in_patch), ('ClothAccent', in_collar)])


# ------------------------------------------------------------------ uniform / suit / coat
def uniform():
    base = base_body()
    boxes = opening_boxes(ankles=True)
    pk = [(s * 0.072, 1.300) for s in (1, -1)]

    def shirt(P, B):
        d = B - 0.011
        for s in (1, -1):
            d = smin(d, sleeve_tubes(P, s, 0.056, 0.043), 0.03)
        d = smin(d, ellipsoid(V(0, 0.004, 1.17), V(0.150, 0.108, 0.16))(P), 0.05)
        d = d + limb_folds(P, 0.002, knees=False, ankles=False)
        d = np.maximum(d, 0.97 - P[:, 2])
        for s in (1, -1):
            d = np.maximum(d, wrist_cut(P, s))
        d = smax(d, -neck_hole(P, 0.064), 0.003)
        d = np.maximum(d, -hollow(P, B, 0.004, boxes))
        x = np.abs(P[:, 0])
        # button placket, chest pockets with flaps (raised on the surface)
        d = d - 0.0014 * smoothstep(0.016, 0.010, x) * (P[:, 1] < -0.05) * (P[:, 2] < 1.45)
        for cx, cz in pk:
            d = d - 0.0022 * rect(P, cx, cz, 0.040, 0.046)
            d = d - 0.0022 * rect(P, cx, cz + 0.048, 0.044, 0.012)
        # collar band + points
        band = torus(V(0, 0.016, 1.478), 0.069, 0.0095, R=rot_matrix(-14, 0, 0))(P)
        band = np.maximum(band, -(P[:, 1] + 0.045))
        d = np.minimum(d, band)
        for s in (1, -1):
            c = side(V(0.036, -0.074, 1.452), s)
            d = np.minimum(d, ellipsoid(c, V(0.024, 0.006, 0.018), R=rot_matrix(-60, 0, -30 * s))(P))
        return d

    S_ = sdf.FnField(lambda P: shirt(P, base.eval(P)))
    buttons = []
    for z in (1.40, 1.32, 1.24, 1.16, 1.08):
        p, n = sdf.surface_frame(S_, V(0.0, -0.13, z))
        buttons.append(sphere(p - n * 0.0008, 0.0045))
    for cx, cz in pk:
        p, n = sdf.surface_frame(S_, V(cx, -0.13, cz + 0.040))
        buttons.append(sphere(p - n * 0.0005, 0.0038))

    def accent(P, B):
        t = B - 0.016
        for s in (1, -1):
            t = smin(t, trouser_tube(P, s, 0.092, 0.068), 0.04)
        t = t + limb_folds(P, 0.0024, elbows=False)
        for s in (1, -1):
            dx = P[:, 0] - s * 0.10
            t = t - 0.0014 * np.exp(-(dx / 0.006) ** 2) * (P[:, 1] < -0.02) * (P[:, 2] < 0.86)
        t = np.maximum(t, np.maximum(0.108 - P[:, 2], P[:, 2] - 1.035))
        t = np.maximum(t, -hollow(P, B, 0.004, opening_boxes(neck=False, wrists=False)))
        d = t
        for b in buttons:
            d = np.minimum(d, b(P))
        for s in (1, -1):
            Sh = side(J['shoulder'], s)
            ep = round_box(Sh + V(-0.050 * s, 0.006, 0.052), V(0.058, 0.022, 0.0045), 0.004,
                           R=rot_matrix(0, -20 * s, 0))(P)
            d = np.minimum(d, ep)
        return d

    def leather(P, B):
        d = np.maximum(B - 0.026, np.abs(P[:, 2] - 1.005) - 0.024)
        d = np.minimum(d, round_box(V(-0.170, -0.010, 0.945), V(0.022, 0.040, 0.075), 0.010, R=rot_matrix(0, 6, 0))(P))
        d = np.minimum(d, round_box(V(-0.172, -0.030, 1.010), V(0.026, 0.045, 0.030), 0.008)(P))
        d = np.minimum(d, round_box(V(0.110, -0.112, 0.990), V(0.022, 0.016, 0.032), 0.006, R=rot_matrix(0, 0, -30))(P))
        d = np.minimum(d, round_box(V(0.062, -0.128, 0.992), V(0.019, 0.014, 0.029), 0.006, R=rot_matrix(0, 0, -12))(P))
        d = np.minimum(d, round_box(V(0.168, 0.010, 0.978), V(0.020, 0.030, 0.045), 0.007)(P))
        d = np.minimum(d, round_box(V(-0.06, 0.124, 0.995), V(0.040, 0.016, 0.026), 0.007, R=rot_matrix(0, 0, 15))(P))
        d = np.minimum(d, round_box(V(0.0, -0.116, 1.005), V(0.028, 0.008, 0.021), 0.004)(P))
        return d

    def badge_region(C):
        return rect(C, 0.072, 1.392, 0.017, 0.019) > 0.5

    def shirt_badge(P, B):
        return shirt(P, B) - 0.0035 * rect(P, 0.072, 1.392, 0.017, 0.019)

    return Garment('Outfit_Uniform', [('Cloth', shirt_badge), ('ClothAccent', accent), ('Leather', leather)],
                   regions=[('ClothAccent', badge_region)])


def suit():
    base = base_body()
    boxes = opening_boxes()
    ZB, SL = 1.10, 0.23

    def jacket(P, B):
        d = B - 0.019
        for s in (1, -1):
            d = smin(d, sleeve_tubes(P, s, 0.062, 0.048), 0.03)
        d = smin(d, ellipsoid(V(0, 0.006, 1.06), V(0.165, 0.122, 0.30))(P), 0.05)
        d = smin(d, round_cone(V(0, 0.01, 1.10), V(0, 0.01, 0.80), 0.155, 0.170)(P), 0.06)
        d = d + limb_folds(P, 0.0018, knees=False, ankles=False)
        d = np.maximum(d, 0.80 - P[:, 2])
        for s in (1, -1):
            d = np.maximum(d, wrist_cut(P, s, back=0.024))
        d = smax(d, -neck_hole(P, 0.070), 0.003)
        d = np.maximum(d, -hollow(P, B, 0.006, boxes))
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        ax = np.abs(x)
        front = (y < -0.03)
        w = v_half(z, ZB, SL)
        inV = (ax < w) & (z > ZB) & (z < 1.52) & front
        # shirt shows in the V: recessed under the jacket edge; tie raised on it
        d = d + 0.0045 * inV
        tie_w = 0.011 + (1.44 - z) * 0.045
        tie = (ax < tie_w) & (z > ZB - 0.001) & (z < 1.44) & front
        d = d - 0.0035 * tie
        # lapels: raised bands just outside the V edge
        lap = (ax >= w) & (ax < w + 0.040) & (z > ZB - 0.02) & (z < 1.47) & front
        d = d - 0.0030 * lap
        # front opening line below the button, pocket flaps, breast pocket welt
        d = d + 0.0016 * (ax < 0.003) * (z < ZB) * front
        for s in (1, -1):
            d = d - 0.0030 * rect(P, s * 0.105, 0.94, 0.055, 0.015)
        d = d - 0.0022 * rect(P, 0.092, 1.31, 0.034, 0.009)
        return d

    J_ = sdf.FnField(lambda P: jacket(P, base.eval(P)))
    buttons = []
    for z in (1.075, 0.985):
        p, n = sdf.surface_frame(J_, V(0.0, -0.14, z))
        buttons.append(sphere(p - n * 0.0005, 0.0062))

    def jacket_b(P, B):
        d = jacket(P, B)
        for b in buttons:
            d = np.minimum(d, b(P))
        return d

    def trousers(P, B):
        t = B - 0.015
        for s in (1, -1):
            t = smin(t, trouser_tube(P, s, 0.088, 0.064), 0.04)
        t = t + limb_folds(P, 0.0018, elbows=False)
        for s in (1, -1):
            dx = P[:, 0] - s * 0.10
            t = t - 0.0016 * np.exp(-(dx / 0.006) ** 2) * (P[:, 1] < -0.02) * (P[:, 2] < 0.86)
        t = np.maximum(t, np.maximum(0.108 - P[:, 2], P[:, 2] - 0.86))
        t = np.maximum(t, -hollow(P, B, 0.004, opening_boxes(neck=False, wrists=False)))
        return t

    def shirt(P, B):
        band = torus(V(0, 0.016, 1.482), 0.071, 0.0095, R=rot_matrix(-14, 0, 0))(P)
        band = np.maximum(band, -(P[:, 1] + 0.05))
        d = band
        for s in (1, -1):
            c = side(V(0.034, -0.076, 1.458), s)
            d = np.minimum(d, ellipsoid(c, V(0.024, 0.006, 0.019), R=rot_matrix(-60, 0, -28 * s))(P))
            S, E, W = arm_pts(s)
            ad = (W - E) / np.linalg.norm(W - E)
            cuff = round_cone(W - ad * 0.036, W - ad * 0.008, 0.032, 0.031)(P)
            d = np.minimum(d, cuff)
        d = np.maximum(d, -hollow(P, B, 0.004, opening_boxes(neck=False, ankles=False)))
        return d

    def tie_knot(P, B):
        return ellipsoid(V(0, -0.080, 1.447), V(0.012, 0.009, 0.013), R=rot_matrix(-25, 0, 0))(P)

    def in_v(C):
        z = C[:, 2]
        return (np.abs(C[:, 0]) < v_half(z, ZB, SL)) & (z > ZB) & (z < 1.52) & (C[:, 1] < -0.03)

    def in_tie(C):
        z = C[:, 2]
        return (np.abs(C[:, 0]) < 0.011 + (1.44 - z) * 0.045) & (z > ZB) & (z < 1.44) & (C[:, 1] < -0.03)

    return Garment('Outfit_Suit', [('Cloth', jacket_b), ('Cloth', trousers), ('ClothAccent', shirt), ('Tie', tie_knot)],
                   regions=[('ClothAccent', in_v), ('Tie', in_tie)])


def coat():
    base = base_body()
    boxes = opening_boxes()
    ZB, SL = 1.17, 0.26

    def coat_body(P, B):
        d = B - 0.020
        for s in (1, -1):
            d = smin(d, sleeve_tubes(P, s, 0.064, 0.050), 0.03)
        d = smin(d, ellipsoid(V(0, 0.006, 1.08), V(0.165, 0.122, 0.28))(P), 0.05)
        d = smin(d, round_cone(V(0, 0.012, 0.98), V(0, 0.015, 0.53), 0.160, 0.200)(P), 0.06)
        d = d + limb_folds(P, 0.002, knees=False, ankles=False)
        ang = np.arctan2(P[:, 0], P[:, 1] - 0.015)
        d = d + 0.0028 * smoothstep(0.95, 0.70, P[:, 2]) * np.sin(ang * 9.0 + 0.5)
        d = np.maximum(d, 0.53 - P[:, 2])
        for s in (1, -1):
            d = np.maximum(d, wrist_cut(P, s, back=0.03))
        d = smax(d, -neck_hole(P, 0.072), 0.003)
        d = np.maximum(d, -hollow(P, B, 0.008, boxes + [(V(-0.3, -0.3, 0.45), V(0.3, 0.3, 0.60))]))
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        ax = np.abs(x)
        front = y < -0.03
        w = v_half(z, ZB, SL)
        inV = (ax < w) & (z > ZB) & (z < 1.52) & front
        d = d + 0.0045 * inV
        lap = (ax >= w) & (ax < w + 0.042) & (z > ZB - 0.02) & (z < 1.47) & front
        d = d - 0.0030 * lap
        d = d + 0.0016 * (ax < 0.003) * (z < ZB) * front
        for s in (1, -1):
            d = d - 0.0022 * rect(P, s * 0.110, 0.86, 0.060, 0.060)
        d = d - 0.0020 * rect(P, 0.088, 1.30, 0.040, 0.040)
        return d

    CB = sdf.FnField(lambda P: coat_body(P, base.eval(P)))
    buttons = []
    for z in (1.12, 1.02, 0.92, 0.82):
        p, n = sdf.surface_frame(CB, V(0.0, -0.14, z))
        buttons.append(sphere(p - n * 0.0005, 0.0060))

    def coat_(P, B):
        d = coat_body(P, B)
        for b in buttons:
            d = np.minimum(d, b(P))
        return d

    def under(P, B):
        t = B - 0.014
        for s in (1, -1):
            t = smin(t, trouser_tube(P, s, 0.086, 0.064), 0.04)
        t = t + limb_folds(P, 0.002, elbows=False)
        t = np.maximum(t, np.maximum(0.108 - P[:, 2], P[:, 2] - 0.70))
        t = np.maximum(t, -hollow(P, B, 0.004, opening_boxes(neck=False, wrists=False)))
        band = torus(V(0, 0.016, 1.480), 0.071, 0.0095, R=rot_matrix(-14, 0, 0))(P)
        band = np.maximum(band, -(P[:, 1] + 0.05))
        for s in (1, -1):
            c = side(V(0.036, -0.077, 1.456), s)
            band = np.minimum(band, ellipsoid(c, V(0.024, 0.006, 0.019), R=rot_matrix(-60, 0, -28 * s))(P))
        return np.minimum(t, band)

    def in_v(C):
        z = C[:, 2]
        return (np.abs(C[:, 0]) < v_half(z, ZB, SL)) & (z > ZB) & (z < 1.52) & (C[:, 1] < -0.03)

    return Garment('Outfit_Coat', [('Cloth', coat_), ('ClothAccent', under)], regions=[('ClothAccent', in_v)])


# ------------------------------------------------------------------ squatter rags
def rags():
    base = base_body()
    boxes = opening_boxes()

    def hoodie(P, B):
        d = B - 0.018
        for s in (1, -1):
            d = smin(d, sleeve_tubes(P, s, 0.064, 0.052), 0.03)
        d = smin(d, ellipsoid(V(0, 0.004, 1.10), V(0.160, 0.118, 0.24))(P), 0.05)
        d = d + limb_folds(P, 0.0032, knees=False, ankles=False) + clumps(P, 0.0015, 0.02, 3.0)
        # ragged hem (irregular bottom edge) and frayed cuffs
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        ang = np.arctan2(x, y)
        hem = 0.86 + 0.018 * np.sin(ang * 7.0) + 0.010 * np.sin(ang * 17.0 + 1.0)
        d = np.maximum(d, hem - z)
        for s in (1, -1):
            S, E, W = arm_pts(s)
            ad = (W - E) / np.linalg.norm(W - E)
            t, _, _ = seg_t(P, E, W)
            perp = P - (E + np.outer(t, ad))
            a2 = np.arctan2(perp @ V(0, 1, 0), perp @ V(0, 0, 1))
            jag = 0.012 * np.sin(a2 * 5.0 + s) + 0.006 * np.sin(a2 * 13.0)
            d = np.maximum(d, wrist_cut(P, s, back=0.035 + 0.0) - jag * in_box(P, np.minimum(E, W) - 0.15, np.maximum(E, W) + 0.15))
        d = smax(d, -neck_hole(P, 0.072), 0.004)
        d = np.maximum(d, -hollow(P, B, 0.008, boxes + [(V(-0.3, -0.3, 0.78), V(0.3, 0.3, 0.92))]))
        # hood bunched behind the neck
        hood = torus(V(0, 0.040, 1.475), 0.070, 0.024, R=rot_matrix(-25, 0, 0))(P)
        hood = np.maximum(hood, -(P[:, 1] + 0.01))
        hood = hood + clumps(P, 0.002, 0.015, 1.0)
        d = smin(d, hood, 0.02)
        # kangaroo pocket
        d = np.minimum(d, round_box(V(0, -0.118, 0.985), V(0.085, 0.012, 0.050), 0.010, R=rot_matrix(8, 0, 0))(P))
        # rips: shallow torn dents
        for c in (V(0.10, -0.12, 1.20), V(-0.06, 0.13, 1.05), side(J['elbow'], 1) + V(0, -0.04, 0)):
            d = d + 0.004 * np.exp(-np.sum((P - c) ** 2, axis=1) / (0.018 ** 2))
        return d

    def pants(P, B):
        t = B - 0.017
        for s in (1, -1):
            t = smin(t, trouser_tube(P, s, 0.092, 0.072), 0.04)
        t = t + limb_folds(P, 0.0035, elbows=False) + clumps(P, 0.0018, 0.025, 7.0)
        ang = np.arctan2(P[:, 0] - np.sign(P[:, 0]) * 0.105, P[:, 1])
        hem = 0.112 + 0.012 * (0.5 + 0.5 * np.sin(ang * 6.0 + 2.0))
        t = np.maximum(t, np.maximum(hem - P[:, 2], P[:, 2] - 1.00))
        t = np.maximum(t, -hollow(P, B, 0.004, opening_boxes(neck=False, wrists=False)))
        # patched knee
        for s in (1, -1):
            K = side(J['knee'], s)
            pk = round_box(K + V(0, -0.062, 0.02), V(0.040, 0.008, 0.045), 0.006, R=rot_matrix(4, 0, 9 * s))(P)
            t = np.minimum(t, pk) if s > 0 else t
        return t

    return Garment('Outfit_Rags', [('Cloth', hoodie), ('ClothAccent', pants)])


# ------------------------------------------------------------------ shoes
def shoes():
    P_ = Program()
    for s in (1, -1):
        A.add_foot(P_, s, extra=0.009)
        Ak = side(J['ankle'], s)
        P_.add(round_cone(Ak + V(0, 0.010, -0.02), Ak + V(0, 0.012, 0.035), 0.042, 0.040), 0.02)

    def fn(P):
        d = P_.eval(P)
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        # sole: slab following the foot outline, slightly wider
        sole = np.maximum(d - 0.004, np.abs(z - 0.012) - 0.012)
        d = np.minimum(d, sole)
        d = np.maximum(d, -z)
        d = np.maximum(d, z - 0.125)
        # sole groove line + lace ridges on top
        d = d + 0.0012 * np.exp(-((z - 0.026) / 0.0018) ** 2)
        for s in (1, -1):
            lx = P[:, 0] - side(V(0.110, 0, 0), s)[0]
            on_top = (np.abs(lx) < 0.016) & (P[:, 1] < -0.02) & (P[:, 1] > -0.115)
            d = d - 0.0012 * on_top * (np.sin(P[:, 1] * 2 * math.pi / 0.014) > 0.3)
        # ankle opening
        for s in (1, -1):
            Ak = side(J['ankle'], s)
            d = np.maximum(d, -(capsule(Ak + V(0, 0.012, 0.02), Ak + V(0, 0.012, 0.3), 0.034)(P)))
        return d

    return sdf.FnField(fn)


# ------------------------------------------------------------------ hair
HL_ANG = np.array([0, 25, 45, 62, 70, 76, 104, 115, 135, 180], dtype=float)
HL_Z = np.array([1.752, 1.748, 1.728, 1.712, 1.668, 1.709, 1.709, 1.655, 1.628, 1.605])


def hair_angles(P):
    x, y = P[:, 0], P[:, 1] - 0.012
    return np.degrees(np.abs(np.arctan2(x, -y)))


def hairline(P, shift=0.0):
    return np.interp(hair_angles(P), HL_ANG, HL_Z) + shift


def hair_field(t_fn, fade=0.010, extra=None, grooves=0.0, groove_scale=0.007, noise=0.0, shift=0.0):
    scalp = scalp_prog()

    def fn(P):
        S = scalp.eval(P)
        hl = hairline(P, shift)
        above = P[:, 2] - hl
        t = t_fn(P) * smoothstep(-0.002, fade, above)
        d = S - t
        if grooves > 0:
            # strands flow from the hairline towards the crown/back: grooves across x on top,
            # across z on the sides
            top = smoothstep(1.70, 1.76, P[:, 2])
            g = top * np.sin(P[:, 0] * 2 * math.pi / groove_scale) + (1 - top) * np.sin(
                (P[:, 2] + 0.3 * P[:, 1]) * 2 * math.pi / groove_scale)
            d = d + grooves * g * smoothstep(0.0, 0.01, above)
        if noise > 0:
            d = d + clumps(P, noise, 0.006, 5.0)
        if extra is not None:
            d = extra(P, d)
        d = np.maximum(d, hl - P[:, 2] - 0.0005)
        # keep hair off the face/ears: nothing below the hairline is generated
        return d

    return sdf.FnField(fn)


def hair_buzz():
    return hair_field(lambda P: np.full(len(P), 0.0032), fade=0.004, noise=0.0002)


def hair_short():
    def t(P):
        top = smoothstep(1.66, 1.77, P[:, 2])
        front = smoothstep(0.02, -0.06, P[:, 1]) * smoothstep(1.70, 1.76, P[:, 2])
        return 0.0045 + 0.010 * top + 0.004 * front
    return hair_field(t, fade=0.010, grooves=0.0011, groove_scale=0.0075, noise=0.0006)


def hair_long():
    def t(P):
        top = smoothstep(1.66, 1.77, P[:, 2])
        return 0.0065 + 0.005 * top

    def extra(P, d):
        tail = sdf.tapered_capsule_chain([V(0, 0.092, 1.705), V(0, 0.122, 1.640), V(0, 0.132, 1.560), V(0, 0.124, 1.47)],
                                         [0.020, 0.024, 0.019, 0.008])(P)
        tail = tail + 0.0012 * np.sin(np.arctan2(P[:, 0], P[:, 1] - 0.12) * 14.0) + clumps(P, 0.0012, 0.008, 2.0)
        return smin(d, tail, 0.012)

    return hair_field(t, fade=0.008, extra=extra, grooves=0.0010, groove_scale=0.0065, noise=0.0003)


def hair_afro():
    def t(P):
        top = smoothstep(1.62, 1.78, P[:, 2])
        return 0.020 + 0.030 * top

    def extra(P, d):
        blob = ellipsoid(V(0, 0.016, 1.745), V(0.112, 0.122, 0.098))(P)
        d = smin(d, np.maximum(blob, hairline(P) - P[:, 2] + 0.004), 0.02)
        # coils
        return d + clumps(P, 0.0035, 0.007, 4.0) + clumps(P, 0.0015, 0.003, 9.0)

    return hair_field(t, fade=0.012, extra=extra)


def beard():
    head = head_prog()

    def fn(P):
        Hh = head.eval(P)
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        ax = np.abs(x)
        # region: lower face below the cheek line, in front of the ears, down onto the upper neck
        cheek_line = 1.640 - 0.35 * np.clip(0.055 - ax, 0, None) - 0.0 * ax
        r_top = z - (cheek_line + 0.012 * smoothstep(0.03, 0.065, ax))
        r_back = y - (0.005 - 0.25 * np.clip(1.60 - z, 0, None))
        r_bot = 1.548 - z + 0.6 * np.clip(y + 0.02, 0, None)
        region = np.maximum(np.maximum(r_top, r_back), r_bot)
        # moustache above the upper lip
        must = np.maximum(np.maximum(np.abs(x) - 0.030, np.abs(z - 1.614) - 0.0075), y + 0.075)
        region = np.minimum(region, must)
        # keep lips clear
        lips = np.maximum(np.abs(x) / 0.028, np.abs(z - 1.5985) / 0.0095) - 1.0
        lips = np.where(y < -0.07, lips, 1.0)
        region = np.maximum(region, -lips * 0.01)
        edge = smoothstep(0.0, 0.006, -region)
        t = 0.0055 * edge
        d = Hh - t + clumps(P, 0.0008, 0.003, 6.0) * edge
        d = np.maximum(d, region)
        return d

    return sdf.FnField(fn)


def brows():
    head = head_prog()

    def fn(P):
        Hh = head.eval(P)
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        ax = np.abs(x)
        zc = 1.7045 + 0.010 * np.sin(np.clip((ax - 0.012) / 0.046, 0, 1) * math.pi * 0.85) - 0.004 * np.clip(ax - 0.045, 0, None) / 0.012
        hw = 0.0042 - 0.0025 * np.clip((ax - 0.012) / 0.044, 0, 1)
        region = np.maximum(np.abs(z - zc) - hw, np.maximum(0.012 - ax, ax - 0.057))
        region = np.maximum(region, y + 0.055)
        edge = smoothstep(0.0, 0.0015, -region)
        d = Hh - 0.0016 * edge
        d = np.maximum(d, region)
        return d

    return sdf.FnField(fn)


def cap():
    scalp = scalp_prog()

    def crown(P):
        # fitted band around the head (scalp + clearance), flaring to a wide flat top
        S = scalp.eval(P) - 0.016
        z = P[:, 2]
        top = ellipsoid(V(0, 0.000, 1.818), V(0.112, 0.128, 0.026))(P)
        body = smin(S, top, 0.05)
        body = np.maximum(body, P[:, 2] - 1.836)
        # tilted lower edge (lower at the back)
        edge = 1.728 + 0.10 * (P[:, 1] - 0.0) * 0.0 - 0.06 * np.clip(P[:, 1], 0, None)
        body = np.maximum(body, edge - z)
        # hat band ridge
        body = body - 0.0015 * np.exp(-((z - (edge + 0.022)) / 0.004) ** 2)
        return body

    def visor(P):
        v = ellipsoid(V(0, -0.098, 1.728), V(0.078, 0.062, 0.0045), R=rot_matrix(-22, 0, 0))(P)
        return np.maximum(v, P[:, 1] + 0.062)

    def badge(P):
        return round_box(V(0, -0.106, 1.775), V(0.016, 0.004, 0.019), 0.004, R=rot_matrix(-12, 0, 0))(P)

    class CapField(sdf.FnField):
        def part_dists(self, P):
            return [np.minimum(crown(P), visor(P)), badge(P)]

        def classify(self, C):
            return np.argmin(np.stack(self.part_dists(C), axis=1), axis=1)

    return CapField(lambda P: np.minimum(np.minimum(crown(P), visor(P)), badge(P)))
