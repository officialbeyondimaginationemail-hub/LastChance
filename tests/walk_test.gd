extends SceneTree
## Walk-mode (3D) test.
##   Visual screenshots (opens a window briefly):
##     godot --path . --script res://tests/walk_test.gd
##   Optional args after "--":  shots=a,b,c  (subset of screenshot names)   live  (use a real simulated game)
##   Headless smoke test for CI (live sim, 120 frames, no errors expected):
##     godot --headless --path . --script res://tests/walk_test.gd -- headless
## Screenshots go to the scratchpad folder below.

const OUT := "C:/Users/crewd/AppData/Local/Temp/claude/s/556628099818/scratchpad/"
const S := 1.5

var Game: Node
var Brain: Node
var Data: Node
var PrisonerCls = null   # loaded at runtime: referencing Prisoner/Staff at compile time breaks under --script
var StaffCls = null
var ww = null
var smoke := false
var live := false
var junk := false        # keep the derelict restoration-phase prison (broken fixtures, rubble, damaged walls)
var walkers: Array = []
var _walk_t := 0.0
var _pris_ids := {}

func _initialize() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	Data = root.get_node("Data")
	PrisonerCls = load("res://scripts/core/prisoner.gd")
	StaffCls = load("res://scripts/core/staff.gd")
	var args := OS.get_cmdline_user_args()
	smoke = "headless" in args
	live = smoke or "live" in args
	seed(1234)
	_run.call_deferred()

func _run() -> void:
	var look: Dictionary = Agent.random_look()
	look.skin = Color("c68e63")
	look.hair = Color("1a1410")
	look.hair_style = 1
	look.beard = false
	Game.new_game("Tester", look)
	junk = "junk" in OS.get_cmdline_user_args()
	if live:
		_make_live_game()
	else:
		if not junk:
			_dress_prison()
		_populate()
	if not live:
		Game.total_min = 1440.0 + 12.0 * 60.0     # noon, so the first shots are in daylight
	var script = load("res://scripts/view3d/walk_world.gd")
	ww = script.new()
	root.add_child(ww)
	var t0 := Time.get_ticks_msec()
	ww.enter()
	print("enter() took %d ms; info %s" % [Time.get_ticks_msec() - t0, ww.debug_info()])
	ww.exit_requested.connect(func(): print("signal exit_requested"))
	ww.talk_requested.connect(func(p): print("signal talk_requested ", p.display_name()))
	ww.toast.connect(func(t): print("toast: ", t))
	if smoke:
		await _smoke()
		return
	await _shots()

# ------------------------------------------------------------------ smoke (CI)
func _smoke() -> void:
	# API edge cases first: leave() before/after enter, double enter, chat toggles
	ww.leave()
	ww.leave()
	assert(not ww.is_active())
	ww.set_chat_open(true)
	ww.enter()
	ww.enter()
	assert(ww.is_active())
	assert(Game.warden.mode3d == true)
	ww.set_chat_open(false)
	var errors := 0
	for i in 120:
		# keep the simulation running like the real host would
		for k in 2:
			if Game.running:
				Game._step(0.5)
		_press(KEY_TAB if i == 100 else KEY_NONE)
		if i == 20:
			ww.debug_place(Vector2(Game.map.L(10, 7)) + Vector2(0.5, 0.5), -PI * 0.5, 0.0, true)
		if i == 40:
			ww.set_chat_open(true)
		if i == 50:
			ww.set_chat_open(false)
		if i == 60:
			ww.debug_place(Vector2(Game.map.L(33, 8)) + Vector2(0.5, 0.5), 1.0, -0.3, false)
		await process_frame
	# structural map change while active must be picked up by the periodic rebuild check
	var v_before: int = ww._built_version
	Game.map.place_object(Game.map.L(20, 4), "tv")
	await create_timer(1.4).timeout
	print("rebuild on map change: built_version %d -> %d (map.version %d)" % [v_before, ww._built_version, Game.map.version])
	assert(ww._built_version == Game.map.version)
	ww.leave()
	assert(not ww.is_active())
	assert(Game.warden.mode3d == false)
	print("SMOKE OK: agents=%d active=%s mode3d=%s pos=%s" % [ww.debug_info().agents, ww.is_active(), Game.warden.mode3d, Game.warden.pos])
	quit(0)

