extends SceneTree
## More screens: title, build tab, staff tab, inmates + inspector, regime editor, intake, operations.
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
	await create_timer(1.2).timeout
	_shot(out, "ui2_title.png")
	main.start_new("UI", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	Game.open_day = 1
	Game.refresh_power(true)
	Game.supply_delivery(true)
	Game.total_min = 1440.0 + 9.0 * 60.0
	for i in 600:
		Game._step(0.5)
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	main.hud._morning.hide()
	main.hud._show_tab(1)
	await create_timer(0.5).timeout
	_shot(out, "ui2_build.png")
	main.hud._show_tab(2)
	await create_timer(0.5).timeout
	_shot(out, "ui2_staff.png")
	main.hud._show_tab(3)
	var p = Game.prisoners.values()[0]
	main.hud.select_agent(p)
	await create_timer(0.5).timeout
	_shot(out, "ui2_inmate.png")
	main.hud.select_agent(null)
	main.hud._show_tab(8)
	await create_timer(0.4).timeout
	_shot(out, "ui2_ops.png")
	main.hud.open_regime()
	await create_timer(0.5).timeout
	_shot(out, "ui2_regime.png")
	main.hud.regime_win.hide()
	for i in 3:
		Game._queue_arrival(1, false)
	main.hud.open_intake()
	await create_timer(0.6).timeout
	_shot(out, "ui2_intake.png")
	quit(0)
