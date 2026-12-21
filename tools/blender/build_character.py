"""Builds assets/models/character.glb (body, eyes, outfits, shoes, hair, beard, cap, rig, animations).

Run:  blender -b --factory-startup --python tools/blender/build_character.py -- [--cache] [--nopreview]
  --cache      reuse the cached geometry .blend (scratch dir) if present (skips SDF meshing)
  --nopreview  skip preview renders
Preview PNGs and the geometry cache go to $LC_SCRATCH (default: %TEMP%/lc_blender).
"""
import sys
import os
import time
import math

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix
import sdf
import anatomy as A
import char_parts as CP
import char_rig as RIG
import bl
from anatomy import V, J

ARGS = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
SCR = os.environ.get('LC_SCRATCH', os.path.join(os.environ.get('TEMP', '/tmp'), 'lc_blender'))
os.makedirs(SCR, exist_ok=True)
CACHE = os.path.join(SCR, 'char_geo.blend')
OUT = os.path.join(bl.MODELS, 'character.glb')
LOG = []


def log(*a):
    s = ' '.join(str(x) for x in a)
    print('[char]', s, flush=True)
    LOG.append(s)


# ------------------------------------------------------------------ materials
def make_eye_image():
    n = 128
    img = bpy.data.images.new('EyeTex', n, n, alpha=False)
    u = (np.arange(n) + 0.5) / n
    U, Vv = np.meshgrid(u, u)  # rows = v
    ang = np.minimum(Vv, 1.0 - Vv) * 180.0  # degrees from the nearest pole (iris on both; back one hidden)
    col = np.zeros((n, n, 3))
    sclera = np.array([0.80, 0.76, 0.72])
    col[:] = sclera
    # faint veins / shading toward the back
    col *= (0.92 + 0.08 * np.clip(1 - ang / 90.0, 0, 1))[..., None]
    iris_r, limb_r, pupil_r = 33.0, 36.0, 12.5
    base = np.array([0.10, 0.050, 0.022])
    rad = np.clip((ang - pupil_r) / (iris_r - pupil_r), 0, 1)
    stri = 0.75 + 0.25 * np.sin(U * 2 * math.pi * 23) * np.sin(U * 2 * math.pi * 7 + 1.3)
    iris = base[None, None, :] * (0.65 + 0.7 * rad[..., None]) * stri[..., None]
    iris = iris + np.array([0.06, 0.045, 0.02]) * np.exp(-((rad - 0.35) / 0.12) ** 2)[..., None]
    m_iris = ang < iris_r
    col[m_iris] = iris[m_iris]
    m_limb = (ang >= iris_r) & (ang < limb_r)
    t = ((ang - iris_r) / (limb_r - iris_r))[..., None]
    col[m_limb] = (np.array([0.05, 0.035, 0.025]) * (1 - t) + sclera * t)[m_limb]
    col[ang < pupil_r] = [0.01, 0.008, 0.008]
    # back pole too (hidden) just sclera
    px = np.concatenate([col, np.ones((n, n, 1))], axis=2).astype(np.float32)
    img.pixels.foreach_set(px.ravel())
    img.pack()
    return img


def materials():
    M = {}
    M['Skin'] = bl.material('Skin', (0.50, 0.30, 0.20), rough=0.52, vcol=True, spec=0.45)
    M['Eyes'] = bl.material('Eyes', (1, 1, 1), rough=0.12, image=make_eye_image(), spec=0.6)
    M['Cloth'] = bl.material('Cloth', (0.80, 0.24, 0.035), rough=0.86, vcol=True, spec=0.3)
    M['ClothAccent'] = bl.material('ClothAccent', (0.75, 0.75, 0.72), rough=0.8, vcol=True, spec=0.3)
    M['Leather'] = bl.material('Leather', (0.022, 0.020, 0.019), rough=0.42, vcol=True, spec=0.5)
    M['Tie'] = bl.material('Tie', (0.24, 0.025, 0.03), rough=0.55, vcol=True, spec=0.4)
    M['Shoes'] = bl.material('Shoes', (0.028, 0.022, 0.018), rough=0.38, vcol=True, spec=0.5)
    M['Hair'] = bl.material('Hair', (0.045, 0.026, 0.015), rough=0.58, vcol=True, spec=0.45)
    M['CapCloth'] = bl.material('CapCloth', (0.025, 0.035, 0.075), rough=0.72, vcol=True, spec=0.35)
    M['Metal'] = bl.material('Metal', (0.85, 0.66, 0.30), rough=0.28, metal=1.0)
    return M


