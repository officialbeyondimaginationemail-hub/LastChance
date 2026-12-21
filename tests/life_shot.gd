extends SceneTree
## A real day in 3D: lunch in the canteen (seated eaters), then night (sleepers on bunks). Screenshots for review.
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
	seed(5)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Life", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	var mp = Game.map
	for p in mp.objects.keys():
		mp.remove_object(p)
	for a in Game.squatters:
		a.gone = true
	for p in Game.prisoners.values():
		p.gone = true
	for i in 9:
		mp.place_object(mp.L(3 + 3 * i, 4), "bed")
		mp.place_object(mp.L(4 + 3 * i, 4), "toilet")
	for t in [[5, 12], [9, 12], [5, 14], [9, 14]]:
		mp.place_object(mp.L(t[0], t[1]), "table")
	mp.place_object(mp.L(15, 10), "stove")
	mp.place_object(mp.L(17, 10), "fridge")
	mp.place_object(mp.L(22, 10), "shower")
	mp.place_object(mp.L(5, 21), "desk")
	mp.place_object(mp.L(22, 22), "desk")
	mp.place_object(mp.L(28, 23), "generator")
	mp.rebuild_nav()
	Game.phase = "open"
	Game.hire("cook")
	for i in 3:
		Game.hire("guard")
	for i in 9:
		var p = Game._queue_arrival(0, false)
		Game.stamp(p, i % 3)
	Game.total_min = 1440.0 + 11.9 * 60.0
	for i in 60:
		Game._step(0.5)
	var eating := 0
	for p in Game.prisoners.values():
		if p.alive and p.activity == "eat":
			eating += 1
	print("at %s: %d eating" % [Game.clock_text(), eating])
	main.toggle_walk()
	await create_timer(1.0).timeout
	var w = main.walk
	w.debug_place(Vector2(mp.L(7, 15)) + Vector2(0.5, 0.5), 0.0, -0.22, true)
	await create_timer(1.5).timeout
	root.get_texture().get_image().save_png(out.path_join("life_lunch.png"))
	main.toggle_walk()
	Game.total_min = 1440.0 + 22.4 * 60.0
	for i in 120:
		Game._step(0.5)
	var asleep := 0
	for p in Game.prisoners.values():
		if p.alive and p.activity == "sleep":
			asleep += 1
	print("at %s: %d asleep" % [Game.clock_text(), asleep])
	main.toggle_walk()
	await create_timer(1.0).timeout
	w.debug_place(Vector2(mp.L(4, 7)) + Vector2(0.0, 0.3), 0.0, -0.3, true)
	await create_timer(1.5).timeout
	root.get_texture().get_image().save_png(out.path_join("life_night.png"))
	quit(0)