func _press(k: int) -> void:
	if k == KEY_NONE:
		return
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	ww._input(ev)

# ------------------------------------------------------------------ screenshots
func _shots() -> void:
	var want: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shots="):
			want = a.substr(6).split(",")
	# debug: hide=warden,static,agents hides parts of the scene (to track down rendering oddities)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("hide="):
			for h in a.substr(5).split(","):
				match h:
					"warden": ww._warden_node.visible = false
					"static": ww._static_root.visible = false
					"agents": ww._agents_root.visible = false
					"vm": ww._vm_gun.get_parent().remove_child(ww._vm_gun)
	# warm up
	for i in 20:
		await process_frame
	var shots := [
		["fp_corridor", Vector2(10.5, 7.5), -PI * 0.5, 0.0, true],
		["tp_cellblock", Vector2(6.5, 7.5), 0.0, -0.05, false],
		["fp_cell", Vector2(12.5, 7.4), 0.0, 0.1, true],
		["tp_cell", Vector2(13.0, 5.2), 0.3, -0.1, false],
		["tp_yard", Vector2(33.5, 9.5), -PI * 0.5 + 0.9, -0.1, false],
		["tp_canteen", Vector2(6.5, 12.5), -PI * 0.5, -0.1, false],
		["tp_kitchen", Vector2(16.5, 13.5), 0.5, -0.1, false],
		["fp_shower", Vector2(24.5, 13.5), 0.0, 0.0, true],
		["tp_infirmary", Vector2(15.5, 22.5), -0.4, -0.1, false],
		["tp_office", Vector2(25.5, 22.0), PI * 0.5, -0.1, false],
		["tp_outside", Vector2(18.5, 33.0), 0.0, -0.1, false],
	]
	for s in shots:
		if not want.is_empty() and not want.has(s[0]):
			continue
		var tp: Vector2 = s[1]
		ww.debug_place(Vector2(Game.map.L(0, 0)) + tp, s[2], s[3], s[4])
		await _settle(14)
		_save(s[0])
	if want.is_empty() or want.has("prompt"):
		await _shot_prompt()
	if want.is_empty() or want.has("actions"):
		await _shot_actions()
	if want.is_empty() or want.has("poses"):
		await _shot_poses()
	if want.is_empty() or want.has("move"):
		await _move_test()
	if want.is_empty() or want.has("night"):
		await _shot_night()
	if want.is_empty() or want.has("perf"):
		await _perf()
	ww.leave()
	print("done")
	quit(0)

func _settle(frames: int) -> void:
	for i in frames:
		_animate_walkers(0.016)
		await process_frame
	await RenderingServer.frame_post_draw

func _save(nm: String) -> void:
	var img := root.get_texture().get_image()
	var path := OUT + "walk_" + nm + ("_junk" if junk else "") + ".png"
	var err := img.save_png(path)
	print("saved %s (%dx%d) err=%d" % [path, img.get_width(), img.get_height(), err])

func _shot_prompt() -> void:
	# stand 1.6 m from a prisoner in the yard and look at him
	var p = _pris_ids.get("target")
	if p == null:
		return
	var pos: Vector2 = p.pos + Vector2(0.0, 1.1)
	ww.debug_place(pos, 0.0, 0.0, true)
	await _settle(20)
	print("target found: ", ww.debug_target() != null)
	_save("prompt_fp")
	ww.debug_place(pos + Vector2(0.0, 0.0), 0.0, -0.08, false)
	await _settle(20)
	_save("prompt_tp")