# ------------------------------------------------------------------ mesh builder
def boundary_vertices(ob, face_part):
    me = ob.data
    nv = len(me.vertices)
    tri = np.empty(len(me.loops), dtype=np.int32)
    me.loops.foreach_get('vertex_index', tri)
    ls = np.empty(len(me.polygons), dtype=np.int32)
    me.polygons.foreach_get('loop_start', ls)
    lt = np.empty(len(me.polygons), dtype=np.int32)
    me.polygons.foreach_get('loop_total', lt)
    face_of_loop = np.repeat(np.arange(len(me.polygons)), lt)
    vmin = np.full(nv, 1 << 30)
    vmax = np.full(nv, -1)
    fp = face_part[face_of_loop]
    np.minimum.at(vmin, tri, fp)
    np.maximum.at(vmax, tri, fp)
    return np.nonzero(vmin != vmax)[0]


def make(name, field, bmin, bmax, h, tris, symmetric=False, part_mats=None, classify=None,
         ao_field=None, ao_strength=0.85, smooth=(0.5, 1), tint=None):
    t0 = time.time()
    Vv, Q = sdf.mesh_program(field, bmin, bmax, h)
    ob = bl.mesh_from_np(name, Vv, Q)
    bl.clean_mesh(ob)
    hi_tris = bl.tri_count(ob)
    hi = ob.copy()
    hi.data = ob.data.copy()
    bpy.context.scene.collection.objects.link(hi)
    if smooth:
        bl.smooth_verts(hi, smooth[0], smooth[1])
    bl.shade_smooth(hi)
    # decimate (QEM keeps the geometric steps that material regions follow)
    cur = bl.tri_count(ob)
    if cur > tris:
        m = ob.modifiers.new('dec', 'DECIMATE')
        m.decimate_type = 'COLLAPSE'
        m.ratio = tris / cur
        m.use_symmetry = symmetric
        m.symmetry_axis = 'X'
        m.use_collapse_triangulate = True
        bl.apply_mod(ob, m)
    bl.triangulate(ob)
    ob.data.validate(clean_customdata=False)
    if smooth:
        # relax the decimated mesh slightly toward the surface (keeps silhouettes, removes slivers)
        pass
    bl.shade_smooth(ob)
    bl.transfer_normals(ob, hi)
    bpy.data.objects.remove(hi, do_unlink=True)
    # materials
    if part_mats:
        uniq = []
        for mname in part_mats:
            if mname not in uniq:
                uniq.append(mname)
        for mname in uniq:
            ob.data.materials.append(bpy.data.materials[mname])
        if classify is not None and len(uniq) > 1:
            fp = classify(bl.face_centers(ob))
            slot = np.array([uniq.index(m) for m in part_mats])
            bl.set_face_materials(ob, slot[fp])
    # vertex colours: SDF ambient occlusion (+ optional tint)
    Vl = bl.get_verts(ob)
    Nl = bl.get_vnormals(ob)
    ao = sdf.sdf_ao(ao_field or field, Vl, Nl, strength=ao_strength) if ao_strength > 0 else np.ones(len(Vl))
    ao = 0.42 + 0.58 * ao
    col = np.repeat(ao[:, None], 3, axis=1)
    if tint is not None:
        col *= tint(Vl)
    bl.set_vertex_colors(ob, np.clip(col, 0, 1))
    log('%-16s hi %7d -> %5d tris  %.1fs' % (name, hi_tris, bl.tri_count(ob), time.time() - t0))
    return ob


def join(name, obs):
    bl.activate(obs[0])
    for o in obs[1:]:
        o.select_set(True)
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


