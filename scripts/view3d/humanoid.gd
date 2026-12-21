extends Node3D
## Procedural low-poly humanoid used for prisoners, staff, squatters, rats and the Warden.
##
## Meshes are built once per distinct look (cached) as vertex-coloured ArrayMeshes and shared:
## torso, head, one arm per side and a leg (shared by both legs).  Limbs are separate
## MeshInstance3Ds whose origin is the joint, so animation is just setting rotation.x.
## Model faces +Z.  Root origin = feet.  1 sim tile = 1.5 world units.

const MeshAcc = preload("res://scripts/view3d/mesh_acc.gd")
const Geo = preload("res://scripts/view3d/walk_geometry.gd")
const S := 1.5

static var _mat: StandardMaterial3D = null
static var _hl_mat: StandardMaterial3D = null
static var _ring_mesh: Mesh = null
static var _blood_mesh: Mesh = null
static var _cache := {}

var agent = null                 # Agent (null for the Warden, driven by update_warden)
var is_warden := false
var is_rat := false
var outfit_kind := "prisoner"

var model: Node3D
var m_torso: MeshInstance3D
var m_head: MeshInstance3D
var m_arm_l: MeshInstance3D
var m_arm_r: MeshInstance3D
var m_leg_l: MeshInstance3D
var m_leg_r: MeshInstance3D
var _parts: Array = []
var _ring: MeshInstance3D = null
var _blood: MeshInstance3D = null
var _name_label: Label3D = null
var _bubble_label: Label3D = null
var _name_text := ""
var _name_col := Color.WHITE
var _bubble_text := ""

var stamp := 0                   # frame stamp used by the owner to find stale nodes
var height_scale := 1.0
var build_scale := 1.0

var _yaw := 0.0
var _phase := 0.0
var _vspeed := 0.0
var _lie := 0.0
var _kneel := 0.0
var _cuff := 0.0
var _fight := 0.0
var _fight_t := 0.0
var _stun_t := 0.0
var _punch_t := 0.0
var _aim_t := 0.0
var _t := 0.0
var _last_xz := Vector2.ZERO
var _init_done := false
var _seed := 0.0
var _bed_cache_t := -1.0
var _bed: Dictionary = {}
var _highlight := false
var _lying_target := false
var _shadow_only := false

# ---- Blender character (assets/models/character.glb) -- used when present, else the procedural box body
const CHAR_GLB := "res://assets/models/character.glb"
const LOOPS := ["Idle", "Walk", "Run", "Fight", "Restrained", "Hostage", "Cower", "Sit", "Sleep", "AimPistol", "Taze"]
static var _char_scene: PackedScene = null
static var _char_checked := false
static var _mat_cache := {}
var glb := false
var _anim: AnimationPlayer = null
var _cur_anim := ""
var _head_parts: Array = []
var _seated := false
var _seat := {}
var _seat_t := -1.0

# ------------------------------------------------------------------ shared resources
static func shared_material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.85
		_mat.metallic = 0.0
	return _mat

static func highlight_material() -> StandardMaterial3D:
	if _hl_mat == null:
		_hl_mat = StandardMaterial3D.new()
		_hl_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hl_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hl_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_hl_mat.albedo_color = Color(0.16, 0.10, 0.015, 1.0)
		_hl_mat.no_depth_test = false
	return _hl_mat

static func _col(look: Dictionary, key: String, def: Color) -> Color:
	var v = look.get(key, def)
	if v is Color:
		return v
	if v is String and String(v).begins_with("#"):
		return Color.html(v)
	return def

# ------------------------------------------------------------------ outfits
static func _outfit(kind: String, role: String, tier: int, leftover: bool) -> Dictionary:
	match kind:
		"prisoner":
			if leftover:
				return {"kind": "squatter", "top": Color(0.50, 0.40, 0.28), "sleeve": Color(0.46, 0.36, 0.25), "bot": Color(0.30, 0.28, 0.25), "shoe": Color(0.15, 0.13, 0.12)}
			return {"kind": "prisoner", "top": Color(0.90, 0.33, 0.05), "sleeve": Color(0.88, 0.31, 0.05), "bot": Color(0.84, 0.29, 0.04), "shoe": Color(0.17, 0.17, 0.19)}
		"squatter":
			return {"kind": "squatter", "top": Color(0.40, 0.38, 0.34), "sleeve": Color(0.36, 0.34, 0.30), "bot": Color(0.28, 0.28, 0.27), "shoe": Color(0.15, 0.14, 0.12)}
		"warden":
			return {"kind": "warden", "top": Color(0.14, 0.14, 0.17), "sleeve": Color(0.14, 0.14, 0.17), "bot": Color(0.12, 0.12, 0.15), "shoe": Color(0.05, 0.05, 0.06)}
		"staff":
			match role:
				"guard":
					var navy := Color(0.13, 0.18, 0.33)
					if tier >= 4:
						navy = Color(0.10, 0.12, 0.16)
					return {"kind": "guard", "tier": tier, "top": navy, "sleeve": navy, "bot": MeshAcc.sh(navy, 0.8), "shoe": Color(0.06, 0.06, 0.07)}
				"cook":
					return {"kind": "cook", "top": Color(0.92, 0.92, 0.9), "sleeve": Color(0.92, 0.92, 0.9), "bot": Color(0.45, 0.45, 0.48), "shoe": Color(0.12, 0.12, 0.13)}
				"janitor":
					return {"kind": "janitor", "top": Color(0.32, 0.43, 0.54), "sleeve": Color(0.32, 0.43, 0.54), "bot": Color(0.28, 0.38, 0.48), "shoe": Color(0.18, 0.15, 0.1)}
				"doctor":
					return {"kind": "doctor", "top": Color(0.34, 0.62, 0.70), "sleeve": Color(0.95, 0.95, 0.96), "bot": Color(0.30, 0.56, 0.64), "shoe": Color(0.9, 0.9, 0.92)}
				"teacher":
					return {"kind": "teacher", "top": Color(0.55, 0.35, 0.3), "sleeve": Color(0.55, 0.35, 0.3), "bot": Color(0.3, 0.3, 0.33), "shoe": Color(0.2, 0.14, 0.1)}
				"chaplain":
					return {"kind": "chaplain", "top": Color(0.08, 0.08, 0.1), "sleeve": Color(0.08, 0.08, 0.1), "bot": Color(0.08, 0.08, 0.1), "shoe": Color(0.05, 0.05, 0.05)}
				"psychologist":
					return {"kind": "psychologist", "top": Color(0.3, 0.32, 0.38), "sleeve": Color(0.3, 0.32, 0.38), "bot": Color(0.2, 0.21, 0.25), "shoe": Color(0.08, 0.08, 0.09)}
				"foreman":
					return {"kind": "foreman", "top": Color(0.95, 0.55, 0.1), "sleeve": Color(0.95, 0.55, 0.1), "bot": Color(0.22, 0.26, 0.34), "shoe": Color(0.25, 0.18, 0.1)}
				_:
					return {"kind": "worker", "top": Color(0.38, 0.40, 0.32), "sleeve": Color(0.38, 0.40, 0.32), "bot": Color(0.25, 0.27, 0.3), "shoe": Color(0.25, 0.18, 0.1)}
	return {"kind": "squatter", "top": Color(0.4, 0.4, 0.4), "sleeve": Color(0.4, 0.4, 0.4), "bot": Color(0.3, 0.3, 0.3), "shoe": Color(0.1, 0.1, 0.1)}

