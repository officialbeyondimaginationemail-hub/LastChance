extends SceneTree
## Drives 3D equipment, firing, the action/equipment wheels, door wheel, and the 2D wheels with real input events.
var Game: Node
var Brain: Node
var main
var w
var fails := 0
var out := "user://"

func _initialize() -> void:
	_run()

func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func _shot(n: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out.path_join(n + ".png"))

func _key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func _tap(code: int) -> void:
	_key(code, true)
	await process_frame
	_key(code, false)
	await process_frame

func _mouse(btn: int, down: bool, at := Vector2(800, 450)) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = down
	e.position = at
	e.global_position = at
	root.push_input(e)

func _move_mouse(at: Vector2) -> void:
	Input.warp_mouse(at)    # keep the real cursor in agreement (tests run in a visible window)
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	root.push_input(e)

func _click(at := Vector2(800, 450)) -> void:
	_mouse(MOUSE_BUTTON_LEFT, true, at)
	await process_frame
	_mouse(MOUSE_BUTTON_LEFT, false, at)
	await process_frame

func _wedge(i: int, n: int, centre: Vector2) -> Vector2:
	var a := -PI * 0.5 + i * TAU / n
	return centre + Vector2(cos(a), sin(a)) * 112.0

func _face(p) -> void:
	## Stand 1.3 tiles south of p, looking at him.
	var stand: Vector2 = p.pos + Vector2(0, 1.25)
	w.debug_place(stand, 0.0, -0.08, false)

