extends SceneTree
## Bad conditions make inmates visibly angry: complaints, protests, vandalism. Also daily buses and auto-stamping.
var Game: Node
var Brain: Node
var fails := 0
var popups := []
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
	seed(12)
	load("res://tests/regime_test.gd").build_open_prison(Game, 6)
	Game.popup.connect(func(t, _b, _s, c): popups.append({"title": t, "choices": c}))
	# --- growth: a daily bus fills free cells; the records office stamps automatically
	Game.open_day = 1
	Game.intake_plan.per_bus = 4
	Game.intake_plan.auto = true
	Game.intake_queue.clear()
	var pop0: int = Game.population()
	Game.next_bus_min = Game.total_min + 1.0
	Game._step(0.5)
	Game._step(0.5)
	Game._step(0.5)
	print("pop %d -> %d, free %d" % [pop0, Game.population(), Game.map.count_free_cells()])
	_check(Game.population() > pop0, "the morning bus brings inmates and the records office stamps them (%d -> %d)" % [pop0, Game.population()])
	_check(Game.next_bus_min - Game.total_min > 1300.0 and Game.next_bus_min - Game.total_min < 1500.0, "the next bus comes tomorrow")
	# --- misery: no cook, no food, no showers
	for s in Game.staff.values().filter(func(x): return x.role == "cook"):
		Game.fire(s.id)
	Game.logi.crates.clear()
	for t in Game.map.objects.keys():
		if Game.map.objects[t].type in ["shower", "crate", "table"]:
			Game.map.remove_object(t)      # no showers, no food, no canteen tables: real misery
	Game.map.rebuild_nav()
	var t0: float = Game.tension()
	var said := {}
	for i in 2880 * 3:
		Game._step(0.5)
		if i % 20 == 0:
			for p in _alive():
				if p.bubble != "":
					said[p.bubble] = true
	var t1: float = Game.tension()
	var angry := _alive().filter(func(p): return p.emo.anger > 50.0).size()
	print("tension %.1f -> %.1f, angry inmates %d/%d, lines heard %d" % [t0, t1, angry, _alive().size(), said.size()])
	_check(t1 > t0 + 15.0 and t1 > 45.0, "three days of misery raise prison tension (%.0f -> %.0f)" % [t0, t1])
	_check(angry >= 2, "inmates get visibly angry (%d over 50)" % angry)
	var hunger_lines := said.keys().filter(func(l): return Brain.COMPLAINTS.hunger.has(l) or Brain.COMPLAINTS.hygiene.has(l)).size()
	_check(hunger_lines > 0, "they complain about what's actually wrong (%s)" % str(said.keys().slice(0, 5)))
	_check(Game.grievances().has("hunger") or Game.grievances().has("hygiene"), "grievances list hunger/hygiene: %s" % str(Game.grievances()))
	# --- protest: force the conditions and check the sit-in flow
	var grp := _alive().slice(0, 4)
	var can: Dictionary = Game.map.rooms_of_type("canteen")[0]
	for p in grp:
		p.emo.anger = 80.0
		p.activity = "free"
		p.place(Game.map.random_tile_in_room(can))
	Game.protest = {}
	Game.riot = {"active": false}
	Game.flags.erase("last_protest")
	for p in grp:
		p.needs.hygiene = 10.0
	popups.clear()
	for k in 20:
		Brain._protest_check()
		if not Game.protest.is_empty():
			break
	_check(not Game.protest.is_empty() and grp.any(func(p): return p.activity == "protest"), "furious inmates in one room stage a sit-in")
	_check(popups.any(func(x): return String(x.title).begins_with("Sit-in")), "the sit-in asks the Warden for a decision")
	var a0: float = grp[0].emo.anger
	Game.popup_choice("protest:hear")
	_check(Game.protest.is_empty() and grp[0].emo.anger < a0 and not Game.promises.is_empty(), "hearing them out calms them and records a promise")
	# broken promise
	Game.promises[0].due = Game.day
	var r0: float = grp[0].emo.respect
	Game._check_promises()
	_check(grp[0].emo.respect < r0, "a broken promise costs respect")
	# --- vandalism
	var v = _alive()[0]
	v.emo.anger = 90.0
	for g in Game.guards():
		g.place(Game.map.L(36, 28))
	var cell: Dictionary = Game.map.rooms.get(v.cell_id, {})
	var toilet: Vector2i = Game.map.find_object("toilet", cell)[0]
	v.place(toilet)
	var smashed := false
	for k in 60:
		Brain._vandalize(v)
		if not Game.map.objects.has(toilet) or Game.map.objects[toilet].type != "toilet":
			smashed = true
			break
	_check(smashed, "a furious inmate smashes the toilet when no guard is near")
	# --- healing no longer starves patients
	var h = _alive()[1]
	h.health = 40.0
	h.needs.hunger = 20.0
	h.activity = "heal"
	h.set_meta("tray_hour", -1)
	Brain._decay(h, 1.0)
	_check(h.needs.hunger > 50.0, "infirmary patients get a meal tray (%.0f)" % h.needs.hunger)
	print("RESULT: %d failure(s)" % fails)
	quit(0)