# ------------------------------------------------------------------ mesh building
static func _build(o: Dictionary, look: Dictionary, gang_col, sec_col, tint: float) -> Dictionary:
	var skin: Color = _col(look, "skin", Color(0.85, 0.68, 0.52))
	var hair: Color = _col(look, "hair", Color(0.2, 0.15, 0.1))
	var style := int(look.get("hair_style", 1))
	var beard := bool(look.get("beard", false))
	var top: Color = MeshAcc.sh(o.top, tint)
	var sleeve: Color = MeshAcc.sh(o.sleeve, tint)
	var bot: Color = MeshAcc.sh(o.bot, tint)
	var shoe: Color = o.shoe
	var kind: String = o.kind
	var out := {}

	# ---------------- torso (pelvis, chest, shoulders, neck + outfit details)
	var t := MeshAcc.new()
	t.uv_scale = 0.0
	t.ao = 0.8
	t.box(Vector3(0, 0.95, 0), Vector3(0.41, 0.18, 0.23), bot)
	t.box(Vector3(0, 1.27, 0), Vector3(0.45, 0.50, 0.24), top)
	t.box(Vector3(0, 1.45, 0), Vector3(0.53, 0.14, 0.25), top)
	t.box(Vector3(0, 1.57, 0), Vector3(0.10, 0.10, 0.10), skin)
	match kind:
		"prisoner":
			if sec_col != null:
				t.box(Vector3(-0.12, 1.37, 0.125), Vector3(0.11, 0.075, 0.012), sec_col)
			t.box(Vector3(0, 1.505, 0.0), Vector3(0.22, 0.03, 0.26), MeshAcc.sh(top, 0.8))
			t.box(Vector3(0, 1.05, 0), Vector3(0.43, 0.025, 0.245), MeshAcc.sh(top, 0.7))
		"squatter":
			t.box(Vector3(0.1, 1.2, 0.125), Vector3(0.16, 0.18, 0.012), MeshAcc.sh(top, 0.65))
			t.box(Vector3(-0.1, 1.35, 0.125), Vector3(0.12, 0.1, 0.012), Color(0.3, 0.26, 0.2))
			t.box(Vector3(0, 1.0, 0.0), Vector3(0.44, 0.04, 0.25), Color(0.2, 0.17, 0.12))
		"guard":
			t.box(Vector3(0, 1.04, 0), Vector3(0.46, 0.055, 0.26), Color(0.05, 0.05, 0.06))
			t.box(Vector3(0, 1.04, 0.13), Vector3(0.07, 0.05, 0.012), Color(0.8, 0.7, 0.25))
			t.box(Vector3(-0.12, 1.38, 0.125), Vector3(0.06, 0.07, 0.012), Color(0.85, 0.72, 0.2))
			t.box(Vector3(0.11, 1.4, 0.125), Vector3(0.1, 0.06, 0.012), MeshAcc.sh(top, 1.35))
			t.box(Vector3(0.25, 1.47, 0), Vector3(0.05, 0.03, 0.12), Color(0.8, 0.7, 0.25))
			t.box(Vector3(-0.25, 1.47, 0), Vector3(0.05, 0.03, 0.12), Color(0.8, 0.7, 0.25))
			t.box(Vector3(0.25, 0.98, 0.04), Vector3(0.07, 0.2, 0.1), Color(0.07, 0.07, 0.08))
			if int(o.get("tier", 0)) >= 3:
				t.box(Vector3(0, 1.3, 0.01), Vector3(0.5, 0.42, 0.27), Color(0.14, 0.15, 0.17))
				t.box(Vector3(-0.1, 1.2, 0.145), Vector3(0.12, 0.12, 0.03), Color(0.1, 0.1, 0.11))
				t.box(Vector3(0.1, 1.2, 0.145), Vector3(0.12, 0.12, 0.03), Color(0.1, 0.1, 0.11))
		"cook":
			t.box(Vector3(0, 1.17, 0.125), Vector3(0.38, 0.55, 0.015), Color(0.97, 0.97, 0.96))
			t.box(Vector3(0, 1.5, 0.01), Vector3(0.16, 0.035, 0.22), Color(0.75, 0.15, 0.1))
		"janitor":
			t.box(Vector3(0, 1.04, 0), Vector3(0.46, 0.05, 0.26), Color(0.55, 0.45, 0.15))
			t.box(Vector3(-0.1, 1.36, 0.125), Vector3(0.12, 0.1, 0.012), MeshAcc.sh(top, 0.8))
			t.box(Vector3(0.24, 1.0, 0.0), Vector3(0.06, 0.14, 0.14), Color(0.7, 0.7, 0.3))
		"doctor":
			t.box(Vector3(0, 1.22, 0.0), Vector3(0.47, 0.62, 0.26), Color(0.96, 0.96, 0.97))
			t.box(Vector3(0, 0.82, 0.0), Vector3(0.5, 0.32, 0.27), Color(0.96, 0.96, 0.97))
			t.box(Vector3(0, 1.3, 0.132), Vector3(0.05, 0.36, 0.012), Color(0.34, 0.62, 0.70))
			t.box(Vector3(0, 1.5, 0.0), Vector3(0.2, 0.025, 0.2), Color(0.08, 0.08, 0.1))
			t.box(Vector3(-0.13, 1.26, 0.135), Vector3(0.06, 0.07, 0.012), Color(0.82, 0.82, 0.84))
		"worker":
			t.box(Vector3(0, 1.28, 0.0), Vector3(0.48, 0.5, 0.265), Color(1.0, 0.52, 0.04))
			t.box(Vector3(0, 1.22, 0.0), Vector3(0.485, 0.04, 0.27), Color(0.95, 0.95, 0.65))
			t.box(Vector3(0, 1.08, 0.0), Vector3(0.485, 0.04, 0.27), Color(0.95, 0.95, 0.65))
			t.box(Vector3(0, 1.04, 0), Vector3(0.44, 0.04, 0.245), Color(0.3, 0.2, 0.1))
		"warden":
			t.box(Vector3(0, 1.27, 0.125), Vector3(0.15, 0.44, 0.012), Color(0.93, 0.93, 0.94))
			t.box(Vector3(0, 1.22, 0.132), Vector3(0.05, 0.34, 0.014), Color(0.7, 0.08, 0.1))
			t.box(Vector3(-0.1, 1.3, 0.13), Vector3(0.06, 0.34, 0.014), Color(0.08, 0.08, 0.1))
			t.box(Vector3(0.1, 1.3, 0.13), Vector3(0.06, 0.34, 0.014), Color(0.08, 0.08, 0.1))
			t.box(Vector3(0, 0.86, 0.0), Vector3(0.45, 0.2, 0.25), top)
			t.box(Vector3(-0.15, 1.4, 0.13), Vector3(0.06, 0.07, 0.012), Color(0.9, 0.75, 0.2))
			t.box(Vector3(0, 1.04, 0), Vector3(0.45, 0.04, 0.245), Color(0.04, 0.04, 0.05))
	out.torso = t.commit()

	# ---------------- head (pivot at the neck)
	var h := MeshAcc.new()
	h.uv_scale = 0.0
	h.sphere(Vector3(0, 0.13, 0), Vector3(0.105, 0.125, 0.11), skin, 10, 7, 0.82)
	h.box(Vector3(-0.04, 0.15, 0.1), Vector3(0.028, 0.02, 0.012), Color(0.05, 0.05, 0.06))
	h.box(Vector3(0.04, 0.15, 0.1), Vector3(0.028, 0.02, 0.012), Color(0.05, 0.05, 0.06))
	h.box(Vector3(0, 0.12, 0.112), Vector3(0.03, 0.04, 0.03), MeshAcc.sh(skin, 0.9))
	h.box(Vector3(0, 0.065, 0.104), Vector3(0.05, 0.01, 0.01), Color(0.35, 0.15, 0.12))
	h.box(Vector3(-0.106, 0.13, 0.0), Vector3(0.015, 0.05, 0.04), MeshAcc.sh(skin, 0.95))
	h.box(Vector3(0.106, 0.13, 0.0), Vector3(0.015, 0.05, 0.04), MeshAcc.sh(skin, 0.95))
	var has_hat := kind in ["guard", "cook", "janitor", "worker"]
	if not has_hat or style >= 2:
		match style:
			1:
				h.sphere(Vector3(0, 0.19, -0.012), Vector3(0.113, 0.085, 0.118), hair, 9, 5, 0.9)
			2:
				h.sphere(Vector3(0, 0.19, -0.012), Vector3(0.113, 0.085, 0.118), hair, 9, 5, 0.9)
				h.box(Vector3(0, 0.03, -0.1), Vector3(0.21, 0.28, 0.05), hair)
				h.box(Vector3(-0.1, 0.1, -0.02), Vector3(0.03, 0.16, 0.1), hair)
				h.box(Vector3(0.1, 0.1, -0.02), Vector3(0.03, 0.16, 0.1), hair)
			3:
				h.sphere(Vector3(0, 0.21, -0.01), Vector3(0.175, 0.15, 0.175), hair, 9, 6, 0.85)
	if beard:
		h.box(Vector3(0, 0.045, 0.085), Vector3(0.13, 0.075, 0.05), MeshAcc.sh(hair, 0.85))
		h.box(Vector3(0, 0.09, 0.108), Vector3(0.07, 0.014, 0.012), MeshAcc.sh(hair, 0.85))
	match kind:
		"guard":
			var navy: Color = MeshAcc.sh(o.top, 1.0)
			h.box(Vector3(0, 0.255, 0.0), Vector3(0.235, 0.075, 0.25), navy)
			h.box(Vector3(0, 0.23, 0.14), Vector3(0.2, 0.015, 0.1), Color(0.05, 0.05, 0.06))
			h.box(Vector3(0, 0.265, 0.126), Vector3(0.05, 0.04, 0.012), Color(0.85, 0.72, 0.2))
		"cook":
			h.prism(Vector3(0, 0.34, 0), 0.115, 0.2, 1, Color(0.97, 0.97, 0.96), 10, true, true, 0.14)
			h.prism(Vector3(0, 0.24, 0), 0.12, 0.04, 1, Color(0.92, 0.92, 0.9), 10)
		"janitor":
			h.sphere(Vector3(0, 0.215, 0.0), Vector3(0.125, 0.085, 0.13), Color(0.22, 0.27, 0.32), 9, 5, 0.9)
		"worker":
			h.sphere(Vector3(0, 0.225, 0.0), Vector3(0.13, 0.085, 0.135), Color(1.0, 0.82, 0.08), 9, 5, 0.9)
			h.box(Vector3(0, 0.205, 0.1), Vector3(0.22, 0.015, 0.1), Color(0.9, 0.72, 0.05))
	out.head = h.commit()

	# ---------------- arms (pivot at the shoulder; hand at the bottom)
	for side in 2:
		var a := MeshAcc.new()
		a.uv_scale = 0.0
		a.ao = 0.85
		a.box(Vector3(0, -0.25, 0), Vector3(0.13, 0.5, 0.14), sleeve)
		a.box(Vector3(0, -0.57, 0), Vector3(0.095, 0.1, 0.105), skin)
		if kind == "doctor" or kind == "warden":
			a.box(Vector3(0, -0.5, 0), Vector3(0.135, 0.04, 0.145), MeshAcc.sh(sleeve, 1.2))
		if side == 0 and gang_col != null:
			a.box(Vector3(0, -0.13, 0), Vector3(0.15, 0.075, 0.16), gang_col)
		out["arm%d" % side] = a.commit()

	# ---------------- leg (shared)
	var l := MeshAcc.new()
	l.uv_scale = 0.0
	l.ao = 0.85
	l.box(Vector3(0, -0.41, 0), Vector3(0.18, 0.82, 0.2), bot)
	l.box(Vector3(0, -0.855, 0.05), Vector3(0.2, 0.09, 0.3), shoe)
	out.leg = l.commit()
	return out