# ------------------------------------------------------------------ body pieces
def skin_tint(Vp):
    col = np.ones((len(Vp), 3))

    def blob(c, r, rgb, power=2.0):
        d = np.linalg.norm((Vp - np.asarray(c)) / np.asarray(r), axis=1)
        w = np.clip(1 - d, 0, 1) ** power
        return 1 - w[:, None] * (1 - np.asarray(rgb)[None, :])

    col *= blob((0, -0.092, 1.5985), (0.026, 0.018, 0.012), (0.80, 0.56, 0.54), 0.7)
    for s in (1, -1):
        col *= blob((0.042 * s, -0.070, 1.640), (0.025, 0.02, 0.022), (0.96, 0.86, 0.84))
        col *= blob((0.074 * s, 0.012, 1.665), (0.012, 0.025, 0.032), (0.93, 0.82, 0.80))
        # lash line / lid edge darkening (reads as eyelashes)
        c = A.side(A.EYE_C, s)
        d = np.linalg.norm(Vp - c, axis=1) - A.EYE_R
        w = np.clip(1 - d / 0.0030, 0, 1) * (Vp[:, 1] < c[1] - 0.006)
        col *= (1 - 0.30 * w)[:, None]
        # brow shading on the skin (under the brow mesh)
        bc = np.asarray((0.034 * s, -0.083, 1.708))
        col *= blob(bc, (0.026, 0.02, 0.008), (0.72, 0.68, 0.66), 1.0)
    col *= blob((0, -0.105, 1.632), (0.013, 0.012, 0.012), (0.96, 0.86, 0.84))
    # stubble shadow on the jaw / upper lip
    x, y, z = Vp[:, 0], Vp[:, 1], Vp[:, 2]
    stub = (z < 1.635 - 0.3 * np.clip(0.05 - np.abs(x), 0, None)) & (z > 1.55) & (y < 0.0)
    lips = (np.abs(x) < 0.026) & (np.abs(z - 1.5985) < 0.0095) & (y < -0.07)
    w = stub & ~lips
    col[w] *= np.array([0.90, 0.89, 0.90])
    return col


def build_body():
    P = A.body_program()
    # head + neck + upper chest
    lo, hi = V(-0.17, -0.14, 1.235), V(0.17, 0.135, 1.83)
    R = P.restricted(lo, hi)
    # torso skin below the collarbones is shrunk a little so it always stays inside the garments
    shrink = lambda Q: 0.007 * np.clip((1.40 - Q[:, 2]) / 0.05, 0, 1)
    head_f = sdf.FnField(lambda Q: np.maximum(np.maximum(R.eval(Q) + shrink(Q), 1.25 - Q[:, 2]), np.abs(Q[:, 0]) - 0.16))
    head = make('BodyHead', head_f, lo, hi, 0.00125, 3300, symmetric=True, part_mats=['Skin'],
                ao_field=R, ao_strength=0.9, tint=skin_tint)
    hands = []
    for s in (1, -1):
        Wr = A.side(J['wrist'], s)
        E = A.side(J['elbow'], s)
        ad = (Wr - E) / np.linalg.norm(Wr - E)
        c = A.hand_to_world(s, 0.03, 0.0, 0.0)
        lo2, hi2 = c - 0.15, c + 0.15
        R2 = P.restricted(lo2, hi2)
        p0 = E + ad * 0.12
        f2 = sdf.FnField(lambda Q, R2=R2, p0=p0, ad=ad: np.maximum(R2.eval(Q), (p0 - Q) @ ad))
        hands.append(make('BodyHand' + ('L' if s > 0 else 'R'), f2, lo2, hi2, 0.00105, 760, part_mats=['Skin'],
                          ao_field=R2, ao_strength=0.9))
    body = join('Body', [head] + hands)
    return body, P


