extends SceneTree
## Drives the real UI with synthetic input: tool clicks on the map, save -> continue, game-over screen, and FPS.
##   godot --path . --script res://tests/input_test.gd -- <screenshot dir>

var Game: Node
var Data: Node
var main
var out_dir := "user://"
var fails := 0

func _initialize() -> void:
	_run()

func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))

func _screen_of(tile: Vector2i) -> Vector2:
	var world := (Vector2(tile) + Vector2(0.5, 0.5)) * 16.0
	return main.view.cam.get_canvas_transform() * world

func _mouse_move(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	root.push_input(e)

func _click(p: Vector2) -> void:
	_mouse_move(p)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = p
		e.global_position = p
		root.push_input(e)
		await process_frame

func _drag(a: Vector2, b: Vector2) -> void:
	_mouse_move(a)
	await process_frame
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = a
	e.global_position = a
	root.push_input(e)
	await process_frame
	_mouse_move(b)
	await process_frame
	e = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = b
	e.global_position = b
	root.push_input(e)
	await process_frame

func _run() -> void:
	Game = root.get_node("Game")
	Data = root.get_node("Data")
	root.get_node("Dialogue").force_off = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	seed(99)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.6).timeout
	main.start_new("Input Tester", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.5).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	main.view.cam.zoom = Vector2(2, 2)
	main.view.center_on_prison()
	await create_timer(0.3).timeout

	# 1. Clear tool: click a junk tile
	var junk := Vector2i(-1, -1)
	for p in Game.map.objects:
		if Data.OBJECTS[Game.map.objects[p].type].get("junk", false) and Game.map.objects[p].type == "bed_rusty":
			junk = p
			break
	Game.hire("worker")
	var before: int = Game.jobs.size()
	main.hud._tool("clear")
	await _click(_screen_of(junk))
	_check(Game.jobs.size() == before + 1, "clicking junk with the Clear tool queues a job (%d -> %d)" % [before, Game.jobs.size()])

	# 2. drag a rectangle over several tiles
	var a: Vector2i = Game.map.L(3, 7)
	var b: Vector2i = Game.map.L(20, 8)
	before = Game.jobs.size()
	main.hud._tool("clear")
	await _drag(_screen_of(a), _screen_of(b))
	print("      drag queued %d more job(s)" % (Game.jobs.size() - before))
	_check(Game.jobs.size() >= before, "drag with the Clear tool does not crash")

	# 3. build tool: place a bunk where one is needed (after clearing)
	for i in 6000:
		Game._step(0.5)
		if Game.jobs.is_empty():
			break
	var cell_bed: Vector2i = Game.map.L(3, 4)
	main.hud._tool("build_obj", {"obj": "bed"})
	await _click(_screen_of(cell_bed))
	var has_job := false
	for j in Game.jobs:
		if j.type == "build_obj" and j.pos == cell_bed:
			has_job = true
	_check(has_job, "Build tool queues a bunk job on a click (jobs=%d, money=%d)" % [Game.jobs.size(), Game.money])

	# 4. right-click cancels the tool
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	rc.position = Vector2(900, 500)
	root.push_input(rc)
	await process_frame
	_check(main.view.tool == "select", "right-click returns to the select tool")

	# 5. select an agent by clicking on him
	var worker = Game.staff_of("worker")[0]
	main.view.center_on_prison()
	await process_frame
	var wp: Vector2 = main.view.cam.get_canvas_transform() * (worker.pos * 16.0 + Vector2(0, -4))
	if wp.x > 400 and wp.x < 1550 and wp.y > 60 and wp.y < 700:
		await _click(wp)
		_check(main.view.selected == worker, "clicking a worker selects him")
		_check(main.hud._insp.visible and main.hud._insp.size.y > 100, "inspector opens with real height (%d px)" % main.hud._insp.size.y)
		await _shot("20_inspector_staff")
	else:
		print("      (worker off-screen at %s, selection check skipped)" % wp)

	# 6. keyboard speed keys
	var k := InputEventKey.new()
	k.keycode = KEY_3
	k.pressed = true
	root.push_input(k)
	await process_frame
	_check(Game.speed == 3, "key 3 sets 3x speed")
	Game.set_speed(1)

	# 7. save, return to title, Continue
	Game.save_game()
	var money_before: float = Game.money
	var day_before: int = Game.day
	main.toggle_menu()
	await process_frame
	main.toggle_menu()
	main.state = "title"
	main.hud.queue_free()
	main.hud = null
	main.view.active = false
	main.title.show()
	main.title._show_menu()
	await create_timer(0.3).timeout
	await _shot("21_title_with_continue")
	main._on_continue()
	await create_timer(0.8).timeout
	_check(main.state == "play" and main.hud != null, "Continue restores play state")
	_check(is_equal_approx(Game.money, money_before) and Game.day == day_before, "loaded money/day match (%d, day %d)" % [Game.money, Game.day])
	await _shot("22_after_continue")

	# 8. FPS with a populated prison
	for i in 30000:
		if Game.phase == "open":
			break
		Game._step(0.5)
	print("      (fps check on the restoration map)")
	main.view.cam.zoom = Vector2(2, 2)
	await create_timer(2.0).timeout
	print("      FPS at 1x: ", Engine.get_frames_per_second())
	Game.set_speed(3)
	await create_timer(2.0).timeout
	print("      FPS at 3x: ", Engine.get_frames_per_second())
	Game.set_speed(1)

	# 9. game over screen
	Game.end_game("The Warden is dead. (test)")
	await create_timer(0.5).timeout
	_check(main.state == "over", "game over state reached")
	_check(not Game.has_save(), "the hardcore save is deleted on death")
	await _shot("23_game_over")
	print("RESULT: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
