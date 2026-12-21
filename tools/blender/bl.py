"""Blender helpers shared by all generators: scene reset, mesh creation, materials,
modifiers, export and preview rendering (EEVEE, 3-point light, grey backdrop)."""
import math
import os
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, '..', '..'))
MODELS = os.path.join(PROJECT, 'assets', 'models')


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = 'METRIC'
    sc.render.fps = 30
    return sc


def link(obj, coll=None):
    (coll or bpy.context.scene.collection).objects.link(obj)
    return obj


def mesh_from_np(name, V, F, coll=None):
    me = bpy.data.meshes.new(name)
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F)
    me.vertices.add(len(V))
    me.vertices.foreach_set('co', V.astype(np.float32).ravel())
    nper = F.shape[1]
    me.loops.add(len(F) * nper)
    me.loops.foreach_set('vertex_index', F.astype(np.int32).ravel())
    me.polygons.add(len(F))
    me.polygons.foreach_set('loop_start', (np.arange(len(F)) * nper).astype(np.int32))
    me.update(calc_edges=True)
    me.validate(clean_customdata=False)
    ob = bpy.data.objects.new(name, me)
    link(ob, coll)
    return ob


def activate(ob):
    for o in list(bpy.context.selected_objects):
        if o is not None:
            o.select_set(False)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)


def apply_mod(ob, mod):
    activate(ob)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def clean_mesh(ob, merge=1e-5):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge)
    # drop loose / degenerate
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context='VERTS')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()


def smooth_verts(ob, factor=0.5, iters=2):
    m = ob.modifiers.new('sm', 'SMOOTH')
    m.factor = factor
    m.iterations = iters
    apply_mod(ob, m)


def decimate(ob, target_tris, symmetric=True):
    ob.data.update()
    cur = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    if cur <= target_tris:
        triangulate(ob)
        return
    m = ob.modifiers.new('dec', 'DECIMATE')
    m.decimate_type = 'COLLAPSE'
    m.ratio = target_tris / cur
    m.use_symmetry = symmetric
    m.symmetry_axis = 'X'
    m.use_collapse_triangulate = True
    apply_mod(ob, m)
    triangulate(ob)


