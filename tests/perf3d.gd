extends SceneTree
## 3D frame rate with a crowd of skinned Blender characters wandering the prison.
var Game: Node
var main
func _initialize() -> void:
	_run()
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var n := 50
	if OS.get_cmdline_user_args().size() > 0:
		n = int(OS.get_cmdline_user_args()[0])
	seed(3)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Perf3D", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	for i in n:
		var p = Game._queue_arrival(i % 4, false)
		Game.intake_queue.erase(p)
		p.security = i % 3
		Game.prisoners[p.id] = p
		p.place(Game.map.nearest_walkable(Game.map.L(4 + (i % 9), 10 + (i / 9) % 6), false))
		p.activity = "yard"
	for i in 6:
		Game.hire("guard")
	Game.total_min = 13.2 * 60.0
	main.toggle_walk()
	await create_timer(1.0).timeout
	main.walk.debug_place(Vector2(Game.map.L(7, 16)) + Vector2(0.5, 0.6), 0.0, -0.15, false)
	await create_timer(2.0).timeout
	var f0 := Engine.get_process_frames()
	var t0 := Time.get_ticks_msec()
	await create_timer(5.0).timeout
	var fps := (Engine.get_process_frames() - f0) / ((Time.get_ticks_msec() - t0) / 1000.0)
	print("3D with %d inmates + %d staff: %.1f fps avg (agents rendered: %d)" % [n, Game.staff.size(), fps, main.walk._nodes.size()])
	root.get_texture().get_image().save_png("C:/Users/crewd/AppData/Local/Temp/claude/s/556628099818/scratchpad/perf3d.png")
	quit(0)
