extends SceneTree
## Model verification for assets/models/*.glb (no autoloads needed).
##   godot --path . --script res://tests/model_test.gd -- <out_dir>
## Loads every model, checks character animation/mesh/material names, recolours materials at
## runtime, attaches the pistol to WeaponSocket and saves screenshots to <out_dir>.

const M := "res://assets/models/"
const REQUIRED_ANIMS := ["Idle", "Walk", "Run", "Punch", "BatonSwing", "AimPistol", "Taze", "Fight",
	"Restrained", "Hostage", "Cower", "Sit", "Sleep", "Dead", "Hit"]
const REQUIRED_MESHES := ["Body", "Eyes", "Outfit_Jumpsuit", "Outfit_Uniform", "Outfit_Suit", "Outfit_Coat",
	"Outfit_Rags", "Shoes", "Hair_Buzz", "Hair_Short", "Hair_Long", "Hair_Afro", "Beard", "Cap"]
const VARIANTS := ["Outfit_Jumpsuit", "Outfit_Uniform", "Outfit_Suit", "Outfit_Coat", "Outfit_Rags",
	"Hair_Buzz", "Hair_Short", "Hair_Long", "Hair_Afro", "Beard", "Cap"]
const PROPS := ["bunk", "toilet", "table", "desk", "shower", "stove", "fridge", "medbed", "generator", "tv",
	"workbench", "bookshelf", "weights", "laundry", "camera", "phone", "bunk_rusty", "toilet_broken",
	"debris", "server", "crt", "generator_broken", "shower_broken", "stove_broken", "camera_broken",
	"rat_nest", "rat", "pistol", "taser", "baton", "cuffs", "radio", "flashlight"]

var out_dir := "user://"
var failures: Array[String] = []
var stage: Node3D
var cam: Camera3D


func _initialize() -> void:
	_run()


func _fail(msg: String) -> void:
	failures.append(msg)
	printerr("FAIL: ", msg)


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	var img := root.get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("shot -> ", path, "  ", img.get_size())


func _load(name: String) -> Node3D:
	var ps = load(M + name + ".glb")
	if ps == null:
		_fail("cannot load " + name)
		return Node3D.new()
	return ps.instantiate()


func _anim_player(n: Node) -> AnimationPlayer:
	var l := n.find_children("*", "AnimationPlayer", true, false)
	return l[0] if l.size() > 0 else null


func _meshes(n: Node) -> Array:
	return n.find_children("*", "MeshInstance3D", true, false)


func _setup_char(c: Node3D, show: Array, colors: Dictionary) -> void:
	for mi in _meshes(c):
		if mi.name in VARIANTS:
			mi.visible = mi.name in show
		var mesh: Mesh = mi.mesh
		for s in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(s)
			if mat == null:
				continue
			var key: String = mat.resource_name
			if colors.has(key):
				var dup: StandardMaterial3D = mat.duplicate()
				dup.albedo_color = colors[key]
				mi.set_surface_override_material(s, dup)


func _env() -> void:
	stage = Node3D.new()
	root.add_child(stage)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.36, 0.38, 0.41)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.72)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	we.environment = env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	stage.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 150, 0)
	fill.light_energy = 0.35
	stage.add_child(fill)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.45, 0.45, 0.46)
	fm.roughness = 0.9
	floor.material_override = fm
	stage.add_child(floor)
	cam = Camera3D.new()
	cam.fov = 40
	stage.add_child(cam)
	cam.current = true


func _look(from: Vector3, at: Vector3, fov := 40.0) -> void:
	cam.fov = fov
	cam.global_position = from
	cam.look_at(at, Vector3.UP)