def triangulate(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.to_mesh(ob.data)
    bm.free()


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def shade_smooth(ob, angle=None):
    ob.data.shade_smooth()
    if angle is not None:
        ob.data.set_sharp_from_angle(angle=math.radians(angle))


def transfer_normals(low, high):
    """Bake smooth shading from a dense copy onto the decimated mesh as custom normals."""
    m = low.modifiers.new('nt', 'DATA_TRANSFER')
    m.object = high
    m.use_loop_data = True
    m.data_types_loops = {'CUSTOM_NORMAL'}
    m.loop_mapping = 'POLYINTERP_NEAREST'
    apply_mod(low, m)


def weighted_normals(ob, keep_sharp=True):
    m = ob.modifiers.new('wn', 'WEIGHTED_NORMAL')
    m.keep_sharp = keep_sharp
    m.weight = 50
    apply_mod(ob, m)


def get_verts(ob):
    V = np.empty(len(ob.data.vertices) * 3, dtype=np.float32)
    ob.data.vertices.foreach_get('co', V)
    return V.reshape(-1, 3).astype(np.float64)


def get_vnormals(ob):
    N = np.empty(len(ob.data.vertices) * 3, dtype=np.float32)
    ob.data.vertex_normals.foreach_get('vector', N)
    return N.reshape(-1, 3).astype(np.float64)


def set_verts(ob, V):
    ob.data.vertices.foreach_set('co', np.asarray(V, dtype=np.float32).ravel())
    ob.data.update()


def face_centers(ob):
    C = np.empty(len(ob.data.polygons) * 3, dtype=np.float32)
    ob.data.polygons.foreach_get('center', C)
    return C.reshape(-1, 3).astype(np.float64)


def set_vertex_colors(ob, cols, name='Col'):
    """cols: (nverts, 3|4) floats -> point-domain FLOAT_COLOR attribute (exported as COLOR_0)."""
    cols = np.asarray(cols, dtype=np.float32)
    if cols.shape[1] == 3:
        cols = np.concatenate([cols, np.ones((len(cols), 1), np.float32)], axis=1)
    me = ob.data
    if name in me.color_attributes:
        me.color_attributes.remove(me.color_attributes[name])
    ca = me.color_attributes.new(name, 'FLOAT_COLOR', 'POINT')
    ca.data.foreach_set('color', cols.ravel())
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = me.color_attributes.active_color_index


# ------------------------------------------------------------------ materials
def material(name, color=(0.8, 0.8, 0.8), rough=0.5, metal=0.0, vcol=False, image=None, emission=None,
             normal_img=None, spec=0.5, alpha=None):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    col = tuple(color) + (1.0,) if len(color) == 3 else tuple(color)
    bsdf.inputs['Base Color'].default_value = col
    bsdf.inputs['Roughness'].default_value = rough
    bsdf.inputs['Metallic'].default_value = metal
    try:
        bsdf.inputs['Specular IOR Level'].default_value = spec
    except KeyError:
        pass
    base_src = None
    if image is not None:
        tex = nt.nodes.new('ShaderNodeTexImage')
        tex.image = image
        base_src = tex.outputs['Color']
    if vcol:
        ca = nt.nodes.new('ShaderNodeVertexColor')
        ca.layer_name = 'Col'
        if base_src is None:
            base_src = ca.outputs['Color']
        else:
            mix = nt.nodes.new('ShaderNodeMix')
            mix.data_type = 'RGBA'
            mix.blend_type = 'MULTIPLY'
            mix.inputs['Factor'].default_value = 1.0
            nt.links.new(base_src, mix.inputs[6])
            nt.links.new(ca.outputs['Color'], mix.inputs[7])
            base_src = mix.outputs[2]
    if base_src is not None:
        # multiply texture/vertex colour by the base colour factor (glTF baseColorFactor)
        mix = nt.nodes.new('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.blend_type = 'MULTIPLY'
        mix.inputs['Factor'].default_value = 1.0
        mix.inputs[6].default_value = col
        nt.links.new(base_src, mix.inputs[7])
        nt.links.new(mix.outputs[2], bsdf.inputs['Base Color'])
    if normal_img is not None:
        nt_ = nt.nodes.new('ShaderNodeTexImage')
        nt_.image = normal_img
        normal_img.colorspace_settings.name = 'Non-Color'
        nm = nt.nodes.new('ShaderNodeNormalMap')
        nt.links.new(nt_.outputs['Color'], nm.inputs['Color'])
        nt.links.new(nm.outputs['Normal'], bsdf.inputs['Normal'])
    if emission is not None:
        bsdf.inputs['Emission Color'].default_value = tuple(emission[:3]) + (1.0,)
        bsdf.inputs['Emission Strength'].default_value = emission[3] if len(emission) > 3 else 1.0
    if alpha is not None:
        bsdf.inputs['Alpha'].default_value = alpha
        try:
            mat.surface_render_method = 'BLENDED'
        except Exception:
            pass
    return mat


def assign_material(ob, mat):
    if mat.name not in [m.name for m in ob.data.materials if m]:
        ob.data.materials.append(mat)
    return list(ob.data.materials).index(mat)


def set_face_materials(ob, idx_array):
    ob.data.polygons.foreach_set('material_index', np.asarray(idx_array, dtype=np.int32))
    ob.data.update()


# ------------------------------------------------------------------ export
def export_glb(path, objects=None, animations=False, anim_mode='ACTIONS'):
    if objects is not None:
        for o in list(bpy.context.selected_objects):
            o.select_set(False)
        for o in objects:
            o.select_set(True)
    kw = dict(filepath=path, export_format='GLB', export_yup=True, export_apply=False,
              use_selection=objects is not None, export_animations=animations,
              export_texcoords=True, export_normals=True, export_materials='EXPORT',
              export_vertex_color='ACTIVE', export_all_vertex_colors=False,
              export_image_format='AUTO', export_lights=False, export_cameras=False)
    if animations:
        kw.update(export_animation_mode=anim_mode, export_force_sampling=True, export_frame_step=1,
                  export_def_bones=False, export_anim_slide_to_zero=True, export_optimize_animation_size=False,
                  export_reset_pose_bones=True, export_bake_animation=False)
    try:
        bpy.ops.export_scene.gltf(**kw)
    except TypeError:
        kw.pop('export_vertex_color', None)
        kw.pop('export_all_vertex_colors', None)
        bpy.ops.export_scene.gltf(**kw)


# ------------------------------------------------------------------ preview render
def setup_render(res=1024, samples=32):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = res
    sc.render.resolution_y = res
    sc.render.film_transparent = False
    try:
        sc.eevee.taa_render_samples = samples
        sc.eevee.use_shadows = True
    except Exception:
        pass
    try:
        sc.eevee.use_raytracing = True
    except Exception:
        pass
    sc.view_settings.view_transform = 'AgX'
    try:
        sc.view_settings.look = 'AgX - Medium High Contrast'
    except Exception:
        pass
    world = bpy.data.worlds.get('PreviewWorld') or bpy.data.worlds.new('PreviewWorld')
    world.use_nodes = True
    bg = world.node_tree.nodes.get('Background')
    if bg is None:
        bg = world.node_tree.nodes.new('ShaderNodeBackground')
    bg.inputs[0].default_value = (0.32, 0.33, 0.35, 1)
    bg.inputs[1].default_value = 0.6
    sc.world = world


_preview_objs = []


def preview_stage(center=(0, 0, 0.9), size=2.0, floor=True):
    """Add backdrop + 3 point lights. Returns list of created objects."""
    global _preview_objs
    clear_stage()
    coll = bpy.data.collections.get('PreviewStage') or bpy.data.collections.new('PreviewStage')
    if coll.name not in bpy.context.scene.collection.children:
        bpy.context.scene.collection.children.link(coll)
    objs = []
    cx, cy, cz = center
    s = size
    if floor:
        bm = bmesh.new()
        # curved cyclorama: floor + back wall with a rounded seam
        R = 1.2 * s
        # floor quad + back wall quad joined with a quarter cylinder
        ys = []
        zs = []
        y0 = 2.5 * s  # start of curve
        ys.append(-8 * s); zs.append(0)
        for i in range(13):
            a = math.radians(90 * i / 12)
            ys.append(y0 + R * math.sin(a)); zs.append(R - R * math.cos(a))
        ys.append(y0 + R); zs.append(8 * s)
        W = 8 * s
        vl = []
        for y, z in zip(ys, zs):
            vl.append((bm.verts.new((cx - W, cy + y, z)), bm.verts.new((cx + W, cy + y, z))))
        for a, b in zip(vl[:-1], vl[1:]):
            bm.faces.new((a[0], a[1], b[1], b[0]))
        me = bpy.data.meshes.new('Backdrop')
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new('Backdrop', me)
        ob.data.shade_smooth()
        mat = material('_Backdrop', (0.42, 0.42, 0.43), rough=0.85)
        ob.data.materials.append(mat)
        coll.objects.link(ob)
        objs.append(ob)

    def light(name, kind, energy, loc, size_, color=(1, 1, 1)):
        ld = bpy.data.lights.new(name, kind)
        ld.energy = energy
        ld.color = color
        if kind == 'AREA':
            ld.size = size_
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        d = Vector(center) - Vector(loc)
        lo.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        coll.objects.link(lo)
        objs.append(lo)
        return lo

    k = s * s
    light('Key', 'AREA', 230 * k, (cx - 2.2 * s, cy - 2.6 * s, cz + 2.0 * s), 1.6 * s, (1.0, 0.96, 0.9))
    light('Fill', 'AREA', 70 * k, (cx + 2.8 * s, cy - 1.8 * s, cz + 0.6 * s), 2.5 * s, (0.85, 0.9, 1.0))
    light('Rim', 'AREA', 200 * k, (cx + 0.8 * s, cy + 2.8 * s, cz + 2.2 * s), 1.2 * s, (1.0, 1.0, 1.0))
    _preview_objs = objs
    return objs


def clear_stage():
    coll = bpy.data.collections.get('PreviewStage')
    if coll:
        for o in list(coll.objects):
            bpy.data.objects.remove(o, do_unlink=True)
    cam = bpy.data.objects.get('PreviewCam')
    if cam:
        bpy.data.objects.remove(cam, do_unlink=True)


def render_view(path, target=(0, 0, 0.9), dist=3.0, yaw=0.0, pitch=8.0, lens=50, res=None, ortho=None):
    """Camera looks at target from the front (-Y side) rotated by yaw (deg, + = towards +X)."""
    sc = bpy.context.scene
    cam = bpy.data.objects.get('PreviewCam')
    if cam is None:
        cd = bpy.data.cameras.new('PreviewCam')
        cam = bpy.data.objects.new('PreviewCam', cd)
        sc.collection.objects.link(cam)
    cam.data.lens = lens
    cam.data.clip_start = 0.01
    cam.data.clip_end = 200
    if ortho:
        cam.data.type = 'ORTHO'
        cam.data.ortho_scale = ortho
    else:
        cam.data.type = 'PERSP'
    y, p = math.radians(yaw), math.radians(pitch)
    off = Vector((math.sin(y) * math.cos(p), -math.cos(y) * math.cos(p), math.sin(p))) * dist
    cam.location = Vector(target) + off
    cam.rotation_euler = (Vector(target) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = cam
    if res:
        sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return path