func _shot_actions() -> void:
	var p = _pris_ids.get("target")
	if p == null:
		return
	var pos: Vector2 = p.pos + Vector2(0.0, 1.0)
	ww.debug_place(pos, 0.0, 0.0, false)
	await _settle(12)
	print("-- actions")
	for k in ["search", "intimidate", "restrain"]:
		print("  ", k, " -> ", ww.do_action(k))
		await _settle(10)
		await create_timer(0.4).timeout
	_save("action_toasts")
	print("  taze -> ", ww.do_action("taze"))
	await _settle(3)
	_save("action_taze")
	await create_timer(0.6).timeout
	print("  punch -> ", ww.do_action("punch"))
	await _settle(8)
	_save("action_punch")
	await create_timer(0.5).timeout
	# shoot: first press arms, second fires
	_press(KEY_B)
	await _settle(10)
	_save("action_shoot_armed")
	await _settle(30)
	_press(KEY_B)
	await _settle(2)
	_save("action_shoot_fire")
	await _settle(40)
	# talk
	_press(KEY_E)
	# take damage -> red vignette
	Game.warden["hp"] = 18.0
	await _settle(8)
	_save("low_hp")
	Game.warden["hp"] = 100.0
	# riot banner
	Game.riot["active"] = true
	await create_timer(0.45).timeout
	await _settle(4)
	_save("riot_banner")
	Game.riot["active"] = false
	# death overlay
	Game.warden["hp"] = 0.0
	await create_timer(1.2).timeout
	await _settle(4)
	_save("dead")
	Game.warden["hp"] = 100.0
	await create_timer(1.2).timeout
	await _settle(4)

func _shot_poses() -> void:
	# fighters
	ww.debug_place(Vector2(Game.map.L(35, 6)) + Vector2(0.5, 0.9), -PI * 0.5, -0.12, false)
	await _settle(30)
	_save("pose_fight")
	# hostage (kneeling, hands up) + restrained prisoner + corpse
	ww.debug_place(Vector2(Game.map.L(34, 10)) + Vector2(0.5, 0.5), PI + 0.5, -0.2, false)
	await _settle(30)
	_save("pose_hostage")
	# camera clipping: stand against a wall with the camera behind us inside the wall
	ww.debug_place(Vector2(Game.map.L(8, 8)) + Vector2(0.5, 0.78), 0.0, -0.05, false)
	await _settle(30)
	_save("camera_clip")

## Drive the real keyboard path: hold W (and sprint) into a wall and confirm collision + facing write-back.
func _move_test() -> void:
	ww.debug_place(Vector2(Game.map.L(8, 8)) + Vector2(0.5, 0.5), 0.0, 0.0, true)
	await _settle(5)
	var start: Vector2 = ww._pos
	_key(KEY_W, true)
	_key(KEY_SHIFT, true)
	var bad := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1500:
		await process_frame
		if ww._hits(ww._pos):
			bad += 1
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	var end: Vector2 = ww._pos
	print("MOVE: start %s end %s (walked north into the wall at y=9? tile row of corridor wall: %d) bad frames in wall: %d; Game.warden.pos=%s facing=%s" % [start, end, Game.map.L(0, 6).y, bad, Game.warden.pos, Game.warden.facing])
	# mouse look: feed relative motion while the mouse is captured
	var yaw0: float = ww._yaw
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(120, -60)
	Input.parse_input_event(mm)
	await process_frame
	print("MOUSE: captured=%s yaw %.3f -> %.3f pitch %.3f" % [Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, yaw0, ww._yaw, ww._pitch])
	# view toggle + help toggle via the real key handler
	var fp0: bool = ww.is_first_person()
	_press(KEY_V)
	print("V toggle: fp %s -> %s" % [fp0, ww.is_first_person()])
	_press(KEY_V)
	_press(KEY_ESCAPE)
	print("ESC: mouse mode now visible=%s" % (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE))
	_press(KEY_ESCAPE)
	# strafe + back
	_key(KEY_D, true)
	await create_timer(0.5).timeout
	_key(KEY_D, false)
	print("MOVE strafe end %s" % ww._pos)