static func _build_rat(c: Color) -> Dictionary:
	var m := MeshAcc.new()
	m.uv_scale = 0.0
	m.ao = 0.8
	m.box(Vector3(0, 0.055, 0), Vector3(0.1, 0.085, 0.2), c)
	m.box(Vector3(0, 0.06, 0.135), Vector3(0.07, 0.06, 0.09), MeshAcc.sh(c, 1.1))
	m.box(Vector3(0, 0.055, 0.19), Vector3(0.03, 0.03, 0.03), Color(0.75, 0.5, 0.5))
	m.box(Vector3(-0.035, 0.1, 0.12), Vector3(0.02, 0.04, 0.015), Color(0.7, 0.5, 0.5))
	m.box(Vector3(0.035, 0.1, 0.12), Vector3(0.02, 0.04, 0.015), Color(0.7, 0.5, 0.5))
	m.box(Vector3(-0.025, 0.08, 0.17), Vector3(0.012, 0.012, 0.01), Color(0.9, 0.05, 0.05))
	m.box(Vector3(0.025, 0.08, 0.17), Vector3(0.012, 0.012, 0.01), Color(0.9, 0.05, 0.05))
	m.beam(Vector3(0, 0.04, -0.1), Vector3(0, 0.03, -0.1), 0.012, Color(0.6, 0.45, 0.45))
	m.beam(Vector3(0, 0.045, -0.1), Vector3(0.0, 0.03, -0.32), 0.014, Color(0.62, 0.47, 0.47))
	return {"torso": m.commit()}