def build_eyes():
    obs = []
    for s in (1, -1):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=9, radius=A.EYE_R, calc_uvs=True)
        me = bpy.data.meshes.new('Eye')
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new('Eye', me)
        bpy.context.scene.collection.objects.link(ob)
        # +Z pole (iris, v=1) faces forward (-Y), with a slight outward gaze correction
        ob.rotation_euler = (math.radians(90), 0, math.radians(-2.0 * s))
        ob.location = Vector(A.side(A.EYE_C, s))
        bl.activate(ob)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        ob.data.shade_smooth()
        obs.append(ob)
    eyes = join('Eyes', obs)
    eyes.data.materials.append(bpy.data.materials['Eyes'])
    log('Eyes %d tris' % bl.tri_count(eyes))
    return eyes


GARMENTS = [
    ('Outfit_Jumpsuit', CP.jumpsuit, 4600),
    ('Outfit_Uniform', CP.uniform, 5000),
    ('Outfit_Suit', CP.suit, 5000),
    ('Outfit_Coat', CP.coat, 4800),
    ('Outfit_Rags', CP.rags, 4800),
]


def build_garments(only=None):
    out = []
    for name, fn, tris in GARMENTS:
        if only and name not in only:
            continue
        g = fn()
        ob = make(name, g, V(-0.76, -0.23, 0.0), V(0.76, 0.23, 1.62), 0.0042, tris, symmetric=False,
                  part_mats=g.materials(), classify=g.classify, ao_strength=0.9)
        out.append(ob)
    return out


def build_hair():
    out = []
    specs = [('Hair_Buzz', CP.hair_buzz(), 0.0011, 800), ('Hair_Short', CP.hair_short(), 0.0011, 1500),
             ('Hair_Long', CP.hair_long(), 0.0012, 1600), ('Hair_Afro', CP.hair_afro(), 0.0016, 1700)]
    for name, f, h, tris in specs:
        out.append(make(name, f, V(-0.135, -0.15, 1.42), V(0.135, 0.165, 1.88), h, tris, symmetric=(name != 'Hair_Afro'),
                        part_mats=['Hair'], ao_strength=1.0))
    out.append(make('Beard', CP.beard(), V(-0.085, -0.125, 1.52), V(0.085, 0.04, 1.69), 0.0009, 900, symmetric=True,
                    part_mats=['Hair'], ao_strength=1.0))
    out.append(make('Brows', CP.brows(), V(-0.07, -0.11, 1.68), V(0.07, -0.05, 1.73), 0.0006, 240, symmetric=True,
                    part_mats=['Hair'], ao_strength=0.0))
    c = CP.cap()
    out.append(make('Cap', c, V(-0.14, -0.18, 1.66), V(0.14, 0.16, 1.88), 0.0016, 1000, symmetric=False,
                    part_mats=['CapCloth', 'Metal'], classify=c.classify, ao_strength=0.8))
    return out


def build_shoes():
    f = CP.shoes()
    return make('Shoes', f, V(-0.2, -0.24, -0.002), V(0.2, 0.15, 0.17), 0.0016, 900, symmetric=True,
                part_mats=['Shoes'], ao_strength=0.8)


# ------------------------------------------------------------------ weights
def skin_shapes(P):
    shapes = A.tagged_shapes(P)
    for s, L in ((1, '.L'), (-1, '.R')):
        shapes.append(('Shoulder' + L, sdf.ellipsoid(A.side(V(0.105, 0.0, 1.455), s), V(0.06, 0.035, 0.028))))
    return shapes


def weight_object(ob, shapes, sigma=0.016, hips_blend=None):
    Vv = bl.get_verts(ob)
    bones, Wt = RIG.compute_weights(Vv, shapes, sigma=sigma)
    if hips_blend is not None:
        f = hips_blend(Vv)
        if 'Hips' in bones:
            j = bones.index('Hips')
            Wt = Wt * (1 - f[:, None])
            Wt[:, j] += f
    RIG.apply_weights(ob, bones, Wt)


def coat_skirt_blend(Vv):
    z = Vv[:, 2]
    r = np.sqrt(Vv[:, 0] ** 2 + (Vv[:, 1] - 0.01) ** 2)
    # loose skirt below the hips: keep the inner (leg-adjacent) part on the legs, the rest on Hips
    return np.clip((0.90 - z) / 0.25, 0, 1) * 0.55 * (r > 0.10)


