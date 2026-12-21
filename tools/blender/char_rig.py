"""Armature, skin weights and procedural animation for character.glb.

Pose representation: every bone gets Q_own = its rotation relative to its parent, expressed in
the *rest-pose world axes* (X = character's left, -Y = forward, Z = up). The pose-bone
quaternion is then R_rest^-1 * Q_own * R_rest. Limbs can also be driven by analytic two-bone IK.
"""
import math
import bpy
import numpy as np
from mathutils import Vector, Quaternion, Matrix
import anatomy as A
from anatomy import J, side, V

FPS = 30

# --------------------------------------------------------------- armature definition
def bone_table():
    U, Vv, W = A.hand_dirs(-1)
    sock = A.hand_to_world(-1, 0.078, 0.024, 0.002)
    t = [
        ('Hips', J['hips'], V(0, 0.008, 1.05), None),
        ('Spine', V(0, 0.008, 1.05), V(0, 0.012, 1.22), 'Hips'),
        ('Chest', V(0, 0.012, 1.22), V(0, 0.018, 1.45), 'Spine'),
        ('Neck', V(0, 0.018, 1.45), V(0, 0.012, 1.585), 'Chest'),
        ('Head', V(0, 0.012, 1.585), V(0, 0.012, 1.80), 'Neck'),
    ]
    for s, L in ((1, '.L'), (-1, '.R')):
        t += [
            ('Shoulder' + L, side(V(0.025, -0.004, 1.44), s), side(J['shoulder'], s), 'Chest'),
            ('UpperArm' + L, side(J['shoulder'], s), side(J['elbow'], s), 'Shoulder' + L),
            ('LowerArm' + L, side(J['elbow'], s), side(J['wrist'], s), 'UpperArm' + L),
            ('Hand' + L, side(J['wrist'], s), side(J['hand_end'], s), 'LowerArm' + L),
            ('UpperLeg' + L, side(J['hip'], s), side(J['knee'], s), 'Hips'),
            ('LowerLeg' + L, side(J['knee'], s), side(J['ankle'], s), 'UpperLeg' + L),
            ('Foot' + L, side(J['ankle'], s), side(J['ball'], s), 'LowerLeg' + L),
        ]
    # glTF keeps Blender bone axes: bone +Y (head->tail) = up/thumb side, bone +Z = barrel (forward).
    # In Godot an item attached with identity transform therefore gets +Y up and +Z forward, which is
    # exactly the item convention (Blender -Y forward / +Z up exported to glTF +Z forward / +Y up).
    t.append(('WeaponSocket', sock, sock + W * 0.06, 'Hand.R'))
    return t


DEFORM = ['Hips', 'Spine', 'Chest', 'Neck', 'Head'] + [b + L for L in ('.L', '.R') for b in
                                                     ('Shoulder', 'UpperArm', 'LowerArm', 'Hand', 'UpperLeg',
                                                      'LowerLeg', 'Foot')]


def build_armature():
    arm = bpy.data.armatures.new('Armature')
    ob = bpy.data.objects.new('Armature', arm)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    eb = arm.edit_bones
    U, Vv, W = A.hand_dirs(-1)
    for name, h, tl, parent in bone_table():
        b = eb.new(name)
        b.head = Vector(h)
        b.tail = Vector(tl)
        if parent:
            b.parent = eb[parent]
            b.use_connect = (Vector(eb[parent].tail) - Vector(h)).length < 1e-5
        # roll: X axis to the character's right/left consistently (lateral), so local X = flex axis
        if name == 'WeaponSocket':
            b.align_roll(Vector(U))
        elif name.startswith(('UpperArm', 'LowerArm', 'Hand')):
            b.align_roll(Vector((0, -1, 0)))
        elif name.startswith('Foot'):
            b.align_roll(Vector((0, 0, 1)))
        else:
            b.align_roll(Vector((0, -1, 0)))
        b.use_deform = name in DEFORM
    bpy.ops.object.mode_set(mode='OBJECT')
    for pb in ob.pose.bones:
        pb.rotation_mode = 'QUATERNION'
    return ob


# --------------------------------------------------------------- skin weights
def compute_weights(V_, shapes, sigma=0.016, max_inf=4, restrict=None):
    """shapes: [(bone, Shape)]. Returns (bones list, weights (N, nb))."""
    bones = sorted(set(b for b, _ in shapes))
    if restrict:
        bones = [b for b in bones if b in restrict]
    D = np.full((len(V_), len(bones)), 10.0)
    for b, s in shapes:
        if b not in bones:
            continue
        j = bones.index(b)
        D[:, j] = np.minimum(D[:, j], s(V_))
    D = np.maximum(D, 0.0)
    dmin = D.min(axis=1, keepdims=True)
    Wt = np.exp(-(D - dmin) / sigma)
    if max_inf < len(bones):
        idx = np.argsort(-Wt, axis=1)[:, max_inf:]
        np.put_along_axis(Wt, idx, 0.0, axis=1)
    Wt[Wt < 0.01] = 0.0
    Wt /= Wt.sum(axis=1, keepdims=True)
    return bones, Wt


