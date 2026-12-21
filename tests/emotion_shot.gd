extends SceneTree
## Screenshots: angry inmates with mood faces and complaints, a sit-in, the bus card, the Overview grow panel.
var Game: Node
var Brain: Node
var main
func _initialize() -> void:
	_run()
func _shot(out: String, n: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(n))
func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	var out: String = OS.get_cmdline_user_args()[0]
	seed(12)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("E", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	Game.intake_queue.clear()
	Game.open_day = 1
	for t in Game.map.objects.keys():
		if Game.map.objects[t].type == "shower":
			Game.map.remove_object(t)
	Game.total_min = 1440.0 + 7.0 * 60.0
	for i in 2880 * 2 + 600:
		Game._step(0.5)
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	main.hud._morning.hide()
	# force a lunch-hour scene in the canteen with a sit-in
	var can: Dictionary = Game.map.rooms_of_type("canteen")[0]
	var ps: Array = Game.prisoners.values().filter(func(p): return p.alive and not p.gone)
	for i in ps.size():
		var p = ps[i]
		p.place(Game.map.random_tile_in_room(can))
		p.emo.anger = [85.0, 78.0, 72.0, 60.0, 55.0, 40.0, 25.0, 15.0, 65.0][i % 9]
		p.activity = "free"
		p.think_cd = 0.0
	for i in 40:
		Game._step(0.5)
	for p in ps.slice(0, 4):
		p.emo.anger = 80.0
	Game.protest = {}
	for k in 30:
		Brain._protest_check()
		if not Game.protest.is_empty():
			break
	for i in 20:
		Game._step(0.5)
	var view = main.view
	view.cam.zoom = Vector2(2.8, 2.8)
	var cc := Vector2.ZERO
	for t in can.tiles:
		cc += Vector2(t) + Vector2(0.5, 0.5)
	view.cam.position = cc / can.tiles.size() * 16.0
	main.hud._show_tab(0)
	await create_timer(0.6).timeout
	_shot(out, "emo_sitin.png")
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.intake_queue.clear()
	for i in 3:
		Game._queue_arrival(1, false)
	main.hud._on_bus(3)
	await create_timer(0.5).timeout
	_shot(out, "emo_bus.png")
	quit(0)
