"""Doors and gates (separate leaves so the game can animate them).

door_cell.glb        sliding barred leaf 1.3 x 2.3 x 0.06, origin bottom-centre, slides along local X.
door_cell_frame.glb  steel frame/track for a 1.5 m opening, 2.45 m tall, origin bottom-centre.
door_security.glb    steel swing leaf 1.3 x 2.3 x 0.06, origin at the HINGE edge bottom; the leaf
                     extends toward +X from the hinge (hinge on the leaf's left when seen from the front, -Y).
door_frame.glb       steel frame for the security door, origin bottom-centre.
gate.glb             perimeter sliding gate leaf 1.5 x 3.5, origin bottom-centre, slides along X.
"""
import sys
import os
import math

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy
import numpy as np
import bl
import props_lib as K
from props_lib import Kit

SCR = os.environ.get('LC_SCRATCH', os.path.join(os.environ.get('TEMP', '/tmp'), 'lc_blender'))
os.makedirs(SCR, exist_ok=True)


def M():
    return dict(
        paint=K.mat('PaintedSteel', (0.20, 0.27, 0.30), rough=0.5, metal=0.55, texture='grime'),
        dark=K.mat('DarkSteel', (0.07, 0.075, 0.08), rough=0.45, metal=0.85, texture='grime'),
        steel=K.mat('Steel', (0.50, 0.51, 0.53), rough=0.35, metal=1.0, texture='grime'),
        stain=K.mat('Stainless', (0.70, 0.71, 0.72), rough=0.25, metal=1.0, texture='grime'),
        door=K.mat('DoorPaint', (0.28, 0.33, 0.36), rough=0.45, metal=0.5, texture='grime'),
        glass=K.mat('WiredGlass', (0.55, 0.65, 0.66), rough=0.08, metal=0.0, texture='wiredglass'),
        led=K.mat('LED_Green', (0.1, 1.0, 0.2), rough=0.3, emission=(0.1, 1.0, 0.25, 6.0)),
        black=K.mat('Plastic', (0.03, 0.03, 0.032), rough=0.5, texture='grime'),
        mesh=K.mat('ChainLink', (0.62, 0.63, 0.64), rough=0.4, metal=1.0, texture='chainlink', alpha_clip=True),
        galv=K.mat('Galvanized', (0.55, 0.57, 0.58), rough=0.45, metal=1.0, texture='grime'),
        rubber=K.mat('Rubber', (0.03, 0.03, 0.03), rough=0.8),
    )


def door_cell():
    m = M()
    k = Kit('DoorCell')
    W, H, D = 1.3, 2.3, 0.06
    k.box((0.06, D, H), (-W / 2 + 0.03, 0, H / 2), m['paint'], bevel=0.004)
    k.box((0.06, D, H), (W / 2 - 0.03, 0, H / 2), m['paint'], bevel=0.004)
    k.box((W - 0.12, D, 0.06), (0, 0, H - 0.03), m['paint'], bevel=0.004)
    k.box((W - 0.12, 0.03, 0.32), (0, 0, 0.16 + 0.04), m['paint'], bevel=0.003)          # kick plate
    k.box((W - 0.12, D, 0.05), (0, 0, 0.025), m['paint'], bevel=0.004)                   # bottom rail
    for z in (0.37, 1.02, 1.62, 2.02):                                                    # flat straps
        k.box((W - 0.12, 0.016, 0.06), (0, 0, z), m['paint'], bevel=0.002)
    n = 10
    for i in range(n):
        x = -W / 2 + 0.06 + (i + 0.5) * (W - 0.12) / n
        k.cyl(0.0125, H - 0.40 - 0.06, (x, 0, 0.36 + (H - 0.40 - 0.06) / 2 + 0.02), m['paint'], n=12, bevel=0.0)
    # food slot: plate with hinged flap and a dark opening
    k.box((0.44, 0.026, 0.26), (0, 0, 1.17), m['paint'], bevel=0.003)
    k.box((0.34, 0.03, 0.09), (0, 0, 1.17), m['dark'], bevel=0.002)
    k.box((0.36, 0.012, 0.11), (0, -0.022, 1.17), m['paint'], rot=(-8, 0, 0), bevel=0.002)
    k.box((0.10, 0.02, 0.018), (0, -0.034, 1.20), m['steel'], bevel=0.004)
    for x in (-0.15, 0.15):
        k.cyl(0.008, 0.06, (x, -0.022, 1.115), m['steel'], rot=(0, 90, 0), n=10, bevel=0.001)
    # lock box on the latch (+X) edge
    k.box((0.16, 0.11, 0.34), (W / 2 - 0.10, 0, 1.05), m['paint'], bevel=0.008, seg=2)
    k.box((0.07, 0.012, 0.10), (W / 2 - 0.10, -0.058, 1.10), m['steel'], bevel=0.003)
    k.cyl(0.011, 0.01, (W / 2 - 0.10, -0.064, 1.10), m['dark'], rot=(90, 0, 0), n=12)
    for z in (0.92, 1.18):
        for x in (W / 2 - 0.16, W / 2 - 0.04):
            k.cyl(0.006, 0.12, (x, 0, z), m['steel'], rot=(90, 0, 0), n=8, bevel=0.001)
    # hanger rollers at the top (run in the overhead track)
    for x in (-0.42, 0.42):
        k.box((0.05, 0.02, 0.06), (x, 0, H + 0.02), m['dark'], bevel=0.003)
        k.cyl(0.028, 0.022, (x, 0, H + 0.055), m['steel'], rot=(90, 0, 0), n=16, bevel=0.002)
    return k.finish(uv_scale=2.0)


