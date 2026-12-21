extends SceneTree
## Frame rate and simulation cost with a big population, at 3x speed.
var Game: Node
var Data: Node
var main

func _initialize() -> void:
	_run()

func _run() -> void:
	Game = root.get_node("Game")
	Data = root.get_node("Data")
	root.get_node("Dialogue").force_off = true
	var extra := 40
	if OS.get_cmdline_user_args().size() > 0:
		extra = int(OS.get_cmdline_user_args()[0])
	seed(5)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Perf", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	Game.open_day = 1
	# populate the 9 original cells properly, then add `extra` roaming prisoners without cells
	for i in 9:
		var p = Game._queue_arrival(0, false)
		Game.stamp(p, i % 3)
	for i in extra:
		var p = Game._queue_arrival(1, false)
		Game.intake_queue.erase(p)
		p.security = i % 3
		Game.prisoners[p.id] = p
		p.place(Game.map.nearest_walkable(Game.map.L(6, 18), false))
		p.activity = "free"
	for i in 6:
		Game.hire("guard")
	Game.hire("cook")
	Game.hire("janitor")
	print("population: ", Game.population(), "  staff: ", Game.staff.size())
	main.view.cam.zoom = Vector2(2, 2)
	main.view.center_on_prison()
	# start at 08:00 on day 2 so everyone is up and moving
	Game.total_min = 1440.0 + 8.0 * 60.0
	# pure sim cost
	var t0 := Time.get_ticks_usec()
	var n := 2880
	for i in n:
		Game._step(0.5)
	var per_step := float(Time.get_ticks_usec() - t0) / n
	print("sim: %.0f us per 0.5-min step (%.1f ms per game hour, one real second at 3x = 14.4 steps = %.2f ms)" % [per_step, per_step * 120.0 / 1000.0, per_step * 14.4 / 1000.0])
	# rendered frame rate at 1x and 3x
	for sp in [1, 3]:
		Game.set_speed(sp)
		await create_timer(1.0).timeout
		var frames0 := Engine.get_process_frames()
		var t1 := Time.get_ticks_msec()
		await create_timer(4.0).timeout
		var fr := Engine.get_process_frames() - frames0
		print("%dx: %.1f fps average over 4 s (%d frames)" % [sp, fr / ((Time.get_ticks_msec() - t1) / 1000.0), fr])
	print("fights %d  riots %d  deaths %d  rating %.1f" % [Game.stats.fights, Game.stats.riots, Game.stats.deaths, Game.rating])
	quit(0)