# ------------------------------------------------------------------ main
def build_geometry():
    bl.reset()
    materials()
    body, P = build_body()
    eyes = build_eyes()
    garments = build_garments()
    shoes = build_shoes()
    hair = build_hair()
    bpy.ops.wm.save_as_mainfile(filepath=CACHE)
    log('cached geometry ->', CACHE)


def rig_and_export():
    arm = RIG.build_armature()
    P = A.body_program()
    shapes = skin_shapes(P)
    meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    for ob in meshes:
        n = ob.name
        if n in ('Eyes', 'Brows', 'Beard', 'Cap') or n.startswith('Hair_'):
            RIG.rigid_weights(ob, 'Head')
        elif n == 'Shoes':
            weight_object(ob, [s for s in shapes if s[0].startswith(('Foot', 'LowerLeg'))], sigma=0.01)
        elif n == 'Outfit_Coat':
            weight_object(ob, shapes, sigma=0.02, hips_blend=coat_skirt_blend)
        elif n.startswith('Outfit_'):
            weight_object(ob, shapes, sigma=0.02)
        else:
            weight_object(ob, shapes, sigma=0.016)
        RIG.bind(ob, arm)
    t = time.time()
    acts = RIG.build_actions(arm)
    log('actions', [a[0] for a in acts], '%.1fs' % (time.time() - t))
    bpy.context.scene.frame_set(0)
    bl.export_glb(OUT, objects=[arm] + meshes, animations=True)
    log('exported', OUT)
    return arm, meshes, acts


# ------------------------------------------------------------------ previews
OUTFIT_COLORS = {
    'Outfit_Jumpsuit': ((0.80, 0.24, 0.035), (0.75, 0.75, 0.72)),
    'Outfit_Uniform': ((0.32, 0.45, 0.62), (0.018, 0.025, 0.06)),
    'Outfit_Suit': ((0.025, 0.027, 0.033), (0.80, 0.80, 0.80)),
    'Outfit_Coat': ((0.80, 0.80, 0.78), (0.05, 0.05, 0.055)),
    'Outfit_Rags': ((0.12, 0.13, 0.10), (0.10, 0.09, 0.08)),
}


def set_color(mat, rgb):
    nt = mat.node_tree
    for n in nt.nodes:
        if n.type == 'MIX' and n.blend_type == 'MULTIPLY' and not n.inputs[6].is_linked:
            n.inputs[6].default_value = tuple(rgb) + (1,)
    nt.nodes['Principled BSDF'].inputs['Base Color'].default_value = tuple(rgb) + (1,)


def show_only(names):
    for o in bpy.context.scene.objects:
        if o.type == 'MESH' and o.parent and o.parent.name == 'Armature':
            o.hide_render = o.name not in names


