"""Regenerate every model in assets/models/.

Run with plain Python (it launches Blender for each generator):
    python tools/blender/build_all.py [--nopreview] [--blender PATH]
or from Blender:
    blender -b --factory-startup --python tools/blender/build_all.py -- [--nopreview]
Afterwards run `godot --headless --path . --import` so Godot re-imports the .glb files.
Generators:
    build_character.py  -> character.glb (SDF-meshed body/outfits/hair, rig, 15 animations) ~6 min
    build_equipment.py  -> pistol/taser/baton/cuffs/radio/flashlight.glb
    build_doors.py      -> door_cell/door_cell_frame/door_security/door_frame/gate.glb
    build_props.py      -> furniture, junk variants, rat.glb
    build_props2.py     -> shelf, crate, school_desk, chalkboard, metal_detector, cctv_console, bench,
                           pool_table, truck.glb (overhaul set)
Preview renders go to $LC_SCRATCH (default %TEMP%/lc_blender).
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
SCRIPTS = ['build_character.py', 'build_equipment.py', 'build_doors.py', 'build_props.py', 'build_props2.py']


def main():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
    blender = DEFAULT_BLENDER
    if '--blender' in argv:
        blender = argv[argv.index('--blender') + 1]
    elif os.path.basename(sys.executable).lower().startswith('blender'):
        blender = sys.executable
    extra = ['--nopreview'] if '--nopreview' in argv else []
    for s in SCRIPTS:
        print('==>', s, flush=True)
        r = subprocess.run([blender, '-b', '--factory-startup', '--python', os.path.join(HERE, s), '--'] + extra)
        if r.returncode != 0:
            print('FAILED:', s)
            sys.exit(r.returncode)
    print('all models rebuilt; now run: godot --headless --path <project> --import')


if __name__ == '__main__':
    main()
