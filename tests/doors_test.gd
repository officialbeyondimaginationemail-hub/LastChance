extends SceneTree
## Door system: night locking, path blocking, manual locks, and visible open/close in 2D + 3D.
var Game: Node
var Brain: Node
var main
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

func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	seed(3)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Door Tester", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	Game.money = 50000
	Game.place_wing(9, 1, true)
	var kinds := {}
	for p in Game.map.doors:
		kinds[Game.map.doors[p].kind] = int(kinds.get(Game.map.doors[p].kind, 0)) + 1
	print("door kinds: ", kinds)
	_check(int(kinds.get("cell", 0)) >= 9, "wing cell doors are recognised as cell doors")
	var ps := []
	for i in 6:
		var p = Game._queue_arrival(0, false)
		if Game.stamp(p, 1) == "":
			ps.append(p)
	_check(ps.size() == 6, "stamped 6 inmates into the wing")
	# run to 23:30
	Game.total_min = 1440.0 + 20.0 * 60.0
	while Game.tod < 23.5 * 60.0:
		Game._step(0.5)
	var locked_home := 0
	var locked_away := 0
	for p in ps:
		var r: Dictionary = Game.map.rooms[p.cell_id]
		var door := Vector2i(-1, -1)
		for t in Game.map.doors:
			var dr: Dictionary = Game.map.door_room(t)
			if not dr.is_empty() and dr.id == r.id:
				door = t
		var home: bool = Game.map.room_at(p.tile()).get("id", -1) == r.id
		if Game.map.door_locked(door):
			if home: locked_home += 1
			else: locked_away += 1
	print("at 23:30: %d inmates locked in at home, %d doors locked with the occupant outside" % [locked_home, locked_away])
	_check(locked_home >= 5, "cell doors lock at lights-out with the occupants inside")
	_check(locked_away == 0, "no cell is locked while its occupant is still outside")
	# a locked-in prisoner can't path out
	var p0 = ps[0]
	var ok_path = Game.map.find_path(p0.tile(), Game.map.L(7, 12), false)
	_check(ok_path.is_empty(), "a locked-in prisoner has no path to the canteen")
	# morning: doors unlock
	for i in 880:   # 23:30 -> ~06:50
		Game._step(0.5)
	var still := 0
	for t in Game.map.doors:
		if Game.map.doors[t].kind == "cell" and Game.map.door_locked(t):
			still += 1
	_check(still == 0, "all cell doors unlock in the morning (%d still locked)" % still)
	# manual lock on the canteen door blocks prisoners but not staff
	var cdoor: Vector2i = Game.map.L(7, 9)
	print(Brain.set_door_mode(cdoor, "locked"))
	_check(Game.map.door_locked(cdoor), "manual lock locks the door")
	_check(Game.map.astar_pris.is_point_solid(cdoor) and not Game.map.astar_staff.is_point_solid(cdoor), "locked door blocks prisoner nav, staff still pass")
	Brain.set_door_mode(cdoor, "auto")
	_check(not Game.map.door_locked(cdoor), "auto mode unlocks it again")
	# doors open when someone walks through
	var opened := 0
	for i in 200:
		Game._step(0.5)
		for t in Game.map.doors:
			if Game.map.doors[t].open:
				opened += 1
	_check(opened > 20, "doors open for passing people (%d open-door samples)" % opened)
	# save/load keeps manual modes
	Brain.set_door_mode(cdoor, "locked")
	Game.save_game()
	Game.load_game()
	_check(Game.map.door_locked(cdoor) and Game.map.doors[cdoor].mode == "locked", "manual lock survives save/load")
	Brain.set_door_mode(cdoor, "auto")
	# 2D look at a cell row at night
	Game.total_min = 2 * 1440.0 + 22.6 * 60.0
	for i in 30:
		Game._step(0.5)
	main.view.cam.zoom = Vector2(4, 4)
	main.view.focus_tile(Game.map.L(14, 26))
	await create_timer(0.6).timeout
	await _shot("60_doors_2d_night")
	# 3D: stand in the wing corridor facing a cell door; walk the warden up so it opens
	var cell_door: Vector2i = Game.map.L(9, 27)
	Brain.set_door_mode(cell_door, "open")
	Game.warden.pos = Vector2(Game.map.L(9, 26)) + Vector2(0.5, 0.5) + Vector2(1.5, 0)
	main.toggle_walk()
	await create_timer(0.6).timeout
	main.walk.debug_place(Vector2(Game.map.L(10, 26)) + Vector2(0.5, 0.2), PI * 0.62, -0.18, false)
	await create_timer(0.3).timeout
	await _shot("61_door_3d_closed")
	main.walk.debug_place(Vector2(Game.map.L(9, 26)) + Vector2(1.1, 0.5), PI * 0.75, -0.18, false)
	for i in 12:
		Game._step(0.5)
		await process_frame
	await create_timer(1.0).timeout
	var st: Dictionary = Game.map.doors.get(cell_door, {})
	_check(bool(st.get("open", false)), "cell door opens when the warden stands next to it")
	await _shot("62_door_3d_open")
	# a swing door in the main building
	main.walk.debug_place(Vector2(Game.map.L(7, 8)) + Vector2(0.5, 0.0), PI, -0.12, false)
	await create_timer(1.2).timeout
	await _shot("63_swing_door_3d")
	main.toggle_walk()
	print("RESULT: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