# ------------------------------------------------------------------ setup
func _inst(mesh: Mesh, parent: Node3D, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = shared_material()
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	_parts.append(mi)
	return mi

func setup_agent(a) -> void:
	agent = a
	_seed = float(a.id) * 1.7
	var look: Dictionary = a.look if a.look is Dictionary else {}
	var kind: String = a.kind
	if kind == "rat":
		is_rat = true
		model = Node3D.new()
		add_child(model)
		if ResourceLoader.exists("res://assets/models/rat.glb"):
			var rs: PackedScene = load("res://assets/models/rat.glb")
			var ri: Node3D = rs.instantiate()
			model.add_child(ri)
			_anim = ri.find_child("AnimationPlayer", true, false)
			if _anim != null and _anim.has_animation("Scurry"):
				_anim.get_animation("Scurry").loop_mode = Animation.LOOP_LINEAR
				_anim.play("Scurry")
			return
		var key := "rat"
		if not _cache.has(key):
			_cache[key] = _build_rat(Color(0.23, 0.2, 0.18))
		m_torso = _inst(_cache[key].torso, model, Vector3.ZERO)
		return
	var role := ""
	var tier := 0
	var leftover := false
	var sec_col = null
	var gang_col = null
	var okind := kind
	if kind == "prisoner":
		leftover = bool(a.get("leftover"))
		var sec := int(a.get("security"))
		if sec >= 0 and sec < Data.SECURITY_COLORS.size() and not leftover:
			sec_col = Data.SECURITY_COLORS[sec]
		var g := String(a.get("gang"))
		if g != "" and Data.GANGS.has(g):
			gang_col = Data.GANGS[g].color
	elif kind == "staff":
		role = String(a.get("role"))
		tier = int(a.get("tier"))
		okind = "staff"
	outfit_kind = okind
	_build_model(_outfit(okind, role, tier, leftover), look, gang_col, sec_col, float(a.id % 4) * 0.035 + 0.95)
	_name_col = _label_colour(kind, role, int(a.get("security")) if kind == "prisoner" else -1)

func setup_warden(look: Dictionary) -> void:
	is_warden = true
	_build_model(_outfit("warden", "", 0, false), look, null, null, 1.0)
	_name_col = Color(1.0, 0.85, 0.4)

static func char_scene() -> PackedScene:
	if not _char_checked:
		_char_checked = true
		if ResourceLoader.exists(CHAR_GLB):
			_char_scene = load(CHAR_GLB)
	return _char_scene

static func _tinted(src: Material, col: Color) -> Material:
	if not (src is BaseMaterial3D):
		return src
	var key := "%d|%s" % [src.get_instance_id(), col.to_html()]
	if not _mat_cache.has(key):
		var d: BaseMaterial3D = src.duplicate()
		d.albedo_color = col
		_mat_cache[key] = d
	return _mat_cache[key]

func _palette(o: Dictionary, look: Dictionary, sec_col) -> Dictionary:
	## Colours by material name. Cloth/ClothAccent depend on the role.
	var skin := _col(look, "skin", Color(0.8, 0.62, 0.5))
	var hair := _col(look, "hair", Color(0.15, 0.1, 0.07))
	var cloth := Color(0.93, 0.47, 0.12)
	var accent := Color(0.75, 0.36, 0.1)
	var outfit := "Outfit_Jumpsuit"
	match String(o.kind):
		"prisoner":
			if sec_col != null:
				cloth = (sec_col as Color).lerp(Color(0.93, 0.47, 0.12), 0.45)
				accent = cloth.darkened(0.25)
		"leftover":
			cloth = Color(0.52, 0.5, 0.46)
			accent = Color(0.38, 0.36, 0.33)
		"guard":
			outfit = "Outfit_Uniform"
			cloth = Color(0.12, 0.17, 0.3)
			accent = Color(0.62, 0.7, 0.85) if int(o.get("tier", 0)) >= 2 else Color(0.2, 0.26, 0.4)
		"janitor":
			outfit = "Outfit_Uniform"
			cloth = Color(0.2, 0.42, 0.45)
			accent = Color(0.15, 0.3, 0.32)
		"worker":
			outfit = "Outfit_Uniform"
			cloth = Color(0.95, 0.72, 0.1)
			accent = Color(0.3, 0.3, 0.33)
		"teacher":
			outfit = "Outfit_Uniform"
			cloth = Color(0.5, 0.33, 0.28)
			accent = Color(0.8, 0.76, 0.66)
		"chaplain":
			outfit = "Outfit_Suit"
			cloth = Color(0.06, 0.06, 0.08)
			accent = Color(0.95, 0.95, 0.95)
		"psychologist":
			outfit = "Outfit_Suit"
			cloth = Color(0.28, 0.3, 0.36)
			accent = Color(0.85, 0.86, 0.9)
		"foreman":
			outfit = "Outfit_Uniform"
			cloth = Color(0.95, 0.5, 0.08)
			accent = Color(0.85, 0.85, 0.3)
		"cook", "doctor":
			outfit = "Outfit_Coat"
			cloth = Color(0.92, 0.93, 0.92)
			accent = Color(0.25, 0.27, 0.32) if o.kind == "cook" else Color(0.3, 0.45, 0.6)
		"squatter":
			outfit = "Outfit_Rags"
			cloth = Color(0.38, 0.33, 0.28)
			accent = Color(0.28, 0.27, 0.25)
		"warden":
			outfit = "Outfit_Suit"
			cloth = Color(0.1, 0.1, 0.13)
			accent = Color(0.9, 0.9, 0.88)
	return {"Skin": skin, "Hair": hair, "Cloth": cloth, "ClothAccent": accent, "CapCloth": Color(0.1, 0.13, 0.25),
		"Tie": Color(0.55, 0.1, 0.12), "outfit": outfit}

func _build_glb(o: Dictionary, look: Dictionary, sec_col) -> void:
	glb = true
	build_scale = clampf(float(look.get("build", 1.0)), 0.85, 1.25)
	height_scale = clampf(float(look.get("height", 1.0)), 0.92, 1.08)
	model = Node3D.new()
	model.scale = Vector3(0.94 + (build_scale - 1.0) * 0.6, height_scale, 0.94 + (build_scale - 1.0) * 0.6)
	add_child(model)
	var inst: Node3D = char_scene().instantiate()
	model.add_child(inst)
	var pal := _palette(o, look, sec_col)
	var style := int(look.get("hair_style", 1))
	var hair_name: String = ["", "Hair_Short", "Hair_Long", "Hair_Afro"][clampi(style, 0, 3)]
	if style == 0 and hash(look.get("skin", 0)) % 2 == 0:
		hair_name = "Hair_Buzz"
	var want := {"Body": true, "Eyes": true, "Brows": true, "Shoes": true, String(pal.outfit): true}
	if hair_name != "" and o.kind != "guard":
		want[hair_name] = true
	if o.kind == "guard":
		want["Cap"] = true
		want["Hair_Buzz"] = true
	if bool(look.get("beard", false)):
		want["Beard"] = true
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		var nm := String(m.name)
		var part := nm
		for key in ["Outfit_Jumpsuit", "Outfit_Uniform", "Outfit_Suit", "Outfit_Coat", "Outfit_Rags", "Hair_Buzz", "Hair_Short", "Hair_Long", "Hair_Afro", "Beard", "Brows", "Cap", "Body", "Eyes", "Shoes"]:
			if nm.begins_with(key):
				part = key
				break
		m.visible = want.has(part)
		if not m.visible:
			continue
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_parts.append(m)
		if part.begins_with("Hair") or part in ["Beard", "Brows", "Cap", "Eyes"]:
			_head_parts.append(m)
		if m.mesh != null:
			for i in m.mesh.get_surface_count():
				var mat := m.mesh.surface_get_material(i)
				if mat == null:
					continue
				var mname := String(mat.resource_name)
				for k in ["ClothAccent", "CapCloth", "Cloth", "Skin", "Hair", "Tie"]:
					if mname.begins_with(k):
						m.set_surface_override_material(i, _tinted(mat, pal[k]))
						break
	_anim = inst.find_child("AnimationPlayer", true, false)
	if _anim != null:
		for n in LOOPS:
			if _anim.has_animation(n):
				_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		_play("Idle", 0.0)
		_anim.seek(randf() * 2.0, true)
	var sock := inst.find_child("WeaponSocket", true, false)
	if sock is Node3D:
		_socket = sock
	else:
		# the socket is a bone: follow it with a BoneAttachment3D
		var sks := inst.find_children("*", "Skeleton3D", true, false)
		if not sks.is_empty():
			var sk: Skeleton3D = sks[0]
			if sk.find_bone("WeaponSocket") >= 0 or sk.find_bone("Hand.R") >= 0:
				var ba := BoneAttachment3D.new()
				sk.add_child(ba)
				ba.bone_name = "WeaponSocket" if sk.find_bone("WeaponSocket") >= 0 else "Hand.R"
				_socket = ba
	m_head = null
	rotation.y = 0.0

func _play(n: String, blend := 0.2, speed := 1.0) -> void:
	if _anim == null or not _anim.has_animation(n):
		return
	if n != _cur_anim:
		_cur_anim = n
		_anim.play(n, blend)
	_anim.speed_scale = speed

func _pose_glb(dt: float, lie_t: float, alive: bool) -> void:
	_lie = move_toward(_lie, lie_t, dt * 3.0)
	_stun_t = maxf(0.0, _stun_t - dt)
	_aim_t = maxf(0.0, _aim_t - dt)
	if _punch_t > 0.0:
		_punch_t = maxf(0.0, _punch_t - dt)
	var act := ""
	if agent != null:
		var av = agent.get("activity")
		act = String(av) if av != null else ""
	var hostage: bool = agent != null and agent.kind == "staff" and bool(agent.get("hostage"))
	if not alive:
		_play("Dead", 0.25)
	elif lie_t > 0.5:
		_play("Sleep", 0.3)
	elif hostage:
		_play("Hostage", 0.25)
	elif act == "restrained":
		_play("Restrained", 0.25)
	elif _punch_t > 0.0:
		_play(_punch_anim, 0.08)
	elif act in ["fight", "riot"]:
		_play("Fight", 0.2)
	elif act == "cower":
		_play("Cower", 0.15)
	elif _seated:
		_play("Sit", 0.3)
	elif _aim_t > 0.0:
		_play("AimPistol", 0.12)
	elif _stun_t > 0.0:
		_play("Hit", 0.08)
	elif _vspeed > 2.6:
		_play("Run", 0.2, clampf(_vspeed / 4.2, 0.7, 1.4))
	elif _vspeed > 0.18:
		_play("Walk", 0.2, clampf(_vspeed / 1.35, 0.5, 1.6))
	elif act in ["eat", "chores"] and agent != null:
		_play("Idle", 0.3)
	else:
		_play("Idle", 0.3)
	if not alive and _lie > 0.9:
		_show_blood()

func _build_model(o: Dictionary, look: Dictionary, gang_col, sec_col, tint: float) -> void:
	if char_scene() != null:
		_build_glb(o, look, sec_col)
		return
	var key := "%s|%d|%s|%s|%d|%d|%s|%s|%.3f" % [o.kind, int(o.get("tier", 0)), str(_col(look, "skin", Color.WHITE).to_html()),
		str(_col(look, "hair", Color.BLACK).to_html()), int(look.get("hair_style", 1)), 1 if bool(look.get("beard", false)) else 0,
		str(gang_col), str(sec_col), tint]
	if not _cache.has(key):
		_cache[key] = _build(o, look, gang_col, sec_col, tint)
	var ms: Dictionary = _cache[key]
	build_scale = clampf(float(look.get("build", 1.0)), 0.8, 1.3)
	height_scale = clampf(float(look.get("height", 1.0)), 0.9, 1.1)
	model = Node3D.new()
	model.scale = Vector3(build_scale, height_scale, build_scale * 0.92)
	add_child(model)
	m_torso = _inst(ms.torso, model, Vector3.ZERO)
	m_head = _inst(ms.head, model, Vector3(0, 1.56, 0))
	m_arm_l = _inst(ms.arm0, model, Vector3(0.30, 1.47, 0))
	m_arm_r = _inst(ms.arm1, model, Vector3(-0.30, 1.47, 0))
	m_leg_l = _inst(ms.leg, model, Vector3(0.115, 0.9, 0))
	m_leg_r = _inst(ms.leg, model, Vector3(-0.115, 0.9, 0))
	rotation.y = 0.0

static func _label_colour(kind: String, role: String, sec: int) -> Color:
	if kind == "prisoner":
		if sec >= 0 and sec < Data.SECURITY_COLORS.size():
			return Color(Data.SECURITY_COLORS[sec]).lerp(Color.WHITE, 0.45)
		return Color(0.9, 0.9, 0.9)
	if kind == "staff":
		match role:
			"guard": return Color(0.6, 0.75, 1.0)
			"doctor": return Color(0.7, 1.0, 0.9)
			"cook": return Color(1.0, 1.0, 0.75)
			"janitor": return Color(0.75, 0.85, 0.95)
	return Color(0.85, 0.85, 0.85)

# ------------------------------------------------------------------ public controls
func set_highlight(on: bool) -> void:
	if on == _highlight:
		return
	_highlight = on
	for p in _parts:
		(p as MeshInstance3D).material_overlay = highlight_material() if on else null
	if on and _ring == null:
		if _ring_mesh == null:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.52
			tm.outer_radius = 0.62
			tm.rings = 24
			tm.ring_segments = 6
			_ring_mesh = tm
		_ring = MeshInstance3D.new()
		_ring.mesh = _ring_mesh
		_ring.scale = Vector3(1.0, 0.12, 1.0)
		_ring.position = Vector3(0, 0.03, 0)
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = Color(1.0, 0.72, 0.15)
		_ring.material_override = rm
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ring)
	if _ring:
		_ring.visible = on