func _clear(nodes: Array) -> void:
	for n in nodes:
		n.queue_free()
	await process_frame


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	_env()

	# ---------------------------------------------------------------- character checks
	var ch := _load("character")
	stage.add_child(ch)
	var ap := _anim_player(ch)
	if ap == null:
		_fail("character has no AnimationPlayer")
	else:
		var names := ap.get_animation_list()
		print("character animations: ", names)
		for a in REQUIRED_ANIMS:
			if not ap.has_animation(a):
				_fail("missing animation " + a)
			else:
				var an := ap.get_animation(a)
				print("  %-11s %.3fs loop=%d tracks=%d" % [a, an.length, an.loop_mode, an.get_track_count()])
	var mesh_names := []
	for mi in _meshes(ch):
		mesh_names.append(mi.name)
		var mats := []
		var tris := 0
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(s)
			var vc := false
			if m is BaseMaterial3D:
				vc = m.vertex_color_use_as_albedo
			mats.append("%s%s" % [m.resource_name if m else "<none>", "(vcol)" if vc else ""])
			tris += mi.mesh.surface_get_array_index_len(s) / 3
		print("  mesh %-16s tris %5d  materials %s  skin=%s" % [mi.name, tris, mats, mi.skin != null])
	for n in REQUIRED_MESHES:
		if not n in mesh_names:
			_fail("missing mesh " + n)
	var skel: Skeleton3D = ch.find_children("*", "Skeleton3D", true, false)[0]
	var bones := []
	for i in skel.get_bone_count():
		bones.append(skel.get_bone_name(i))
	print("bones: ", bones)
	if skel.find_bone("WeaponSocket") < 0:
		_fail("no WeaponSocket bone")
	# facing check: eyes must be in front (+Z) of the head bone
	var eyes: MeshInstance3D = ch.find_child("Eyes", true, false)
	var head_pos: Vector3 = skel.get_bone_global_rest(skel.find_bone("Head")).origin
	var eye_c: Vector3 = eyes.mesh.get_aabb().get_center()
	print("facing check: eyes z=%.3f head z=%.3f -> front is +Z: %s" % [eye_c.z, head_pos.z, eye_c.z > head_pos.z])
	ch.queue_free()
	await process_frame

	# ---------------------------------------------------------------- lineup
	var looks := [
		[["Outfit_Jumpsuit", "Hair_Short"], {"Skin": Color("c68e6a"), "Hair": Color("2b1a10"), "Cloth": Color("e0661a"), "ClothAccent": Color("dddddd")}],
		[["Outfit_Uniform", "Cap", "Hair_Buzz"], {"Skin": Color("8d5a3b"), "Hair": Color("111111"), "Cloth": Color("7d9ac0"), "ClothAccent": Color("1c2538"), "CapCloth": Color("1c2538")}],
		[["Outfit_Suit", "Hair_Short"], {"Skin": Color("e8c3a6"), "Hair": Color("9a9590"), "Cloth": Color("26272c"), "ClothAccent": Color("eeeeee")}],
		[["Outfit_Coat", "Hair_Long"], {"Skin": Color("d7a27c"), "Hair": Color("6b4423"), "Cloth": Color("ececea"), "ClothAccent": Color("333338")}],
		[["Outfit_Rags", "Hair_Afro", "Beard"], {"Skin": Color("5c3a26"), "Hair": Color("0d0b0a"), "Cloth": Color("4a5040"), "ClothAccent": Color("3a3631")}],
		[["Outfit_Jumpsuit", "Hair_Buzz", "Beard"], {"Skin": Color("b07850"), "Hair": Color("3a2a1a"), "Cloth": Color("3d6fb0"), "ClothAccent": Color("eeeeee")}],
		[["Outfit_Jumpsuit", "Hair_Afro"], {"Skin": Color("3f2a1e"), "Hair": Color("0a0908"), "Cloth": Color("e0661a"), "ClothAccent": Color("dddddd")}],
	]
	var lineup := []
	for i in looks.size():
		var c := _load("character")
		stage.add_child(c)
		c.position = Vector3((i - (looks.size() - 1) / 2.0) * 0.95, 0, 0)
		_setup_char(c, looks[i][0], looks[i][1])
		var p := _anim_player(c)
		p.play("Idle")
		p.seek(0.3 * i, true)
		lineup.append(c)
	_look(Vector3(0.0, 1.5, 7.6), Vector3(0, 0.95, 0), 40)
	await _shot("01_lineup")
	_look(Vector3(-2.3, 1.62, 1.3), Vector3(-2.85, 1.55, 0), 30)
	await _shot("01b_lineup_faces_left")
	_look(Vector3(1.0, 1.62, 1.3), Vector3(0.95, 1.55, 0), 30)
	await _shot("01c_lineup_faces_right")
	await _clear(lineup)

	# ---------------------------------------------------------------- walk + aim
	var w := _load("character")
	stage.add_child(w)
	_setup_char(w, ["Outfit_Jumpsuit", "Hair_Short"], {"Skin": Color("c68e6a"), "Cloth": Color("e0661a")})
	var wp := _anim_player(w)
	wp.play("Walk")
	wp.seek(0.3, true)
	wp.pause()
	var a := _load("character")
	stage.add_child(a)
	a.position = Vector3(1.4, 0, 0)
	_setup_char(a, ["Outfit_Uniform", "Cap", "Hair_Buzz"], {"Skin": Color("8d5a3b"), "Cloth": Color("7d9ac0"), "ClothAccent": Color("1c2538"), "CapCloth": Color("1c2538")})
	var app := _anim_player(a)
	app.play("AimPistol")
	var sk: Skeleton3D = a.find_children("*", "Skeleton3D", true, false)[0]
	var att := BoneAttachment3D.new()
	att.bone_name = "WeaponSocket"
	sk.add_child(att)
	var pistol := _load("pistol")
	att.add_child(pistol)
	var muzzle := pistol.find_child("Muzzle", true, false)
	print("pistol muzzle node: ", muzzle != null)
	_look(Vector3(-2.6, 1.3, 2.6), Vector3(0.6, 1.0, 0), 38)
	await _shot("02_walk_and_aim")
	_look(Vector3(2.6, 1.6, -1.2), Vector3(1.3, 1.45, 0.3), 30)
	await _shot("03_aim_closeup")
	_look(Vector3(-2.5, 1.0, 0.0), Vector3(0, 0.9, 0), 40)
	await _shot("04_walk_side")
	if muzzle:
		print("muzzle global ", muzzle.global_position, " (should be in front (+Z) of the shooter at ~eye height)")
	await _clear([w, a])

	# ---------------------------------------------------------------- doors
	var doors := []
	var fr := _load("door_cell_frame"); stage.add_child(fr); fr.position = Vector3(-2.2, 0, 0); doors.append(fr)
	var dc := _load("door_cell"); stage.add_child(dc); dc.position = Vector3(-2.2 + 0.65, 0, 0); doors.append(dc)
	var sf := _load("door_frame"); stage.add_child(sf); sf.position = Vector3(0, 0, 0); doors.append(sf)
	var sd := _load("door_security"); stage.add_child(sd); sd.position = Vector3(-0.65, 0, 0); sd.rotation_degrees = Vector3(0, -55, 0); doors.append(sd)
	var g := _load("gate"); stage.add_child(g); g.position = Vector3(2.2, 0, 0); doors.append(g)
	_look(Vector3(0, 2.0, 6.2), Vector3(0, 1.4, 0), 45)
	await _shot("05_doors")
	await _clear(doors)

	# ---------------------------------------------------------------- props grid
	var items := []
	var cols := 9
	for i in PROPS.size():
		var p := _load(PROPS[i])
		stage.add_child(p)
		var r := i / cols
		var c2 := i % cols
		var pos := Vector3((c2 - (cols - 1) / 2.0) * 2.0, 0, -r * 2.6)
		if PROPS[i] in ["camera", "camera_broken"]:
			pos.y = 1.6
		if PROPS[i] in ["pistol", "taser", "baton", "cuffs", "radio", "flashlight", "rat"]:
			p.scale = Vector3(3, 3, 3)
		p.position = pos
		var lb := Label3D.new()
		lb.text = PROPS[i]
		lb.font_size = 48
		lb.position = pos + Vector3(0, 0.05, 0.85)
		lb.rotation_degrees = Vector3(-60, 0, 0)
		stage.add_child(lb)
		items.append(p)
		items.append(lb)
	_look(Vector3(0, 6.5, 6.5), Vector3(0, 0.3, -3.2), 62)
	await _shot("06_props_grid")
	_look(Vector3(-4.0, 2.2, 3.0), Vector3(-4.0, 0.6, -0.5), 50)
	await _shot("07_props_close_a")
	_look(Vector3(4.0, 2.2, 3.0), Vector3(4.0, 0.6, -0.5), 50)
	await _shot("07_props_close_b")
	_look(Vector3(0.0, 2.4, 0.4), Vector3(0.0, 0.6, -3.4), 55)
	await _shot("07_props_close_c")
	await _clear(items)

	print("FAILURES: ", failures.size())
	for f in failures:
		print("  ", f)
	quit(1 if failures.size() > 0 else 0)
