extends SceneTree
## Loads a COPY of a save (path in args) headless and checks the player can dig out of a cash hole:
## duplicate generator refund, selling placed items, state grant, loan repayments, and reaching approval.
var Game: Node
var fails := 0
func _initialize() -> void:
	_run()
func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
func _run() -> void:
	Game = root.get_node("Game")
	root.get_node("Dialogue").force_off = true
	var args: Array = OS.get_cmdline_user_args()
	if args.is_empty():
		args = [ProjectSettings.globalize_path("res://tests/data/softlock_case.json")]
	# work on a throwaway copy: the game autosaves while the sim runs
	DirAccess.copy_absolute(args[0], ProjectSettings.globalize_path("user://test_save.json"))
	Game.save_path = "user://test_save.json"
	var ok: bool = Game.load_game()
	_check(ok, "save copy loads")
	print("money after load: %d   phase=%s" % [int(Game.money), Game.phase])
	var refunded := false
	for e in Game.log_entries:
		if str(e).contains("duplicate generator"):
			refunded = true
	_check(refunded, "duplicate generator charge refunded on load")
	var m0: float = Game.money
	var ids: Array = Game.funding_options().map(func(o): return o.id)
	_check(ids.has("grant_state") and ids.has("loan"), "restoration offers the state grant and a loan: %s" % str(ids))
	# sell spare canteen tables (keep one)
	var tables := []
	for p in Game.map.objects:
		if String(Game.map.objects[p].type) == "table":
			tables.append(p)
	var sold := 0
	for i in range(1, tables.size()):
		if Game.add_job("demolish", tables[i]) == "":
			sold += 1
	_check(sold == tables.size() - 1, "can queue selling %d spare tables in restoration" % sold)
	_check(Game.add_job("demolish", Vector2i(Game.map.L(0, 0))) != "", "walls still can't be demolished in restoration")
	var m1: float = Game.money
	Game.popup_choice("fund:grant_state")
	_check(absf(Game.money - (m1 + 2500.0)) < 1.0, "state grant paid")
	_check(not Game.funding_options().map(func(o): return o.id).has("grant_state") or not Game.funding_options().filter(func(o): return o.id == "grant_state")[0].ok, "grant can't be taken twice")
	# hire and run the sim until restoration is done
	for i in 2:
		Game.hire("worker")
	for i in 2:
		Game.hire("guard")
	Game.hire("cook")
	for p in Game.map.objects.keys():
		var t := String(Game.map.objects[p].type)
		if Data_junk(t):
			Game.add_job("clear", p)
	for a in Game.squatters:
		if not a.gone:
			Game.add_job("evict", Vector2i(a.pos), {"target": a.id})
	for i in 2400:
		Game._step(0.5)
		if Game.restoration_complete() and Game.jobs.is_empty():
			break
	for p in Game.map.objects:
		var jt := String(Game.map.objects[p].type)
		if Data_junk(jt):
			print("  junk left: %s at %s  tile=%d  reachable_from_gate=%s" % [jt, str(p), Game.map.get_t(p), str(Game.map.has_method("reachable"))])
	for a in Game.squatters:
		if not a.gone:
			var has_job := false
			for j in Game.jobs:
				if j.type == "evict" and int(j.data.target) == int(a.id):
					has_job = true
			print("  pest left: %s id=%d at %s activity=%s job=%s nav_ok=%s" % [a.kind, a.id, str(a.pos), str(a.get("activity")), str(has_job), str(not Game.map.astar_staff.is_point_solid(Vector2i(a.pos)))])
	for e in Game.log_entries:
		if str(e).contains("gave up") or str(e).to_lower().contains("evict"):
			print("  LOG: " + str(e.text))
	print("after work: money %d, jobs %d, day %d" % [int(Game.money), Game.jobs.size(), Game.day])
	for it in Game.restoration_status():
		if not it.done:
			print("  open item: " + it.text)
	_check(Game.restoration_complete(), "restoration can be completed from this save")
	_check(Game.money > 0.0, "still solvent after selling + grant (money %d)" % int(Game.money))
	# blocking a 1-tile-wide passage must be refused
	var corridor := Vector2i(-1, -1)
	for y in 72:
		for x in 96:
			var c := Vector2i(x, y)
			var mp = Game.map
			if mp.tile_solid(mp.get_t(c)) or mp.objects.has(c) or mp.get_t(c) == 8:
				continue
			if mp.tile_solid(mp.get_t(c + Vector2i(0, 1))) and mp.tile_solid(mp.get_t(c + Vector2i(0, -1))) \
					and not mp.tile_solid(mp.get_t(c + Vector2i(1, 0))) and not mp.tile_solid(mp.get_t(c + Vector2i(-1, 0))) and mp.room_at(c).is_empty() == false:
				corridor = c
				break
		if corridor.x >= 0:
			break
	_check(corridor.x >= 0 and Game.map.would_split(corridor), "a table in a 1-wide passage counts as blocking it (%s)" % str(corridor))
	# loan: take it, then a few days of repayments
	Game.popup_choice("fund:loan")
	var owed: float = float(Game.loan.left)
	_check(owed == 3600.0, "loan recorded ($3600 to repay)")
	Game._daily()
	_check(absf(float(Game.loan.left) - (owed - 180.0)) < 0.5, "a day's repayment is taken")
	Game.money = 50.0
	Game._daily()
	_check(int(Game.loan.late) == 1, "missed payment is recorded with a penalty (owed %d)" % int(Game.loan.left))
	print("RESULT: %d failure(s)" % fails)
	quit(0)
func Data_junk(t: String) -> bool:
	return bool(root.get_node("Data").OBJECTS.get(t, {}).get("junk", false))