func set_ring_visible(v: bool) -> void:
	if _ring:
		_ring.visible = v and _highlight

func set_shadow_only(on: bool) -> void:
	if on == _shadow_only:
		return
	_shadow_only = on
	for p in _parts:
		(p as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if _name_label:
		_name_label.visible = _name_label.visible and not on

func set_head_visible(on: bool) -> void:
	if m_head:
		m_head.visible = on
	for h in _head_parts:
		(h as Node3D).visible = on

var _socket: Node3D = null

## A node in the right hand: held items attach here (item forward is -Z; it points down the arm, and forward when aiming).
func weapon_socket() -> Node3D:
	if _socket == null and m_arm_r != null:
		_socket = Node3D.new()
		_socket.name = "WeaponSocket"
		_socket.position = Vector3(0, -0.6, -0.02)
		_socket.rotation.x = -PI * 0.5
		m_arm_r.add_child(_socket)
	return _socket

func stun(t: float) -> void:
	_stun_t = maxf(_stun_t, t)

var _punch_anim := "Punch"

func play_punch(baton := false) -> void:
	_punch_t = 0.28 if not glb else 0.55
	_punch_anim = "BatonSwing" if baton else "Punch"
	_cur_anim = ""  # restart the one-shot

func play_aim(t: float) -> void:
	_aim_t = t

func is_lying() -> bool:
	return _lie > 0.5

# ------------------------------------------------------------------ per-frame updates
var _carry_node: Node3D = null

func _update_carry() -> void:
	## Staff hauling a supply crate hold it in front of the chest.
	var want: bool = agent is Staff and agent.carry == "crate"
	if want and _carry_node == null and ResourceLoader.exists("res://assets/models/crate.glb"):
		_carry_node = load("res://assets/models/crate.glb").instantiate()
		_carry_node.scale = Vector3(0.55, 0.55, 0.55)
		_carry_node.position = Vector3(0.0, 0.78, 0.42)
		add_child(_carry_node)
	if _carry_node != null:
		_carry_node.visible = want

func update(dt: float, focus: Vector3) -> void:
	if agent == null:
		return
	var a = agent
	_t += dt
	if a is Staff:
		_update_carry()
	var tp := Vector3(a.pos.x * S, 0.0, a.pos.y * S)
	if is_rat:
		_update_rat(dt, tp, focus)
		return
	var act := ""
	var av = a.get("activity")
	if av != null:
		act = String(av)
	var alive: bool = a.alive
	var kind: String = a.kind
	# sleeping prisoners lie on their own bunk
	var on_bed := false
	if alive and act == "sleep" and kind == "prisoner":
		if _t - _bed_cache_t > 0.5 or _bed_cache_t < 0.0:
			_bed_cache_t = _t
			_bed = _find_bed(a)
		if not _bed.is_empty():
			on_bed = true
			tp = _bed.pos
	# eating prisoners sit on a canteen stool, facing the table
	_seated = false
	if glb and alive and act in ["eat", "program"] and kind == "prisoner" and a.path.is_empty():
		if _t - _seat_t > 1.0 or _seat_t < 0.0:
			_seat_t = _t
			_seat = _find_seat(a) if act == "eat" else _find_desk(a)
		if not _seat.is_empty():
			_seated = true
			tp = _seat.pos
	var lie_target := 1.0 if (not alive or act == "sleep") else 0.0
	var kneel_target := 1.0 if (alive and kind == "staff" and bool(a.get("hostage"))) else 0.0
	var cuff_target := 1.0 if (alive and (act == "restrained")) else 0.0
	var fight_target := 1.0 if (alive and (act == "fight" or act == "riot")) else 0.0
	# position smoothing (sim steps in coarse increments)
	var cur := Vector2(position.x, position.z)
	var goal := Vector2(tp.x, tp.z)
	if not _init_done or cur.distance_to(goal) > 6.0:
		position = Vector3(goal.x, tp.y, goal.y)
		_last_xz = goal
		_init_done = true
		if a.facing.length() > 0.1:
			_yaw = atan2(a.facing.x, a.facing.y)
	else:
		var k := 1.0 - exp(-dt * 11.0)
		var nxz := cur.lerp(goal, k)
		position = Vector3(nxz.x, lerpf(position.y, tp.y, 1.0 - exp(-dt * 8.0)), nxz.y)
	var moved := Vector2(position.x, position.z).distance_to(_last_xz)
	_last_xz = Vector2(position.x, position.z)
	_vspeed = lerpf(_vspeed, moved / maxf(dt, 0.0001), 1.0 - exp(-dt * 9.0))
	_phase += moved * 4.6
	# facing
	var want_yaw := _yaw
	if on_bed:
		want_yaw = _bed.yaw
	elif _seated:
		want_yaw = _seat.yaw
	elif alive and a.facing.length() > 0.1:
		want_yaw = atan2(a.facing.x, a.facing.y)
	_yaw = lerp_angle(_yaw, want_yaw, 1.0 - exp(-dt * 10.0))
	rotation.y = _yaw
	_pose(dt, lie_target, kneel_target, cuff_target, fight_target, alive)

func update_warden(dt: float, world_pos: Vector3, yaw: float, speed: float, dead: bool) -> void:
	_t += dt
	position = world_pos
	_yaw = yaw
	rotation.y = yaw
	_vspeed = lerpf(_vspeed, speed, 1.0 - exp(-dt * 12.0))
	_phase += speed * dt * 4.6
	_pose(dt, 1.0 if dead else 0.0, 0.0, 0.0, 0.0, not dead)

func _pose(dt: float, lie_t: float, kneel_t: float, cuff_t: float, fight_t: float, alive: bool) -> void:
	if glb:
		_pose_glb(dt, lie_t, alive)
		return
	_lie = move_toward(_lie, lie_t, dt * (4.0 if lie_t > _lie else 2.0))
	_kneel = move_toward(_kneel, kneel_t, dt * 3.0)
	_cuff = move_toward(_cuff, cuff_t, dt * 4.0)
	_fight = move_toward(_fight, fight_t, dt * 6.0)
	_stun_t = maxf(0.0, _stun_t - dt)
	_punch_t = maxf(0.0, _punch_t - dt)
	_aim_t = maxf(0.0, _aim_t - dt)
	_fight_t += dt * 9.0
	var upright := 1.0 - _lie
	var walk := clampf(_vspeed / 2.3, 0.0, 1.35) * upright * (1.0 - _kneel)
	var sw := sin(_phase) * 0.78 * walk
	var breathe := sin(_t * 2.2 + _seed) * 0.025
	var arm_l_x := -sw * 0.85 + breathe
	var arm_r_x := sw * 0.85 - breathe
	var arm_l_z := 0.04
	var arm_r_z := -0.04
	var leg_l_x := sw
	var leg_r_x := -sw
	# restrained: hands behind the back
	arm_l_x = lerpf(arm_l_x, 0.55, _cuff)
	arm_r_x = lerpf(arm_r_x, 0.55, _cuff)
	arm_l_z = lerpf(arm_l_z, -0.38, _cuff)
	arm_r_z = lerpf(arm_r_z, 0.38, _cuff)
	# fighting: alternate hooks
	if _fight > 0.01:
		var f1 := maxf(0.0, sin(_fight_t))
		var f2 := maxf(0.0, sin(_fight_t + PI))
		arm_l_x = lerpf(arm_l_x, -1.05 - 0.6 * f1, _fight)
		arm_r_x = lerpf(arm_r_x, -1.05 - 0.6 * f2, _fight)
		arm_l_z = lerpf(arm_l_z, -0.2, _fight)
		arm_r_z = lerpf(arm_r_z, 0.2, _fight)
	# kneeling hostage, hands up
	arm_l_x = lerpf(arm_l_x, -2.75, _kneel)
	arm_r_x = lerpf(arm_r_x, -2.75, _kneel)
	arm_l_z = lerpf(arm_l_z, -0.25, _kneel)
	arm_r_z = lerpf(arm_r_z, 0.25, _kneel)
	leg_l_x = lerpf(leg_l_x, 1.15, _kneel)
	leg_r_x = lerpf(leg_r_x, 1.15, _kneel)
	# lying: arms relaxed by the sides
	arm_l_z = lerpf(arm_l_z, 0.22, _lie)
	arm_r_z = lerpf(arm_r_z, -0.22, _lie)
	arm_l_x = lerpf(arm_l_x, 0.1, _lie)
	arm_r_x = lerpf(arm_r_x, 0.05, _lie)
	# warden actions
	if _punch_t > 0.0:
		var pk := sin((1.0 - _punch_t / 0.28) * PI)
		arm_r_x = lerpf(arm_r_x, -1.55, pk)
		arm_r_z = lerpf(arm_r_z, 0.1, pk)
	if _aim_t > 0.0:
		var ak := clampf(_aim_t * 6.0, 0.0, 1.0)
		arm_r_x = lerpf(arm_r_x, -1.5, ak)
		arm_r_z = lerpf(arm_r_z, 0.05, ak)
	# stun: violent jitter
	var jx := 0.0
	var jz := 0.0
	if _stun_t > 0.0:
		jx = sin(_t * 90.0) * 0.045
		jz = cos(_t * 77.0) * 0.045
		arm_l_x += sin(_t * 60.0) * 0.5
		arm_r_x += cos(_t * 55.0) * 0.5
	m_leg_l.rotation.x = leg_l_x
	m_leg_r.rotation.x = leg_r_x
	m_arm_l.rotation = Vector3(arm_l_x, 0.0, arm_l_z)
	m_arm_r.rotation = Vector3(arm_r_x, 0.0, arm_r_z)
	m_head.rotation.x = lerpf(0.0, 0.25, _cuff) + (sin(_t * 1.1 + _seed) * 0.03)
	var bob := absf(sin(_phase)) * 0.035 * walk
	var bow := 0.16 * _cuff + 0.12 * _fight
	model.rotation.x = lerpf(bow, -PI * 0.5, _lie)
	model.position = Vector3(jx, bob - 0.5 * _kneel + 0.14 * _lie, 0.8 * _lie + jz)
	# blood pool under the dead
	if not alive and _lie > 0.9:
		_show_blood()
	elif _blood:
		_blood.visible = false

func _show_blood() -> void:
	if _blood == null:
		if _blood_mesh == null:
			var cm := CylinderMesh.new()
			cm.top_radius = 0.5
			cm.bottom_radius = 0.5
			cm.height = 0.01
			cm.radial_segments = 14
			cm.rings = 1
			_blood_mesh = cm
		_blood = MeshInstance3D.new()
		_blood.mesh = _blood_mesh
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.32, 0.02, 0.02)
		bm.roughness = 0.25
		_blood.material_override = bm
		_blood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_blood)
	_blood.visible = true
	_blood.position = Vector3(0, 0.012, -0.1)
	var gs := minf(1.0, (_lie - 0.9) * 10.0 + 0.2)
	_blood.scale = Vector3(1.5 * gs, 1.0, 1.1 * gs)