def apply_weights(ob, bones, Wt):
    for vg in list(ob.vertex_groups):
        ob.vertex_groups.remove(vg)
    for j, b in enumerate(bones):
        vg = ob.vertex_groups.new(name=b)
        nz = np.nonzero(Wt[:, j] > 0)[0]
        # group by weight value for speed
        for i in nz:
            vg.add([int(i)], float(Wt[i, j]), 'REPLACE')


def rigid_weights(ob, bone):
    for vg in list(ob.vertex_groups):
        ob.vertex_groups.remove(vg)
    vg = ob.vertex_groups.new(name=bone)
    vg.add(list(range(len(ob.data.vertices))), 1.0, 'REPLACE')


def bind(ob, arm_ob):
    ob.parent = arm_ob
    m = ob.modifiers.new('Armature', 'ARMATURE')
    m.object = arm_ob


# --------------------------------------------------------------- pose solver
def qeuler(x=0.0, y=0.0, z=0.0):
    """World-axes rotation: Y (abduction) first, then X (pitch), then Z (yaw). Degrees."""
    qx = Quaternion((1, 0, 0), math.radians(x))
    qy = Quaternion((0, 1, 0), math.radians(y))
    qz = Quaternion((0, 0, 1), math.radians(z))
    return qz @ qx @ qy


def frame_q(d, e):
    d = Vector(d).normalized()
    e = Vector(e)
    e = (e - d * e.dot(d)).normalized()
    c = d.cross(e)
    return Matrix((d, e, c)).transposed().to_quaternion()


class Rig:
    def __init__(self, arm_ob):
        self.ob = arm_ob
        self.bones = [b.name for b in arm_ob.data.bones]
        self.parent = {b.name: (b.parent.name if b.parent else None) for b in arm_ob.data.bones}
        self.head = {b.name: Vector(b.head_local) for b in arm_ob.data.bones}
        self.tail = {b.name: Vector(b.tail_local) for b in arm_ob.data.bones}
        self.rrest = {b.name: b.matrix_local.to_quaternion() for b in arm_ob.data.bones}
        self.length = {b: (self.tail[b] - self.head[b]).length for b in self.bones}
        self.rdir = {b: (self.tail[b] - self.head[b]).normalized() for b in self.bones}


class Pose:
    def __init__(self, rig):
        self.rig = rig
        self.q = {b: Quaternion() for b in rig.bones}
        self.off = Vector((0, 0, 0))

    def copy(self):
        p = Pose(self.rig)
        p.q = {k: v.copy() for k, v in self.q.items()}
        p.off = self.off.copy()
        return p

    # accumulated world rotation of bone
    def acc(self, b):
        if b is None:
            return Quaternion()
        par = self.rig.parent[b]
        return self.acc(par) @ self.q[b]

    def headw(self, b):
        r = self.rig
        par = r.parent[b]
        if par is None:
            return r.head[b] + self.off
        return self.headw(par) + self.acc(par) @ (r.head[b] - r.head[par])

    def tailw(self, b):
        return self.headw(b) + self.acc(b) @ (self.rig.tail[b] - self.rig.head[b])

    def rot(self, b, x=0.0, y=0.0, z=0.0, mirror=False):
        if mirror:
            y, z = -y, -z
        self.q[b] = qeuler(x, y, z)
        return self

    def mul(self, b, q):
        self.q[b] = q @ self.q[b]
        return self

    def flex(self, b, deg, toward=(0, -1, 0)):
        """Hinge rotation of b relative to its parent, bending its rest direction toward `toward`."""
        d = self.rig.rdir[b]
        ax = d.cross(Vector(toward))
        if ax.length < 1e-6:
            ax = Vector((1, 0, 0))
        self.q[b] = Quaternion(ax.normalized(), math.radians(deg))
        return self

    def ik(self, upper, lower, target, pole, rest_pole):
        r = self.rig
        S = self.headw(upper)
        a, b = r.length[upper], r.length[lower]
        T = Vector(target)
        dv = T - S
        dist = max(min(dv.length, a + b - 1e-4), abs(a - b) + 1e-4)
        dirv = dv.normalized()
        ca = (a * a + dist * dist - b * b) / (2 * a * dist)
        ang = math.acos(max(-1.0, min(1.0, ca)))
        pp = Vector(pole) - dirv * Vector(pole).dot(dirv)
        if pp.length < 1e-6:
            pp = Vector((0, -1, 0)) - dirv * (-dirv.y)
        pp.normalize()
        M = S + (dirv * math.cos(ang) + pp * math.sin(ang)) * a
        d1 = (M - S).normalized()
        Tn = S + dirv * dist
        d2 = (Tn - M).normalized()
        e1 = pp
        d0 = r.rdir[upper]
        Ru = frame_q(d1, e1) @ frame_q(d0, Vector(rest_pole)).inverted()
        self.q[upper] = self.acc(r.parent[upper]).inverted() @ Ru
        local = Ru.inverted() @ d2
        self.q[lower] = r.rdir[lower].rotation_difference(local)
        return self

    def orient(self, b, dir_w, up_w, rest_up):
        """Set bone b's world orientation: its direction -> dir_w, rest_up axis -> up_w."""
        r = self.rig
        Rw = frame_q(dir_w, up_w) @ frame_q(r.rdir[b], Vector(rest_up)).inverted()
        self.q[b] = self.acc(r.parent[b]).inverted() @ Rw
        return self

    def arm_ik(self, s, wrist, elbow_pole=(0, 1, -0.3)):
        L = '.L' if s > 0 else '.R'
        return self.ik('UpperArm' + L, 'LowerArm' + L, wrist, Vector(elbow_pole), (0, 1, 0))

    def leg_ik(self, s, ankle, knee_pole=(0, -1, 0)):
        L = '.L' if s > 0 else '.R'
        return self.ik('UpperLeg' + L, 'LowerLeg' + L, ankle, Vector(knee_pole), (0, -1, 0))

    def foot_flat(self, s, pitch=0.0, yaw=0.0):
        """Foot pointing forward (rest direction) pitched by `pitch` deg (+ = toes up), world-aligned."""
        L = '.L' if s > 0 else '.R'
        d0 = self.rig.rdir['Foot' + L]
        q = qeuler(-pitch, 0, yaw * s)
        self.orient('Foot' + L, q @ d0, q @ Vector((0, 0, 1)), (0, 0, 1))
        return self

    def hand_orient(self, s, dir_w, thumb_w):
        L = '.L' if s > 0 else '.R'
        U, Vv, W = A.hand_dirs(s)
        return self.orient('Hand' + L, dir_w, thumb_w, W)

    def basis(self):
        out = {}
        for b in self.rig.bones:
            R = self.rig.rrest[b]
            out[b] = R.inverted() @ self.q[b] @ R
        loc = self.rig.rrest['Hips'].inverted() @ self.off
        return out, loc


