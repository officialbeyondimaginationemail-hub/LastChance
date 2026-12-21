"""Adult male anatomy (1.80 m, ~7.5 heads) authored as tagged SDF primitives.

Rest pose: A-pose (arms 45 deg below horizontal), character faces -Y, Z up, feet on Z=0.
Every 'add' primitive carries the name of the bone that owns it; the tags drive skin
weights (see character.py).
"""
import math
import numpy as np
from sdf import (Program, sphere, ellipsoid, round_cone, capsule, round_box, custom, halfspace,
                 rot_matrix, frame_from, torus, smin, smax)

V = lambda *a: np.array(a, dtype=np.float64)

# ------------------------------------------------------------------ skeleton landmarks
ARM_ANGLE = 45.0  # degrees below horizontal (A-pose)
_ca, _sa = math.cos(math.radians(ARM_ANGLE)), math.sin(math.radians(ARM_ANGLE))


def side(p, s):
    """Mirror a left-side (+X) point to side s (+1 left / -1 right)."""
    return V(p[0] * s, p[1], p[2])


J = {}
J['hips'] = V(0, 0.005, 0.95)
J['spine'] = V(0, 0.010, 1.06)
J['chest'] = V(0, 0.012, 1.22)
J['neck'] = V(0, 0.018, 1.46)
J['head'] = V(0, 0.010, 1.585)
J['head_top'] = V(0, 0.010, 1.80)
J['clav'] = V(0.025, -0.010, 1.445)   # sternoclavicular (left)
J['shoulder'] = V(0.180, 0.012, 1.440)
ARM_DIR = V(_ca, 0.0, -_sa)
UPPER_LEN = 0.290
FORE_LEN = 0.255
J['elbow'] = J['shoulder'] + ARM_DIR * UPPER_LEN
FORE_DIR = V(_ca, -0.0, -_sa)
J['wrist'] = J['elbow'] + FORE_DIR * FORE_LEN
HAND_LEN = 0.095
J['hand_end'] = J['wrist'] + FORE_DIR * HAND_LEN
J['hip'] = V(0.092, 0.005, 0.925)
J['knee'] = V(0.100, -0.008, 0.500)
J['ankle'] = V(0.106, 0.020, 0.082)
J['ball'] = V(0.112, -0.112, 0.022)
J['toe'] = V(0.114, -0.185, 0.02)

# hand frame (left): u along hand, v = palm normal (out of palm), w = thumb side
HAND_U = FORE_DIR / np.linalg.norm(FORE_DIR)
HAND_V = V(-_sa, 0.0, -_ca)            # palm faces down/inward
HAND_V = HAND_V - np.dot(HAND_V, HAND_U) * HAND_U
HAND_V /= np.linalg.norm(HAND_V)
HAND_W = np.cross(HAND_U, HAND_V)        # for left hand this is -Y (thumb forward)
if HAND_W[1] > 0:
    HAND_W = -HAND_W

EYE_R = 0.0118
EYE_C = V(0.0315, -0.0705, 1.6830)


def hand_to_world(s, u, v, w):
    """Local hand coords -> world, side s."""
    p = J['wrist'] + HAND_U * u + HAND_V * v + HAND_W * w
    return side(p, s)


def hand_dirs(s):
    U = side(HAND_U, s)
    Vv = side(HAND_V, s)
    W = side(HAND_W, s)
    return U, Vv, W


