"""Hand-held equipment: pistol, taser, baton, cuffs, radio, flashlight.

Convention (all): origin = where the right palm grips the item, forward/barrel = Blender -Y,
up = +Z (grip points down -Z). Attach with identity transform to the character's WeaponSocket.
"""
import sys
import os
import math

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy
import bmesh
import numpy as np
from mathutils import Vector
import bl
import props_lib as K
from props_lib import Kit

SCR = os.environ.get('LC_SCRATCH', os.path.join(os.environ.get('TEMP', '/tmp'), 'lc_blender'))
os.makedirs(SCR, exist_ok=True)
REPORT = {}


def cut(ob, cutters):
    for c in cutters:
        m = ob.modifiers.new('cut', 'BOOLEAN')
        m.operation = 'DIFFERENCE'
        m.object = c
        try:
            m.solver = 'EXACT'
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


def mats():
    return dict(
        gun=K.mat('GunMetal', (0.11, 0.11, 0.115), rough=0.38, metal=0.9, texture='grime'),
        poly=K.mat('Polymer', (0.035, 0.035, 0.037), rough=0.62, texture='grime'),
        yellow=K.mat('TaserYellow', (0.85, 0.62, 0.02), rough=0.45, texture='grime'),
        rubber=K.mat('Rubber', (0.025, 0.025, 0.027), rough=0.78, texture='grime'),
        steel=K.mat('Steel', (0.62, 0.63, 0.65), rough=0.22, metal=1.0, texture='grime'),
        screen=K.mat('Screen', (0.2, 0.5, 0.25), rough=0.2, emission=(0.15, 0.6, 0.25, 1.5)),
        lens=K.mat('Lens', (0.9, 0.92, 0.95), rough=0.05, emission=(1.0, 0.95, 0.8, 0.5)),
    )


def pistol():
    M = mats()
    k = Kit('Pistol')
    slide = k.box((0.0255, 0.186, 0.031), (0, -0.0625, 0.0505), M['gun'], bevel=0.0028, seg=2, taper=(0.82, 1.0))
    cuts = [cutter_box((0.008, 0.0016, 0.022), (sx * 0.0128, 0.007 + i * 0.0032, 0.049)) for sx in (1, -1) for i in range(7)]
    cuts += [cutter_box((0.009, 0.032, 0.009), (-0.006, -0.040, 0.0665)),
             cutter_cyl(0.0046, 0.03, (0, -0.155, 0.0505), (90, 0, 0))]
    cut(slide, cuts)
    k.box((0.0235, 0.142, 0.019), (0, -0.078, 0.0265), M['poly'], bevel=0.003)          # dust cover / frame
    k.box((0.016, 0.110, 0.003), (0, -0.090, 0.0160), M['poly'], bevel=0.001, seg=1)    # rail
    k.box((0.0295, 0.050, 0.104), (0, 0.0125, -0.031), M['poly'], rot=(18, 0, 0), bevel=0.0085, seg=3)  # grip
    k.box((0.0225, 0.016, 0.010), (0, 0.033, 0.024), M['poly'], rot=(-18, 0, 0), bevel=0.0035)  # beavertail
    for i in range(3):  # finger grooves on the front strap
        k.cyl(0.0055, 0.018, (0, -0.0140 + i * 0.0068, -0.010 - i * 0.021), M['poly'], rot=(0, 90, 0), n=10, bevel=0.001)
    k.box((0.0315, 0.053, 0.0085), (0, 0.0277, -0.0782), M['poly'], rot=(18, 0, 0), bevel=0.0025)  # mag base
    k.tube([(0, -0.012, 0.016), (0, -0.016, -0.004), (0, -0.030, -0.011), (0, -0.054, -0.009), (0, -0.064, 0.002),
            (0, -0.066, 0.018)], 0.0034, M['poly'], n=8)                                # trigger guard
    k.tube([(0, -0.031, 0.018), (0, -0.036, 0.006), (0, -0.033, -0.003)], 0.0026, M['poly'], n=8)  # trigger
    k.box((0.004, 0.005, 0.006), (0, -0.147, 0.068), M['gun'], bevel=0.001, seg=1)       # front sight
    k.box((0.019, 0.007, 0.0065), (0, 0.023, 0.068), M['gun'], bevel=0.0012, seg=1)      # rear sight
    k.box((0.003, 0.018, 0.005), (0.0128, -0.020, 0.030), M['gun'], bevel=0.001, seg=1)  # slide stop
    k.cyl(0.0042, 0.003, (0.0124, -0.055, 0.031), M['gun'], rot=(0, 90, 0), n=10)        # takedown pin
    k.empty('Muzzle', (0, -0.156, 0.0505))
    return k.finish(uv_scale=8.0)


