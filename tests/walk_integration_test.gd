extends SceneTree
## Tests the seam between main.gd and the 3D walk module: enter/leave, movement, chat from 3D, TAB handling, state sync.
##   godot --path . --script res://tests/walk_integration_test.gd -- <screenshot dir>
var Game: Node
var Dialogue: Node
var main
var fails := 0
var out_dir := "user://"

func _initialize() -> void:
	_run()

func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func _key(code: int, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)

func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))

func _run() -> void:
	Game = root.get_node("Game")
	Dialogue = root.get_node("Dialogue")
	Dialogue.force_off = true
	if OS.get_cmdline_user_args().size() > 0:
		out_dir = OS.get_cmdline_user_args()[0]
	seed(21)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Walker", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	Game.money = 50000
	Game.place_wing(9, 1, true)
	var someone = null
	for i in 8:
		var p = Game._queue_arrival(1, false)
		if Game.stamp(p, 1) == "":
			someone = p
	for i in 400:
		Game._step(0.5)
	_check(someone != null, "set up a populated prison (pop=%d)" % Game.population())

	# 1. enter via the real toggle
	main.toggle_walk()
	await create_timer(0.8).timeout
	_check(main.in_walk, "toggle_walk enters walk mode")
	_check(main.walk != null and main.walk.is_active(), "WalkWorld reports active")
	_check(bool(Game.warden.mode3d), "Game.warden.mode3d is set")
	_check(not main.view.visible, "2D view is hidden in 3D")
	_check(not main.hud._side_panel.visible, "management side panel hidden in 3D")
	await _shot("50_walk_enter")

	# 2. walk forward with W for a second
	var before: Vector2 = Game.warden.pos
	_key(KEY_W, true)
	await create_timer(1.0).timeout
	_key(KEY_W, false)
	var moved: float = before.distance_to(Game.warden.pos)
	_check(moved > 0.5, "W moves the warden and syncs Game.warden.pos (moved %.2f tiles)" % moved)

	# 3. the sim keeps running while walking
	var t0: float = Game.total_min
	Game.set_speed(3)
	await create_timer(1.0).timeout
	_check(Game.total_min > t0 + 1.0, "game clock advances during walk mode (%.1f min)" % (Game.total_min - t0))
	Game.set_speed(1)

	# 4. chat opened from 3D
	main.open_chat(someone)
	await create_timer(0.4).timeout
	_check(main.hud.chat.visible, "chat window opens over 3D")
	await _shot("51_walk_chat")
	main.hud.chat.close()
	await create_timer(0.2).timeout
	_check(not main.hud.chat.visible, "chat closes")

	# 5. TAB leaves 3D exactly once (no bounce back in)
	_key(KEY_TAB, true)
	_key(KEY_TAB, false)
	await create_timer(0.8).timeout
	_check(not main.in_walk, "TAB leaves walk mode and stays out (in_walk=%s)" % main.in_walk)
	_check(main.view.visible and main.view.active, "2D view is back")
	_check(not bool(Game.warden.mode3d), "Game.warden.mode3d cleared")
	_check(main.hud._side_panel.visible, "management panels restored")

	# 6. goto a prisoner from the inspector button path
	main.goto_prisoner(someone)
	await create_timer(0.6).timeout
	_check(main.in_walk, "goto_prisoner enters 3D")
	var d: float = Game.warden.pos.distance_to(someone.pos)
	_check(d < 4.0, "warden placed near the prisoner (%.1f tiles)" % d)
	await _shot("52_walk_goto")
	main.walk.exit_requested.emit()
	await create_timer(0.4).timeout
	_check(not main.in_walk, "exit_requested leaves 3D")

	# 7. re-enter after a map change (rebuild path)
	Game.map.place_object(Game.map.L(34, 8), "weights")
	Game.map.version += 1
	main.toggle_walk()
	await create_timer(0.6).timeout
	_check(main.in_walk, "re-entering after a map change works")
	main.toggle_walk()
	await create_timer(0.3).timeout
	print("RESULT: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