# ------------------------------------------------------------------ head
def add_head(P, detail=True):
    """Skull, face, ears, neck. Tags: Head / Neck."""
    H = 'Head'
    # cranium (two ellipsoids: broad parietal dome + braincase) + forehead
    P.add(ellipsoid(V(0, 0.016, 1.700), V(0.0765, 0.097, 0.081), tag=H), 0.0)
    P.add(ellipsoid(V(0, 0.020, 1.728), V(0.0725, 0.084, 0.054), tag=H), 0.02)
    P.add(ellipsoid(V(0, -0.040, 1.722), V(0.065, 0.052, 0.056), tag=H), 0.02)
    # face mass
    P.add(ellipsoid(V(0, -0.032, 1.650), V(0.0655, 0.061, 0.068), tag=H), 0.025)
    # cheekbones, zygomatic width, cheek soft tissue
    for s in (1, -1):
        P.add(ellipsoid(side(V(0.045, -0.060, 1.668), s), V(0.022, 0.016, 0.013),
                        R=rot_matrix(0, 0, -25 * s), tag=H), 0.02)
        P.add(ellipsoid(side(V(0.057, -0.022, 1.667), s), V(0.012, 0.032, 0.013), tag=H), 0.02)
        P.add(ellipsoid(side(V(0.035, -0.064, 1.628), s), V(0.022, 0.016, 0.024), tag=H), 0.025)
    # jaw: mass + mandible angles + chin
    P.add(ellipsoid(V(0, -0.024, 1.607), V(0.050, 0.058, 0.040), tag=H), 0.025)
    for s in (1, -1):
        P.add(round_cone(side(V(0.046, 0.006, 1.607), s), side(V(0.018, -0.070, 1.575), s), 0.0150, 0.0140, tag=H), 0.014)
        P.add(round_cone(side(V(0.046, 0.006, 1.607), s), side(V(0.054, 0.014, 1.655), s), 0.0145, 0.0125, tag=H), 0.014)
    P.add(ellipsoid(V(0, -0.0785, 1.5765), V(0.0235, 0.0185, 0.0185), tag=H), 0.014)
    # muzzle (teeth arch / maxilla)
    P.add(ellipsoid(V(0, -0.066, 1.604), V(0.031, 0.030, 0.030), tag=H), 0.014)
    # brow ridge
    P.add(capsule(V(0.038, -0.083, 1.7035), V(-0.038, -0.083, 1.7035), 0.0092, tag=H), 0.014)
    P.add(sphere(V(0, -0.0865, 1.702), 0.0095, tag=H), 0.012)
    # nose
    P.add(round_cone(V(0, -0.0855, 1.688), V(0, -0.1015, 1.643), 0.0068, 0.0085, tag=H), 0.008)
    P.add(sphere(V(0, -0.1015, 1.6355), 0.0095, tag=H), 0.008)
    for s in (1, -1):
        P.add(ellipsoid(side(V(0.0115, -0.0945, 1.6315), s), V(0.0072, 0.0080, 0.0068), tag=H), 0.006)
    # lips
    P.add(ellipsoid(V(0, -0.0915, 1.6040), V(0.0225, 0.0085, 0.0056), R=rot_matrix(-10, 0, 0), tag=H), 0.005)
    P.add(ellipsoid(V(0, -0.0895, 1.5938), V(0.0195, 0.0085, 0.0058), R=rot_matrix(12, 0, 0), tag=H), 0.005)
    # ears
    for s in (1, -1):
        Re = rot_matrix(-12, 0, 24 * s)
        P.add(ellipsoid(side(V(0.0745, 0.003, 1.665), s), V(0.0090, 0.0205, 0.0310), R=Re, tag=H), 0.006)
    # neck + muscles
    P.add(round_cone(V(0, 0.018, 1.43), V(0, 0.014, 1.560), 0.063, 0.057, tag='Neck'), 0.02)
    P.add(round_cone(V(0, 0.014, 1.560), V(0, 0.012, 1.630), 0.057, 0.049, tag=H), 0.02)
    for s in (1, -1):
        P.add(capsule(side(V(0.054, 0.022, 1.630), s), side(V(0.016, -0.042, 1.462), s), 0.0118, tag='Neck'), 0.010)
    P.add(ellipsoid(V(0, -0.044, 1.534), V(0.0080, 0.008, 0.011), tag='Neck'), 0.01)

    # ---- subtractive detail
    # temples (flatten sides of the forehead a touch)
    for s in (1, -1):
        P.sub(ellipsoid(side(V(0.082, -0.050, 1.700), s), V(0.014, 0.030, 0.030), tag=H), 0.01)
    # eye sockets
    for s in (1, -1):
        P.sub(ellipsoid(side(V(0.032, -0.0845, 1.6855), s), V(0.0185, 0.0105, 0.0125), tag=H), 0.008)
    # under-brow / upper-lid crease region slightly deeper at inner corner
    # nostrils
    for s in (1, -1):
        P.sub(ellipsoid(side(V(0.0068, -0.0985, 1.6275), s), V(0.0034, 0.0046, 0.0024), tag=H), 0.0015)
    # mouth slit + corners
    P.sub(ellipsoid(V(0, -0.097, 1.5990), V(0.0235, 0.0125, 0.0009), tag=H), 0.0009)
    for s in (1, -1):
        P.sub(sphere(side(V(0.0240, -0.0850, 1.5995), s), 0.0022, tag=H), 0.003)
    # philtrum groove
    P.sub(capsule(V(0, -0.0990, 1.6230), V(0, -0.0985, 1.6110), 0.0020, tag=H), 0.003)
    # chin crease (mentolabial sulcus)
    P.sub(capsule(V(-0.013, -0.0915, 1.5845), V(0.013, -0.0915, 1.5845), 0.0035, tag=H), 0.006)
    # ear concha / helix
    for s in (1, -1):
        Re = rot_matrix(-12, 0, 24 * s)
        c = side(V(0.0745, 0.003, 1.665), s) + Re @ V(0.0072 * s, 0.002, -0.004)
        P.sub(ellipsoid(c, V(0.0048, 0.0125, 0.0185), R=Re, tag=H), 0.003)
        P.sub(sphere(side(V(0.0745, -0.006, 1.657), s), 0.0042, tag=H), 0.003)  # ear canal
    # eyelids: thin shell around the eyeball with an almond opening
    for s in (1, -1):
        c = side(EYE_C, s)

        def lids(Pp, c=c, s=s):
            q = Pp - c
            r = np.linalg.norm(q, axis=1)
            shell = np.abs(r - (EYE_R + 0.0024)) - 0.0019
            # almond opening in x-z (face plane), tilted outer corner up
            x = q[:, 0] * s
            z = q[:, 2] - 0.0008 - 0.07 * x
            hw = 0.0126
            top = 0.0049 * np.clip(1 - (x / hw) ** 2, 0, None) ** 0.6
            bot = -0.0038 * np.clip(1 - (x / hw) ** 2, 0, None) ** 0.7
            mid = 0.5 * (top + bot)
            half = 0.5 * (top - bot)
            open_d = np.maximum(np.abs(z - mid) - half, np.abs(x) - hw)
            front = -q[:, 1] - 0.002  # only cut on the front of the eye
            opening = np.maximum(open_d, -front)
            return np.maximum(shell, -opening)

        lo = c - 0.02
        hi = c + 0.02
        P.add(custom(lids, lo, hi, tag=H), 0.0025)
        # carve the eyeball itself so the separate Eyes mesh is never covered
        P.sub(sphere(c, EYE_R + 0.0003, tag=H), 0.0)
    return P