func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	seed(9)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Combat Tester", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	Game.money = 50000
	Game.place_wing(9, 1, true)
	var ps := []
	for i in 6:
		var p = Game._queue_arrival(0, false)
		if Game.stamp(p, 1) == "":
			ps.append(p)
	Game.total_min = 1440.0 + 13.5 * 60.0
	for i in 60:
		Game._step(0.5)
	Game.set_speed(1)
	main.toggle_walk()
	await create_timer(0.6).timeout
	w = main.walk
	w.toast.connect(func(t): print("      TOAST: ", t))
	_check(w.is_active(), "walk mode active")
	_check(w._hud.hotbar.slots.size() == 6, "hotbar shows 6 equipment slots")
	# --- number key equips the baton
	await _tap(KEY_2)
	_check(w._equip == "baton", "key 2 equips the baton (equip=%s)" % w._equip)
	# --- freeze a target in place: restrain-free, stand him still
	var tgt = ps[0]
	# a quiet stage: everyone else freezes in their cell, the target stands in the open canteen
	var stage: Dictionary = Game.map.rooms_of_type("canteen")[0]
	var sc := Vector2.ZERO
	for tt in stage.tiles:
		sc += Vector2(tt) + Vector2(0.5, 0.5)
	sc /= stage.tiles.size()
	for q in ps:
		q.path.clear()
		q.think_cd = 99999.0
		if q != tgt and q != ps[1]:
			var cell: Dictionary = Game.map.rooms.get(q.cell_id, {})
			if not cell.is_empty():
				q.place(cell.tiles[0])
				q.activity = "locked"
	tgt.place(Game.map.nearest_walkable(Vector2i(sc)))
	tgt.pos = Vector2(tgt.tile()) + Vector2(0.5, 0.5)
	tgt.path.clear()
	tgt.activity = "free"
	tgt.think_cd = 999.0
	_face(tgt)
	await create_timer(0.5).timeout
	print("      DEBUG warden pos=%s yaw=%.2f | tgt pos=%s act=%s alive=%s | target=%s staff_target=%s dead=%s chat=%s" % [w._pos, w._yaw, tgt.pos, tgt.activity, tgt.alive, w._target, w._staff_target, w._dead, w._chat_open])
	_check(w._target != null, "a prisoner is targeted in front of the warden")
	if w._target != null:
		tgt = w._target
		tgt.path.clear()
		tgt.think_cd = 999.0
	var hp0: float = tgt.health
	w._equip_t = 0.0
	w._use_cd = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _click()
	await create_timer(0.2).timeout
	_check(tgt.health < hp0, "LMB with the baton hits him (%.0f -> %.0f)" % [hp0, tgt.health])
	await _shot("70_baton_tp")
	# --- hold E: action wheel opens; click 'Pat down' wedge
	tgt.health = 100.0
	tgt.activity = "free"
	_face(tgt)
	await create_timer(0.3).timeout
	if w._target != null:
		tgt = w._target
	tgt.contraband = ["shiv"]
	_key(KEY_E, true)
	await create_timer(0.45).timeout
	_check(w._hud.wheel.is_open() and w._wheel_kind == "action", "holding E opens the action wheel")
	await _shot("71_action_wheel")
	var c: Vector2 = w._hud.wheel.centre
	var n: int = w._hud.wheel.items.size()
	_move_mouse(_wedge(1, n, c))
	await process_frame
	await _click(_wedge(1, n, c))
	_key(KEY_E, false)
	await create_timer(0.2).timeout
	_check(tgt.contraband.is_empty(), "choosing 'Pat down' on the wheel searches him (contraband=%s)" % str(tgt.contraband))
	_check(not w._hud.wheel.is_open(), "wheel closes after choosing")
	# --- quick tap E opens chat
	await _tap(KEY_E)
	await create_timer(0.3).timeout
	_check(main.hud.chat.visible, "tapping E talks to him (chat open)")
	main.hud.chat.close()
	await create_timer(0.2).timeout
	# --- Q wheel: choose the pistol
	_key(KEY_Q, true)
	await create_timer(0.2).timeout
	_check(w._hud.wheel.is_open() and w._wheel_kind == "equip", "Q opens the equipment wheel")
	await _shot("72_equip_wheel")
	c = w._hud.wheel.centre
	await process_frame
	_move_mouse(_wedge(4, 6, c) + Vector2(3, 3))
	await process_frame
	_move_mouse(_wedge(4, 6, c))
	await process_frame
	print("      DEBUG equip wheel: centre=%s wedge=%s last_mouse=%s hovered=%d" % [c, _wedge(4, 6, c), w._hud.wheel._last_mouse, w._hud.wheel.hovered])
	_key(KEY_Q, false)
	await create_timer(0.3).timeout
	_check(w._equip == "pistol", "releasing Q over the pistol equips it (equip=%s)" % w._equip)
	# --- first person, aim, fire at the target
	w._fp = true
	w._apply_view_mode()
	_face(tgt)
	w._fp = true
	w._apply_view_mode()
	w._pitch = -0.12
	await create_timer(0.4).timeout
	if w._target != null:
		tgt = w._target
		tgt.path.clear()
		tgt.think_cd = 999.0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_mouse(MOUSE_BUTTON_RIGHT, true)
	await create_timer(0.35).timeout
	_check(w._aiming, "RMB aims the pistol")
	await _shot("73_fp_pistol_aim")
	var ammo0 := int(Game.warden.ammo)
	w._equip_t = 0.0
	w._use_cd = 0.0
	await _click()
	await create_timer(0.1).timeout
	await _shot("74_fp_pistol_fire")
	_check(int(Game.warden.ammo) == ammo0 - 1, "firing uses a round (%d -> %d)" % [ammo0, int(Game.warden.ammo)])
	print("      target after shot: alive=%s health=%.0f activity=%s" % [tgt.alive, tgt.health, tgt.activity])
	_check(not tgt.alive or tgt.health < 100.0, "the shot hits the prisoner")
	var cowering := 0
	for q in Game.prisoners.values():
		if q.alive and q.activity == "cower":
			cowering += 1
	_check(cowering > 0, "nearby inmates drop and cover after the gunshot (%d cowering)" % cowering)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	# --- reload
	await _tap(KEY_R)
	await create_timer(1.6).timeout
	_check(int(Game.warden.ammo) == 15, "R reloads the magazine (ammo=%d, mags=%d)" % [int(Game.warden.ammo), int(Game.warden.mags)])
	# --- taser on another prisoner
	var t2 = ps[1]
	# the first target goes back to his cell so he can't wander through the shot
	var tcell: Dictionary = Game.map.rooms.get(tgt.cell_id, {})
	if not tcell.is_empty():
		tgt.place(tcell.tiles[0])
	tgt.path.clear()
	tgt.activity = "locked"
	tgt.think_cd = 99999.0
	t2.path.clear()
	t2.activity = "free"
	t2.think_cd = 999.0
	# open ground for the shot: the middle of the canteen, away from walls and doors
	var can: Dictionary = Game.map.rooms_of_type("canteen")[0]
	var cc := Vector2.ZERO
	for tt in can.tiles:
		cc += Vector2(tt) + Vector2(0.5, 0.5)
	cc /= can.tiles.size()
	t2.place(Game.map.nearest_walkable(Vector2i(cc)))
	t2.pos = Vector2(t2.tile()) + Vector2(0.5, 0.5)
	await _tap(KEY_4)
	_check(w._equip == "taser", "key 4 equips the taser")
	_face(t2)
	w._fp = true
	w._apply_view_mode()
	w._pitch = -0.1
	await create_timer(0.45).timeout
	if w._target != null:
		t2 = w._target
	w._equip_t = 0.0
	w._use_cd = 0.0
	var vc: Vector2 = w.get_viewport().get_visible_rect().size * 0.5
	var ro: Vector3 = w._cam.project_ray_origin(vc)
	var rd: Vector3 = w._cam.project_ray_normal(vc)
	var tn = w._nodes.get(t2.id)
	print("      DEBUG ray o=%s d=%s fp=%s | t2 sim=%s node=%s | hit=%s" % [ro, rd, w._fp, t2.pos * 1.5, tn.position if tn else null, w._ray_hit(7.5).keys()])
	var ch0 := int(Game.warden.charges)
	await _click()
	await create_timer(0.15).timeout
	await _shot("75_fp_taser")
	_check(int(Game.warden.charges) == ch0 - 1, "taser uses a cartridge")
	_check(t2.activity == "restrained", "tased prisoner is restrained (activity=%s)" % t2.activity)
	# --- flashlight
	await _tap(KEY_6)
	w._equip_t = 0.0
	w._use_cd = 0.0
	await _click()
	await create_timer(0.1).timeout
	_check(w._light_on and w._flashlight.visible, "flashlight turns on")
	# --- door wheel: face the canteen door and lock it
	w._fp = false
	w._apply_view_mode()
	var door: Vector2i = Game.map.L(7, 9)
	w.debug_place(Vector2(door) + Vector2(0.5, -0.9), PI, -0.05, false)
	await create_timer(0.4).timeout
	_key(KEY_E, true)
	await create_timer(0.45).timeout
	_check(w._hud.wheel.is_open() and w._door_target == door, "holding E at a door opens the door wheel")
	await _shot("76_door_wheel")
	c = w._hud.wheel.centre
	await _click(_wedge(0, 3, c))
	_key(KEY_E, false)
	await create_timer(0.2).timeout
	_check(Game.map.door_locked(door) and Game.map.doors[door].mode == "locked", "choosing Lock locks the door")
	await _tap(KEY_E)
	_check(not Game.map.door_locked(door), "tapping E at a locked door unlocks it")
	# --- leave, 2D wheels
	main.toggle_walk()
	await create_timer(0.4).timeout
	var p3 = ps[2]
	main.view.focus_tile(p3.tile())
	main.view.cam.zoom = Vector2(3, 3)
	p3.path.clear()
	p3.think_cd = 999.0
	await create_timer(0.3).timeout
	var sp: Vector2 = main.view.get_canvas_transform() * (p3.pos * 16.0 + Vector2(0, -4))
	_mouse(MOUSE_BUTTON_RIGHT, true, sp)
	await process_frame
	_mouse(MOUSE_BUTTON_RIGHT, false, sp)
	await create_timer(0.25).timeout
	_check(main.hud.wheel.is_open(), "right-clicking a prisoner in 2D opens his wheel")
	await _shot("77_2d_prisoner_wheel")
	main.hud.wheel.close()
	var em := Vector2(1000, 600)
	main.view.set_tool("select")
	main.hud.open_tool_wheel(em)
	await create_timer(0.25).timeout
	_check(main.hud.wheel.is_open(), "tool wheel opens")
	await _shot("78_2d_tool_wheel")
	c = main.hud.wheel.centre
	await _click(_wedge(1, main.hud.wheel.items.size(), c))
	_check(main.view.tool == "clear", "picking Clear on the tool wheel selects the clear tool (tool=%s)" % main.view.tool)
	print("RESULT: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
