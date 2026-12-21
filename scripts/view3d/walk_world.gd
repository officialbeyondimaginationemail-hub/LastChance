class_name WalkWorld
extends Node3D
## 3D walk mode: the Warden leaves the 2D management view and walks the prison.
## The simulation keeps running (the host ticks it); this node only RENDERS its state and forwards
## the player's actions to Brain.warden_action().  Everything is procedural, nothing is loaded from disk.
##
## Contract (see module brief):  enter(), leave(), is_active(), set_chat_open(bool),
## signals exit_requested, talk_requested(prisoner), toast(text).

signal exit_requested
signal talk_requested(prisoner: Prisoner)
signal toast(text: String)

const GeoBuilder = preload("res://scripts/view3d/walk_geometry.gd")
const HumanoidNode = preload("res://scripts/view3d/humanoid.gd")
const HudLayer = preload("res://scripts/view3d/walk_hud.gd")
const MeshAcc = preload("res://scripts/view3d/mesh_acc.gd")

const S := 1.5                   # world units per tile
const WALK_SPEED := 3.2          # m/s
const SPRINT_SPEED := 5.5
const PLAYER_R := 0.25           # tiles
const EYE_H := 1.7
const TP_ARM := 2.7
const RANGE := 2.4               # interaction range (world units)
const SENS := 0.0023
const MAX_LIGHTS := 6
const MAX_LABELS := 7

const ITEMS := [
	{"id": "hands", "label": "Hands", "icon": "fist", "verb": "Punch"},
	{"id": "baton", "label": "Baton", "icon": "baton", "verb": "Strike"},
	{"id": "cuffs", "label": "Cuffs", "icon": "cuffs", "verb": "Cuff"},
	{"id": "taser", "label": "Taser", "icon": "taser", "verb": "Taze"},
	{"id": "pistol", "label": "Pistol", "icon": "pistol", "verb": "Fire"},
	{"id": "flashlight", "label": "Light", "icon": "flashlight", "verb": "Toggle light"},
]
const TASER_RANGE := 7.5
const GUN_RANGE := 60.0
const MAG_SIZE := 15
const HOLD_TIME := 0.22

# ------------------------------------------------------------------ state
var _active := false
var _chat_open := false
var _fp := false
var _scene_ready := false
var _dead := false

var _pos := Vector2.ZERO          # warden position, tile space
var _yaw := 0.0
var _pitch := 0.0
var _speed_now := 0.0             # m/s measured
var _bob_t := 0.0
var _shake := 0.0
var _kick := 0.0
var _arm_cur := TP_ARM
var _eye_h := EYE_H
var _last_hp := 100.0
var _built_version := -1
var _check_t := 0.0
var _dirt_t := 0.0
var _dirt_sig := -1.0
var _env_t := 99.0
var _info_t := 99.0
var _lights_t := 99.0
var _frame_stamp := 0
var _action_cd := 0.0
var _fire_armed_until := 0.0
var _gun_t := 0.0
var _muzzle_t := 0.0
var _arc_t := 0.0
var _arc_target := Vector3.ZERO
var _sprinting := false
var _body_hidden := false         # third-person camera squeezed against a wall: hide the Warden's body

var _target: Prisoner = null
var _staff_target: Staff = null
var _target_node = null

# nodes
var _world_env: WorldEnvironment
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _sun: DirectionalLight3D
var _cam: Camera3D
var _static_root: Node3D
var _mi_floor: MeshInstance3D
var _mi_walls: MeshInstance3D
var _mi_roof: MeshInstance3D
var _mi_fence: MeshInstance3D
var _mi_fix: MeshInstance3D
var _mi_lamp: MeshInstance3D
var _mat_lamp: StandardMaterial3D
var _day := 1.0
var _sign_root: Node3D
var _agents_root: Node3D
var _nodes := {}
var _warden_node
var _hud
var _omni: Array = []
var _omni_fix: Array = []
var _fixture_list: Array = []
var _gun_light: OmniLight3D
var _flash_quad: MeshInstance3D
var _vm_gun: MeshInstance3D
var _arc: MeshInstance3D
var _mat_world: StandardMaterial3D
var _mat_fence: StandardMaterial3D
var _mat_fix: StandardMaterial3D
var _geo_stats := {}
var _geo = null                   # last GeoBuilder (kept for floor-only rebuilds)
var _built_map_id := 0
var _warden_look_sig := ""
var _equip := "hands"
var _equip_t := 0.0
var _aiming := false
var _use_cd := 0.0
var _reload_t := 0.0
var _swing_t := 0.0
var _e_down := false
var _e_t := 0.0
var _wheel_kind := ""
var _door_target := Vector2i(-1, -1)
var _vm_root: Node3D
var _vm_items := {}
var _hand_items := {}
var _flashlight: SpotLight3D
var _light_on := false
var _sparks: Array = []
var _spark_i := 0
var _step_acc := 0.0
var GLB_ITEM_FIX := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)   # Blender -Y forward exports as +Z; our items face -Z
var _door_root: Node3D
var _props_root: Node3D
var _scene_cache := {}
var _doors3d := {}                # Vector2i -> {root, leaf, lamps, bars, hinge_left, anim}
var _mesh_bar_leaf: ArrayMesh
var _mesh_slab_leaf: ArrayMesh
var _mat_lock_red: StandardMaterial3D
var _mat_lock_green: StandardMaterial3D

# ------------------------------------------------------------------ lifecycle
func _ready() -> void:
	_ensure_scene()
	if not _active:
		visible = false
		set_process(false)
		set_process_input(false)

func is_active() -> bool:
	return _active

func set_chat_open(open: bool) -> void:
	_chat_open = open
	if not _active:
		return
	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func enter() -> void:
	if Game.map == null:
		push_warning("WalkWorld.enter(): no map yet")
		return
	_ensure_scene()
	var w: Dictionary = Game.warden
	_pos = w.get("pos", Vector2(Game.map.owned.position) + Vector2(5, 5))
	var f: Vector2 = w.get("facing", Vector2.DOWN)
	if f.length() < 0.1:
		f = Vector2.DOWN
	_yaw = atan2(-f.x, -f.y)
	_pitch = 0.0
	_unstick()
	_last_hp = float(w.get("hp", 100.0))
	_dead = false
	_hud.set_dead(false)
	_refresh_warden_model()
	_equip = String(w.get("equip", "hands"))
	_aiming = false
	_e_down = false
	_refresh_hotbar()
	if Game.map.version != _built_version or Game.map.get_instance_id() != _built_map_id:
		_rebuild_static()
	_frame_stamp += 1
	_sync_agents(0.0)
	visible = true
	set_process(true)
	set_process_input(true)
	_active = true
	_env_t = 99.0
	_info_t = 99.0
	_lights_t = 99.0
	_apply_view_mode()
	_hud.visible = true
	_update_camera(0.0)
	_cam.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _chat_open else Input.MOUSE_MODE_CAPTURED
	Game.warden["mode3d"] = true

func leave() -> void:
	if Game.warden is Dictionary and not Game.warden.is_empty():
		Game.warden["pos"] = _pos
		Game.warden["facing"] = Vector2(-sin(_yaw), -cos(_yaw))
		Game.warden["mode3d"] = false
		Game.warden["equip"] = _equip
	if _scene_ready:
		_hud.wheel.close()
	_aiming = false
	_e_down = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _scene_ready:
		if _cam.current:
			_cam.clear_current()
		_hud.visible = false
	_active = false
	visible = false
	set_process(false)
	set_process_input(false)

func _exit_tree() -> void:
	if _active:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if Game.warden is Dictionary and not Game.warden.is_empty():
			Game.warden["mode3d"] = false

