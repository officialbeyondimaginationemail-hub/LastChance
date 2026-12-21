extends SceneTree
## Characters in game: prisoners, guards, staff, the Warden; walking, idle, aiming. Screenshots for review.
var Game: Node
var main
func _initialize() -> void:
	_run()
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var out := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	seed(12)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Chars", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": true})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	Game.money = 99999
	var mp = Game.map
	for p in mp.objects.keys():
		mp.remove_object(p)
	for a in Game.squatters:
		a.gone = true
	for p in Game.prisoners.values():
		p.gone = true
	mp.rebuild_nav()
	for r in ["guard", "guard", "cook", "doctor", "janitor", "worker"]:
		Game.hire(r)
	var row := []
	for i in 6:
		var p = Game._queue_arrival(i % 4, false)
		Game.intake_queue.erase(p)
		p.security = i % 3
		Game.prisoners[p.id] = p
		row.append(p)
	# line everyone up in the canteen, facing south
	var all: Array = row + Game.staff.values()
	for i in all.size():
		var a = all[i]
		a.place(mp.L(3 + i, 13))
		a.path.clear()
		a.facing = Vector2(0, 1)
		if a.kind == "prisoner":
			a.think_cd = 9999.0
			a.activity = "free"
		else:
			a.think_cd = 9999.0
			a.training_until = 0.0
	Game.set_speed(1)
	Game.total_min = 12 * 60.0
	main.toggle_walk()
	await create_timer(0.8).timeout
	var w = main.walk
	# freeze the sim so nobody walks off during the lineup shot
	main.state = "frozen"
	w.debug_place(Vector2(mp.L(8, 15)) + Vector2(0.5, 0.9), 0.0, -0.05, true)
	await create_timer(1.2).timeout
	root.get_texture().get_image().save_png(out.path_join("char_lineup.png"))
	print("glb character in use: ", w._nodes.values()[0].glb if not w._nodes.is_empty() else "?")
	# walking prisoner + aiming warden in third person
	main.state = "play"
	var p0 = row[0]
	p0.go_to(mp, mp.L(12, 11))
	w._equip_item("pistol")
	w._aiming = true
	w.debug_place(Vector2(mp.L(8, 11)) + Vector2(0.5, 0.5), PI + 0.35, -0.05, false)
	for i in 40:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("char_tp_aim.png"))
	w._aiming = false
	quit(0)