def lerp_pose(p0, p1, t):
    p = p0.copy()
    for b in p.q:
        q0, q1 = p0.q[b], p1.q[b]
        if q0.dot(q1) < 0:
            q1 = -q1
        p.q[b] = q0.slerp(q1, t)
    p.off = p0.off.lerp(p1.off, t)
    return p


def ease(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


# --------------------------------------------------------------- action writing
def write_action(rig, name, frames, pose_fn, loop):
    """pose_fn(frame_index) -> Pose. Frames 0..frames inclusive (last == first for loops)."""
    ob = rig.ob
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if ob.animation_data is None:
        ob.animation_data_create()
    ob.animation_data.action = act
    data = {}
    prev = {}
    for f in range(frames + 1):
        p = pose_fn(f if not (loop and f == frames) else 0)
        qs, loc = p.basis()
        for b, q in qs.items():
            if b in prev and prev[b].dot(q) < 0:
                q = -q
            prev[b] = q
            data.setdefault(b, []).append((f, q))
        data.setdefault('__loc', []).append((f, loc))
    slot = ob.animation_data.action_slot

    def fc(path, idx, group):
        try:
            return act.fcurve_ensure_for_datablock(ob, path, index=idx, group_name=group)
        except Exception:
            return act.fcurves.new(path, index=idx, action_group=group)

    for b, keys in data.items():
        if b == '__loc':
            for i in range(3):
                c = fc('pose.bones["Hips"].location', i, 'Hips')
                c.keyframe_points.add(len(keys))
                c.keyframe_points.foreach_set('co', [v for f, l in keys for v in (f, l[i])])
                for k in c.keyframe_points:
                    k.interpolation = 'LINEAR'
            continue
        for i in range(4):
            c = fc('pose.bones["%s"].rotation_quaternion' % b, i, b)
            c.keyframe_points.add(len(keys))
            c.keyframe_points.foreach_set('co', [v for f, q in keys for v in (f, q[i])])
            for k in c.keyframe_points:
                k.interpolation = 'LINEAR'
    act.use_frame_range = True
    act.frame_range = (0, frames)
    act.use_cyclic = loop
    # NLA track so every action is kept and exported
    tr = ob.animation_data.nla_tracks.new()
    tr.name = name
    st = tr.strips.new(name, 0, act)
    st.name = name
    tr.mute = True
    ob.animation_data.action = None
    return act


# --------------------------------------------------------------- poses / animations
REST_FEET = {s: Vector(side(J['ankle'], s)) for s in (1, -1)}


def stand_base(rig, t=0.0):
    p = Pose(rig)
    for s, L in ((1, '.L'), (-1, '.R')):
        p.rot('UpperArm' + L, 4, 39, 0, mirror=s < 0)
        p.flex('LowerArm' + L, 14)
        p.rot('Hand' + L, 0, -6, 0, mirror=s < 0)
    return p


def plant_feet(p, s_list=(1, -1), feet=None, pitch=None):
    for s in s_list:
        tgt = (feet or REST_FEET)[s]
        p.leg_ik(s, tgt)
        p.foot_flat(s, 0.0 if pitch is None else pitch[s])
    return p


def a_idle(rig, f, n):
    ph = 2 * math.pi * f / n
    p = stand_base(rig)
    p.off = Vector((0.012 * math.sin(ph), 0.0, -0.012 + 0.003 * math.sin(2 * ph)))
    p.rot('Hips', 0, -1.2 * math.sin(ph), 1.0 * math.sin(ph))
    p.rot('Spine', 1.0 + 0.8 * math.sin(ph * 2), 0.8 * math.sin(ph), 0)
    p.rot('Chest', 1.0 * math.sin(ph * 2 + 0.5), 0.6 * math.sin(ph), -0.6 * math.sin(ph))
    p.rot('Neck', 2, 0.5 * math.sin(ph), 0)
    p.rot('Head', 1.5 * math.sin(ph + 1.0), 0, 2.5 * math.sin(ph + 2.0))
    for s, L in ((1, '.L'), (-1, '.R')):
        p.rot('Shoulder' + L, 0, -0.8 * math.sin(ph * 2), 0, mirror=s < 0)
        p.rot('UpperArm' + L, 4 + 1.0 * math.sin(ph * 2 + s), 39 - 0.8 * math.sin(ph * 2), 0, mirror=s < 0)
    feet = {1: REST_FEET[1] + Vector((0.01, 0, 0)), -1: REST_FEET[-1] + Vector((-0.01, 0, 0))}
    plant_feet(p, feet=feet)
    return p


def gait(rig, f, n, run=False):
    """In-place locomotion. Left foot contact at phase 0, right at 0.5."""
    ph = f / n
    speed = 3.2 if run else 1.30
    cycle = n / FPS
    stride = speed * cycle
    duty = 0.36 if run else 0.62
    p = stand_base(rig)
    lean = 9.0 if run else 2.5
    bob_amp = 0.030 if run else 0.017
    # pelvis height: lowest just after contact, highest mid-stance (walk); run: highest mid-flight
    if run:
        bob = -0.06 + bob_amp * math.cos(4 * math.pi * (ph - 0.30))
    else:
        bob = -0.025 + bob_amp * math.cos(4 * math.pi * (ph - 0.25))
    sway = (0.006 if run else 0.016) * math.sin(2 * math.pi * (ph - 0.25))
    p.off = Vector((sway, 0.02 if run else 0.0, bob))
    yaw = (6.0 if run else 5.0) * math.sin(2 * math.pi * (ph + 0.0))
    p.rot('Hips', lean * 0.4, (2.0 if run else 3.5) * math.sin(2 * math.pi * (ph - 0.25)), -yaw)
    p.rot('Spine', lean * 0.4, -1.5 * math.sin(2 * math.pi * (ph - 0.25)), yaw * 0.6)
    p.rot('Chest', lean * 0.3 + (1.5 if run else 0.8) * math.cos(4 * math.pi * ph), 0, yaw * 0.9)
    p.rot('Neck', -lean * 0.4, 0, -yaw * 0.25)
    p.rot('Head', -lean * 0.35 - 1.0 * math.cos(4 * math.pi * ph), 0, -yaw * 0.25)
    # arms swing opposite to legs
    for s, L in ((1, '.L'), (-1, '.R')):
        swing = math.sin(2 * math.pi * (ph + (0.0 if s > 0 else 0.5)) - math.pi / 2)  # + = forward
        sw = -swing  # left arm forward when right leg forward
        if run:
            p.rot('UpperArm' + L, -32 * sw - 10, 46, 8 * sw, mirror=s < 0)
            p.flex('LowerArm' + L, 88 + 12 * sw)
            p.rot('Hand' + L, 0, -10, 0, mirror=s < 0)
        else:
            p.rot('UpperArm' + L, -17 * sw + 2, 40, 4 * sw, mirror=s < 0)
            p.flex('LowerArm' + L, 18 + 14 * max(0.0, sw) + 4 * max(0.0, -sw))
        p.rot('Shoulder' + L, 2.0 * sw, 0, 0, mirror=s < 0)
    # legs via IK on explicit foot trajectories
    for s in (1, -1):
        lph = (ph + (0.0 if s > 0 else 0.5)) % 1.0
        base = REST_FEET[s].copy()
        base.x -= 0.025 * s if run else 0.0
        if lph < duty:  # stance: foot moves backwards linearly under the body
            u = lph / duty
            y = -stride * duty / 2 + stride * duty * u
            heel = 0.0
            pitch = 0.0
            if u < 0.12 and not run:  # heel strike -> foot flat
                pitch = 14.0 * (1 - u / 0.12)
            if u > 0.62:  # heel rise, pivot at the ball
                pitch = -(32.0 if not run else 40.0) * ((u - 0.62) / 0.38) ** 1.5
            z = 0.0
        else:  # swing: from toe-off back to front
            u = (lph - duty) / (1 - duty)
            y0 = stride * duty / 2
            y1 = -stride * duty / 2
            y = y0 + (y1 - y0) * ease(u * 1.05)
            z = (0.13 if run else 0.075) * math.sin(math.pi * min(1.0, u * 1.1)) ** 1.2
            pitch = -(32.0 if not run else 45.0) * (1 - ease(u * 2.2)) + (14.0 if not run else 6.0) * ease((u - 0.55) / 0.45)
        # convert foot pitch about heel/ball into an ankle position
        ank = Vector((base.x, base.y + y, base.z + z))
        heel_off = Vector((0, 0.06, -0.08))
        ball_off = Vector((0, -0.132, -0.06))
        if pitch > 0:  # toes up, pivot at heel
            q = qeuler(-pitch, 0, 0)
            ank = ank + heel_off - q @ heel_off
        elif pitch < 0:  # heel up, pivot at ball
            q = qeuler(-pitch, 0, 0)
            ank = ank + ball_off - q @ ball_off
        p.leg_ik(s, ank, knee_pole=(0.06 * s, -1, 0))
        p.foot_flat(s, pitch)
    return p


def a_walk(rig, f, n):
    return gait(rig, f, n, run=False)


def a_run(rig, f, n):
    return gait(rig, f, n, run=True)


def guard_pose(rig, crouch=0.04, bob=0.0, stance=True):
    p = stand_base(rig)
    p.off = Vector((0, 0.01, -crouch + bob))
    p.rot('Hips', 4, 0, 18)
    p.rot('Spine', 4, 0, -6)
    p.rot('Chest', 4, 0, -6)
    p.rot('Neck', -2, 0, -3)
    p.rot('Head', -4, 0, 0)
    # fists up: wrist targets in front of the chin
    chin = Vector((0, -0.14, 1.52 - crouch + bob))
    for s in (1, -1):
        Ls = '.L' if s > 0 else '.R'
        p.rot('Shoulder' + Ls, 0, -4, 0, mirror=s < 0)
        w = chin + Vector((0.09 * s, -0.04 if s > 0 else 0.02, -0.07 if s > 0 else -0.10))
        p.arm_ik(s, w, elbow_pole=(0.6 * s, 0.2, -1))
        p.hand_orient(s, Vector((0.25 * -s, -0.4, 1)).normalized(), Vector((0.3 * -s, -1, 0)).normalized())
    if stance:
        feet = {1: REST_FEET[1] + Vector((0.03, -0.16, 0)), -1: REST_FEET[-1] + Vector((-0.04, 0.14, 0))}
        for s in (1, -1):
            p.leg_ik(s, feet[s], knee_pole=(0.25 * s, -1, 0))
            p.foot_flat(s, 0, yaw=12 if s < 0 else 4)
    return p


def a_fight(rig, f, n):
    ph = 2 * math.pi * f / n
    p = guard_pose(rig, 0.05, 0.016 * math.sin(2 * ph))
    p.q['Chest'] = qeuler(4 + 2 * math.sin(ph), 1.5 * math.sin(ph), -6 + 3 * math.sin(ph + 0.5))
    p.q['Head'] = qeuler(-4 + 1.5 * math.sin(2 * ph), 0, 2 * math.sin(ph))
    # re-solve arms after chest change
    chin = Vector((0, -0.14, 1.52 - 0.05 + 0.016 * math.sin(2 * ph)))
    for s in (1, -1):
        w = chin + Vector((0.09 * s, -0.04 if s > 0 else 0.02, -0.07 if s > 0 else -0.10))
        w += Vector((0.0, 0.012 * math.sin(ph + s), 0.01 * math.sin(2 * ph + s)))
        p.arm_ik(s, w, elbow_pole=(0.6 * s, 0.2, -1))
        p.hand_orient(s, Vector((0.25 * -s, -0.4, 1)).normalized(), Vector((0.3 * -s, -1, 0)).normalized())
    feet = {1: REST_FEET[1] + Vector((0.03, -0.16, 0)), -1: REST_FEET[-1] + Vector((-0.04, 0.14, 0))}
    for s in (1, -1):
        p.leg_ik(s, feet[s], knee_pole=(0.25 * s, -1, 0))
        p.foot_flat(s, 0, yaw=12 if s < 0 else 4)
    return p


def a_punch(rig, f, n):
    t = f / n
    # 0-0.25 wind (slight), 0.25-0.45 extend, 0.45-0.6 hold, 0.6-1 retract
    if t < 0.25:
        k = 0.0
        tw = ease(t / 0.25) * 0.3
    elif t < 0.45:
        k = ease((t - 0.25) / 0.2)
        tw = 0.3 + 0.7 * k
    elif t < 0.6:
        k = 1.0
        tw = 1.0
    else:
        k = 1 - ease((t - 0.6) / 0.4)
        tw = k
    p = guard_pose(rig, 0.05)
    p.q['Hips'] = qeuler(4, 0, 18 - 22 * tw)
    p.q['Spine'] = qeuler(4 + 3 * tw, 0, -6 - 8 * tw)
    p.q['Chest'] = qeuler(4 + 4 * tw, 0, -6 - 12 * tw)
    chin = Vector((0, -0.14, 1.47))
    for s in (1, -1):
        w = chin + Vector((0.09 * s, -0.04 if s > 0 else 0.02, -0.07 if s > 0 else -0.10))
        if s < 0:
            ext = Vector((-0.02, -0.56, 1.45))
            w = w.lerp(ext, k)
        p.arm_ik(s, w, elbow_pole=(0.6 * s, 0.2 if s > 0 else 0.6, -1))
        if s < 0:
            p.hand_orient(s, Vector((0.25 * -s, -0.4, 1)).normalized().lerp(Vector((0, -1, 0)), k).normalized(),
                          Vector((0.3 * -s, -1, 0)).normalized().lerp(Vector((1, 0, 0.0)), k).normalized())
        else:
            p.hand_orient(s, Vector((0.25 * -s, -0.4, 1)).normalized(), Vector((0.3 * -s, -1, 0)).normalized())
    feet = {1: REST_FEET[1] + Vector((0.03, -0.16, 0)), -1: REST_FEET[-1] + Vector((-0.04, 0.14, 0))}
    for s in (1, -1):
        p.leg_ik(s, feet[s], knee_pole=(0.25 * s, -1, 0))
        p.foot_flat(s, 0, yaw=12 if s < 0 else 4)
    return p


def a_baton(rig, f, n):
    t = f / n
    # keys: 0 ready, 0.3 raised back/up, 0.55 strike down-forward, 0.7 follow-through, 1 ready
    keys = [(0.0, 0.0), (0.30, 1.0), (0.52, 2.0), (0.68, 2.6), (1.0, 3.0)]
    for i in range(len(keys) - 1):
        if keys[i][0] <= t <= keys[i + 1][0]:
            u = (t - keys[i][0]) / (keys[i + 1][0] - keys[i][0])
            ph = keys[i][1] + (keys[i + 1][1] - keys[i][1]) * ease(u)
            break
    else:
        ph = 3.0
    # wrist path: ready -> up/back over the shoulder -> down in front -> low follow-through -> ready
    path = [Vector((-0.22, -0.20, 1.05)), Vector((-0.20, 0.02, 1.68)), Vector((-0.06, -0.48, 1.30)),
            Vector((0.04, -0.36, 0.98)), Vector((-0.22, -0.20, 1.05))]
    hand_dir = [Vector((0, -1, 0.3)), Vector((0.2, 0.6, 1)), Vector((0.1, -1, -0.2)), Vector((0.3, -0.4, -1)),
                Vector((0, -1, 0.3))]
    i0 = int(min(3, math.floor(ph)))
    u = ph - i0
    w = path[i0].lerp(path[i0 + 1], u)
    hd = hand_dir[i0].lerp(hand_dir[i0 + 1], u).normalized()
    twist = [8, -14, -22, -10, 8]
    tw = twist[i0] + (twist[i0 + 1] - twist[i0]) * u
    p = stand_base(rig)
    p.off = Vector((0, 0, -0.03 - 0.03 * math.sin(math.pi * min(1, ph / 3))))
    p.rot('Hips', 3, 0, tw * 0.5)
    p.rot('Spine', 3 + 4 * max(0, ph - 1.5) / 1.5, 0, tw * 0.5)
    p.rot('Chest', 4, 0, tw)
    p.rot('Head', 0, 0, -tw * 0.6)
    p.rot('Shoulder.R', 0, 8 if ph < 1.6 else 0, 0)
    p.arm_ik(-1, w, elbow_pole=(-0.8, 0.3, -0.5))
    p.hand_orient(-1, hd, Vector((1, 0, 0)).cross(hd).normalized() if abs(hd.x) < 0.9 else Vector((0, 0, 1)))
    # left arm guards
    p.arm_ik(1, Vector((0.20, -0.20, 1.20)), elbow_pole=(0.8, 0.3, -1))
    feet = {1: REST_FEET[1] + Vector((0.02, -0.12, 0)), -1: REST_FEET[-1] + Vector((-0.02, 0.10, 0))}
    for s in (1, -1):
        p.leg_ik(s, feet[s], knee_pole=(0.15 * s, -1, 0))
        p.foot_flat(s, 0, yaw=6)
    return p


def aim_common(rig, f, n, height=1.565, dist=0.555):
    ph = 2 * math.pi * f / n
    p = stand_base(rig)
    p.off = Vector((0, 0.01, -0.02 + 0.002 * math.sin(ph)))
    p.rot('Hips', 2, 0, 10)
    p.rot('Spine', 3, 0, -4)
    p.rot('Chest', 3 + 0.5 * math.sin(ph), 0, -6)
    p.rot('Neck', 4, 0, 0)
    p.rot('Head', 4, 0, 0)
    sway = Vector((0.003 * math.sin(ph), 0, 0.002 * math.sin(ph * 2)))
    gun = Vector((-0.035, -dist, height)) + sway
    fwd = Vector((0.02, -1, 0)).normalized()
    up = Vector((0, 0, 1))
    # wrist so that the socket lands on `gun`: socket = wrist + U*0.078 + V*0.024 + W*0.002 in hand frame
    palm = up.cross(fwd).normalized()  # right hand thumb up -> palm faces the character's left (+X)
    wrist = gun - fwd * 0.078 - palm * 0.024 - up * 0.002
    p.rot('Shoulder.R', 0, -6, 6)
    p.arm_ik(-1, wrist, elbow_pole=(-0.6, 0.2, -1))
    p.hand_orient(-1, fwd, up)
    # support hand: cupped under/around the right hand
    lw = gun + Vector((0.055, 0.075, -0.045))
    p.rot('Shoulder.L', 0, -4, -6)
    p.arm_ik(1, lw, elbow_pole=(0.6, 0.2, -1))
    p.hand_orient(1, Vector((-0.55, -1, 0.15)).normalized(), Vector((-0.2, 0.1, 1)).normalized())
    feet = {1: REST_FEET[1] + Vector((0.02, -0.10, 0)), -1: REST_FEET[-1] + Vector((-0.02, 0.10, 0))}
    for s in (1, -1):
        p.leg_ik(s, feet[s], knee_pole=(0.12 * s, -1, 0))
        p.foot_flat(s, 0, yaw=8 if s < 0 else 2)
    return p


def a_aim(rig, f, n):
    return aim_common(rig, f, n, 1.565, 0.555)


def a_taze(rig, f, n):
    return aim_common(rig, f, n, 1.36, 0.50)


def a_restrained(rig, f, n):
    ph = 2 * math.pi * f / n
    p = stand_base(rig)
    p.off = Vector((0.004 * math.sin(ph), 0.0, -0.015))
    p.rot('Spine', 6, 0, 0)
    p.rot('Chest', 6 + 1.0 * math.sin(ph), 0, 1.5 * math.sin(ph))
    p.rot('Neck', 18, 0, 0)
    p.rot('Head', 16 + 2 * math.sin(ph), 0, 4 * math.sin(ph * 0.5))
    for s in (1, -1):
        L = '.L' if s > 0 else '.R'
        p.rot('Shoulder' + L, -8, -6, 0, mirror=s < 0)
        w = Vector((0.035 * s, 0.14, 0.99))
        p.arm_ik(s, w, elbow_pole=(0.9 * s, 0.3, 0))
        p.hand_orient(s, Vector((-s * 0.9, 0.2, -0.3)).normalized(), Vector((0, -0.2, 1)).normalized() if s > 0 else Vector((0, 0.2, -1)).normalized())
    plant_feet(p)
    return p


def a_hostage(rig, f, n):
    ph = 2 * math.pi * f / n
    p = Pose(rig)
    # kneeling: knees on the floor, shins flat behind, sitting up straight
    hz = 0.47 + 0.004 * math.sin(ph)
    p.off = Vector((0, 0.03, hz - J['hips'][2]))
    p.rot('Hips', -4, 0, 0)
    p.rot('Spine', 6, 0, 0)
    p.rot('Chest', 4 + 1.5 * math.sin(ph), 0, 0)
    p.rot('Neck', 10, 0, 0)
    p.rot('Head', 10 + 3 * math.sin(ph * 2), 0, 3 * math.sin(ph))
    for s in (1, -1):
        L = '.L' if s > 0 else '.R'
        knee = Vector((0.11 * s, -0.12, 0.055))
        hip = p.headw('UpperLeg' + L)
        d1 = (knee - hip).normalized()
        Ru = frame_q(d1, Vector((0, -1, 0.2))) @ frame_q(rig.rdir['UpperLeg' + L], Vector((0, -1, 0))).inverted()
        p.q['UpperLeg' + L] = p.acc('Hips').inverted() @ Ru
        shin_dir = Vector((0.0, 1.0, 0.06)).normalized()
        p.q['LowerLeg' + L] = rig.rdir['LowerLeg' + L].rotation_difference(Ru.inverted() @ shin_dir)
        p.orient('Foot' + L, Vector((0, 1.0, -0.12)).normalized(), Vector((0, 0.1, -1)), (0, 0, 1))
        p.rot('Shoulder' + L, 0, -14, 0, mirror=s < 0)
    head = p.headw('Head')
    for s in (1, -1):
        L = '.L' if s > 0 else '.R'
        # fingers interlaced behind the head, elbows out to the sides
        w = head + Vector((0.075 * s, 0.105, 0.085))
        p.arm_ik(s, w, elbow_pole=(1.0 * s, -0.15, 0.25))
        p.hand_orient(s, Vector((-s, 0.15, 0.35)).normalized(), Vector((0, 0.3, 1)).normalized())
    return p


def a_cower(rig, f, n):
    ph = 2 * math.pi * f / n
    tremble = 0.6 * math.sin(ph * 6)
    p = Pose(rig)
    hz = 0.42
    p.off = Vector((0, 0.10, hz - J['hips'][2]))
    p.rot('Hips', 30, 0, 0)
    p.rot('Spine', 22 + tremble, 0, 0)
    p.rot('Chest', 18, 0, 0)
    p.rot('Neck', 25, 0, 0)
    p.rot('Head', 15 + tremble, 0, 0)
    for s in (1, -1):
        L = '.L' if s > 0 else '.R'
        p.leg_ik(s, Vector((0.13 * s, -0.10, 0.09)), knee_pole=(0.3 * s, -1, 0.4))
        p.foot_flat(s, -8)
        # arms wrapped over the head
        head = p.headw('Head')
        w = head + Vector((0.03 * s, -0.05, 0.11 + 0.004 * tremble))
        p.rot('Shoulder' + L, 6, -16, 0, mirror=s < 0)
        p.arm_ik(s, w, elbow_pole=(0.8 * s, -1, -0.2))
        p.hand_orient(s, Vector((-s * 0.9, 0.3, 0.1)).normalized(), Vector((0, 0, 1)))
    return p


SIT_HIP_Z = 0.535


def a_sit(rig, f, n):
    ph = 2 * math.pi * f / n
    p = Pose(rig)
    p.off = Vector((0, 0.06, SIT_HIP_Z - J['hip'][2]))
    p.rot('Hips', -6, 0, 0)
    p.rot('Spine', 3 + 0.8 * math.sin(ph), 0, 0)
    p.rot('Chest', 3 + 0.8 * math.sin(ph + 0.6), 0, 0)
    p.rot('Neck', 3, 0, 0)
    p.rot('Head', 2 + 1.2 * math.sin(ph), 0, 3 * math.sin(ph * 0.5))
    for s in (1, -1):
        L = '.L' if s > 0 else '.R'
        p.leg_ik(s, Vector((0.12 * s, -0.40, J['ankle'][2])), knee_pole=(0.05 * s, -0.3, 1))
        p.foot_flat(s, 0, yaw=4)
        # hands resting on the thighs
        p.arm_ik(s, Vector((0.14 * s, -0.20, 0.66)), elbow_pole=(0.3 * s, 1, -0.4))
        p.hand_orient(s, Vector((-0.15 * s, -1, -0.35)).normalized(), Vector((-s * 0.3, 0, 1)).normalized())
    return p


SLEEP_BACK_Z = 0.50


def lying(rig, back_z, f, n, dead=False):
    ph = 2 * math.pi * f / n
    p = Pose(rig)
    hip_z = back_z + 0.112
    p.off = Vector((0, -0.08 - J['hips'][1], hip_z - J['hips'][2]))
    if dead:
        p.rot('Hips', -90, 0, 0)
        p.rot('Spine', 0, 3, 0)
        p.rot('Chest', -2, -4, 0)
        p.rot('Neck', -3, 0, 0)
        p.rot('Head', 0, 0, 0)
        p.q['Head'] = Quaternion((0, 1, 0), math.radians(0)) @ Quaternion((0, 0, 1), math.radians(-38))
        for s in (1, -1):
            L = '.L' if s > 0 else '.R'
            ab = 22 if s > 0 else 0
            p.rot('UpperArm' + L, 14, -ab - (10 if s < 0 else 0), 0, mirror=s < 0)
            p.flex('LowerArm' + L, 35 if s > 0 else 12)
            p.rot('Hand' + L, 0, -10, 0, mirror=s < 0)
            p.rot('UpperLeg' + L, -14 if s > 0 else -6, -(12 if s > 0 else 7), 0, mirror=s < 0)
            p.flex('LowerLeg' + L, 26 if s > 0 else 10, toward=(0, 1, 0))
            p.rot('Foot' + L, 35, 0, -18 * 1.0, mirror=s < 0)
    else:
        b = math.sin(ph)
        p.rot('Hips', -90, 0, 0)
        p.rot('Spine', 0.0, 0, 0)
        p.rot('Chest', -1.0 * b, 0, 0)
        p.rot('Neck', 14, 0, 0)
        p.rot('Head', 6, 0, 8)
        for s in (1, -1):
            L = '.L' if s > 0 else '.R'
            p.rot('UpperArm' + L, 8, 30, 0, mirror=s < 0)
            p.flex('LowerArm' + L, 28 if s > 0 else 12)
            p.rot('UpperLeg' + L, 3, 3 if s > 0 else 2, 0, mirror=s < 0)
            p.flex('LowerLeg' + L, 6 if s > 0 else 12, toward=(0, 1, 0))
            p.rot('Foot' + L, 30, 0, -12, mirror=s < 0)
    return p


def a_sleep(rig, f, n):
    return lying(rig, SLEEP_BACK_Z, f, n, dead=False)


def a_dead(rig, f, n):
    return lying(rig, 0.0, f, n, dead=True)


def a_hit(rig, f, n):
    t = f / n
    k = ease(t / 0.25) if t < 0.25 else 1 - ease((t - 0.25) / 0.75)
    p = stand_base(rig)
    p.off = Vector((0, 0.025 * k, -0.02 * k))
    p.rot('Hips', -4 * k, 0, 4 * k)
    p.rot('Spine', -8 * k, 0, 0)
    p.rot('Chest', -10 * k, 2 * k, 6 * k)
    p.rot('Neck', -6 * k, 0, 0)
    p.rot('Head', -14 * k, 4 * k, 10 * k)
    for s in (1, -1):
        L = '.L' if s > 0 else '.R'
        p.rot('UpperArm' + L, -18 * k + 4, 39 - 18 * k, 0, mirror=s < 0)
        p.flex('LowerArm' + L, 14 + 40 * k)
    plant_feet(p)
    return p


ANIMS = [
    # name, frames, loop, fn
    ('Idle', 90, True, a_idle),
    ('Walk', 33, True, a_walk),
    ('Run', 21, True, a_run),
    ('Punch', 18, False, a_punch),
    ('BatonSwing', 21, False, a_baton),
    ('AimPistol', 30, True, a_aim),
    ('Taze', 30, True, a_taze),
    ('Fight', 30, True, a_fight),
    ('Restrained', 60, True, a_restrained),
    ('Hostage', 60, True, a_hostage),
    ('Cower', 45, True, a_cower),
    ('Sit', 60, True, a_sit),
    ('Sleep', 90, True, a_sleep),
    ('Dead', 30, True, a_dead),
    ('Hit', 12, False, a_hit),
]


def build_actions(arm_ob, only=None):
    rig = Rig(arm_ob)
    out = []
    for name, n, loop, fn in ANIMS:
        if only and name not in only:
            continue
        write_action(rig, name, n, lambda f, fn=fn, n=n: fn(rig, f, n), loop)
        out.append((name, n, loop))
    return out


def apply_pose(arm_ob, name, frame):
    """Evaluate an action at a frame on the armature (for previews)."""
    act = bpy.data.actions[name]
    arm_ob.animation_data.action = act
    try:
        arm_ob.animation_data.action_slot = act.slots[0]
    except Exception:
        pass
    sc = bpy.context.scene
    sc.frame_set(int(frame) + 1)
    sc.frame_set(int(frame))
    bpy.context.view_layer.update()
