extends SceneTree
## Regime: per-level schedules drive behaviour, cell locks follow each occupant's regime, warnings, save/load.
var Game: Node
var Brain: Node
var fails := 0

func _initialize() -> void:
	_run()

func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

static func build_open_prison(G: Node, n_prisoners := 9) -> void:
	## Shared helper: a small working prison, open for business, with stamped inmates.
	G.new_game("Test", {"skin": Color("c68e63"), "hair": Color("1a1410"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	var mp = G.map
	for p in mp.objects.keys():
		mp.remove_object(p)
	for a in G.squatters:
		a.gone = true
	for p in G.prisoners.values():
		p.gone = true
	G.prisoners.clear()
	for y in PrisonMap.H:
		for x in PrisonMap.W:
			if mp.get_t(Vector2i(x, y)) == PrisonMap.T.WALL_DMG:
				mp.set_t(Vector2i(x, y), PrisonMap.T.WALL)
	for i in 9:
		mp.place_object(mp.L(3 + 3 * i, 4), "bed")
		mp.place_object(mp.L(4 + 3 * i, 4), "toilet")
	for t in [[5, 12], [9, 12], [5, 15], [9, 15]]:
		mp.place_object(mp.L(t[0], t[1]), "table")
	mp.place_object(mp.L(15, 10), "stove")
	mp.place_object(mp.L(17, 10), "fridge")
	mp.place_object(mp.L(22, 10), "shower")
	mp.place_object(mp.L(24, 10), "shower")
	mp.place_object(mp.L(5, 21), "desk")
	mp.place_object(mp.L(22, 22), "desk")
	for p in mp.objects.keys():
		if String(mp.objects[p].type) == "generator_broken":
			mp.remove_object(p)
			mp.place_object(p, "generator")
	var gens: Array = mp.find_object("generator")
	if gens.is_empty():
		mp.place_object(mp.L(28, 23), "generator")
	mp.tunnels.clear()
	mp.secrets.clear()
	mp.rebuild_nav()
	G.phase = "open"
	G.flags.opened = true
	G.hire("cook")
	G.hire("janitor")
	for i in 3:
		G.hire("guard")
	for i in n_prisoners:
		var p = G._queue_arrival(0, false)
		G.stamp(p, i % 3)

func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	seed(11)
	build_open_prison(Game)
	_check(Game.regime.size() == 3 and Game.regime[0].size() == 24, "three 24-hour regimes exist")
	_check(Game.regime_warnings().is_empty(), "the default (staggered) regime has no warnings: %s" % str(Game.regime_warnings()))
	# Maximum on strict, everyone else standard. 14:00 standard = yard, strict = yard (14), 13:00 strict = lockup.
	Game.apply_regime_preset("strict", 2)
	_check(Game.regime_act(2, 13) == "lockup" and Game.regime_act(1, 13) == "yard", "per-level presets apply")
	Game.total_min = 1440.0 + 12.5 * 60.0
	for i in 160:   # 80 game minutes: into the 13:00 block
		Game._step(0.5)
	var max_in_cell := 0
	var max_n := 0
	var med_yard := 0
	var med_n := 0
	for p in Game.prisoners.values():
		if not p.alive or p.gone:
			continue
		var r: Dictionary = Game.map.room_at(p.tile())
		if p.security == 2:
			max_n += 1
			if p.activity == "locked" and not r.is_empty() and r.id == p.cell_id:
				max_in_cell += 1
		elif p.security == 1:
			med_n += 1
			if p.activity in ["yard", "common", "free"]:
				med_yard += 1
	print("13:20  max locked in cell %d/%d   medium out %d/%d" % [max_in_cell, max_n, med_yard, med_n])
	_check(max_n > 0 and max_in_cell >= max_n - 1, "Maximum is locked in its cells during its lockup hour")
	_check(med_n > 0 and med_yard >= med_n - 1, "Medium is out in the yard at the same hour")
	# cell doors: a Maximum cell locks (occupant settled), a Medium cell does not
	var max_locked := false
	var med_open := true
	for d in Game.map.doors:
		var room: Dictionary = Game.map.door_room(d)
		if room.is_empty() or not Game.map.doors[d].kind == "cell":
			continue
		var occ = Game.prisoners.get(int(room.get("occupant", -1)))
		if occ == null:
			continue
		if occ.security == 2 and Game.map.door_locked(d):
			max_locked = true
		if occ.security == 1 and Game.map.door_locked(d):
			med_open = false
	_check(max_locked, "a Maximum cell door is locked during Maximum lockup")
	_check(med_open, "Medium cell doors stay open while Medium is in the yard")
	# warnings
	Game.apply_regime_preset("standard")
	for h in 24:
		Game.set_regime_slot(0, h, "lockup")
	var w: Array = Game.regime_warnings()
	_check(w.any(func(x): return String(x).contains("sleep")) and w.any(func(x): return String(x).contains("meal")), "a 24h-lockup regime warns about sleep and meals")
	Game.apply_regime_preset("standard")
	var mixed: bool = Game.regime_warnings().any(func(x): return String(x).contains("Predators"))
	_check(mixed, "identical regimes warn that Minimum and Maximum share rooms")
	# save / load round trip
	Game.set_regime_slot(1, 15, "programs")
	Game.save_game()
	Game.apply_regime_preset("work")
	Game.load_game()
	_check(Game.regime_act(1, 15) == "programs", "regime survives save and load")
	print("RESULT: %d failure(s)" % fails)
	quit(0)
