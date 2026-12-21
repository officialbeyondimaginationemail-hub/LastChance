extends SceneTree
## 3D: the new furniture in place (classroom, storage, security room, common room) and the supply truck at the gate.
var Game: Node
var main
func _initialize() -> void:
	_run()
func _furnish(mp, room: Dictionary, items: Array) -> void:
	var i := 0
	for t in room.tiles:
		if i >= items.size():
			return
		if mp.objects.has(t) or mp.tile_solid(mp.get_t(t)) or mp.get_t(t) == PrisonMap.T.DOOR or mp.would_split(t):
			continue
		mp.place_object(t, items[i])
		i += 1
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var out: String = OS.get_cmdline_user_args()[0]
	seed(2)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("3D", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	load("res://tests/regime_test.gd").build_open_prison(Game, 6)
	var mp = Game.map
	var inf: Dictionary = mp.rooms_of_type("infirmary")[0]
	inf.type = "classroom"
	_furnish(mp, inf, ["chalkboard", "school_desk", "school_desk", "school_desk", "school_desk", "school_desk", "school_desk"])
	var off: Dictionary = mp.rooms_of_type("office")[0]
	off.type = "security"
	_furnish(mp, off, ["cctv_console", "shelf", "shelf"])
	var rec: Dictionary = mp.rooms_of_type("reception")[0]
	_furnish(mp, rec, ["pool_table", "bench", "bench", "metal_detector"])
	mp.rebuild_nav()
	Game.refresh_power(true)
	Game.hire("teacher")
	Game.hire("psychologist")
	for sec in 3:
		for h in [8, 9, 10]:
			Game.set_regime_slot(sec, h, "programs")
	Game.total_min = 1440.0 + 8.5 * 60.0
	Game.supply_delivery(true)
	for i in 90:
		Game._step(0.5)
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	main.toggle_walk()
	await create_timer(1.2).timeout
	var w = main.walk
	var shots := [["p3_classroom", inf], ["p3_security", off], ["p3_reception", rec]]
	for s in shots:
		var r: Dictionary = s[1]
		var c := Vector2.ZERO
		for t in r.tiles:
			c += Vector2(t) + Vector2(0.5, 0.5)
		c /= r.tiles.size()
		w.debug_place(c + Vector2(0, 1.6), 0.0, -0.4, true)
		await create_timer(1.0).timeout
		root.get_texture().get_image().save_png(out.path_join(s[0] + ".png"))
	var gate: Vector2i = mp.L(6, 29)
	w.debug_place(Vector2(gate) + Vector2(0.5, 0.5), PI, -0.05, true)
	await create_timer(1.0).timeout
	root.get_texture().get_image().save_png(out.path_join("p3_truck.png"))
	quit(0)