def door_cell_frame():
    m = M()
    k = Kit('DoorCellFrame')
    for s in (1, -1):
        k.box((0.10, 0.26, 2.45), (s * 0.70, 0, 1.225), m['paint'], bevel=0.006)
        k.box((0.02, 0.18, 2.30), (s * 0.645, 0, 1.15), m['dark'], bevel=0.002)          # guide channel
        for z in (0.3, 0.9, 1.5, 2.1):
            for y in (-0.10, 0.10):
                k.cyl(0.009, 0.01, (s * 0.70, y, z), m['steel'], rot=(0, 90, 0), n=8, bevel=0.002)
    k.box((1.50, 0.30, 0.16), (0, 0, 2.45 - 0.08 + 0.0), m['paint'], bevel=0.008)        # track housing
    k.box((1.40, 0.32, 0.02), (0, 0, 2.30), m['dark'], bevel=0.003)
    k.box((1.32, 0.012, 0.11), (0, -0.155, 2.40), m['steel'], bevel=0.002)               # access cover
    for x in (-0.6, -0.2, 0.2, 0.6):
        k.cyl(0.007, 0.01, (x, -0.163, 2.40), m['dark'], rot=(90, 0, 0), n=8)
    k.box((1.40, 0.12, 0.012), (0, 0, 0.006), m['steel'], bevel=0.003)                   # floor track
    k.box((1.40, 0.012, 0.004), (0, 0, 0.013), m['dark'], bevel=0.0)
    k.box((0.05, 0.14, 0.40), (0.645 - 0.03, 0, 1.05), m['dark'], bevel=0.004)           # lock receiver
    return k.finish(uv_scale=2.0)