# ------------------------------------------------------------------ scene construction
func _ensure_scene() -> void:
	if _scene_ready:
		return
	_scene_ready = true
	# materials
	var grain := _make_grain()
	_mat_world = StandardMaterial3D.new()
	_mat_world.vertex_color_use_as_albedo = true
	_mat_world.albedo_texture = grain
	_mat_world.roughness = 0.92
	_mat_world.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mat_fence = StandardMaterial3D.new()
	_mat_fence.albedo_texture = _make_chain()
	_mat_fence.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	_mat_fence.alpha_scissor_threshold = 0.28
	_mat_fence.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_fence.roughness = 0.5
	_mat_fence.metallic = 0.5
	_mat_fence.vertex_color_use_as_albedo = true
	_mat_fence.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mat_fix = StandardMaterial3D.new()
	_mat_fix.vertex_color_use_as_albedo = true
	_mat_fix.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_lamp = StandardMaterial3D.new()
	_mat_lamp.vertex_color_use_as_albedo = true
	_mat_lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# environment
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_curve = 0.12
	_sky_mat.ground_curve = 0.05
	sky.sky_material = _sky_mat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_sky_contribution = 0.0
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 1.0
	_env.ssao_enabled = true
	_env.ssao_radius = 1.2
	_env.ssao_intensity = 2.2
	_env.ssao_power = 1.6
	_env.glow_enabled = true
	_env.glow_intensity = 0.55
	_env.glow_bloom = 0.04
	_env.glow_hdr_threshold = 1.0
	_env.fog_enabled = true
	_env.fog_density = 0.0045
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 1.08
	_env.adjustment_contrast = 1.06
	_world_env = WorldEnvironment.new()
	_world_env.environment = _env
	add_child(_world_env)
	# sun / moon
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 55.0
	_sun.shadow_bias = 0.04
	_sun.shadow_normal_bias = 1.2
	_sun.directional_shadow_split_1 = 0.22
	_sun.rotation_degrees = Vector3(-50, 60, 0)
	add_child(_sun)
	# camera
	_cam = Camera3D.new()
	_cam.fov = 72.0
	_cam.near = 0.05
	_cam.far = 400.0
	add_child(_cam)
	# static world containers
	_static_root = Node3D.new()
	add_child(_static_root)
	_mi_floor = _static_mesh_node("Floor", _mat_world, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_mi_walls = _static_mesh_node("Walls", _mat_world, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	_mi_roof = _static_mesh_node("Roof", _mat_world, GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED)
	_mi_fence = _static_mesh_node("Fence", _mat_fence, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	_mi_fix = _static_mesh_node("Fixtures", _mat_fix, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_mi_lamp = _static_mesh_node("Lamps", _mat_lamp, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_sign_root = Node3D.new()
	_static_root.add_child(_sign_root)
	_door_root = Node3D.new()
	_door_root.name = "Doors"
	_static_root.add_child(_door_root)
	_props_root = Node3D.new()
	_props_root.name = "Props"
	_static_root.add_child(_props_root)
	_build_door_meshes()
	# infinite-ish ground
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.22, 0.34, 0.15)
	gm.albedo_texture = grain
	gm.uv1_scale = Vector3(260, 260, 1)
	gm.roughness = 1.0
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	ground.material_override = gm
	ground.position = Vector3(PrisonMap.W * S * 0.5, -0.03, PrisonMap.H * S * 0.5)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_static_root.add_child(ground)
	# agents
	_agents_root = Node3D.new()
	add_child(_agents_root)
	_refresh_warden_model()
	# pooled fixture lights that follow the player
	for i in MAX_LIGHTS:
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.omni_range = 8.5
		l.omni_attenuation = 1.3
		l.light_energy = 0.0
		l.light_specular = 0.25
		add_child(l)
		_omni.append(l)
		_omni_fix.append(-1)
	# effects
	_gun_light = OmniLight3D.new()
	_gun_light.light_color = Color(1.0, 0.75, 0.4)
	_gun_light.omni_range = 9.0
	_gun_light.light_energy = 0.0
	_gun_light.shadow_enabled = false
	add_child(_gun_light)
	_flash_quad = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.7, 0.7)
	_flash_quad.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_texture = _make_flash_tex()
	fm.no_depth_test = true
	_flash_quad.material_override = fm
	_flash_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_quad.visible = false
	add_child(_flash_quad)
	_arc = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.04, 0.04, 1.0)
	_arc.mesh = bm
	var am := StandardMaterial3D.new()
	am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	am.albedo_color = Color(0.7, 0.88, 1.0)
	_arc.material_override = am
	_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc.visible = false
	add_child(_arc)
	# first-person pistol viewmodel
	var g := MeshAcc.new()
	g.uv_scale = 0.0
	g.box(Vector3(0, 0, 0), Vector3(0.05, 0.065, 0.3), Color(0.12, 0.12, 0.14))
	g.box(Vector3(0, -0.075, 0.09), Vector3(0.045, 0.1, 0.07), Color(0.08, 0.08, 0.09))
	g.box(Vector3(0, 0.038, -0.02), Vector3(0.012, 0.014, 0.012), Color(0.7, 0.7, 0.7))
	_vm_gun = MeshInstance3D.new()
	_vm_gun.mesh = g.commit()
	_vm_gun.material_override = HumanoidNode.shared_material()
	_vm_gun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vm_gun.position = Vector3(0.2, -0.2, -0.45)
	_vm_gun.visible = false
	_cam.add_child(_vm_gun)
	_vm_root = Node3D.new()
	_vm_root.name = "Viewmodel"
	_cam.add_child(_vm_root)
	_flashlight = SpotLight3D.new()
	_flashlight.spot_range = 22.0
	_flashlight.spot_angle = 24.0
	_flashlight.spot_attenuation = 0.9
	_flashlight.light_energy = 5.0
	_flashlight.light_color = Color(1.0, 0.97, 0.9)
	_flashlight.shadow_enabled = true
	_flashlight.visible = false
	_cam.add_child(_flashlight)
	var spm := SphereMesh.new()
	spm.radius = 0.05
	spm.height = 0.1
	for i in 6:
		var sp := MeshInstance3D.new()
		sp.mesh = spm
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.albedo_color = Color(1, 0.85, 0.5)
		sp.material_override = sm
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.visible = false
		add_child(sp)
		_sparks.append(sp)
	# HUD
	_hud = HudLayer.new()
	_hud.visible = false
	add_child(_hud)
	_hud.wheel.chosen.connect(_on_wheel_chosen)
	_hud.wheel.closed.connect(_on_wheel_closed)
	_attach_items()

func _static_mesh_node(nm: String, mat: Material, shadow: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.material_override = mat
	mi.cast_shadow = shadow
	_static_root.add_child(mi)
	return mi

## Rebuild the Warden's body if the look dictionary changed (new game / loaded save).
func _refresh_warden_model() -> void:
	var look: Dictionary = Game.warden.get("look", {}) if Game.warden is Dictionary else {}
	var sig := str(look)
	if sig == _warden_look_sig and _warden_node != null:
		return
	_warden_look_sig = sig
	if _warden_node != null:
		_warden_node.queue_free()
	_warden_node = HumanoidNode.new()
	_warden_node.setup_warden(look)
	add_child(_warden_node)
	_warden_node.set_shadow_only(_fp)
	if _vm_root != null:
		_attach_items()

# ------------------------------------------------------------------ procedural textures
static func _make_grain() -> ImageTexture:
	var n := 128
	var lat_n := 8
	var lat := PackedFloat32Array()
	for i in lat_n * lat_n:
		lat.append(GeoBuilder.hash2(i % lat_n, i / lat_n, 99))
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var fx := float(x) / n * lat_n
			var fy := float(y) / n * lat_n
			var x0 := int(floor(fx))
			var y0 := int(floor(fy))
			var tx := fx - x0
			var ty := fy - y0
			tx = tx * tx * (3.0 - 2.0 * tx)
			ty = ty * ty * (3.0 - 2.0 * ty)
			var a := lat[(y0 % lat_n) * lat_n + (x0 % lat_n)]
			var b := lat[(y0 % lat_n) * lat_n + ((x0 + 1) % lat_n)]
			var c := lat[((y0 + 1) % lat_n) * lat_n + (x0 % lat_n)]
			var d := lat[((y0 + 1) % lat_n) * lat_n + ((x0 + 1) % lat_n)]
			var low := lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)
			var fine := GeoBuilder.hash2(x, y, 5)
			var v := 0.87 + 0.075 * low + 0.055 * fine
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_chain() -> ImageTexture:
	var n := 16
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	var line := Color(0.74, 0.76, 0.80, 1.0)
	var clear := Color(0.74, 0.76, 0.80, 0.0)
	for y in n:
		for x in n:
			var a := (x + y) % 8
			var b := ((x - y) % 8 + 8) % 8
			img.set_pixel(x, y, line if (a < 2 or b < 2) else clear)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_flash_tex() -> GradientTexture2D:
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray([Color(1, 0.95, 0.7, 1), Color(1, 0.6, 0.15, 0.7), Color(1, 0.3, 0.0, 0.0)])
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	return gt

# ------------------------------------------------------------------ static geometry
func _rebuild_static() -> void:
	var g := GeoBuilder.new()
	_geo = g
	var res: Dictionary = g.build(Game.map)
	_mi_floor.mesh = res.floor
	_mi_walls.mesh = res.walls
	_mi_roof.mesh = res.roof
	_mi_fence.mesh = res.fence
	_mi_fix.mesh = res.fixtures
	_mi_lamp.mesh = res.lamps
	_fixture_list = (res.fixture_list as Array) + (res.lamp_list as Array)
	_geo_stats = g.stats
	for i in _omni_fix.size():
		_omni_fix[i] = -1
	for c in _sign_root.get_children():
		c.queue_free()
	for s in res.signs:
		var l := Label3D.new()
		l.text = String(s.text)
		l.font_size = 40
		l.pixel_size = 0.0065
		l.outline_size = 6
		l.modulate = Color(1.0, 0.82, 0.4)
		l.outline_modulate = Color(0.05, 0.04, 0.02, 1.0)
		l.shaded = false
		l.double_sided = false
		l.position = s.pos
		l.rotation.y = s.yaw
		l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
		_sign_root.add_child(l)
	_build_doors(res.get("doors", []))
	_build_props(res.get("props", []))
	_built_version = Game.map.version
	_built_map_id = Game.map.get_instance_id()
	_dirt_sig = _dirt_signature()

# ------------------------------------------------------------------ doors (animated, driven by Game.map.doors)
static var _mat_fix_cache := {}

## Imported PBR metals render near-black here (no reflection probes indoors), so soften them into brushed metal.
static func fix_materials(root: Node) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.get_active_material(i)
			if src is BaseMaterial3D and (src as BaseMaterial3D).metallic > 0.35:
				if not _mat_fix_cache.has(src):
					var d: BaseMaterial3D = src.duplicate()
					d.metallic = 0.3
					d.roughness = maxf(d.roughness, 0.42)
					d.albedo_color = d.albedo_color.lightened(0.12)
					_mat_fix_cache[src] = d
				m.set_surface_override_material(i, _mat_fix_cache[src])

var _truck: Node3D = null

func _update_truck(_dt: float) -> void:
	## The supply truck rolls up outside the gate while it unloads (same timing as the 2D view).
	var lg: Logistics = Game.logi
	var active := lg.truck_until >= Game.total_min
	if not active:
		if _truck != null:
			_truck.visible = false
		return
	if _truck == null:
		var file := "res://assets/models/truck.glb"
		if not ResourceLoader.exists(file):
			return
		_truck = _scene(file).instantiate()
		fix_materials(_truck)
		add_child(_truck)
	_truck.visible = true
	var left := lg.truck_until - Game.total_min
	var drive := clampf((90.0 - left) / 10.0, 0.0, 1.0) * clampf(left / 10.0, 0.0, 1.0)
	var gate: Vector2i = Game.map.L(6, 31)
	# rear door toward the gate, cab pointing away down the road
	_truck.position = Vector3((gate.x + 0.5) * S, 0.0, (gate.y + 1.0) * S + 4.2 + (1.0 - drive) * 40.0)
	_truck.rotation.y = 0.0

func _scene(file: String) -> PackedScene:
	if not _scene_cache.has(file):
		_scene_cache[file] = load(file)
	return _scene_cache[file]

func _build_props(list: Array) -> void:
	## Furniture and junk that have a Blender model are real instanced scenes (lit by the scene lights).
	for c in _props_root.get_children():
		c.queue_free()
	for e in list:
		var sc := _scene(e.file)
		if sc == null:
			continue
		var n: Node3D = sc.instantiate()
		n.position = e.pos
		n.rotation.y = e.yaw
		fix_materials(n)
		_props_root.add_child(n)

func _build_door_meshes() -> void:
	var dark := Color(0.17, 0.18, 0.2)
	var b := MeshAcc.new()
	b.uv_scale = 0.0
	# barred sliding leaf, centred on x = 0, spans 1.3 m
	var n := 9
	for i in n + 1:
		var x := -0.65 + 1.3 * float(i) / n
		b.box(Vector3(x, 1.15, 0), Vector3(0.035, 2.3, 0.035), dark)
	for yy in [0.08, 0.95, 1.2, 2.25]:
		b.box(Vector3(0, yy, 0), Vector3(1.34, 0.07, 0.06), Color(0.22, 0.23, 0.26))
	b.box(Vector3(0.25, 1.07, 0), Vector3(0.4, 0.17, 0.05), Color(0.28, 0.29, 0.32))      # food slot plate
	b.box(Vector3(0.55, 1.15, 0.05), Vector3(0.14, 0.22, 0.08), Color(0.12, 0.12, 0.13))   # lock box
	_mesh_bar_leaf = b.commit()
	# swinging steel leaf: hinge at x = 0, extends to +x
	var s := MeshAcc.new()
	s.uv_scale = 0.0
	var steel := Color(0.36, 0.43, 0.5)
	s.box(Vector3(0.65, 1.15, 0), Vector3(1.28, 2.28, 0.06), steel)
	s.box(Vector3(0.65, 1.62, 0), Vector3(0.36, 0.42, 0.07), Color(0.55, 0.68, 0.78))        # wired-glass window
	s.box(Vector3(0.65, 1.62, 0), Vector3(0.4, 0.46, 0.065), Color(0.2, 0.22, 0.25))
	s.box(Vector3(1.12, 1.0, 0.05), Vector3(0.05, 0.05, 0.16), Color(0.75, 0.76, 0.78))      # handle
	s.box(Vector3(1.12, 1.0, -0.05), Vector3(0.05, 0.05, 0.16), Color(0.75, 0.76, 0.78))
	s.box(Vector3(0.65, 0.12, 0), Vector3(1.28, 0.22, 0.065), steel.darkened(0.35))          # kick plate
	for hy in [0.3, 1.15, 2.0]:
		s.box(Vector3(0.02, hy, 0), Vector3(0.05, 0.16, 0.08), dark)                         # hinges
	_mesh_slab_leaf = s.commit()
	_mat_lock_red = StandardMaterial3D.new()
	_mat_lock_red.albedo_color = Color(1.0, 0.15, 0.1)
	_mat_lock_red.emission_enabled = true
	_mat_lock_red.emission = Color(1.0, 0.1, 0.05)
	_mat_lock_red.emission_energy_multiplier = 2.5
	_mat_lock_green = StandardMaterial3D.new()
	_mat_lock_green.albedo_color = Color(0.2, 1.0, 0.35)
	_mat_lock_green.emission_enabled = true
	_mat_lock_green.emission = Color(0.1, 1.0, 0.3)
	_mat_lock_green.emission_energy_multiplier = 1.6

func _build_doors(list: Array) -> void:
	for c in _door_root.get_children():
		c.queue_free()
	_doors3d.clear()
	var lamp_mesh := BoxMesh.new()
	lamp_mesh.size = Vector3(0.08, 0.06, 0.03)
	for e in list:
		var root := Node3D.new()
		root.position = e.pos
		root.rotation.y = e.yaw
		_door_root.add_child(root)
		var leaf := Node3D.new()
		root.add_child(leaf)
		var bars: bool = e.bars
		var hinge_left: bool = e.hinge_left
		var model := _door_model(bars and not e.get("fence", false), hinge_left)
		if model != null:
			if not bars:
				leaf.position = Vector3(-0.65 if hinge_left else 0.65, 0, 0)
			leaf.add_child(model)
		else:
			var mi := MeshInstance3D.new()
			mi.material_override = _mat_world
			if bars:
				mi.mesh = _mesh_bar_leaf
			else:
				mi.mesh = _mesh_slab_leaf
				leaf.position = Vector3(-0.65 if hinge_left else 0.65, 0, 0)
				if not hinge_left:
					mi.scale = Vector3(-1, 1, 1)
			leaf.add_child(mi)
		var lamps: Array = []
		for side in [-1.0, 1.0]:
			var lm := MeshInstance3D.new()
			lm.mesh = lamp_mesh
			lm.material_override = _mat_lock_green
			lm.position = Vector3(0.62, 2.48, side * 0.77)
			lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(lm)
			lamps.append(lm)
		var st: Dictionary = Game.map.doors.get(e.tile, {})
		var a0 := 1.0 if bool(st.get("open", false)) else 0.0
		_doors3d[e.tile] = {"root": root, "leaf": leaf, "lamps": lamps, "bars": bars, "hinge_left": hinge_left, "anim": a0, "locked": null}
		_apply_door(_doors3d[e.tile])

static func _aabb_of(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		if mi.mesh == null:
			continue
		var xf: Transform3D = (n as Node3D).global_transform.affine_inverse() * mi.global_transform if mi.is_inside_tree() else mi.transform
		var bb := xf * mi.mesh.get_aabb()
		out = bb if first else out.merge(bb)
		first = false
	return out

func _door_model(bars: bool, hinge_left: bool) -> Node3D:
	## The Blender door leaf, oriented to our convention: barred leaves are centred and slide along X;
	## swing leaves have their pivot at the hinge and extend toward +X (left hinge) or -X (right hinge).
	var file := "res://assets/models/%s.glb" % ("door_cell" if bars else "door_security")
	if not ResourceLoader.exists(file):
		return null
	var sc := _scene(file)
	if sc == null:
		return null
	var holder := Node3D.new()
	var inst: Node3D = sc.instantiate()
	holder.add_child(inst)
	fix_materials(inst)
	if not bars:
		var bb := _aabb_of(inst)
		var extends_pos := bb.get_center().x > 0.0
		if extends_pos != hinge_left:
			inst.rotation.y = PI
	return holder

func _apply_door(d: Dictionary) -> void:
	var o: float = d.anim
	o = o * o * (3.0 - 2.0 * o)
	var leaf: Node3D = d.leaf
	if d.bars:
		leaf.position.x = -1.3 * o
	else:
		leaf.rotation.y = (-1.0 if d.hinge_left else 1.0) * o * 1.5

func _update_doors(dt: float) -> void:
	var doors: Dictionary = Game.map.doors
	for t in _doors3d:
		var d: Dictionary = _doors3d[t]
		var st: Dictionary = doors.get(t, {})
		var target := 1.0 if bool(st.get("open", false)) else 0.0
		if d.anim != target and (d.anim == 0.0 or d.anim == 1.0) and _active:
			var r: Node3D = d.root
			if r.global_position.distance_to(Vector3(_pos.x * S, 1.0, _pos.y * S)) < 22.0:
				Sfx.play_at("door_slide" if d.bars else "door_swing", r.global_position + Vector3(0, 1.2, 0), -6.0)
		if d.anim != target:
			d.anim = move_toward(d.anim, target, dt * (1.6 if d.bars else 2.2))
			_apply_door(d)
		var locked := bool(st.get("locked", false))
		if d.locked != locked:
			if d.locked != null and _active:
				Sfx.play_at("lock", (d.root as Node3D).global_position + Vector3(0, 1.2, 0), -4.0)
			d.locked = locked
			for lm in d.lamps:
				lm.material_override = _mat_lock_red if locked else _mat_lock_green

func nearest_door(max_dist := 2.6) -> Vector2i:
	## The door tile the Warden is facing / standing next to (for the interaction wheel).
	var fwd := Vector2(-sin(_yaw), -cos(_yaw))
	var best := Vector2i(-1, -1)
	var bs := 1e9
	for t in Game.map.doors:
		var c := Vector2(t) + Vector2(0.5, 0.5)
		var dv := c - _pos
		var dist := dv.length() * S
		if dist > max_dist:
			continue
		var dotv := 1.0 if dist < 0.6 else fwd.dot(dv.normalized())
		if dotv < 0.4:
			continue
		var sc := dist * (2.0 - dotv)
		if sc < bs:
			bs = sc
			best = t
	return best

func _dirt_signature() -> float:
	var s := 0.0
	var m: PrisonMap = Game.map
	var r := m.owned
	for y in range(r.position.y, r.end.y):
		var base := y * PrisonMap.W
		for x in range(r.position.x, r.end.x):
			s += m.dirt[base + x]
	return s

func _rebuild_floor_only() -> void:
	# dirt changed: only the floor mesh needs regenerating (the builder keeps its baked light grid)
	if _geo == null:
		return
	_mi_floor.mesh = _geo.build_floor()
	_dirt_sig = _dirt_signature()

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not _active:
		return
	var wheel_open: bool = _hud.wheel.is_open()
	if event is InputEventKey:
		var k: int = event.keycode
		if event.pressed and not event.echo:
			if k == KEY_TAB:
				get_viewport().set_input_as_handled()
				_hud.wheel.close()
				exit_requested.emit()
				return
			if _chat_open:
				return
			match k:
				KEY_ESCAPE:
					get_viewport().set_input_as_handled()
					if wheel_open:
						_hud.wheel.close()
					else:
						Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
					return
				KEY_V:
					_fp = not _fp
					_apply_view_mode()
					get_viewport().set_input_as_handled()
					return
				KEY_F1:
					_hud.toggle_legend()
					get_viewport().set_input_as_handled()
					return
			if _dead:
				return
			if k == KEY_E:
				get_viewport().set_input_as_handled()
				_e_down = true
				_e_t = 0.0
				return
			if k == KEY_Q:
				get_viewport().set_input_as_handled()
				if not wheel_open:
					_open_equip_wheel()
				return
			if k == KEY_R:
				get_viewport().set_input_as_handled()
				_reload()
				return
			if k >= KEY_1 and k <= KEY_6:
				get_viewport().set_input_as_handled()
				_equip_item(ITEMS[k - KEY_1].id)
				return
		elif not event.pressed:
			if k == KEY_E and _e_down:
				_e_down = false
				get_viewport().set_input_as_handled()
				if _hud.wheel.is_open() and _wheel_kind == "action":
					_hud.wheel.commit()
				elif not _chat_open and not _dead:
					_quick_interact()
				return
			if k == KEY_Q and _hud.wheel.is_open() and _wheel_kind == "equip":
				get_viewport().set_input_as_handled()
				_hud.wheel.commit()
				return
	elif event is InputEventMouseMotion:
		if wheel_open or _chat_open or _dead or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		var mm := event as InputEventMouseMotion
		var sens := SENS * OptionsPanel.sensitivity * (0.55 if _aiming else 1.0)
		_yaw -= mm.relative.x * sens
		_pitch -= mm.relative.y * sens
		_clamp_pitch()
	elif event is InputEventMouseButton:
		if wheel_open or _chat_open:
			return
		var mb := event as InputEventMouseButton
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			if mb.pressed:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				get_viewport().set_input_as_handled()
			return
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					get_viewport().set_input_as_handled()
					_use_item()
			MOUSE_BUTTON_RIGHT:
				_aiming = mb.pressed and _equip in ["pistol", "taser", "flashlight"]
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var ids := ITEMS.map(func(it): return it.id)
					var i := ids.find(_equip)
					i = (i + (1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1) + ids.size()) % ids.size()
					_equip_item(ids[i])
					get_viewport().set_input_as_handled()

# ------------------------------------------------------------------ equipment
func _item_def(id: String) -> Dictionary:
	for it in ITEMS:
		if it.id == id:
			return it
	return ITEMS[0]

func _item_node(id: String) -> Node3D:
	## A holdable model: the Blender .glb when it exists, else a procedural stand-in.
	var path := "res://assets/models/%s.glb" % id
	if id != "hands" and ResourceLoader.exists(path):
		var sc = load(path)
		if sc is PackedScene:
			var holder := Node3D.new()
			var inst: Node3D = sc.instantiate()
			inst.transform = GLB_ITEM_FIX
			fix_materials(inst)
			holder.add_child(inst)
			for c in inst.find_children("*", "GeometryInstance3D", true, false):
				(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			return holder
	var g := MeshAcc.new()
	g.uv_scale = 0.0
	var steel := Color(0.62, 0.63, 0.66)
	match id:
		"pistol":
			g.box(Vector3(0, 0, 0), Vector3(0.05, 0.065, 0.3), Color(0.12, 0.12, 0.14))
			g.box(Vector3(0, -0.075, 0.09), Vector3(0.045, 0.1, 0.07), Color(0.08, 0.08, 0.09))
			g.box(Vector3(0, 0.038, -0.02), Vector3(0.012, 0.014, 0.012), Color(0.7, 0.7, 0.7))
		"baton":
			g.box(Vector3(0, 0, -0.24), Vector3(0.034, 0.034, 0.62), Color(0.05, 0.05, 0.06))
			g.box(Vector3(0, 0, 0.04), Vector3(0.044, 0.044, 0.16), Color(0.12, 0.12, 0.12))
			g.box(Vector3(0, -0.07, -0.08), Vector3(0.03, 0.12, 0.03), Color(0.08, 0.08, 0.08))
		"taser":
			g.box(Vector3(0, 0, -0.03), Vector3(0.046, 0.06, 0.17), Color(0.95, 0.78, 0.08))
			g.box(Vector3(0, -0.075, 0.04), Vector3(0.042, 0.1, 0.05), Color(0.08, 0.08, 0.08))
			g.box(Vector3(0, 0.0, -0.125), Vector3(0.05, 0.05, 0.025), Color(0.1, 0.1, 0.1))
		"cuffs":
			g.box(Vector3(-0.045, 0, 0), Vector3(0.07, 0.014, 0.07), steel)
			g.box(Vector3(0.045, 0, 0), Vector3(0.07, 0.014, 0.07), steel)
			g.box(Vector3(0, 0, 0), Vector3(0.04, 0.01, 0.01), steel)
		"flashlight":
			g.box(Vector3(0, 0, -0.04), Vector3(0.036, 0.036, 0.2), Color(0.1, 0.1, 0.11))
			g.box(Vector3(0, 0, -0.155), Vector3(0.05, 0.05, 0.035), Color(0.2, 0.2, 0.22))
			g.box(Vector3(0, 0, -0.175), Vector3(0.042, 0.042, 0.005), Color(0.95, 0.97, 1.0))
		_:
			return null
	var mi := MeshInstance3D.new()
	mi.mesh = g.commit()
	mi.material_override = HumanoidNode.shared_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _equip_item(id: String) -> void:
	if _equip == id:
		return
	_equip = id
	Game.warden["equip"] = id
	_aiming = false
	_use_cd = 0.25
	_reload_t = 0.0
	if id != "flashlight":
		_light_on = false
	for k in _vm_items:
		_vm_items[k].visible = false
	for k in _hand_items:
		_hand_items[k].visible = false
	_equip_t = 0.35
	_show_toast("Equipped: %s" % _item_def(id).label)
	_refresh_hotbar()

func _attach_items() -> void:
	## Viewmodel copies under the camera, and third-person copies in the Warden's right hand.
	for k in _vm_items:
		if is_instance_valid(_vm_items[k]):
			_vm_items[k].queue_free()
	for k in _hand_items:
		if is_instance_valid(_hand_items[k]):
			_hand_items[k].queue_free()
	_vm_items.clear()
	_hand_items.clear()
	for it in ITEMS:
		var vm := _item_node(it.id)
		if vm != null:
			vm.visible = false
			_vm_root.add_child(vm)
			_vm_items[it.id] = vm
		var hand := _item_node(it.id)
		if hand != null and _warden_node != null:
			var socket: Node3D = _warden_node.weapon_socket() if _warden_node.has_method("weapon_socket") else null
			if socket != null:
				hand.visible = false
				socket.add_child(hand)
				if _warden_node.glb:
					# the Blender socket is oriented for the raw .glb item: cancel our forward fix
					hand.transform = GLB_ITEM_FIX.affine_inverse()
				_hand_items[it.id] = hand
			else:
				hand.queue_free()

func _refresh_hotbar() -> void:
	var slots := []
	for it in ITEMS:
		var sl := {"id": it.id, "label": it.label, "icon": it.icon, "count": ""}
		match it.id:
			"pistol":
				sl.count = "%d/%d" % [int(Game.warden.get("ammo", 0)), int(Game.warden.get("mags", 0)) * MAG_SIZE]
				sl.empty = int(Game.warden.get("ammo", 0)) == 0 and int(Game.warden.get("mags", 0)) == 0
			"taser":
				sl.count = str(int(Game.warden.get("charges", 0)))
				sl.empty = int(Game.warden.get("charges", 0)) == 0
			"flashlight":
				sl.count = "ON" if _light_on else ""
		slots.append(sl)
	var lbl: String = _item_def(_equip).label
	match _equip:
		"pistol":
			lbl = "PISTOL   %d / %d" % [int(Game.warden.get("ammo", 0)), int(Game.warden.get("mags", 0)) * MAG_SIZE]
			if _reload_t > 0.0:
				lbl = "PISTOL   reloading..."
		"taser":
			lbl = "TASER   %d cartridges" % int(Game.warden.get("charges", 0))
		_:
			lbl = lbl.to_upper()
	_hud.set_equipment(slots, _equip, lbl)

func _use_item() -> void:
	if _dead or _chat_open or _use_cd > 0.0 or _reload_t > 0.0 or _equip_t > 0.0:
		return
	match _equip:
		"hands":
			_melee("punch", 0.45)
		"baton":
			_melee("baton", 0.65)
		"cuffs":
			_melee("cuff", 0.9)
		"taser":
			_fire_taser()
		"pistol":
			_fire_pistol()
		"flashlight":
			_light_on = not _light_on
			_use_cd = 0.2
			_refresh_hotbar()

func _melee(kind: String, cd: float) -> void:
	_use_cd = cd
	_swing_t = 0.3
	_warden_node.play_punch(kind == "baton")
	if _target != null:
		var node = _target_node
		var msg: String = Brain.warden_action(kind, _target)
		_show_toast(msg)
		Sfx.play("lock" if kind == "cuff" else ("baton" if kind == "baton" else "punch"), -3.0)
		if kind != "cuff":
			_shake = maxf(_shake, 0.45 if kind == "baton" else 0.35)
			_kick = -0.03
			if node: node.stun(0.35)
	elif _staff_target != null and kind != "cuff":
		_show_toast(Brain.warden_hit_staff("baton" if kind == "baton" else "punch", _staff_target))
		_shake = maxf(_shake, 0.3)
	elif kind == "cuff":
		_show_toast("Nobody close enough to cuff.")

func _fire_taser() -> void:
	var ch := int(Game.warden.get("charges", 0))
	if ch <= 0:
		_show_toast("Out of taser cartridges. Restock at the Armory (Modes tab).")
		_use_cd = 0.5
		return
	Game.warden["charges"] = ch - 1
	Sfx.play("taser", -4.0)
	_use_cd = 1.4
	_gun_t = 0.6
	var hit := _ray_hit(TASER_RANGE)
	_arc_t = 0.3
	_arc_target = hit.point
	_hud.flash_white(0.25)
	_warden_node.play_aim(0.6)
	if hit.has("agent"):
		var a = hit.agent
		if a is Prisoner:
			_show_toast(Brain.warden_action("taze", a))
		elif a is Staff:
			_show_toast(Brain.warden_hit_staff("taze", a))
		if hit.node:
			hit.node.stun(1.4)
		_shake = maxf(_shake, 0.25)
	else:
		_show_toast("The probes miss.")
	_refresh_hotbar()

func _fire_pistol() -> void:
	var ammo := int(Game.warden.get("ammo", 0))
	if ammo <= 0:
		Sfx.play("empty", -4.0)
		_show_toast("*click* Empty. Press R to reload." if int(Game.warden.get("mags", 0)) > 0 else "*click* No ammo left. Restock at the Armory.")
		_use_cd = 0.35
		return
	Game.warden["ammo"] = ammo - 1
	Sfx.play("gunshot", -1.0)
	_use_cd = 0.24
	_gun_t = 1.2
	_muzzle_t = 0.07
	_shake = maxf(_shake, 0.55)
	_kick = 0.07
	_warden_node.play_aim(1.2)
	var hit := _ray_hit(GUN_RANGE)
	_spark(hit.point, hit.has("agent"))
	if hit.has("agent"):
		var a = hit.agent
		var kind := "shoot_head" if hit.head else "shoot"
		if a is Prisoner:
			_show_toast(Brain.warden_action(kind, a))
		elif a is Staff:
			_show_toast(Brain.warden_hit_staff(kind, a))
		if hit.node:
			hit.node.stun(0.6)
	# every gunshot is heard: nearby inmates drop and cover (the angriest may charge)
	Brain.gunshot(_pos)
	_refresh_hotbar()

func _reload() -> void:
	if _equip != "pistol" or _reload_t > 0.0:
		return
	var mags := int(Game.warden.get("mags", 0))
	if int(Game.warden.get("ammo", 0)) >= MAG_SIZE:
		return
	if mags <= 0:
		_show_toast("No spare magazines. Restock at the Armory.")
		return
	_reload_t = 1.35
	Sfx.play("reload", -6.0)
	_show_toast("Reloading...")
	_refresh_hotbar()

func _ray_hit(maxd: float) -> Dictionary:
	## Crosshair ray against walls, fences, floor and every agent's body/head. Returns {point, t, agent?, node?, head?}.
	var vc := get_viewport().get_visible_rect().size * 0.5
	var o := _cam.project_ray_origin(vc)
	var d := _cam.project_ray_normal(vc)
	var wp := Vector3(_pos.x * S, 1.4, _pos.y * S)
	var t0 := 0.0 if _fp else maxf(0.0, (wp - o).dot(d))
	var wall_t := _ray_wall(o, d, t0, t0 + maxd)
	var best := {"point": o + d * wall_t, "t": wall_t}
	var best_t := wall_t
	var dh := Vector2(d.x, d.z)
	var dd := dh.length_squared()
	if dd < 1e-6:
		return best
	for id in _nodes:
		var n = _nodes[id]
		if n.is_rat or n.agent == null or not n.agent.alive or n.agent.gone:
			continue
		var p3: Vector3 = n.position
		var tt := Vector2(p3.x - o.x, p3.z - o.z).dot(dh) / dd
		if tt < t0 or tt > best_t:
			continue
		var hp := o + d * tt
		var y := hp.y - p3.y
		var miss := Vector2(hp.x - p3.x, hp.z - p3.z).length()
		var lying: bool = n.is_lying()
		var head := false
		var ok := false
		if lying:
			ok = y > -0.1 and y < 0.6 and miss < 0.55
		elif y > 0.0 and y < 1.92:
			head = y > 1.52
			ok = miss < (0.2 if head else 0.38)   # slightly generous: it's a game, not a ballistics sim
		if ok:
			best = {"point": hp, "t": tt, "agent": n.agent, "node": n, "head": head}
			best_t = tt
	return best

func _ray_wall(o: Vector3, d: Vector3, t0: float, t1: float) -> float:
	var m: PrisonMap = Game.map
	var t := t0
	while t < t1:
		var p := o + d * t
		if p.y <= 0.0:
			return t
		var tile := Vector2i(floori(p.x / S), floori(p.z / S))
		if not m.inb(tile):
			return t
		var tt := m.get_t(tile)
		if (tt == PrisonMap.T.WALL or tt == PrisonMap.T.WALL_DMG) and p.y < 3.0:
			return t
		if tt == PrisonMap.T.FENCE and p.y < 3.5:
			return t
		if p.y > 2.98 and _tile_roofed(tile):
			return t
		t += 0.07
	return t1

func _spark(at: Vector3, flesh: bool) -> void:
	var sp: MeshInstance3D = _sparks[_spark_i % _sparks.size()]
	_spark_i += 1
	sp.global_position = at
	sp.visible = true
	(sp.material_override as StandardMaterial3D).albedo_color = Color(0.65, 0.02, 0.02) if flesh else Color(1.0, 0.85, 0.5)
	sp.set_meta("t", 0.18 if not flesh else 0.35)

# ------------------------------------------------------------------ wheels (hold E = actions, hold Q = equipment)
func _open_wheel(items: Array, title: String, kind: String) -> void:
	_wheel_kind = kind
	var vc := get_viewport().get_visible_rect().size * 0.5
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.warp_mouse(vc)
	_hud.wheel.open(items, vc, title)
	Sfx.play("wheel", -8.0)

func _open_equip_wheel() -> void:
	var items := []
	for it in ITEMS:
		var hint := ""
		match it.id:
			"pistol": hint = "%d in mag, %d spare mags" % [int(Game.warden.get("ammo", 0)), int(Game.warden.get("mags", 0))]
			"taser": hint = "%d cartridges, range 7 m" % int(Game.warden.get("charges", 0))
			"baton": hint = "melee, can drop a fighter"
			"cuffs": hint = "restrain a subdued inmate"
			"hands": hint = "punch / shove"
			"flashlight": hint = "click to toggle"
		items.append({"id": it.id, "label": it.label, "icon": it.icon, "hint": hint})
	_open_wheel(items, "EQUIPMENT", "equip")

func _open_action_wheel() -> void:
	var items := []
	var title := ""
	if _target != null:
		var p := _target
		title = p.display_name()
		var broke := Game.money < 200.0
		items = [
			{"id": "talk", "label": "Talk", "icon": "talk", "hint": "free conversation", "color": Color(0.45, 0.75, 1.0)},
			{"id": "search", "label": "Pat down", "icon": "patdown", "hint": "search his pockets"},
			{"id": "search_cell", "label": "Toss cell", "icon": "cell", "hint": "search his cell for contraband and tunnels"},
			{"id": "intimidate", "label": "Intimidate", "icon": "intimidate", "hint": "fear up, anger up"},
			{"id": "shove", "label": "Shove", "icon": "shove", "hint": "rough, witnesses notice", "color": Color(1, 0.5, 0.3)},
			{"id": "cuff", "label": "Cuff", "icon": "cuffs", "hint": "works if he's subdued"},
			{"id": "bribe", "label": "Bribe $200", "icon": "money", "hint": "buy respect, maybe an informant", "disabled": broke, "color": Color(0.5, 0.9, 0.5)},
			{"id": "punish", "label": "Solitary", "icon": "solitary", "hint": "two hours in the hole"},
			{"id": "order_beating", "label": "Order beating", "icon": "beat", "hint": "a guard works him over", "color": Color(1, 0.35, 0.3)},
		]
	elif _staff_target != null:
		var s := _staff_target
		title = "%s (%s)" % [s.name, s.title()]
		items = [{"id": "report", "label": "Report", "icon": "report", "hint": "how are things?"}]
		if s.role == "guard":
			if s.activity == "escort":
				items.append({"id": "unfollow", "label": "Back to post", "icon": "guard", "hint": "resume patrol"})
			else:
				items.append({"id": "follow", "label": "Follow me", "icon": "follow", "hint": "bodyguard: stays with you, jumps in on fights"})
	else:
		var door := nearest_door()
		if door.x >= 0:
			_door_target = door
			var st: Dictionary = Game.map.doors[door]
			title = "%s door  -  %s" % [String(st.kind).capitalize(), "LOCKED" if st.locked else "unlocked"]
			items = [
				{"id": "door_locked", "label": "Lock", "icon": "lock", "hint": "prisoners can't pass", "color": Color(1, 0.4, 0.3)},
				{"id": "door_open", "label": "Hold open", "icon": "unlock", "hint": "never locks, even at night", "color": Color(0.5, 0.9, 0.5)},
				{"id": "door_auto", "label": "Automatic", "icon": "auto", "hint": "cells lock at lights-out"},
			]
	if items.is_empty():
		_show_toast("Nothing to interact with. Face a prisoner, guard or door.")
		return
	_open_wheel(items, title, "action")

func _on_wheel_chosen(id: String) -> void:
	if _wheel_kind == "equip":
		_equip_item(id)
		return
	match id:
		"talk":
			if _target != null:
				talk_requested.emit(_target)
		"report":
			if _staff_target != null:
				_show_toast(Brain.staff_report(_staff_target))
		"follow", "unfollow":
			if _staff_target != null:
				_show_toast(Brain.order_follow(_staff_target, id == "follow"))
		"door_locked", "door_open", "door_auto":
			if _door_target.x >= 0:
				_show_toast(Brain.set_door_mode(_door_target, id.substr(5)))
		_:
			do_action(id)

func _on_wheel_closed() -> void:
	_wheel_kind = ""
	if _active and not _chat_open and not _dead:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _quick_interact() -> void:
	## A tap of E: talk to a prisoner, ask a guard for a report, or toggle the lock on the door you face.
	if _target != null:
		talk_requested.emit(_target)
	elif _staff_target != null:
		_show_toast(Brain.staff_report(_staff_target))
	else:
		var door := nearest_door()
		if door.x >= 0:
			# E toggles what you see: a locked door (manual or lights-out) is held open, an open one is locked
			var mode := "open" if bool(Game.map.doors[door].locked) else "locked"
			_show_toast(Brain.set_door_mode(door, mode))
		else:
			_show_toast("Nobody in front of you.")

func _clamp_pitch() -> void:
	if _fp:
		_pitch = clampf(_pitch, -1.45, 1.45)
	else:
		_pitch = clampf(_pitch, -1.0, 0.55)

func _apply_view_mode() -> void:
	_clamp_pitch()
	_body_hidden = false
	_warden_node.set_shadow_only(_fp)
	_vm_gun.visible = false
	_hud.set_info(Game.clock_text(), float(Game.rating), int(Game.speed), _fp)

# ------------------------------------------------------------------ frame update
func _process(delta: float) -> void:
	if not _active:
		return
	var dt := minf(delta, 0.1)
	_frame_stamp += 1
	var w: Dictionary = Game.warden
	var hp := float(w.get("hp", 100.0))
	_dead = hp <= 0.0 or not Game.running or not bool(w.get("alive", true))
	if hp < _last_hp - 0.05:
		_hud.flash_red(0.95)
		_shake = maxf(_shake, 0.5)
	_last_hp = hp
	_move(dt)
	_action_cd = maxf(0.0, _action_cd - dt)
	_use_cd = maxf(0.0, _use_cd - dt)
	_equip_t = maxf(0.0, _equip_t - dt)
	_swing_t = maxf(0.0, _swing_t - dt)
	if _e_down and not _hud.wheel.is_open():
		_e_t += dt
		if _e_t > HOLD_TIME:
			_open_action_wheel()
			if not _hud.wheel.is_open():
				_e_down = false
	if _reload_t > 0.0:
		_reload_t -= dt
		if _reload_t <= 0.0:
			Game.warden["mags"] = maxi(0, int(Game.warden.get("mags", 0)) - 1)
			Game.warden["ammo"] = MAG_SIZE
			_show_toast("Reloaded.")
			_refresh_hotbar()
	if _aiming and _equip in ["pistol", "taser"]:
		_warden_node.play_aim(0.15)
	elif _equip == "flashlight" and _light_on:
		_warden_node.play_aim(0.15)
	# world housekeeping
	_check_t += dt
	if _check_t > 1.0:
		_check_t = 0.0
		if Game.map.version != _built_version or Game.map.get_instance_id() != _built_map_id:
			_rebuild_static()
	_dirt_t += dt
	if _dirt_t > 12.0:
		_dirt_t = 0.0
		if absf(_dirt_signature() - _dirt_sig) > 8.0:
			_rebuild_floor_only()
	_sync_agents(dt)
	_update_doors(dt)
	_update_truck(dt)
	_update_warden_node(dt)
	_find_target()
	_update_camera(dt)
	_update_effects(dt)
	_update_items(dt)
	_update_lights(dt)
	_update_env(dt)
	_update_hud(dt, hp)
	# write back for the simulation (rioters attack the Warden when adjacent)
	w["pos"] = _pos
	w["facing"] = Vector2(-sin(_yaw), -cos(_yaw))

func _move(dt: float) -> void:
	var dir := Vector2.ZERO
	var sprint := false
	if not _dead and not _chat_open:
		if Input.is_physical_key_pressed(KEY_W): dir.y += 1.0
		if Input.is_physical_key_pressed(KEY_S): dir.y -= 1.0
		if Input.is_physical_key_pressed(KEY_D): dir.x += 1.0
		if Input.is_physical_key_pressed(KEY_A): dir.x -= 1.0
		sprint = Input.is_physical_key_pressed(KEY_SHIFT)
	_sprinting = sprint and dir != Vector2.ZERO
	var before := _pos
	if dir != Vector2.ZERO:
		dir = dir.normalized()
		var fwd := Vector2(-sin(_yaw), -cos(_yaw))
		var right := Vector2(cos(_yaw), -sin(_yaw))
		var mv := (right * dir.x + fwd * dir.y) * ((SPRINT_SPEED if sprint else WALK_SPEED) / S) * dt
		var np := _pos + Vector2(mv.x, 0.0)
		if not _hits(np):
			_pos = np
		np = _pos + Vector2(0.0, mv.y)
		if not _hits(np):
			_pos = np
	var moved := (_pos - before).length() * S
	_step_acc += moved
	if _step_acc > (0.95 if sprint else 0.72):
		_step_acc = 0.0
		Sfx.play("step", -14.0 if not sprint else -10.0, randf_range(0.9, 1.1))
	_speed_now = lerpf(_speed_now, moved / maxf(dt, 0.0001), 1.0 - exp(-dt * 12.0))
	if _speed_now < 0.05:
		_speed_now = 0.0

func _blocked(t: Vector2i) -> bool:
	var m: PrisonMap = Game.map
	if not m.inb(t):
		return true
	var tt := m.get_t(t)
	if m.tile_solid(tt) or tt == PrisonMap.T.GATE:
		return true
	return m.obj_blocks(t)

func _hits(p: Vector2) -> bool:
	var r := PLAYER_R
	var x0 := floori(p.x - r)
	var x1 := floori(p.x + r)
	var y0 := floori(p.y - r)
	var y1 := floori(p.y + r)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if _blocked(Vector2i(tx, ty)):
				var nx := clampf(p.x, float(tx), float(tx) + 1.0)
				var ny := clampf(p.y, float(ty), float(ty) + 1.0)
				var dx := p.x - nx
				var dy := p.y - ny
				if dx * dx + dy * dy < r * r:
					return true
	return false

func _unstick() -> void:
	if not _hits(_pos):
		return
	for r in range(1, 9):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := Vector2(floorf(_pos.x) + dx + 0.5, floorf(_pos.y) + dy + 0.5)
				if not _hits(c):
					_pos = c
					return

# ------------------------------------------------------------------ agents
func _sync_agents(dt: float) -> void:
	var focus := Vector3(_pos.x * S, 0.0, _pos.y * S)
	for p in Game.prisoners.values():
		_touch(p, dt, focus)
	for s in Game.staff.values():
		_touch(s, dt, focus)
	for a in Game.squatters:
		_touch(a, dt, focus)
	var near: Array = []
	for id in _nodes.keys():
		var n = _nodes[id]
		if n.stamp != _frame_stamp:
			if n == _target_node:
				_target_node = null
			n.queue_free()
			_nodes.erase(id)
		elif not n.is_rat:
			var d: float = n.position.distance_squared_to(focus)
			if d < 90.25:
				near.append([d, n])
	# name labels only for the nearest few agents (keeps the screen readable)
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in near.size():
		near[i][1].update_labels(focus, i < MAX_LABELS)
	for id in _nodes.keys():
		var n2 = _nodes[id]
		if n2.is_rat:
			continue
		if n2.position.distance_squared_to(focus) >= 90.25:
			n2.update_labels(focus, false)

func _touch(a, dt: float, focus: Vector3) -> void:
	if a.gone:
		return
	var n = _nodes.get(a.id)
	if n == null:
		n = HumanoidNode.new()
		n.setup_agent(a)
		_agents_root.add_child(n)
		_nodes[a.id] = n
	n.stamp = _frame_stamp
	n.update(dt, focus)

func _update_warden_node(dt: float) -> void:
	var wp := Vector3(_pos.x * S, 0.0, _pos.y * S)
	_warden_node.update_warden(dt, wp, _yaw + PI, _speed_now, _dead)
	var hide_body := _fp or _body_hidden
	_warden_node.set_shadow_only(hide_body)
	_warden_node.set_head_visible(not hide_body)

# ------------------------------------------------------------------ camera
func _update_camera(dt: float) -> void:
	var wp := Vector3(_pos.x * S, 0.0, _pos.y * S)
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	_bob_t += _speed_now * dt * 2.3
	_eye_h = lerpf(_eye_h, 0.35 if _dead else EYE_H, 1.0 - exp(-dt * 3.0))
	var shake_off := Vector3.ZERO
	var shake_rot := Vector3.ZERO
	if _shake > 0.001:
		shake_off = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * _shake * 0.14
		shake_rot = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * _shake * 0.05
		_shake = maxf(0.0, _shake - dt * 2.4)
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-dt * 10.0))
	var target_fov := (78.0 if _fp else 70.0) + (5.0 if _sprinting else 0.0) - (18.0 if _aiming else 0.0)
	_cam.fov = lerpf(_cam.fov, target_fov, 1.0 - exp(-dt * 6.0))
	if _fp:
		var bob := Vector3(cos(_bob_t * 0.5) * 0.02, absf(sin(_bob_t)) * 0.045, 0.0) * clampf(_speed_now / WALK_SPEED, 0.0, 1.5)
		var p := wp + Vector3(0, _eye_h, 0) + fwd * 0.1 + right * bob.x + Vector3(0, bob.y, 0) + shake_off
		_cam.global_position = p
		_cam.rotation = Vector3(_pitch + _kick + shake_rot.x, _yaw + shake_rot.y, shake_rot.z + (0.6 if _dead else 0.0))
		_arm_cur = TP_ARM
	else:
		var pivot := wp + Vector3(0, 1.6 if not _dead else 0.5, 0) + right * 0.42
		var elev := clampf(0.2 - _pitch * 0.9, -0.12, 1.2)
		var desired := TP_ARM
		var dirv := -fwd * cos(elev) + Vector3(0, sin(elev), 0)
		var cam_p := pivot + dirv * desired
		# roof clamp: under a ceiling the camera must stay below it
		var ct := Vector2i(floori(cam_p.x / S), floori(cam_p.z / S))
		var roofed := _tile_roofed(ct)
		var max_y := 2.72 if roofed else 8.0
		if cam_p.y > max_y:
			# shorten the arm so the camera stays under the ceiling
			var sy := dirv.y
			if sy > 0.001:
				desired = clampf((max_y - pivot.y) / sy, 0.6, TP_ARM)
		# wall clip: march from the pivot out to the camera and stop before the first wall
		var clip := _march_clip(pivot, dirv, desired)
		if clip < _arm_cur:
			_arm_cur = clip
		else:
			_arm_cur = lerpf(_arm_cur, clip, 1.0 - exp(-dt * 5.0))
		# camera crammed against a wall: hide the Warden so we do not stare into his head
		if _arm_cur < 0.95:
			_body_hidden = true
		elif _arm_cur > 1.25:
			_body_hidden = false
		var cam_pos := pivot + dirv * _arm_cur + shake_off
		cam_pos.y = clampf(cam_pos.y, 0.25, 12.0)
		var look_dist := lerpf(9.0, 1.5, clampf((elev - 0.15) / 0.9, 0.0, 1.0))
		var aim := pivot - right * 0.42 + fwd * look_dist
		_cam.global_position = cam_pos
		_cam.look_at(aim, Vector3.UP)
		_cam.rotation += Vector3(shake_rot.x + _kick, shake_rot.y, shake_rot.z)

func _tile_roofed(t: Vector2i) -> bool:
	var m: PrisonMap = Game.map
	if not m.inb(t):
		return false
	var tt := m.get_t(t)
	if tt == PrisonMap.T.DOOR:
		return true
	if tt in [PrisonMap.T.CONCRETE, PrisonMap.T.FLOOR, PrisonMap.T.CELLFLOOR, PrisonMap.T.TILEF]:
		var r := m.room_at(t)
		return r.is_empty() or r.type != "yard"
	return false

func _march_clip(pivot: Vector3, dirv: Vector3, dist: float) -> float:
	var m: PrisonMap = Game.map
	var steps := int(dist / 0.12) + 1
	for i in range(1, steps + 1):
		var d := minf(float(i) * 0.12, dist)
		var p := pivot + dirv * d
		var t := Vector2i(floori(p.x / S), floori(p.z / S))
		if not m.inb(t):
			return maxf(0.5, d - 0.25)
		var tt := m.get_t(t)
		var hit := false
		if tt == PrisonMap.T.WALL or tt == PrisonMap.T.WALL_DMG:
			hit = p.y < 3.05
		elif tt == PrisonMap.T.FENCE:
			hit = p.y < 3.55
		if hit:
			return maxf(0.45, d - 0.3)
	return dist

# ------------------------------------------------------------------ targeting & actions
func _find_target() -> void:
	var fwd := Vector2(-sin(_yaw), -cos(_yaw))
	var best := 1e9
	var bp: Prisoner = null
	var bs: Staff = null
	if not _dead:
		for p in Game.prisoners.values():
			if not p.alive or p.gone:
				continue
			var d: Vector2 = p.pos - _pos
			var dist := d.length() * S
			if dist > RANGE:
				continue
			var dotv := 1.0 if dist < 0.45 else fwd.dot(d / d.length())
			if dotv < 0.6:
				continue
			var score := dist * (2.2 - dotv)
			if score < best:
				best = score
				bp = p
				bs = null
		for s in Game.staff.values():
			if not s.alive or s.gone:
				continue
			var d2: Vector2 = s.pos - _pos
			var dist2 := d2.length() * S
			if dist2 > RANGE:
				continue
			var dot2 := 1.0 if dist2 < 0.45 else fwd.dot(d2 / d2.length())
			if dot2 < 0.6:
				continue
			var score2 := dist2 * (2.2 - dot2)
			if score2 < best:
				best = score2
				bs = s
				bp = null
	_target = bp
	_staff_target = bs
	var new_node = null
	if bp != null:
		new_node = _nodes.get(bp.id)
	elif bs != null:
		new_node = _nodes.get(bs.id)
	if new_node != _target_node:
		if _target_node != null and is_instance_valid(_target_node):
			_target_node.set_highlight(false)
		_target_node = new_node
		if _target_node != null:
			_target_node.set_highlight(true)
	if _target_node != null:
		_target_node.set_ring_visible(not _fp)

func _show_toast(text: String) -> void:
	if text == "":
		return
	_hud.toast(text)
	toast.emit(text)

## Public so a host (or test) can trigger a Warden action programmatically. Returns the feedback line.
func do_action(kind: String) -> String:
	if _dead or _chat_open:
		return ""
	if _target == null:
		_show_toast("Nobody in front of you.")
		return ""
	if _action_cd > 0.0:
		return ""
	_action_cd = 0.3
	_fire_armed_until = 0.0
	var p := _target
	var node = _target_node
	var msg: String = Brain.warden_action(kind, p)
	_show_toast(msg)
	match kind:
		"punch":
			_warden_node.play_punch()
			_shake = maxf(_shake, 0.45)
			_kick = -0.03
			if node: node.stun(0.3)
		"taze":
			_hud.flash_white(0.8)
			_shake = maxf(_shake, 0.4)
			_arc_t = 0.28
			_warden_node.play_aim(0.4)
			if node:
				node.stun(1.2)
				_arc_target = node.position + Vector3(0, 1.1, 0)
		"shove":
			_warden_node.play_punch()
			_shake = maxf(_shake, 0.22)
			if node: node.stun(0.25)
		"order_beating":
			_shake = maxf(_shake, 0.15)
			if node: node.stun(0.8)
	return msg

func _try_shoot() -> void:
	if _target == null:
		_fire_armed_until = 0.0
		_show_toast("Nobody in front of you.")
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now > _fire_armed_until:
		_fire_armed_until = now + 1.5
		_gun_t = 1.5
		_warden_node.play_aim(1.5)
		return
	_fire_armed_until = 0.0
	_gun_t = 0.9
	var node = _target_node
	var msg: String = Brain.warden_action("shoot", _target)
	_show_toast(msg)
	_muzzle_t = 0.09
	_shake = 1.0
	_kick = 0.09
	_hud.flash_white(0.3)
	_warden_node.play_aim(0.8)
	if node: node.stun(0.5)

func _update_items(dt: float) -> void:
	var live := not _dead and _active
	var aimk := 1.0 if _aiming else 0.0
	for k in _vm_items:
		var vm: Node3D = _vm_items[k]
		vm.visible = live and _fp and k == _equip
	if _fp and _vm_items.has(_equip):
		var vm2: Node3D = _vm_items[_equip]
		var bob := Vector3(cos(_bob_t * 0.5) * 0.012, absf(sin(_bob_t)) * 0.016, 0.0) * clampf(_speed_now / WALK_SPEED, 0.0, 1.5)
		var base := Vector3(0.21, -0.19, -0.4).lerp(Vector3(0.0, -0.088, -0.31), aimk)
		base.y -= _equip_t * 0.7
		if _reload_t > 0.0:
			base.y -= sin(clampf(_reload_t / 1.35, 0.0, 1.0) * PI) * 0.12
		vm2.position = vm2.position.lerp(base + bob + Vector3(0, 0, -_kick * 1.4), 1.0 - exp(-dt * 18.0))
		var sw := sin(clampf(_swing_t / 0.3, 0.0, 1.0) * PI)
		vm2.rotation = Vector3(_kick * 3.0 - sw * 0.9, -sw * 0.4, sw * 0.3)
	for k in _hand_items:
		var h: Node3D = _hand_items[k]
		h.visible = live and not _fp and not _body_hidden and k == _equip
	_flashlight.visible = live and _equip == "flashlight" and _light_on
	for sp in _sparks:
		if sp.visible:
			var tl: float = float(sp.get_meta("t", 0.0)) - dt
			sp.set_meta("t", tl)
			sp.scale = Vector3.ONE * (1.0 + (0.2 - tl) * 4.0)
			if tl <= 0.0:
				sp.visible = false

# ------------------------------------------------------------------ effects, lights, environment, HUD
func _update_effects(dt: float) -> void:
	_gun_t = maxf(0.0, _gun_t - dt)
	_vm_gun.visible = false
	# muzzle flash
	if _muzzle_t > 0.0:
		_muzzle_t -= dt
		var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		var wp := Vector3(_pos.x * S, 0.0, _pos.y * S)
		var mp := wp + Vector3(0, 1.35, 0) + fwd * 0.9 + right * 0.28
		if _fp:
			mp = _cam.global_position + (-_cam.global_transform.basis.z) * 0.7 + _cam.global_transform.basis.x * 0.2 - _cam.global_transform.basis.y * 0.12
		_flash_quad.visible = true
		_flash_quad.global_position = mp
		_flash_quad.scale = Vector3.ONE * (0.8 + randf() * 0.5)
		_gun_light.global_position = mp
		_gun_light.light_energy = 6.0
	else:
		_flash_quad.visible = false
		_gun_light.light_energy = 0.0
	# taser arc
	if _arc_t > 0.0:
		_arc_t -= dt
		var from := Vector3(_pos.x * S, 1.2, _pos.y * S) + Vector3(-sin(_yaw), 0.0, -cos(_yaw)) * 0.5
		var to := _arc_target + Vector3((randf() - 0.5) * 0.25, (randf() - 0.5) * 0.4, (randf() - 0.5) * 0.25)
		var dist := from.distance_to(to)
		if dist > 0.05:
			_arc.visible = randf() > 0.25
			_arc.global_position = (from + to) * 0.5
			_arc.look_at(to, Vector3.UP)
			_arc.scale = Vector3(1.0 + randf() * 2.0, 1.0 + randf() * 2.0, dist)
	else:
		_arc.visible = false

func _update_lights(dt: float) -> void:
	_lights_t += dt
	var pw := Vector3(_pos.x * S, 1.5, _pos.y * S)
	if _lights_t > 0.15:
		_lights_t = 0.0
		var cand: Array = []
		for i in _fixture_list.size():
			var fxi: Dictionary = _fixture_list[i]
			var d: float = (fxi.pos as Vector3).distance_to(pw)
			if fxi.get("outdoor", false):
				if _day < 0.9 and d < 24.0:
					cand.append([d * 0.8, i])
			elif d < 13.0:
				cand.append([d, i])
		cand.sort_custom(func(a, b): return a[0] < b[0])
		var wanted := {}
		for k in mini(MAX_LIGHTS, cand.size()):
			wanted[int(cand[k][1])] = true
		# release lights whose fixture is no longer wanted once they have faded out
		for li in _omni.size():
			var fi: int = _omni_fix[li]
			if fi >= 0 and not wanted.has(fi):
				var l: OmniLight3D = _omni[li]
				if l.light_energy < 0.03:
					_omni_fix[li] = -1
		for fi in wanted.keys():
			if _omni_fix.has(fi):
				continue
			for li in _omni.size():
				if _omni_fix[li] == -1:
					_omni_fix[li] = fi
					var l2: OmniLight3D = _omni[li]
					var fxa: Dictionary = _fixture_list[fi]
					l2.global_position = (fxa.pos as Vector3) + Vector3(0, -0.25, 0)
					l2.light_color = fxa.col
					l2.omni_range = 15.0 if fxa.get("outdoor", false) else 8.5
					l2.light_energy = 0.0
					break
	for li in _omni.size():
		var l3: OmniLight3D = _omni[li]
		var fi3: int = _omni_fix[li]
		var target := 0.0
		if fi3 >= 0:
			var fx3: Dictionary = _fixture_list[fi3]
			var d3 := (fx3.pos as Vector3).distance_to(pw)
			if fx3.get("outdoor", false):
				target = 3.2 * (1.0 - _day) * smoothstep(24.0, 7.0, d3)
			else:
				target = 1.5 * smoothstep(13.0, 4.5, d3)
		l3.light_energy = lerpf(l3.light_energy, target, 1.0 - exp(-dt * 6.0))

func _update_env(dt: float) -> void:
	_env_t += dt
	if _env_t < 0.5:
		return
	_env_t = 0.0
	var tod: float = Game.tod
	var ang := (tod - 360.0) / 1440.0 * TAU
	var elev := sin(ang)
	var day := smoothstep(-0.18, 0.22, elev)
	_day = day
	_mat_lamp.albedo_color = Color(1, 1, 1).lerp(Color(0.38, 0.38, 0.4), day)
	var golden := clampf(1.0 - absf(elev) * 4.0, 0.0, 1.0) * (1.0 if elev > -0.12 else 0.0)
	var az := 60.0 + (tod - 360.0) / 1440.0 * 360.0
	if elev < 0.0:
		az += 180.0
	var el_deg := lerpf(7.0, 62.0, clampf(absf(elev), 0.0, 1.0))
	_sun.rotation_degrees = Vector3(-el_deg, az, 0.0)
	var sun_col := Color(1.0, 0.95, 0.88).lerp(Color(1.0, 0.72, 0.45), golden * 0.8)
	var moon_col := Color(0.52, 0.64, 1.0)
	_sun.light_color = moon_col.lerp(sun_col, day)
	_sun.light_energy = lerpf(0.55, 1.45, day)
	# sky / ambient / fog
	var top_n := Color(0.012, 0.02, 0.055)
	var hor_n := Color(0.05, 0.075, 0.15)
	var top_d := Color(0.20, 0.42, 0.78)
	var hor_d := Color(0.66, 0.76, 0.88)
	var top := top_n.lerp(top_d, day).lerp(Color(0.28, 0.38, 0.62), golden * 0.45)
	var hor := hor_n.lerp(hor_d, day).lerp(Color(0.90, 0.62, 0.46), golden * 0.5)
	_sky_mat.sky_top_color = top
	_sky_mat.sky_horizon_color = hor
	_sky_mat.ground_horizon_color = hor.lerp(Color(0.25, 0.3, 0.2), 0.4)
	_sky_mat.ground_bottom_color = top_n.lerp(Color(0.16, 0.22, 0.12), day)
	_env.ambient_light_color = Color(0.15, 0.19, 0.33).lerp(Color(0.60, 0.62, 0.66), day)
	_env.ambient_light_energy = lerpf(1.25, 0.62, day)
	_env.fog_light_color = hor.lerp(Color.WHITE, 0.05)
	_env.fog_density = lerpf(0.008, 0.0042, day)

func _update_hud(dt: float, hp: float) -> void:
	_info_t += dt
	if _info_t > 0.25:
		_info_t = 0.0
		_hud.set_info(Game.clock_text(), float(Game.rating), int(Game.speed), _fp)
		_hud.set_riot(bool(Game.riot.get("active", false)))
	_hud.set_health(hp)
	_hud.set_mouse_hint(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not _chat_open and not _dead and not _hud.wheel.is_open())
	_hud.set_spread(clampf(_speed_now * 1.2, 0.0, 8.0))
	_hud.set_fire_prompt(_reload_t > 0.0, "RELOADING")
	var verb: String = _item_def(_equip).verb
	_hud.set_dead(_dead, "YOU ARE DEAD" if hp <= 0.0 else "GAME OVER")
	if _dead:
		_hud.set_target({})
	elif _target != null:
		var p := _target
		_hud.set_target({"name": p.display_name(), "staff": false, "sec": p.security, "mood": p.mood_word(),
			"activity": p.activity, "hp": p.health, "keys": "[E] Talk    [Hold E] Actions    [LMB] %s" % verb})
	elif _staff_target != null:
		var s := _staff_target
		_hud.set_target({"name": s.display_name(), "staff": true, "title": s.title(), "activity": s.activity,
			"keys": "[E] Report    [Hold E] Orders"})
	else:
		var door := nearest_door(2.3)
		if door.x >= 0:
			var st: Dictionary = Game.map.doors[door]
			var mode := " (manual)" if st.mode != "auto" else ""
			_hud.set_target({"name": "%s door" % String(st.kind).capitalize(), "staff": true,
				"title": ("LOCKED" if st.locked else "Unlocked") + mode, "activity": "",
				"keys": "[E] %s    [Hold E] Door options" % ("Unlock" if st.locked else "Lock")})
		else:
			_hud.set_target({})
	_hud.tick(dt)

# ------------------------------------------------------------------ test / debug helpers
func get_camera() -> Camera3D:
	return _cam

func is_first_person() -> bool:
	return _fp

func debug_place(tile_pos: Vector2, yaw: float, pitch := 0.0, first_person := false) -> void:
	_pos = tile_pos
	_yaw = yaw
	_pitch = pitch
	_fp = first_person
	_apply_view_mode()
	_arm_cur = TP_ARM

func debug_target() -> Prisoner:
	return _target

func debug_info() -> Dictionary:
	return {"agents": _nodes.size(), "fixtures": _fixture_list.size(), "geo": _geo_stats, "pos": _pos, "yaw": _yaw}
