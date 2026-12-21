extends SceneTree
## Screenshots: supply truck + crates + a cook carrying, the Ops tab, the Regime editor, the Policy tab.
var Game: Node
var main
func _initialize() -> void:
	_run()
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var out: String = OS.get_cmdline_user_args()[0]
	seed(7)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Ops", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.refresh_power(true)
	Game.total_min = 1440.0 + 9.0 * 60.0
	Game.supply_delivery(true)
	for i in 30:
		Game._step(0.5)
	var view = main.view
	view.cam.zoom = Vector2(2.6, 2.6)
	view.cam.position = (Vector2(Game.map.L(8, 27)) + Vector2(0.5, 0.5)) * 16.0
	main.hud._show_tab(8)
	await create_timer(0.5).timeout
	root.get_texture().get_image().save_png(out.path_join("ops_truck.png"))
	main.hud._show_tab(7)
	await create_timer(0.4).timeout
	root.get_texture().get_image().save_png(out.path_join("ops_policy.png"))
	main.hud.open_regime()
	await create_timer(0.5).timeout
	root.get_texture().get_image().save_png(out.path_join("ops_regime.png"))
	main.hud.regime_win.hide()
	# blackout + overload look
	var yard: Dictionary = Game.map.rooms_of_type("yard")[0]
	var n := 0
	for t in yard.tiles:
		if n < 12 and not Game.map.objects.has(t):
			Game.map.place_object(t, "laundry")
			n += 1
	Game.logi.broken[Game.map.find_object("generator")[0]] = Game.total_min
	Game.refresh_power(true)
	view.cam.zoom = Vector2(1.6, 1.6)
	view.cam.position = (Vector2(Game.map.L(16, 14)) + Vector2(0.5, 0.5)) * 16.0
	await create_timer(0.5).timeout
	root.get_texture().get_image().save_png(out.path_join("ops_blackout.png"))
	quit(0)