def door_security():
    m = M()
    k = Kit('DoorSecurity')
    W, H, D = 1.3, 2.3, 0.06
    cx = W / 2
    k.box((W, D, H), (cx, 0, H / 2), m['door'], bevel=0.005)
    # pressed panel lines (both faces)
    for y in (-D / 2 - 0.002, D / 2 + 0.002):
        for z0, z1 in ((0.12, 0.98), (1.20, 2.18)):
            if z0 > 1:  # upper panel framed around the window
                k.box((W - 0.24, 0.006, 0.02), (cx, y, z1), m['door'], bevel=0.002)
                k.box((W - 0.24, 0.006, 0.02), (cx, y, z0), m['door'], bevel=0.002)
            else:
                k.box((W - 0.24, 0.006, 0.02), (cx, y, z1), m['door'], bevel=0.002)
                k.box((W - 0.24, 0.006, 0.02), (cx, y, z0), m['door'], bevel=0.002)
            for x in (0.12, W - 0.12):
                k.box((0.02, 0.006, z1 - z0), (x, y, (z0 + z1) / 2), m['door'], bevel=0.002)
    # vision panel (wired glass) with stainless trim, centred above the push plate
    wx, wz, ww, wh = cx + 0.12, 1.66, 0.26, 0.42
    for y in (-D / 2 - 0.006, D / 2 + 0.006):
        k.box((ww + 0.06, 0.014, 0.03), (wx, y, wz + wh / 2 + 0.015), m['stain'], bevel=0.003)
        k.box((ww + 0.06, 0.014, 0.03), (wx, y, wz - wh / 2 - 0.015), m['stain'], bevel=0.003)
        k.box((0.03, 0.014, wh), (wx - ww / 2 - 0.015, y, wz), m['stain'], bevel=0.003)
        k.box((0.03, 0.014, wh), (wx + ww / 2 + 0.015, y, wz), m['stain'], bevel=0.003)
    k.box((ww, D + 0.006, wh), (wx, 0, wz), m['glass'], bevel=0.0)
    # push plate + pull handle, kick plates
    k.box((0.10, 0.004, 0.32), (W - 0.13, -D / 2 - 0.002, 1.12), m['stain'], bevel=0.0015, seg=1)
    k.tube([(W - 0.12, D / 2, 0.98), (W - 0.12, D / 2 + 0.06, 1.00), (W - 0.12, D / 2 + 0.06, 1.26),
            (W - 0.12, D / 2, 1.28)], 0.013, m['stain'], n=12)
    for y in (-D / 2 - 0.002, D / 2 + 0.002):
        k.box((W - 0.04, 0.004, 0.25), (cx, y, 0.15), m['stain'], bevel=0.0015, seg=1)
    # lock cylinder + latch edge strip
    k.cyl(0.016, 0.012, (W - 0.13, -D / 2 - 0.006, 0.92), m['stain'], rot=(90, 0, 0), n=16, bevel=0.002)
    k.box((0.006, 0.03, 0.30), (W + 0.002, 0, 1.0), m['stain'], bevel=0.001, seg=1)
    # card reader with status LED (front face, latch side)
    k.box((0.06, 0.022, 0.10), (W - 0.13, -D / 2 - 0.011, 1.44), m['black'], bevel=0.006)
    k.box((0.04, 0.004, 0.04), (W - 0.13, -D / 2 - 0.023, 1.43), m['dark'], bevel=0.0015, seg=1)
    k.cyl(0.005, 0.006, (W - 0.13, -D / 2 - 0.023, 1.475), m['led'], rot=(90, 0, 0), n=10)
    # hinges (3 barrels on the hinge edge, x = 0, front side) + door closer on the back
    for z in (0.25, 1.15, 2.05):
        k.cyl(0.013, 0.11, (0.0, -D / 2 - 0.004, z), m['stain'], n=14, bevel=0.002)
        k.box((0.05, 0.004, 0.10), (0.025, -D / 2 - 0.002, z), m['stain'], bevel=0.001, seg=1)
    k.box((0.30, 0.06, 0.07), (0.30, D / 2 + 0.03, 2.18), m['dark'], bevel=0.008)
    k.box((0.25, 0.015, 0.02), (0.55, D / 2 + 0.07, 2.22), m['dark'], rot=(0, 0, -12), bevel=0.003)
    return k.finish(uv_scale=2.0)


def door_frame():
    m = M()
    k = Kit('DoorFrame')
    for s in (1, -1):
        k.box((0.10, 0.22, 2.45), (s * 0.70, 0, 1.225), m['dark'], bevel=0.006)
        k.box((0.03, 0.02, 2.33), (s * 0.645, 0.04, 1.165), m['dark'], bevel=0.003)       # door stop
    k.box((1.50, 0.22, 0.10), (0, 0, 2.40), m['dark'], bevel=0.006)
    k.box((1.30, 0.02, 0.03), (0, 0.04, 2.335), m['dark'], bevel=0.003)
    k.box((0.012, 0.03, 0.12), (0.644, -0.02, 1.0), m['stain'], bevel=0.002)             # strike plate
    k.box((1.30, 0.20, 0.012), (0, 0, 0.006), m['steel'], bevel=0.003)                    # threshold
    for z in (0.25, 1.15, 2.05):
        k.box((0.012, 0.05, 0.10), (-0.644, -0.03, z), m['stain'], bevel=0.002)
    # access control box beside the door on the latch side
    k.box((0.07, 0.03, 0.12), (0.70, -0.125, 1.25), m['black'], bevel=0.006)
    k.cyl(0.006, 0.006, (0.70, -0.141, 1.29), m['led'], rot=(90, 0, 0), n=10)
    return k.finish(uv_scale=2.0)