# ------------------------------------------------------------------ hands
FINGERS = [
    # name, base (u, w), seg lengths, radius base/tip, spread deg
    ('index', 0.093, 0.0265, (0.044, 0.026, 0.021), (0.0093, 0.0074), 7.0),
    ('middle', 0.096, 0.0085, (0.049, 0.029, 0.023), (0.0096, 0.0076), 1.5),
    ('ring', 0.092, -0.0095, (0.046, 0.027, 0.022), (0.0091, 0.0072), -4.0),
    ('pinky', 0.085, -0.0265, (0.036, 0.021, 0.019), (0.0080, 0.0064), -10.0),
]
CURL = (24.0, 38.0, 22.0)


def add_hand(P, s, curl=CURL):
    tag = 'Hand.L' if s > 0 else 'Hand.R'
    U, Vv, W = hand_dirs(s)
    hw = lambda u, v, w: hand_to_world(s, u, v, w)
    M = np.stack([U, Vv, W], axis=1)  # local->world
    # wrist / carpus
    P.add(ellipsoid(hw(0.012, 0.0, 0.000), V(0.026, 0.0165, 0.027), R=M, tag=tag), 0.012)
    # palm
    P.add(round_box(hw(0.058, 0.0, 0.000), V(0.040, 0.0125, 0.0395), 0.011, R=M, tag=tag), 0.010)
    # hypothenar + thenar pads
    P.add(ellipsoid(hw(0.048, 0.007, -0.024), V(0.030, 0.010, 0.012), R=M, tag=tag), 0.008)
    P.add(ellipsoid(hw(0.034, 0.008, 0.021), V(0.027, 0.012, 0.016), R=M, tag=tag), 0.008)
    # fingers
    for name, ub, wb, lens, rad, spread in FINGERS:
        base = hw(ub, -0.001, wb)
        sp = math.radians(spread)
        d = U * math.cos(sp) + W * math.sin(sp)
        pts = [base]
        ang = 0.0
        for i, L in enumerate(lens):
            ang += math.radians(curl[i])
            dd = d * math.cos(ang) + Vv * math.sin(ang)
            pts.append(pts[-1] + dd * L)
        r0, r1 = rad
        radii = [r0, r0 * 0.93, (r0 + r1) / 2 * 0.95, r1]
        for i in range(3):
            P.add(round_cone(pts[i], pts[i + 1], radii[i], radii[i + 1], tag=tag), 0.0035 if i == 0 else 0.002)
        # knuckle bump (dorsal)
        P.add(sphere(pts[0] - Vv * 0.004 + d * 0.002, r0 * 0.75, tag=tag), 0.006)
    # thumb (opposed, pointing forward/inward under the index finger)
    c0 = hw(0.020, 0.004, 0.022)
    c1 = hw(0.058, 0.018, 0.044)
    c2 = hw(0.092, 0.031, 0.052)
    c3 = hw(0.118, 0.039, 0.046)
    P.add(round_cone(c0, c1, 0.0125, 0.0108, tag=tag), 0.010)
    P.add(round_cone(c1, c2, 0.0108, 0.0094, tag=tag), 0.004)
    P.add(round_cone(c2, c3, 0.0094, 0.0080, tag=tag), 0.003)
    return P


