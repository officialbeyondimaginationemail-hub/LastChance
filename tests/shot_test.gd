extends SceneTree
## Visual test. Boots the real main scene in a window, plays to the open prison, and saves screenshots.
##   godot --path . --script res://tests/shot_test.gd
## PNGs go to the scratchpad dir given as the first user arg (after `--`), else user://.

var Game: Node
var Brain: Node
var Data: Node
var out_dir := "user://"
var main

func _initialize() -> void:
	_run()

func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	var path: String = out_dir.path_join(name + ".png")
	img.save_png(path)
	print("shot -> ", path, "  ", img.get_size())

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	Data = root.get_node("Data")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	seed(777)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.2)
	await _shot("01_title")
	main.title._show_create()
	await _wait(0.4)
	await _shot("02_create")
	main.title._start_cutscene()
	await _wait(2.5)
	await _shot("03_cutscene")
	main.start_new("Marcus Vance", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": true})
	await _wait(1.0)
	await _shot("04a_the_deal_popup")
	main.hud._popup.hide()
	await _shot("04_restoration_start")
	# queue some clearing so the job overlay shows
	for p in Game.map.objects.keys():
		if Data.OBJECTS[Game.map.objects[p].type].get("junk", false) and p.x < Game.map.origin.x + 14:
			Game.add_job("clear", p)
	Game.hire("worker")
	Game.hire("worker")
	main.view.overlay = "rooms"
	await _wait(0.5)
	await _shot("05_restoration_rooms_overlay")
	main.view.overlay = ""
	for i in 1400:
		Game._step(0.5)
	main.hud._show_tab(1)
	await _wait(0.4)
	await _shot("06_build_tab")
	_finish_restoration()
	Game.request_approval()
	Game.popup_choice("open_prison")
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.money += 8000
	Game.place_wing(9, 1, true)
	Dialogue_off()
	# run a few days with a player who stamps correctly
	var target_day: int = Game.open_day + 7
	while Game.day < target_day:
		Game._step(0.5)
		for p in Game.intake_queue.duplicate():
			if Game.stamp(p, Game.ideal_security(p)) != "":
				Game.stamp(p, 1)
		if Game.guards().size() < 3 and Game.money > 600:
			Game.hire("guard")
	# advance to 14:30 so the yard is busy
	while fmod(Game.tod, 1440.0) < 14.5 * 60.0 or fmod(Game.tod, 1440.0) > 15.5 * 60.0:
		Game._step(0.5)
	main.hud._show_tab(0)
	main.view.cam.zoom = Vector2(2, 2)
	main.view.center_on_prison()
	await _wait(0.5)
	await _shot("07_open_main")
	var pick = null
	for p in Game.prisoners.values():
		if p.alive and not p.leftover and p.gang != "":
			pick = p
			break
	if pick == null:
		for p in Game.prisoners.values():
			if p.alive and not p.leftover:
				pick = p
				break
	if pick != null:
		main.view.selected = pick
		main.hud.select_agent(pick)
		main.view.focus_tile(pick.tile())
		main.view.cam.zoom = Vector2(3, 3)
		main.hud._show_tab(3)
		await _wait(0.5)
		await _shot("08_inspector_people")
		main.view.overlay = "gangs"
		main.hud._show_tab(4)
		main.view.cam.zoom = Vector2(2, 2)
		main.view.center_on_prison()
		await _wait(0.4)
		await _shot("09_gangs_overlay")
		main.view.overlay = ""
		main.open_chat(pick)
		await _wait(0.3)
		main.hud.chat._send("How are you holding up in here?")
		await _wait(1.5)
		await _shot("10_chat")
		main.hud.chat.close()
	# make sure a bus is waiting
	Game.next_bus_min = Game.total_min + 1.0
	Game._step(0.5)
	Game._step(0.5)
	main.hud.open_intake()
	await _wait(0.5)
	await _shot("11_intake")
	main.hud.intake.hide()
	main.hud._show_tab(5)
	await _wait(0.3)
	await _shot("12_modes")
	print("pop=%d rating=%.1f money=%d day=%d" % [Game.population(), Game.rating, Game.money, Game.day])
	quit(0)

func Dialogue_off() -> void:
	var d = root.get_node("Dialogue")
	d.force_off = true

func _finish_restoration() -> void:
	for p in Game.map.objects.keys():
		if Data.OBJECTS[Game.map.objects[p].type].get("junk", false):
			Game.add_job("clear", p)
	for y in 72:
		for x in 96:
			var t := Vector2i(x, y)
			if Game.map.get_t(t) == 7 and Game.map.is_owned(t):
				Game.add_job("repair_wall", t)
	for a in Game.squatters:
		if not a.gone:
			Game.add_job("evict", a.tile(), {"target": a.id})
	for p in Game.prisoners.values():
		if p.leftover and not p.gone:
			Game.add_job("evict", p.tile(), {"target": p.id})
	_run_jobs()
	for i in 9:
		var cx := 3 + 3 * i
		Game.add_job("build_obj", Game.map.L(cx, 4), {"obj": "bed"})
		Game.add_job("build_obj", Game.map.L(cx + 1, 4), {"obj": "toilet"})
	for e in [[5, 12, "table"], [9, 12, "table"], [15, 10, "stove"], [17, 10, "fridge"], [22, 10, "shower"], [24, 10, "shower"], [5, 21, "desk"], [22, 22, "desk"]]:
		Game.add_job("build_obj", Game.map.L(e[0], e[1]), {"obj": e[2]})
	if Game.flags.get("tunnel_known", false):
		var tp = Game.flags.tunnel_pos
		Game.add_job("seal", Vector2i(int(tp[0]), int(tp[1])))
	_run_jobs()
	Game.hire("guard")
	Game.hire("guard")
	Game.hire("cook")
	Game.hire("janitor")

func _run_jobs() -> void:
	var n := 0
	while not Game.jobs.is_empty() and n < 80000:
		Game._step(0.5)
		n += 1
