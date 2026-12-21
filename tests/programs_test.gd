extends SceneTree
## Programs: enrollment, attendance with a teacher, exams, grant, reform, parole odds, seats, save/load.
var Game: Node
var Brain: Node
var fails := 0
func _initialize() -> void:
	_run()
func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	seed(3)
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	var mp = Game.map
	# turn the infirmary into a classroom with 4 desks and a board
	var inf: Dictionary = mp.rooms_of_type("infirmary")[0]
	inf.type = "classroom"
	var placed := 0
	for t in inf.tiles:
		if mp.objects.has(t) or mp.tile_solid(mp.get_t(t)) or mp.get_t(t) == PrisonMap.T.DOOR:
			continue
		if placed == 0:
			mp.place_object(t, "chalkboard")
		elif placed <= 4 and (t.x + t.y) % 2 == 0:
			mp.place_object(t, "school_desk")
		else:
			placed -= 1
		placed += 1
		if placed > 4:
			break
	mp.rebuild_nav()
	_check(mp.room_functional(inf), "classroom is functional")
	Game.hire("teacher")
	Game.hire("psychologist")
	for s in 3:
		for h in [8, 9, 10, 15]:
			Game.set_regime_slot(s, h, "programs")
	var ps: Array = Game.prisoners.values().filter(func(p): return p.alive and not p.gone)
	var any_rec := ps.filter(func(p): return not p.recommended_programs().is_empty()).size()
	_check(any_rec >= ps.size() - 1, "most inmates get recommended programs (%d/%d)" % [any_rec, ps.size()])
	var odds0 := 0.0
	for p in ps:
		odds0 += Brain.parole_success(p)
	var m0: float = Game.money
	Game.total_min = 1440.0 + 7.5 * 60.0
	var attended := 0
	for day in 6:
		for i in 2880:
			Game._step(0.5)
			if i % 40 == 0:
				for p in ps:
					if p.activity == "program":
						attended += 1
	var passed: int = int(Game.stats.get("programs_passed", 0))
	print("attendance samples %d, passed %d" % [attended, passed])
	_check(attended > 20, "inmates attend programs during Programs hours")
	_check(passed >= 3, "inmates pass programs within six days (%d)" % passed)
	var odds1 := 0.0
	var reform := 0.0
	for p in ps:
		odds1 += Brain.parole_success(p)
		reform += p.reform
	_check(reform > 0.0 and odds1 > odds0, "reform raises parole odds (%.2f -> %.2f)" % [odds0 / ps.size(), odds1 / ps.size()])
	# seats: never more students in class than desks
	var max_class := 0
	for i in 600:
		Game._step(0.5)
		var n := 0
		for p in ps:
			if p.activity == "program" and String(p.get_meta("prog", "")) in ["education", "anger", "substance"]:
				n += 1
		max_class = maxi(max_class, n)
	var desks: int = mp.find_object("school_desk", inf).size()
	_check(max_class <= desks, "never more students than desks (%d <= %d)" % [max_class, desks])
	Game.save_game()
	var snap := 0.0
	for p in Game.prisoners.values():
		if p.alive and not p.gone:
			snap += p.reform
	Game.load_game()
	var snap2 := 0.0
	for p in Game.prisoners.values():
		if p.alive and not p.gone:
			snap2 += p.reform
	_check(absf(snap - snap2) < 0.01, "reform survives save and load (%.1f vs %.1f)" % [snap, snap2])
	print("RESULT: %d failure(s)" % fails)
	quit(0)