# ------------------------------------------------------------------ torso, arms, legs
def add_torso(P):
    C, S, Hh = 'Chest', 'Spine', 'Hips'
    P.add(ellipsoid(V(0, 0.012, 1.300), V(0.142, 0.098, 0.180), tag=C), 0.0)
    P.add(ellipsoid(V(0, 0.000, 1.385), V(0.150, 0.088, 0.075), tag=C), 0.04)
    P.add(capsule(V(-0.168, 0.016, 1.432), V(0.168, 0.016, 1.432), 0.050, tag=C), 0.05)
    for s in (1, -1):
        P.add(round_box(side(V(0.066, -0.062, 1.372), s), V(0.074, 0.022, 0.046), 0.020, R=rot_matrix(0, 7 * s, 0), tag=C), 0.04)
        P.add(ellipsoid(side(V(0.110, 0.035, 1.275), s), V(0.050, 0.066, 0.120), tag=C), 0.04)
        # trapezius
        P.add(round_cone(side(V(0.030, 0.040, 1.560), s), side(V(0.168, 0.025, 1.462), s), 0.036, 0.030, tag='Neck'), 0.03)
        # shoulder blades
        P.add(ellipsoid(side(V(0.085, 0.082, 1.350), s), V(0.058, 0.025, 0.078), tag=C), 0.04)
    P.add(ellipsoid(V(0, 0.006, 1.105), V(0.138, 0.092, 0.150), tag=S), 0.05)
    P.add(ellipsoid(V(0, -0.046, 1.068), V(0.090, 0.046, 0.085), tag=S), 0.04)
    P.add(ellipsoid(V(0, 0.012, 0.955), V(0.140, 0.098, 0.095), tag=Hh), 0.05)
    for s in (1, -1):
        P.add(ellipsoid(side(V(0.060, 0.058, 0.885), s), V(0.068, 0.055, 0.080), tag=Hh), 0.04)
    return P


def add_arm(P, s, hands=True):
    L = '.L' if s > 0 else '.R'
    S, E, Wr = side(J['shoulder'], s), side(J['elbow'], s), side(J['wrist'], s)
    U, Vv, W = hand_dirs(s)
    ad = side(ARM_DIR, s)
    # perpendiculars: fwd = -Y, out-of-plane normal
    fwd = V(0, -1, 0)
    up_perp = np.cross(ad, fwd)  # points up/out of the arm plane
    if up_perp[2] < 0:
        up_perp = -up_perp
    # deltoid
    P.add(ellipsoid(S + ad * 0.035 + up_perp * 0.018, V(0.068, 0.056, 0.058),
                    R=frame_from(ad, fwd), tag='UpperArm' + L), 0.03)
    P.add(round_cone(S, E, 0.047, 0.036, tag='UpperArm' + L), 0.03)
    # biceps (front) / triceps (back)
    P.add(ellipsoid(S + ad * 0.16 + fwd * 0.014, V(0.075, 0.026, 0.030), R=frame_from(ad, fwd), tag='UpperArm' + L), 0.02)
    P.add(ellipsoid(S + ad * 0.13 - fwd * 0.016, V(0.085, 0.026, 0.032), R=frame_from(ad, fwd), tag='UpperArm' + L), 0.02)
    # elbow
    P.add(sphere(E, 0.036, tag='LowerArm' + L), 0.02)
    # forearm: flattened toward the wrist
    P.add(ellipsoid(E + ad * 0.075, V(0.085, 0.040, 0.036), R=frame_from(ad, Vv), tag='LowerArm' + L), 0.025)
    P.add(round_cone(E, Wr, 0.034, 0.025, tag='LowerArm' + L), 0.02)
    P.add(ellipsoid(Wr - U * 0.010, V(0.020, 0.016, 0.026), R=np.stack([U, Vv, W], axis=1), tag='LowerArm' + L), 0.012)
    if hands:
        add_hand(P, s)
    return P


