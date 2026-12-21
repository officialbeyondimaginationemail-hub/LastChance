extends SceneTree
## Screenshots of furnished rooms in 3D (to check Blender prop scale, facing and lighting).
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
	seed(4)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Props", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	var mp = Game.map
	for p in mp.objects.keys():
		mp.remove_object(p)
	for i in 9:
		mp.place_object(mp.L(3 + 3 * i, 4), "bed")
		mp.place_object(mp.L(4 + 3 * i, 4), "toilet")
	for t in [[5, 12], [9, 12], [5, 14], [9, 14]]:
		mp.place_object(mp.L(t[0], t[1]), "table")
	mp.place_object(mp.L(15, 10), "stove")
	mp.place_object(mp.L(16, 10), "stove")
	mp.place_object(mp.L(17, 10), "fridge")
	for x in [22, 24, 26, 28]:
		mp.place_object(mp.L(x, 10), "shower")
	mp.place_object(mp.L(22, 21), "desk")
	mp.place_object(mp.L(5, 21), "desk")
	mp.rebuild_nav()
	Game.total_min = 12.0 * 60.0
	main.toggle_walk()
	await create_timer(0.8).timeout
	var w = main.walk
	# first person; yaw 0 looks north (-Z), PI looks south
	var views := [["cell", Vector2(mp.L(6, 7)) + Vector2(0.5, 0.2), 0.0, -0.35, true],
		["canteen", Vector2(mp.L(7, 15)) + Vector2(0.5, 0.4), 0.0, -0.3, true],
		["kitchen", Vector2(mp.L(16, 14)) + Vector2(0.5, 0.5), 0.0, -0.25, true],
		["showers", Vector2(mp.L(25, 14)) + Vector2(0.5, 0.5), 0.0, -0.2, true],
		["office", Vector2(mp.L(23, 23)) + Vector2(0.5, 0.3), 0.0, -0.3, true]]
	for v in views:
		w.debug_place(v[1], v[2], v[3], v[4])
		await create_timer(0.7).timeout
		await process_frame
		root.get_texture().get_image().save_png(out.path_join("props_%s.png" % v[0]))
		print("shot ", v[0], "  fps ", Engine.get_frames_per_second())
	quit(0)