def taser():
    M = mats()
    k = Kit('Taser')
    k.box((0.034, 0.128, 0.046), (0, -0.050, 0.045), M['yellow'], bevel=0.009, seg=3)
    k.box((0.037, 0.038, 0.052), (0, -0.131, 0.044), M['poly'], bevel=0.005, seg=2)    # cartridge
    for z in (0.034, 0.056):
        k.cyl(0.0055, 0.004, (0, -0.1500, z), M['steel'], rot=(90, 0, 0), n=12, bevel=0.0008)
    k.box((0.030, 0.046, 0.098), (0, 0.014, -0.028), M['poly'], rot=(15, 0, 0), bevel=0.009, seg=3)  # grip
    k.box((0.020, 0.026, 0.012), (0, 0.004, 0.069), M['poly'], bevel=0.004)            # rear sight hump
    k.box((0.014, 0.010, 0.008), (0, -0.100, 0.069), M['poly'], bevel=0.003)           # front sight
    k.tube([(0, -0.012, 0.022), (0, -0.016, -0.003), (0, -0.034, -0.010), (0, -0.058, -0.004), (0, -0.068, 0.022)],
           0.0036, M['poly'], n=8)
    k.tube([(0, -0.034, 0.022), (0, -0.039, 0.008), (0, -0.036, -0.001)], 0.0028, M['poly'], n=8)
    k.cyl(0.0042, 0.006, (0, -0.106, 0.018), M['lens'], rot=(90, 0, 0), n=10)           # laser
    k.box((0.004, 0.030, 0.008), (0.0172, -0.040, 0.058), M['poly'], bevel=0.0015, seg=1)  # safety
    k.empty('Muzzle', (0, -0.151, 0.045))
    return k.finish(uv_scale=8.0)


def baton():
    M = mats()
    k = Kit('Baton')
    prof = [(0.0, 0.108), (0.0125, 0.108), (0.0165, 0.103), (0.0165, 0.094), (0.0150, 0.090)]
    y = 0.090
    while y > -0.085:  # ridged foam grip
        prof += [(0.0150, y), (0.0143, y - 0.006), (0.0150, y - 0.012)]
        y -= 0.012
    prof += [(0.0150, -0.088), (0.0128, -0.094), (0.0112, -0.098), (0.0108, -0.27), (0.0118, -0.275), (0.0118, -0.282),
             (0.0090, -0.288), (0.0087, -0.445), (0.0105, -0.452), (0.0118, -0.462), (0.0110, -0.474), (0.0070, -0.481),
             (0.0, -0.483)]
    # profile is (r, along) with along = -Y; lathe around Z then rotate Z -> -Y
    k.lathe([(r, a) for r, a in prof], (0, 0, 0), M['rubber'], rot=(-90, 0, 0), n=18)
    return k.finish(uv_scale=8.0, smooth_angle=50)


def cuffs():
    M = mats()
    k = Kit('Cuffs')
    for s in (1, -1):
        cx = 0.058 * s
        k.torus(0.033, 0.0048, (cx, 0, 0), M['steel'], n=28, m=8)
        k.torus(0.029, 0.0032, (cx, 0, 0.007), M['steel'], n=20, m=6, arc=200, rot=(0, 0, 90 if s > 0 else -90))
        k.box((0.018, 0.016, 0.016), (cx - 0.030 * s, 0, 0.002), M['steel'], bevel=0.003)
        k.box((0.010, 0.012, 0.012), (cx - 0.012 * s, -0.026, 0.0), M['steel'], bevel=0.002, seg=1)
    for i, x in enumerate((-0.016, 0.0, 0.016)):
        k.torus(0.0065, 0.0016, (x, 0, 0.002), M['steel'], rot=(90 if i % 2 else 0, 0, 0), n=12, m=6)
    return k.finish(uv_scale=8.0, smooth_angle=50)