def add_leg(P, s, feet=True):
    L = '.L' if s > 0 else '.R'
    Hp, K, A = side(J['hip'], s), side(J['knee'], s), side(J['ankle'], s)
    P.add(round_cone(Hp + V(0, 0, 0.02), K, 0.098, 0.058, tag='UpperLeg' + L), 0.04)
    # quads / hamstrings / adductor
    P.add(ellipsoid(side(V(0.108, -0.032, 0.700), s), V(0.070, 0.060, 0.160), R=rot_matrix(0, -3 * s, 0), tag='UpperLeg' + L), 0.03)
    P.add(ellipsoid(side(V(0.097, 0.032, 0.720), s), V(0.066, 0.060, 0.170), tag='UpperLeg' + L), 0.03)
    P.add(ellipsoid(side(V(0.064, 0.000, 0.770), s), V(0.046, 0.058, 0.120), tag='UpperLeg' + L), 0.03)
    # knee + kneecap
    P.add(sphere(K, 0.052, tag='LowerLeg' + L), 0.045)
    P.add(ellipsoid(K + V(0, -0.042, 0.005), V(0.026, 0.012, 0.028), tag='LowerLeg' + L), 0.03)
    # shin + calf
    P.add(round_cone(K, A + V(0, 0, 0.02), 0.050, 0.032, tag='LowerLeg' + L), 0.03)
    P.add(ellipsoid(side(V(0.104, 0.030, 0.355), s), V(0.054, 0.054, 0.106), tag='LowerLeg' + L), 0.03)
    P.add(sphere(A, 0.030, tag='Foot' + L), 0.02)
    if feet:
        add_foot(P, s)
    return P


def add_foot(P, s, extra=0.0):
    L = '.L' if s > 0 else '.R'
    A = side(J['ankle'], s)
    # heel
    P.add(ellipsoid(A + V(0, 0.028, -0.045), V(0.030 + extra, 0.038 + extra, 0.038 + extra), tag='Foot' + L), 0.02)
    # body of foot (arch to ball)
    P.add(round_cone(A + V(0, 0.0, -0.030), side(V(0.112, -0.120, 0.024), s), 0.034 + extra, 0.029 + extra, tag='Foot' + L), 0.025)
    P.add(round_box(side(V(0.112, -0.060, 0.020), s), V(0.040 + extra, 0.090 + extra, 0.020 + extra), 0.018 + extra * 0.8,
                    R=rot_matrix(0, 0, 4 * s), tag='Foot' + L), 0.02)
    P.add(ellipsoid(side(V(0.110, -0.165, 0.022), s), V(0.040 + extra, 0.045 + extra, 0.022 + extra), tag='Foot' + L), 0.02)
    return P


def body_program(hands=True, feet=True, head=True):
    P = Program()
    add_torso(P)
    for s in (1, -1):
        add_arm(P, s, hands=hands)
        add_leg(P, s, feet=feet)
    if head:
        add_head(P)
    else:
        # simple head/neck volume for clothing offsets
        P.add(ellipsoid(V(0, 0.0, 1.68), V(0.075, 0.10, 0.11), tag='Head'), 0.02)
        P.add(round_cone(V(0, 0.016, 1.43), V(0, 0.012, 1.60), 0.061, 0.054, tag='Neck'), 0.02)
    return P


def tagged_shapes(P):
    return [(s.tag, s) for op, s, k in P.ops if op == 'add' and s is not None and s.tag]
