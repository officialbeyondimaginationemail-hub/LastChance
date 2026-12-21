extends SceneTree
## Screenshots of the redesigned UI: main screen, reports, overlays, an event popup.
var Game: Node
var main
func _initialize() -> void:
	_run()
func _shot(out: String, name: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(name))
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var out: String = OS.get_cmdline_user_args()[0]
	seed(7)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("UI", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	Game.open_day = 1
	Game.refresh_power(true)
	Game.supply_delivery(true)
	Game.map.place_object(Game.map.L(6, 13), "camera")
	Game.total_min = 1440.0 + 6.0 * 60.0
	for d in 3:
		for i in 2880:
			Game._step(0.5)
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	main.hud._show_tab(0)
	await create_timer(0.6).timeout
	_shot(out, "ui_main.png")
	main.hud._morning.hide()
	main.hud.open_reports()
	await create_timer(0.6).timeout
	_shot(out, "ui_reports.png")
	main.hud.report_win.hide()
	main.hud.set_overlay("security")
	main.hud._show_tab(9)
	await create_timer(0.5).timeout
	_shot(out, "ui_security.png")
	main.hud.set_overlay("needs")
	main.hud._show_tab(7)
	await create_timer(0.5).timeout
	_shot(out, "ui_needs.png")
	main.hud.set_overlay("")
	Game.events.fire("lawsuit")
	await create_timer(0.5).timeout
	_shot(out, "ui_popup.png")
	quit(0)
