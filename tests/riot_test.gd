extends SceneTree
## Forces a riot in a populated prison and watches the response: riot panel, negotiation, tear gas, deaths, rating.
var Game: Node
var Brain: Node
var Data: Node
var main

func _initialize() -> void:
	_run()

func _shot(name: String, dir: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))

func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	Data = root.get_node("Data")
	root.get_node("Dialogue").force_off = true
	var dir := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		dir = OS.get_cmdline_user_args()[0]
	seed(31337)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.5).timeout
	main.start_new("Riot Tester", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	# fast restoration + population (same recipe as the sim test)
	var t = load("res://tests/sim_test.gd")
	Game.money = 40000
	for i in 3:
		Game.hire("worker")
	var steps := 0
	for p in Game.map.objects.keys():
		if Data.OBJECTS[Game.map.objects[p].type].get("junk", false):
			Game.add_job("clear", p)
	for y in 72:
		for x in 96:
			var tl := Vector2i(x, y)
			if Game.map.get_t(tl) == 7 and Game.map.is_owned(tl):
				Game.add_job("repair_wall", tl)
	for a in Game.squatters:
		Game.add_job("evict", a.tile(), {"target": a.id})
	for p in Game.prisoners.values():
		if p.leftover:
			Game.add_job("evict", p.tile(), {"target": p.id})
	while not Game.jobs.is_empty() and steps < 90000:
		Game._step(0.5)
		steps += 1
	for i in 9:
		var cx := 3 + 3 * i
		Game.add_job("build_obj", Game.map.L(cx, 4), {"obj": "bed"})
		Game.add_job("build_obj", Game.map.L(cx + 1, 4), {"obj": "toilet"})
	for e in [[5, 12, "table"], [9, 12, "table"], [15, 10, "stove"], [17, 10, "fridge"], [22, 10, "shower"], [5, 21, "desk"], [22, 22, "desk"]]:
		Game.add_job("build_obj", Game.map.L(e[0], e[1]), {"obj": e[2]})
	if Game.flags.get("tunnel_known", false):
		var tp = Game.flags.tunnel_pos
		Game.add_job("seal", Vector2i(int(tp[0]), int(tp[1])))
	steps = 0
	while not Game.jobs.is_empty() and steps < 90000:
		Game._step(0.5)
		steps += 1
	for i in 3:
		Game.hire("guard")
	Game.hire("cook")
	Game.request_approval()
	Game.popup_choice("open_prison")
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.place_wing(9, 1, true)
	while Game.day < Game.open_day + 9:
		Game._step(0.5)
		for p in Game.intake_queue.duplicate():
			if Game.stamp(p, Game.ideal_security(p)) != "":
				Game.stamp(p, 1)
	print("population %d, guards %d, rating %.1f" % [Game.population(), Game.guards().size(), Game.rating])
	# make everyone furious, then light the fuse in the yard
	for p in Game.active_prisoners():
		p.emo.anger = 85.0
		p.agg = maxf(p.agg, 0.5)
	var centre := Vector2(Game.map.L(35, 10))
	Brain.start_riot(centre, "Tension boiled over in the yard")
	main.hud._popup.hide()
	var rating0: float = Game.rating
	for i in 60:
		Game._step(0.5)
	main.view.center_on_prison()
	await create_timer(0.5).timeout
	await _shot("30_riot_start", dir)
	var rioters := 0
	for p in Game.prisoners.values():
		if p.activity == "riot":
			rioters += 1
	print("rioters after 30 min: ", rioters, " riot active: ", Game.riot.get("active", false))
	print("negotiate: ", Brain.riot_negotiate())
	for i in 40:
		Game._step(0.5)
	print("tear gas: ", Brain.riot_tear_gas())
	print("team: ", Brain.riot_team())
	var guard_steps := 0
	while Game.riot.get("active", false) and guard_steps < 6000:
		Game._step(0.5)
		guard_steps += 1
	print("riot ended: ", not Game.riot.get("active", false), " after ", guard_steps / 2, " more min")
	print("rating %.1f -> %.1f, deaths %d, money %d, warden hp %.0f" % [rating0, Game.rating, Game.stats.deaths, Game.money, Game.warden.hp])
	await create_timer(0.3).timeout
	await _shot("31_riot_aftermath", dir)
	quit(0)
