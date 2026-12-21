extends SceneTree
## Policies change outcomes: punishments after a fight, deterrence, menu cost, privileges, intake search,
## parole board, save/load, and inmates reacting to harsher rules.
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
	seed(21)
	var RT = load("res://tests/regime_test.gd")
	RT.build_open_prison(Game, 9)
	var ps: Array = _alive()
	_check(ps.size() >= 6, "inmates in the prison (%d)" % ps.size())
	# punishment: solitary after a fight
	var a = ps[0]
	Game.set_policy("punish_fight", "solitary_long")
	Brain.restrain(a, 1.0, "fight")
	Game._step(0.5)
	Game._step(0.5)
	Game._step(0.5)
	_check(a.activity in ["solitary", "locked_pen"] and a.solitary_for > 1000.0, "24h solitary after a fight (%s, %d min)" % [a.activity, int(a.solitary_for)])
	_check(a.deterrence > 0.3 and a.misconducts == 1, "deterrence and record go up (%.2f, %d)" % [a.deterrence, a.misconducts])
	# extend sentence
	var b = ps[1]
	var before: float = b.days_left
	Game.set_policy("punish_escape", "extend")
	Brain.restrain(b, 1.0, "escape")
	for i in 4:
		Game._step(0.5)
	_check(b.days_left > before + 9.0, "escape attempt extends the sentence (%.1f -> %.1f)" % [before, b.days_left])
	# privileges lost
	var c = ps[2]
	Game.set_policy("punish_contraband", "privileges")
	Game.punish(c, "contraband")
	_check(not Game.privileged(c), "contraband costs privileges")
	# menu: the price per meal is paid when the food is delivered
	Game.set_policy("menu", "good")
	Game.logi.crates.clear()
	var m0: float = Game.money
	Game.supply_delivery()
	var good_cost: float = m0 - Game.money
	Game.logi.crates.clear()
	for t in Game.map.objects.keys():
		if Game.map.objects[t].type == "crate":
			Game.map.remove_object(t)
	Game.jobs = Game.jobs.filter(func(j): return j.type != "haul")
	Game.set_policy("menu", "basic")
	m0 = Game.money
	Game.supply_delivery()
	var basic_cost: float = m0 - Game.money
	_check(good_cost > basic_cost * 3.0 and basic_cost > 0.0, "a good menu costs far more per delivery than basic ($%.0f vs $%.0f)" % [good_cost, basic_cost])
	# harsher policy angers inmates
	var anger0 := 0.0
	for p in _alive():
		anger0 += p.emo.anger
	Game.set_policy("tv", "off")
	var anger1 := 0.0
	for p in _alive():
		anger1 += p.emo.anger
	_check(anger1 > anger0 + 10.0, "banning TV makes inmates angrier (%.0f -> %.0f)" % [anger0, anger1])
	# intake search catches smugglers
	Game.set_policy("intake_search", "on")
	var caught := 0
	var through := 0
	for i in 30:
		var q = Game._queue_arrival(0, false)
		q.greed = 1.0
		Game.intake_queue.erase(q)
		var cell: Dictionary = Game.map.free_cell(0)
		if cell.is_empty():
			# free a cell so stamping works
			for r in Game.map.rooms_of_type("cell"):
				r.occupant = -1
		var logs0: int = Game.log_entries.size()
		Game.stamp(q, 0)
		if Game.log_entries.slice(logs0).any(func(e): return str(e).contains("Intake search found")):
			caught += 1
		through += q.contraband.size()
		Game._free_cell(q)
		q.gone = true
	_check(caught > 3 and through == 0, "intake search catches smuggled items (%d caught, %d through)" % [caught, through])
	Game.set_policy("intake_search", "off")
	through = 0
	for i in 30:
		var q2 = Game._queue_arrival(0, false)
		q2.greed = 1.0
		Game.intake_queue.erase(q2)
		for r in Game.map.rooms_of_type("cell"):
			if not Game.prisoners.has(int(r.get("occupant", -1))):
				r.occupant = -1
		Game.stamp(q2, 0)
		through += q2.contraband.size()
		Game._free_cell(q2)
		q2.gone = true
	_check(through > 3, "without a search, contraband walks in (%d items)" % through)
	# parole board decides automatically
	Game.set_policy("parole", "lenient")
	var e = _alive()[4]
	e.days_left = -0.5
	var released0: int = Game.stats.released
	Brain.daily()
	_check(not Game.parole_queue.has(e.id) and (Game.stats.released > released0 or e.days_left > 5.0), "the parole board decides without the Warden")
	# save / load keeps policies
	Game.set_policy("force", "heavy")
	Game.save_game()
	Game.set_policy("force", "minimal")
	Game.load_game()
	_check(Game.pol("force") == "heavy" and Game.pol("menu") == "basic", "policies survive save and load")
	print("RESULT: %d failure(s)" % fails)
	quit(0)