func _find_bed(a) -> Dictionary:
	var map: PrisonMap = Game.map
	if map == null:
		return {}
	var room: Dictionary = map.rooms.get(int(a.get("cell_id")), {})
	if room.is_empty():
		return {}
	var beds: Array = map.find_object("bed", room)
	if beds.is_empty():
		beds = map.find_object("bed_rusty", room)
	if beds.is_empty():
		return {}
	if glb:
		# The Blender bunk lies along its local X; the Sleep animation lays the body along the character's Z
		# (head 0.55 m behind the origin, already at mattress height). Turn the body 90 deg onto the bunk and
		# shift it so the torso is centred on the mattress.
		var bp: Vector2i = beds[0]
		var byaw := Geo.object_yaw(map, bp)
		var c := Vector3((bp.x + 0.5) * S, 0.0, (bp.y + 0.5) * S) + Geo.bunk_offset(map, bp)
		return {"pos": c, "yaw": byaw - PI * 0.5}
	return Geo.bed_pose(map, beds[0])

func _find_seat(a) -> Dictionary:
	## The stool (one of four around the nearest table) this inmate uses; table.glb stools sit at r = 0.555 on +-X / +-Z.
	var map: PrisonMap = Game.map
	if map == null:
		return {}
	var best := Vector2i(-1, -1)
	var bd := 2.2
	for p in map.objects:
		if String(map.objects[p].type) == "table":
			var d: float = (Vector2(p) + Vector2(0.5, 0.5)).distance_to(a.pos)
			if d < bd:
				bd = d
				best = p
	if best.x < 0:
		return {}
	var centre := Vector3((best.x + 0.5) * S, 0.0, (best.y + 0.5) * S)
	var dirs := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	var d3: Vector3 = dirs[int(a.id) % 4]
	var seat := centre + d3 * 0.555
	var to_table := centre - seat
	return {"pos": seat, "yaw": atan2(to_table.x, to_table.z)}