def radio():
    M = mats()
    k = Kit('Radio')
    body = k.box((0.058, 0.036, 0.118), (0, 0, 0.012), M['poly'], bevel=0.007, seg=3)
    cut(body, [cutter_box((0.044, 0.004, 0.0018), (0, -0.018, -0.018 + i * 0.0055)) for i in range(7)])
    k.box((0.040, 0.004, 0.020), (0, -0.0175, 0.044), M['screen'], bevel=0.001, seg=1)
    k.box((0.050, 0.030, 0.020), (0, 0.001, 0.078), M['poly'], bevel=0.005)
    k.cyl(0.0075, 0.014, (0.014, 0.0, 0.094), M['rubber'], n=14, bevel=0.0015)
    k.cyl(0.0060, 0.010, (-0.006, 0.0, 0.092), M['rubber'], n=12, bevel=0.0015)
    k.cyl(0.0068, 0.022, (-0.019, 0.0, 0.098), M['rubber'], n=12, bevel=0.002)
    k.cyl(0.0050, 0.085, (-0.019, 0.0, 0.150), M['rubber'], n=10, bevel=0.002, r2=0.0035)
    k.box((0.020, 0.006, 0.055), (0, 0.021, 0.030), M['poly'], bevel=0.002)            # belt clip
    k.box((0.006, 0.010, 0.026), (-0.031, 0.0, 0.028), M['rubber'], bevel=0.002)       # PTT button
    return k.finish(uv_scale=8.0)


def flashlight():
    M = mats()
    k = Kit('Flashlight')
    prof = [(0.0, -0.075), (0.012, -0.075), (0.0135, -0.072), (0.0135, -0.060)]
    y = -0.058
    for i in range(12):  # knurled body rings
        prof += [(0.0135, y), (0.0128, y + 0.0025), (0.0135, y + 0.005)]
        y += 0.0062
    prof += [(0.0135, 0.020), (0.0145, 0.030), (0.0195, 0.058), (0.0205, 0.075), (0.0185, 0.079), (0.0, 0.079)]
    k.lathe([(r, a) for r, a in prof], (0, 0, 0), M['gun'], rot=(90, 0, 0), n=20)
    k.cyl(0.0175, 0.002, (0, -0.0785, 0), M['lens'], rot=(90, 0, 0), n=20, bevel=0.0)
    k.cyl(0.0075, 0.006, (0, 0.077, 0), M['rubber'], rot=(90, 0, 0), n=12, bevel=0.0015)
    k.box((0.004, 0.035, 0.006), (0, 0.002, 0.0145), M['gun'], bevel=0.001, seg=1)    # clip
    return k.finish(uv_scale=8.0, smooth_angle=50)


def render(ob, name, size):
    bl.setup_render(700, 24)
    V = bl.get_verts(ob)
    ctr = (V.min(axis=0) + V.max(axis=0)) / 2
    bl.preview_stage(center=tuple(ctr), size=size * 1.6, floor=False)
    bl.render_view(os.path.join(SCR, 'eq_%s.png' % name), target=tuple(ctr), dist=size * 2.0, yaw=-60, pitch=18, lens=50)
    bl.render_view(os.path.join(SCR, 'eq_%s_b.png' % name), target=tuple(ctr), dist=size * 2.0, yaw=40, pitch=25, lens=50)
    bl.clear_stage()


def main(preview=True):
    items = [('pistol', pistol, 0.2), ('taser', taser, 0.2), ('baton', baton, 0.6), ('cuffs', cuffs, 0.16),
             ('radio', radio, 0.25), ('flashlight', flashlight, 0.18)]
    for name, fn, size in items:
        K.new_scene()
        K._TEX.clear()
        ob = fn()
        path = os.path.join(bl.MODELS, name + '.glb')
        K.export(ob, path)
        d, lo, hi = K.dims(ob)
        REPORT[name] = (bl.tri_count(ob), tuple(np.round(d, 3)))
        print('[equip] %-11s tris %5d dims %s' % (name, bl.tri_count(ob), np.round(d, 3)), flush=True)
        if preview:
            render(ob, name, size)
    return REPORT


if __name__ == '__main__':
    main('--nopreview' not in sys.argv)
