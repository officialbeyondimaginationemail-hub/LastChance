extends SceneTree
## Security: deployment posts, unseen incidents, CCTV with a staffed console, metal detectors, drugs, informants.
var Game: Node
var Brain: Node
var fails := 0
func _initialize() -> void:
	_run()
func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
func _alive() -> Array:
	return Game.prisoners.values().filter(func(p): return p.alive and not p.gone)
func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	seed(9)
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	var mp = Game.map
	# a security room (the office) with a console
	var office: Dictionary = mp.rooms_of_type("office")[0]
	office.type = "security"
	for t in office.tiles:
		if not mp.objects.has(t) and not mp.tile_solid(mp.get_t(t)) and mp.get_t(t) != PrisonMap.T.DOOR and not mp.would_split(t):
			mp.place_object(t, "cctv_console")
			break
	mp.rebuild_nav()
	Game.refresh_power(true)
	_check(mp.room_functional(office), "security room is functional")
	# 1. deployment: post all 3 guards to the yard
	var yard: Dictionary = mp.rooms_of_type("yard")[0]
	Game.set_deploy(yard.id, 3)
	var posted: Array = Game.guards().filter(func(g): return g.post == yard.id)
	_check(posted.size() == 3, "three guards posted to the yard")
	Game.total_min = 1440.0 + 10.0 * 60.0
	for i in 120:
		Game._step(0.5)
	var in_yard := posted.filter(func(g): return mp.room_at(g.tile()).get("id", -1) == yard.id).size()
	_check(in_yard >= 2, "posted guards walk the yard (%d/3 there)" % in_yard)
	# 2. an unseen fight in the canteen is not known at first
	var ps := _alive()
	var a = ps[0]
	var b = ps[1]
	var can: Dictionary = mp.rooms_of_type("canteen")[0]
	var spot: Vector2i = mp.random_tile_in_room(can)
	a.place(spot)
	b.place(spot)
	Brain._start_fight(a, b)
	var inc: Dictionary = Game.incidents.filter(func(i): return i.type == "fight").back()
	_check(not inc.get("known", true), "nobody sees a fight in an unwatched canteen")
	for i in 14:
		Game._step(0.5)
	_check(inc.get("known", false) or not Game.incidents.has(inc), "after a few minutes the shouting carries and guards respond")
	for p in [a, b]:
		Brain._end_fight(p, false)
		p.health = 100.0
	Game.incidents.clear()
	# 3. CCTV: camera in the canteen + a guard posted to the security room = instant detection
	for t in can.tiles:
		if Vector2(t).distance_to(Vector2(spot)) < 3.0 and not mp.objects.has(t) and t != spot:
			mp.place_object(t, "camera")
			break
	Game.refresh_power(true)
	Game.set_deploy(yard.id, 2)
	Game.set_deploy(office.id, 1)
	var watcher = Game.guards().filter(func(g): return g.post == office.id)[0]
	watcher.place(mp.random_tile_in_room(office, true))
	_check(Brain.monitoring(), "a guard at the console means the cameras are monitored")
	Game.total_min += 300.0
	var c = ps[2]
	var d = ps[3]
	c.last_fight = -9999.0
	d.last_fight = -9999.0
	c.place(spot)
	d.place(spot)
	Brain._start_fight(c, d)
	var inc2: Dictionary = Game.incidents.filter(func(i): return i.type == "fight").back()
	_check(inc2.get("known", false), "the camera spots the fight immediately")
	for p in [c, d]:
		Brain._end_fight(p, false)
	Game.incidents.clear()
	# 4. metal detector on a corridor tile
	var cor: Dictionary = mp.rooms_of_type("corridor")[0]
	var md: Vector2i = mp.random_tile_in_room(cor)
	mp.place_object(md, "metal_detector")
	Game.refresh_power(true)
	var e = ps[4]
	e.contraband = ["shiv"]
	e.place(md)
	e.remove_meta("md_tile")
	Brain._metal_detector(e)
	_check(Brain.stats_md_hits == 1, "walking through the detector with a shiv sets it off")
	# 5. drugs: an addict uses, and craving builds without them
	var f = ps[5]
	f.traits.append("addict")
	f.contraband = ["drugs"]
	var used := false
	for i in 40:
		Brain._drug_hour(f)
		if not f.contraband.has("drugs"):
			used = true
			break
	_check(used, "an addict uses his drugs")
	var anger0: float = f.emo.anger
	for i in 5:
		Brain._drug_hour(f)
	_check(f.emo.anger > anger0, "craving makes an addict angrier")
	# 6. informant
	var g = ps[0]
	g.emo.fear = 90.0
	g.emo.hope = 80.0
	g.emo.anger = 0.0
	g.greed = 1.0
	g.gang = ""
	g.leader = false
	var got := false
	for i in 20:
		Brain.recruit_informant(g)
		if g.informant:
			got = true
			break
	_check(got, "a scared, hopeful, greedy inmate agrees to inform")
	var h = ps[1]
	h.contraband = ["phone"]
	Game.search_queue.clear()
	for i in 60:
		Brain._informant_hour(g)
		if not Game.search_queue.is_empty():
			break
	_check(Game.search_queue.has(h.cell_id) or not Game.search_queue.is_empty(), "informant tips trigger a cell search")
	# save/load
	Game.save_game()
	Game.load_game()
	_check(int(Game.deploy.get(office.id, 0)) == 1 and Game.guards().any(func(x): return x.post == office.id), "deployment survives save and load")
	print("RESULT: %d failure(s)" % fails)
	quit(0)