func _find_desk(a) -> Dictionary:
	## In class: the nearest school desk (seat at local z -0.17, facing the desk's own direction).
	var map: PrisonMap = Game.map
	if map == null:
		return {}
	var r: Dictionary = map.room_at(a.tile())
	if r.is_empty():
		return {}
	var desks: Array = map.find_object("school_desk", r)
	if desks.is_empty():
		# chapel: sit on a bench (sitter faces the bench's front, +Z)
		var benches: Array = map.find_object("bench", r)
		if benches.is_empty():
			return {}
		var bp: Vector2i = benches[int(a.id) % benches.size()]
		var by := Geo.object_yaw(map, bp)
		var side := float(int(a.id) % 3 - 1) * 0.42
		return {"pos": Vector3((bp.x + 0.5) * S, 0.0, (bp.y + 0.5) * S) + Basis(Vector3.UP, by) * Vector3(side, 0, 0.01), "yaw": by}
	var p: Vector2i = desks[int(a.id) % desks.size()]
	var yaw := 0.0
	for q in map.find_object("chalkboard", r):
		var d := Vector2(q - p)
		yaw = atan2(d.x, d.y)
		break
	var c := Vector3((p.x + 0.5) * S, 0.0, (p.y + 0.5) * S)
	return {"pos": c + Basis(Vector3.UP, yaw) * Vector3(0, 0, -0.17), "yaw": yaw}