def gate():
    m = M()
    k = Kit('Gate')
    W, Hf = 1.5, 3.05
    t = 0.06
    zb = 0.10  # frame bottom (above rollers)
    k.box((W, t, t), (0, 0, zb + t / 2), m['galv'], bevel=0.004)
    k.box((W, t, t), (0, 0, Hf - t / 2), m['galv'], bevel=0.004)
    k.box((W - 2 * t, 0.04, 0.04), (0, 0, (zb + Hf) / 2), m['galv'], bevel=0.003)
    for s in (1, -1):
        k.box((t, t, Hf - zb), (s * (W / 2 - t / 2), 0, (zb + Hf) / 2), m['galv'], bevel=0.004)
    # diagonal brace (lower half)
    L = math.hypot(W - 2 * t, (Hf - zb) / 2 - t)
    ang = math.degrees(math.atan2((Hf - zb) / 2 - t, W - 2 * t))
    k.box((L, 0.03, 0.03), (0, 0.0, zb + (Hf - zb) / 4), m['galv'], rot=(0, -ang, 0), bevel=0.002)
    # chain-link panel (alpha-tested, double sided)
    k.plane((W - 2 * t, Hf - zb - 2 * t), (0, 0.0, (zb + Hf) / 2), m['mesh'], rot=(90, 0, 0))
    # rollers
    for x in (-0.55, 0.55):
        k.cyl(0.05, 0.035, (x, 0, 0.05), m['dark'], rot=(90, 0, 0), n=20, bevel=0.004)
        k.box((0.06, 0.05, 0.06), (x, 0, 0.10), m['galv'], bevel=0.004)
    # barbed wire outriggers (Y arms) on top of both posts + 3 strands each side
    top = 3.5
    for s in (1, -1):
        x = s * (W / 2 - t / 2)
        k.box((0.04, 0.04, 0.10), (x, 0, Hf + 0.05), m['galv'], bevel=0.003)
        for side in (1, -1):
            k.box((0.03, 0.03, 0.48), (x, side * 0.15, Hf + 0.25), m['galv'], rot=(side * -38, 0, 0), bevel=0.002)
    strands = []
    for side in (1, -1):
        for i in range(3):
            f = (i + 1) / 3.0
            y = side * 0.30 * f
            z = Hf + 0.10 + (top - Hf - 0.10) * f
            strands.append((y, z))
    for y, z in strands:
        k.tube([(-W / 2 - 0.02, y, z), (W / 2 + 0.02, y, z)], 0.0025, m['galv'], n=6)
        for j in range(12):  # barbs
            bx = -W / 2 + 0.06 + j * (W - 0.12) / 11
            k.box((0.002, 0.03, 0.002), (bx, y, z), m['galv'], rot=(0, 0, 45), bevel=0.0)
            k.box((0.002, 0.03, 0.002), (bx, y, z), m['galv'], rot=(45, 0, -45), bevel=0.0)
    ob = k.finish(uv_scale=2.0)
    mm = bpy.data.materials['ChainLink']
    mm.use_backface_culling = False
    return ob


def render(ob, name, h):
    bl.setup_render(720, 24)
    V = bl.get_verts(ob)
    ctr = (V.min(axis=0) + V.max(axis=0)) / 2
    bl.preview_stage(center=(0, 0, h / 2), size=h * 0.8)
    bl.render_view(os.path.join(SCR, 'door_%s.png' % name), target=tuple(ctr), dist=h * 2.3, yaw=-30, pitch=10,
                   lens=50)
    bl.clear_stage()


REPORT = {}


def main(preview=True):
    for name, fn, h in [('door_cell', door_cell, 2.4), ('door_cell_frame', door_cell_frame, 2.5),
                        ('door_security', door_security, 2.4), ('door_frame', door_frame, 2.5), ('gate', gate, 3.6)]:
        K.new_scene()
        K._TEX.clear()
        ob = fn()
        K.export(ob, os.path.join(bl.MODELS, name + '.glb'))
        d, lo, hi = K.dims(ob)
        REPORT[name] = (bl.tri_count(ob), tuple(np.round(lo, 3)), tuple(np.round(hi, 3)))
        print('[doors] %-16s tris %5d  min %s  max %s' % (name, bl.tri_count(ob), np.round(lo, 3), np.round(hi, 3)),
              flush=True)
        if preview:
            render(ob, name, h)
    return REPORT


if __name__ == '__main__':
    main('--nopreview' not in sys.argv)