def previews(arm, acts):
    bl.setup_render(900, 32)
    sc = bpy.context.scene
    arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    looks = [('Outfit_Jumpsuit', 'Hair_Short', False, False), ('Outfit_Uniform', 'Hair_Buzz', False, True),
             ('Outfit_Suit', 'Hair_Short', False, False), ('Outfit_Coat', 'Hair_Long', False, False),
             ('Outfit_Rags', 'Hair_Afro', True, False)]
    common = ['Body', 'Eyes', 'Brows', 'Shoes']
    bl.preview_stage(center=(0, 0, 0.95), size=1.4)
    for outfit, hair, beard, cap in looks:
        c1, c2 = OUTFIT_COLORS[outfit]
        set_color(bpy.data.materials['Cloth'], c1)
        set_color(bpy.data.materials['ClothAccent'], c2)
        names = common + [outfit, hair] + (['Beard'] if beard else []) + (['Cap'] if cap else [])
        if cap:
            names.remove(hair)
            names.append('Hair_Buzz')
        show_only(names)
        tag = outfit.split('_')[1].lower()
        RIG.apply_pose(arm, 'Idle', 0)
        for view, yaw in (('front', 0), ('q34', 35), ('side', 90), ('back', 180)):
            bl.render_view(os.path.join(SCR, 'char_%s_%s.png' % (tag, view)), target=(0, 0, 0.92), dist=4.4,
                           yaw=yaw, pitch=6, lens=50)
        RIG.apply_pose(arm, 'Walk', 8)
        bl.render_view(os.path.join(SCR, 'char_%s_walk.png' % tag), target=(0, 0, 0.92), dist=4.4,
                       yaw=60, pitch=6, lens=50)
        bl.render_view(os.path.join(SCR, 'char_%s_collar_back.png' % tag), target=(0, 0.05, 1.45), dist=1.2,
                       yaw=160, pitch=20, lens=50)
    # close-ups
    set_color(bpy.data.materials['Cloth'], OUTFIT_COLORS['Outfit_Jumpsuit'][0])
    set_color(bpy.data.materials['ClothAccent'], OUTFIT_COLORS['Outfit_Jumpsuit'][1])
    show_only(common + ['Outfit_Jumpsuit', 'Hair_Short'])
    RIG.apply_pose(arm, 'Idle', 0)
    bl.preview_stage(center=(0, 0, 1.65), size=0.6, floor=False)
    for view, yaw in (('front', 0), ('q34', 35), ('side', 90)):
        bl.render_view(os.path.join(SCR, 'head_%s.png' % view), target=(0, -0.02, 1.66), dist=0.85, yaw=yaw, pitch=4,
                       lens=85)
    show_only(common + ['Outfit_Jumpsuit', 'Beard', 'Hair_Afro'])
    bl.render_view(os.path.join(SCR, 'head_beard.png'), target=(0, -0.02, 1.66), dist=0.85, yaw=25, pitch=4, lens=85)
    show_only(common + ['Outfit_Uniform', 'Cap', 'Hair_Buzz'])
    bl.render_view(os.path.join(SCR, 'head_cap.png'), target=(0, -0.02, 1.68), dist=0.9, yaw=25, pitch=4, lens=85)
    # animation frames
    show_only(common + ['Outfit_Jumpsuit', 'Hair_Short'])
    bl.preview_stage(center=(0, 0, 0.9), size=1.4)
    frames = [('Walk', 0), ('Walk', 8), ('Walk', 16), ('Walk', 24), ('Run', 0), ('Run', 5), ('Punch', 8),
              ('BatonSwing', 7), ('BatonSwing', 11), ('AimPistol', 0), ('Taze', 0), ('Fight', 0), ('Restrained', 0),
              ('Hostage', 0), ('Cower', 0), ('Sit', 0), ('Sleep', 0), ('Dead', 0), ('Hit', 3), ('Idle', 45)]
    for name, fr in frames:
        RIG.apply_pose(arm, name, fr)
        yaw = 55 if name not in ('Sleep', 'Dead') else 20
        pitch = 8 if name not in ('Sleep', 'Dead') else 35
        bl.render_view(os.path.join(SCR, 'anim_%s_%02d.png' % (name, fr)), target=(0, -0.05, 0.85 if name not in (
            'Sleep', 'Dead') else 0.4), dist=4.2, yaw=yaw, pitch=pitch, lens=50)
    # hands close-up
    RIG.apply_pose(arm, 'Idle', 0)
    arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    c = A.hand_to_world(-1, 0.05, 0, 0)
    bl.preview_stage(center=tuple(c), size=0.3, floor=False)
    bl.render_view(os.path.join(SCR, 'hand_r.png'), target=tuple(c), dist=0.5, yaw=-30, pitch=10, lens=85)
    bl.render_view(os.path.join(SCR, 'hand_r2.png'), target=tuple(c), dist=0.5, yaw=-120, pitch=-20, lens=85)


def main():
    t = time.time()
    if '--cache' in ARGS and os.path.exists(CACHE):
        bpy.ops.wm.open_mainfile(filepath=CACHE)
        log('loaded cache')
    else:
        build_geometry()
    arm, meshes, acts = rig_and_export()
    tot = {o.name: bl.tri_count(o) for o in meshes}
    log('TRIS', tot)
    if '--nopreview' not in ARGS:
        previews(arm, acts)
    log('total %.1fs' % (time.time() - t))


if __name__ == '__main__':
    main()
