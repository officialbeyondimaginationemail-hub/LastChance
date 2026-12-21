extends SceneTree
## Build guidance: room labels on a fresh game, then a Bunk placement ghost over a valid cell and an invalid room.
var Game: Node
var main
var fails := 0
func _initialize() -> void:
	_run()
func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
func _hover_tile(view, t: Vector2i) -> void:
	var world := (Vector2(t) + Vector2(0.5, 0.5)) * 16.0
	var screen: Vector2 = view.get_canvas_transform() * world
	root.warp_mouse(screen)
	await process_frame
	await process_frame
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var out := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Guide", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.5).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	var view = main.view
	await create_timer(0.3).timeout
	root.get_texture().get_image().save_png(out.path_join("guide_labels.png"))
	var mp = Game.map
	var cell_t := Vector2i(-1, -1)
	var bad_t := Vector2i(-1, -1)
	for rid in mp.rooms:
		var r: Dictionary = mp.rooms[rid]
		for t in r.tiles:
			if mp.objects.has(t) or mp.tile_solid(mp.get_t(t)):
				continue
			if r.type == "cell" and cell_t.x < 0 and mp.room_missing(r).has("bed"):
				cell_t = t
			if r.type == "canteen" and bad_t.x < 0:
				bad_t = t
	_check(cell_t.x >= 0 and bad_t.x >= 0, "found a cell that needs a bunk and a canteen tile")
	_check(Game.check_build(cell_t, "bed") == "", "bunk is allowed in a cell needing one: '%s'" % Game.check_build(cell_t, "bed"))
	var why: String = Game.check_build(bad_t, "bed")
	_check(why.contains("Cell"), "bunk in the canteen is refused with a hint: '%s'" % why)
	_check(Game.check_build(cell_t, "generator") != "", "generator refused during restoration")
	_check(Data_rooms_text() != "", "object_rooms_text works")
	main.hud._tool("build_obj", {"obj": "bed"})
	view.cam.zoom = Vector2(3.0, 3.0)
	view.cam.position = (Vector2(cell_t) + Vector2(0.5, 0.5)) * 16.0
	await create_timer(0.2).timeout
	await _hover_tile(view, cell_t)
	_check(view.hover == cell_t, "hover follows the warped mouse")
	root.get_texture().get_image().save_png(out.path_join("guide_bunk_ok.png"))
	view.cam.position = (Vector2(bad_t) + Vector2(0.5, 0.5)) * 16.0
	await create_timer(0.2).timeout
	await _hover_tile(view, bad_t)
	root.get_texture().get_image().save_png(out.path_join("guide_bunk_bad.png"))
	# clicking the valid tile actually queues a job
	var before: int = Game.jobs.size()
	view.cam.position = (Vector2(cell_t) + Vector2(0.5, 0.5)) * 16.0
	await create_timer(0.2).timeout
	await _hover_tile(view, cell_t)
	var sp: Vector2 = view.get_canvas_transform() * ((Vector2(cell_t) + Vector2(0.5, 0.5)) * 16.0)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = sp
		e.global_position = sp
		root.push_input(e)
		await process_frame
	_check(Game.jobs.size() == before + 1, "clicking a green tile queues the bunk")
	print("RESULT: %d failure(s)" % fails)
	quit(0)
func Data_rooms_text() -> String:
	return root.get_node("Data").object_rooms_text("bed")