func _update_rat(dt: float, tp: Vector3, focus: Vector3) -> void:
	var cur := Vector2(position.x, position.z)
	var goal := Vector2(tp.x, tp.z)
	if not _init_done or cur.distance_to(goal) > 6.0:
		position = tp
		_last_xz = goal
		_init_done = true
	else:
		var nxz := cur.lerp(goal, 1.0 - exp(-dt * 12.0))
		position = Vector3(nxz.x, 0.0, nxz.y)
	var moved := Vector2(position.x, position.z).distance_to(_last_xz)
	_last_xz = Vector2(position.x, position.z)
	_vspeed = lerpf(_vspeed, moved / maxf(dt, 0.0001), 1.0 - exp(-dt * 9.0))
	_phase += moved * 22.0
	if agent.facing.length() > 0.1:
		_yaw = lerp_angle(_yaw, atan2(agent.facing.x, agent.facing.y), 1.0 - exp(-dt * 14.0))
	rotation.y = _yaw
	var run := clampf(_vspeed / 1.0, 0.0, 1.0)
	model.position.y = absf(sin(_phase)) * 0.02 * run
	model.rotation.y = sin(_phase * 0.5) * 0.12 * run
	model.rotation.z = (PI * 0.5 * 0.9) if not agent.alive else 0.0
	visible = position.distance_to(focus) < 40.0

# ------------------------------------------------------------------ labels
func update_labels(focus: Vector3, show_labels: bool) -> void:
	if agent == null or is_rat:
		return
	var d := position.distance_to(focus)
	var a = agent
	var top_y := 1.85 * height_scale * (1.0 - _lie) + 0.55 * _lie + 0.22
	var want_name := show_labels and d < 9.5 and not _shadow_only
	if want_name:
		var txt: String = a.display_name() if a.has_method("display_name") else String(a.name)
		if a.kind == "staff":
			txt = "%s\n%s" % [txt, a.title()]
		elif a.kind == "squatter":
			txt = "Squatter"
		if not a.alive:
			txt += "\n(dead)"
		if _name_label == null:
			_name_label = _make_label(0.00085, 30, 7)
			add_child(_name_label)
		if txt != _name_text:
			_name_text = txt
			_name_label.text = txt
		var fade := clampf((9.5 - d) / 4.0, 0.0, 1.0)
		var nc: Color = _name_col if a.alive else Color(0.7, 0.7, 0.7)
		_name_label.modulate = Color(nc.r, nc.g, nc.b, fade)
		_name_label.outline_modulate = Color(0, 0, 0, 0.95 * fade)
		_name_label.position = Vector3(0, top_y, 0)
		_name_label.visible = true
	elif _name_label:
		_name_label.visible = false
	var b := String(a.bubble)
	if b != "" and d < 20.0:
		if _bubble_label == null:
			_bubble_label = _make_label(0.001, 34, 10)
			_bubble_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_bubble_label.width = 520.0
			add_child(_bubble_label)
		if b != _bubble_text:
			_bubble_text = b
			_bubble_label.text = b
		_bubble_label.modulate = Color(1, 1, 1)
		_bubble_label.position = Vector3(0, top_y + (0.4 if want_name else 0.12), 0)
		_bubble_label.visible = true
	elif _bubble_label:
		_bubble_label.visible = false

func _make_label(px: float, fsize: int, outline: int) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = px
	l.font_size = fsize
	l.outline_size = outline
	l.outline_modulate = Color(0.0, 0.0, 0.0, 0.95)
	l.no_depth_test = false
	l.shaded = false
	l.double_sided = true
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.render_priority = 2
	l.outline_render_priority = 1
	return l