func _key(k: int, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = down
	Input.parse_input_event(ev)

func _shot_night() -> void:
	Game.total_min = 1440.0 * 3.0 + 23.0 * 60.0
	ww.debug_place(Vector2(Game.map.L(33, 9)) + Vector2(0.5, 0.5), -PI * 0.5, -0.1, false)
	await _settle(20)
	await create_timer(0.7).timeout
	await _settle(10)
	_save("night_yard")
	ww.debug_place(Vector2(Game.map.L(10, 7)) + Vector2(0.5, 0.5), -PI * 0.5, 0.0, true)
	await _settle(12)
	_save("night_corridor")
	Game.total_min = 1440.0 * 3.0 + 18.0 * 60.0 + 20.0
	ww.debug_place(Vector2(Game.map.L(33, 9)) + Vector2(0.5, 0.5), 0.6, -0.1, false)
	await create_timer(0.7).timeout
	await _settle(12)
	_save("dusk_yard")
	Game.total_min = 1440.0 * 3.0 + 12.0 * 60.0

func _perf() -> void:
	ww.debug_place(Vector2(Game.map.L(33, 9)) + Vector2(0.5, 0.5), -PI * 0.5, -0.1, false)
	await _settle(30)
	var frames := 180
	var t0 := Time.get_ticks_usec()
	for i in frames:
		_animate_walkers(0.016)
		await process_frame
	var dt := float(Time.get_ticks_usec() - t0) / frames / 1000.0
	var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	print("PERF: avg frame %.2f ms (%.0f fps), fps counter %d, draw calls %d, primitives %d, agents %d" % [dt, 1000.0 / dt, Engine.get_frames_per_second(), dc, prims, ww.debug_info().agents])
	# inside a corridor too
	ww.debug_place(Vector2(Game.map.L(10, 7)) + Vector2(0.5, 0.5), -PI * 0.5, 0.0, true)
	await _settle(30)
	t0 = Time.get_ticks_usec()
	for i in frames:
		await process_frame
	dt = float(Time.get_ticks_usec() - t0) / frames / 1000.0
	dc = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("PERF corridor: avg frame %.2f ms (%.0f fps), draw calls %d" % [dt, 1000.0 / dt, dc])

# ------------------------------------------------------------------ staged game
func _dress_prison() -> void:
	var m = Game.map
	# replace restoration junk with working fixtures (keep a few broken things for the visual check)
	for p in m.objects.keys():
		var t: String = m.objects[p].type
		if t in ["bed_rusty", "toilet_broken", "stove_broken", "shower_broken"]:
			m.remove_object(p)
	for i in 9:
		var cx := 3 + 3 * i
		if i == 8:
			m.place_object(m.L(cx, 4), "bed_rusty")
			m.place_object(m.L(cx + 1, 4), "toilet_broken")
		else:
			m.place_object(m.L(cx, 4), "bed")
			m.place_object(m.L(cx + 1, 4), "toilet")
	for p in [Vector2i(5, 12), Vector2i(8, 12), Vector2i(5, 14), Vector2i(8, 14), Vector2i(11, 13)]:
		m.place_object(m.L(p.x, p.y), "table")
	m.place_object(m.L(15, 10), "stove")
	m.place_object(m.L(17, 10), "stove_broken")
	m.place_object(m.L(19, 10), "fridge")
	m.place_object(m.L(16, 14), "table")
	for x in [22, 24, 26]:
		m.place_object(m.L(x, 10), "shower")
	m.place_object(m.L(28, 10), "shower_broken")
	m.place_object(m.L(5, 21), "desk")
	m.place_object(m.L(22, 22), "desk")
	m.place_object(m.L(26, 20), "bookshelf")
	m.place_object(m.L(24, 20), "workbench")
	m.place_object(m.L(14, 21), "medbed")
	m.place_object(m.L(16, 21), "medbed")
	m.place_object(m.L(18, 23), "laundry")
	m.place_object(m.L(36, 6), "weights")
	m.place_object(m.L(35, 8), "weights")
	m.place_object(m.L(4, 22), "tv")
	m.place_object(m.L(9, 7), "phone")
	m.place_object(m.L(6, 8), "camera")
	m.place_object(m.L(28, 23), "generator")
	m.place_object(m.L(7, 22), "generator_broken")
	for p in [Vector2i(2, 12), Vector2i(29, 14), Vector2i(13, 14), Vector2i(2, 21)]:
		m.set_t(m.L(p.x, p.y), PrisonMap.T.WALL)
	m.rebuild_nav()

func _populate() -> void:
	var m = Game.map
	Game.phase = "open"
	Game.running = true
	# prisoners in cells
	var cells: Array = m.rooms_of_type("cell")
	cells.sort_custom(func(a, b): return a.id < b.id)
	var gi := 0
	for i in range(3, 8):
		var p = PrisonerCls.generate(1, Game.nid())
		p.security = i % 3
		var c: Dictionary = cells[i]
		p.cell_id = c.id
		c.occupant = p.id
		p.activity = "sleep" if i % 2 == 1 else "free"
		p.place(c.tiles[2])
		Game.prisoners[p.id] = p
	# canteen
	for i in 7:
		var p = PrisonerCls.generate(1, Game.nid())
		p.security = i % 3
		p.activity = "eat"
		p.place(m.L(4 + i, 11 + (i % 4)))
		p.facing = Vector2.DOWN if i % 2 == 0 else Vector2.UP
		Game.prisoners[p.id] = p
		if i == 2:
			p.say("Is this meatloaf?", 60.0)
	# yard
	for i in 9:
		var p = PrisonerCls.generate(2, Game.nid())
		p.security = i % 3
		p.activity = "yard"
		p.place(m.L(33 + (i % 5), 5 + (i / 5) * 4 + (i % 3)))
		p.facing = Vector2.from_angle(float(i))
		Game.prisoners[p.id] = p
		if i == 0:
			_pris_ids["target"] = p
			p.place(m.L(35, 9))
			p.gang = "cuervos"
			p.nickname = "Knuckles"
			p.security = 2
			p.facing = Vector2.DOWN
		if i == 1:
			p.gang = "kings"
	# two fighters
	var f1 = PrisonerCls.generate(2, Game.nid())
	var f2 = PrisonerCls.generate(2, Game.nid())
	for f in [f1, f2]:
		f.activity = "fight"
		f.security = 1
		Game.prisoners[f.id] = f
	f1.place(m.L(37, 6))
	f2.place(m.L(38, 6))
	f1.facing = Vector2.RIGHT
	f2.facing = Vector2.LEFT
	# restrained + dead + corridor walkers
	var r = PrisonerCls.generate(1, Game.nid())
	r.activity = "restrained"
	r.security = 2
	r.place(m.L(33, 12))
	Game.prisoners[r.id] = r
	var d = PrisonerCls.generate(1, Game.nid())
	d.activity = "dead"
	d.alive = false
	d.place(m.L(36, 13))
	Game.prisoners[d.id] = d
	for i in 3:
		var w = PrisonerCls.generate(1, Game.nid())
		w.security = i % 3
		w.activity = "free"
		w.place(m.L(5 + i * 2, 7 + (i % 2)))
		Game.prisoners[w.id] = w
		walkers.append(w)
	# staff
	var roles := ["guard", "guard", "guard", "cook", "janitor", "doctor", "worker"]
	var spots := [m.L(8, 8), m.L(34, 10), m.L(20, 7), m.L(16, 12), m.L(12, 8), m.L(17, 22), m.L(24, 21)]
	for i in roles.size():
		var s = StaffCls.generate(roles[i], Game.nid(), 1)
		if roles[i] == "guard":
			s.tier = [0, 3, 4][i]
		s.place(spots[i])
		s.facing = Vector2.from_angle(float(i) * 1.3)
		Game.staff[s.id] = s
	var h = StaffCls.generate("guard", Game.nid(), 1)
	h.hostage = true
	h.activity = "hostage"
	h.place(m.L(32, 13))
	Game.staff[h.id] = h
	# the warden starts in the corridor
	Game.warden["pos"] = Vector2(m.L(10, 7)) + Vector2(0.5, 0.5)
	Game.warden["facing"] = Vector2.RIGHT

func _animate_walkers(dt: float) -> void:
	_walk_t += dt
	var i := 0
	for w in walkers:
		var dir := 1.0 if int(_walk_t / 6.0 + i) % 2 == 0 else -1.0
		w.pos.x += dir * 1.2 * dt * 0.9
		w.facing = Vector2(dir, 0)
		w.moving = true
		i += 1

# ------------------------------------------------------------------ live (real simulation) game
func _make_live_game() -> void:
	for i in 3:
		Game.hire("worker")
	_run_until_jobs_done(1500)
	for p in Game.map.objects.keys():
		if Data.OBJECTS[Game.map.objects[p].type].get("junk", false):
			Game.add_job("clear", p)
	for y in PrisonMap.H:
		for x in PrisonMap.W:
			var t = Vector2i(x, y)
			if Game.map.get_t(t) == PrisonMap.T.WALL_DMG and Game.map.is_owned(t):
				Game.add_job("repair_wall", t)
	for a in Game.squatters:
		Game.add_job("evict", a.tile(), {"target": a.id})
	for p in Game.prisoners.values():
		if p.leftover:
			Game.add_job("evict", p.tile(), {"target": p.id})
	_run_until_jobs_done(6000)
	for i in 9:
		var cx = 3 + 3 * i
		Game.add_job("build_obj", Game.map.L(cx, 4), {"obj": "bed"})
		Game.add_job("build_obj", Game.map.L(cx + 1, 4), {"obj": "toilet"})
	Game.add_job("build_obj", Game.map.L(5, 12), {"obj": "table"})
	Game.add_job("build_obj", Game.map.L(9, 12), {"obj": "table"})
	Game.add_job("build_obj", Game.map.L(15, 10), {"obj": "stove"})
	Game.add_job("build_obj", Game.map.L(17, 10), {"obj": "fridge"})
	Game.add_job("build_obj", Game.map.L(22, 10), {"obj": "shower"})
	Game.add_job("build_obj", Game.map.L(24, 10), {"obj": "shower"})
	Game.add_job("build_obj", Game.map.L(5, 21), {"obj": "desk"})
	Game.add_job("build_obj", Game.map.L(22, 22), {"obj": "desk"})
	_run_until_jobs_done(6000)
	for i in 2:
		Game.hire("guard")
	Game.hire("cook")
	if not Game.restoration_complete():
		for it in Game.restoration_status():
			if not it.done:
				print("  restoration not done: ", it.text)
		# force the open phase anyway so there is something to look at
		Game.popup_choice("open_prison")
	else:
		Game.request_approval()
		Game.popup_choice("open_prison")
	Game.money += 6000
	Game.place_wing(9, 1, true)
	# let some days pass so prisoners arrive and wander
	var steps := 0
	while Game.running and steps < 14000 and (Game.prisoners.size() < 14 or steps < 4000):
		Game._step(0.5)
		steps += 1
		if not Game.intake_queue.is_empty():
			for p in Game.intake_queue.duplicate():
				var lvl = Game.ideal_security(p)
				if Game.stamp(p, lvl) != "":
					for alt in [1, 0, 2]:
						if Game.stamp(p, alt) == "":
							break
	print("live game ready: day %d, prisoners %d, staff %d, phase %s" % [Game.day, Game.prisoners.size(), Game.staff.size(), Game.phase])
	Game.delete_save()

func _run_until_jobs_done(max_steps: int) -> void:
	var n := 0
	while not Game.jobs.is_empty() and n < max_steps * 10:
		Game._step(0.5)
		n += 1
