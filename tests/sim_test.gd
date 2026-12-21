extends SceneTree
## Headless simulation test. Run:
##   godot --headless --path . --script res://tests/sim_test.gd -- 12
## Plays the whole loop with no UI and prints stats so balance and runtime errors show up.

var days_to_run = 10
var Game: Node
var Brain: Node
var Data: Node

func _initialize() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	Data = root.get_node("Data")
	var args = OS.get_cmdline_user_args()
	if args.size() > 0:
		days_to_run = int(args[0])
	var seed_val = 4242
	if args.size() > 1:
		seed_val = int(args[1])
	seed(seed_val)
	Game.new_game("Tester", Agent.random_look())
	# an engaged player: answer every event popup with its first (usually most responsible) choice
	Game.popup.connect(func(_t, _b, _s, choices):
		if not choices.is_empty() and (String(choices[0].id).begins_with("ev:") or String(choices[0].id).begins_with("protest:")):
			Game.popup_choice(String(choices[0].id)))
	Game.log_added.connect(func(text, kind):
		if text.contains(" died") or text.contains("killed") or text.contains("COURT") or text.contains("Outbreak") or text.contains("OVERDOSE") \
				or (OS.get_environment("SIM_VERBOSE") != "" and (text.contains("strike") or text.contains("BLACKOUT") or text.contains("OVERLOAD") or text.contains("truck") or text.contains("spoiled") or text.contains("Nowhere") or text.contains("broke down") or text.contains("delivery") or text.contains("RIOT") or text.contains("PROTEST") or text.contains("sit-in") or text.contains("promise") or text.contains("Policy") or text.contains("let go") or text.contains("Hired") or text.contains("generator") or text.contains("electrician"))):
			print("  [day %d] %s" % [Game.day, text]))
	_restore()
	if not Game.restoration_complete():
		print("RESTORATION FAILED:")
		for a in Game.squatters:
			if not a.gone:
				print("  pest id=%d kind=%s pos=%s tile=%s solid_staff=%s path=%d" % [a.id, a.kind, a.pos, a.tile(), Game.map.astar_staff.is_point_solid(a.tile()), a.path.size()])
		for pr in Game.prisoners.values():
			if pr.leftover and not pr.gone:
				print("  leftover id=%d pos=%s" % [pr.id, pr.pos])
		print("  jobs left: ", Game.jobs.size())
		for j in Game.jobs:
			print("   job ", j.type, " ", j.pos, " fails=", j.fails, " worker=", j.worker)
		for it in Game.restoration_status():
			print("  [%s] %s" % ["x" if it.done else " ", it.text])
		quit(1)
		return
	Game.request_approval()
	Game.popup_choice("open_prison")
	print("== OPEN on day %d, money $%d, rating %.1f" % [Game.day, Game.money, Game.rating])
	Game.money += 6000
	var werr = Game.place_wing(9, 1, true)
	print("wing: [%s] cells now %d" % [werr, Game.map.rooms_of_type("cell").size()])
	var chaos = args.size() > 2 and args[2] == "chaos"
	if chaos:
		print("CHAOS MODE: random prison modes + random warden actions")
		print("solitary room: ", Game.designate_room("solitary", Game.map.L(31, 26), Game.map.L(32, 27), 2))
		Game.map.place_object(Game.map.L(31, 26), "bed")
	var last_day = Game.day
	var chaos_hour = -1
	var doc_done := false
	var guard_target = 3
	while Game.running and Game.day < Game.open_day + days_to_run:
		Game._step(0.5)
		if Game.day == Game.open_day + 6 and not Game.flags.get("sim_phones", false):
			Game.flags.sim_phones = true
			var cn: Dictionary = Game.map.rooms_of_type("canteen")[0]
			var placed := 0
			for t in cn.tiles:
				if placed < 2 and Game.add_job("build_obj", t, {"obj": "phone"}) == "":
					placed += 1
		if not doc_done and Game.day >= Game.open_day + 1 and Game.money > 2500:
			doc_done = true
			for r in Game.map.rooms_of_type("infirmary"):
				for t in r.tiles:
					if Game.add_job("build_obj", t, {"obj": "medbed"}) == "":
						break
				break
			Game.hire("doctor")
		# an engaged player answers a riot within a couple of hours (not in chaos mode)
		if not chaos and Game.riot.get("active", false):
			var age: float = Game.total_min - float(Game.riot.start)
			if age > 60.0 and age < 61.0:
				Brain.riot_negotiate()
			elif age > 150.0 and int(age) % 60 == 0:
				Brain.riot_tear_gas()
		# the player stamps prisoners as they arrive, and hires guards to keep up
		if not Game.intake_queue.is_empty():
			for p in Game.intake_queue.duplicate():
				var lvl = Game.ideal_security(p)
				var err = Game.stamp(p, lvl)
				if err != "":
					for alt in [1, 0, 2]:
						if Game.stamp(p, alt) == "":
							break
		if chaos and int(Game.tod / 60.0) != chaos_hour:
			chaos_hour = int(Game.tod / 60.0)
			if randf() < 0.3:
				var modes = Data.MODES.keys()
				Game.set_mode(modes[randi() % modes.size()])
			var actives = Game.active_prisoners()
			if actives.size() > 0 and randf() < 0.8:
				var tgt = actives[randi() % actives.size()]
				var kinds = ["intimidate", "shove", "restrain", "taze", "punch", "search", "search_cell", "bribe", "punish", "order_beating"]
				if randf() < 0.05:
					kinds.append("shoot")
				var k = kinds[randi() % kinds.size()]
				Brain.warden_action(k, tgt)
			if randf() < 0.1:
				var rn = Game.riot_roll_for_test() if Game.has_method("riot_roll_for_test") else null
		if Game.parole_queue.size() > 0:
			for id in Game.parole_queue.duplicate():
				Brain.resolve_parole(id, true)
		if Game.day != last_day:
			last_day = Game.day
			guard_target = maxi(3, int(Game.population() / 6.0) + 1)
			while Game.guards().size() < guard_target and Game.money > 600:
				Game.hire("guard")
			if Game.staff_of("janitor").is_empty() and Game.money > 400:
				Game.hire("janitor")
			var riot: String = "RIOT" if Game.riot.get("active", false) else ""
			var an = 0.0
			var st = 0.0
			var hu = 0.0
			var cnt = 0
			for q in Game.active_prisoners():
				an += q.emo.anger
				st += q.stress()
				hu += q.needs.hunger
				cnt += 1
			cnt = maxi(cnt, 1)
			if Game.day in [14, 18, 22, 26]:
				print("   rating parts: ", Game.rating_parts, " dirt %.2f" % Brain.avg_dirt())
			var nd := {}
			for q in Game.active_prisoners():
				for k in q.needs:
					nd[k] = float(nd.get(k, 0.0)) + float(q.needs[k]) / cnt
			var nds := ""
			for k in nd:
				nds += "%s %d " % [String(k).substr(0, 3), int(nd[k])]
			print("   needs: ", nds, " tension %d" % int(Game.tension()))
			print("day %2d pop %2d g%d rate %5.1f $%6d fights %2d riots %d dead %d esc %d | anger %4.1f stress %4.1f hunger %4.1f %s" % [
				Game.day, Game.population(), Game.guards().size(), Game.rating, Game.money, Game.stats.fights,
				Game.stats.riots, Game.stats.deaths, Game.stats.escapes, an / cnt, st / cnt, hu / cnt, riot])
	print("== END running=%s day=%d rating=%.1f money=$%d" % [Game.running, Game.day, Game.rating, Game.money])
	print("stats: ", Game.stats)
	print("fight causes: ", Brain.fight_causes)
	var log_tail = Game.log_entries.slice(maxi(0, Game.log_entries.size() - 14))
	for e in log_tail:
		print("  LOG[%s] %s" % [e.kind, e.text])
	# save / load round trip
	Game.save_game()
	var before_pop = Game.population()
	var before_money = Game.money
	var ok = Game.load_game()
	print("save/load ok=%s pop %d->%d money %d->%d" % [ok, before_pop, Game.population(), before_money, Game.money])
	for i in 400:
		Game._step(0.5)
	print("post-load sim ok, day %d" % Game.day)
	Game.delete_save()
	quit(0)

func _restore() -> void:
	for i in 3:
		Game.hire("worker")
	_run_until_jobs_done(1500)
	# stage 1: clear junk and repair walls
	for p in Game.map.objects.keys():
		if Data.OBJECTS[Game.map.objects[p].type].get("junk", false):
			Game.add_job("clear", p)
	for y in PrisonMap.H:
		for x in PrisonMap.W:
			var t = Vector2i(x, y)
			if Game.map.get_t(t) == PrisonMap.T.WALL_DMG and Game.map.is_owned(t):
				Game.add_job("repair_wall", t)
	for a in Game.squatters:
		Game.add_job("evict", a.tile(), {"target": a.id})
	for p in Game.prisoners.values():
		if p.leftover:
			Game.add_job("evict", p.tile(), {"target": p.id})
	_run_until_jobs_done(6000)
	print("after stage 1: money $%d junk %d walls %d pests %d day %d" % [Game.money, Game.map.count_junk(), Game.map.count_damaged_walls(), Game.count_pests(), Game.day])
	# stage 2: fit out
	for i in 9:
		var cx = 3 + 3 * i
		var r = Game.map.L(cx, 4)
		_build(r, "bed")
		_build(Game.map.L(cx + 1, 4), "toilet")
	_build(Game.map.L(5, 12), "table")
	_build(Game.map.L(9, 12), "table")
	_build(Game.map.L(15, 10), "stove")
	_build(Game.map.L(17, 10), "fridge")
	_build(Game.map.L(22, 10), "shower")
	_build(Game.map.L(24, 10), "shower")
	_build(Game.map.L(5, 21), "desk")
	_build(Game.map.L(22, 22), "desk")
	if Game.flags.get("tunnel_known", false) and not Game.flags.get("tunnel_sealed", false):
		var tp = Game.flags.tunnel_pos
		print("sealing tunnel: ", Game.add_job("seal", Vector2i(int(tp[0]), int(tp[1]))))
	# the generator is a junk object: repaired via the clear job (type changes to repair_gen)
	_run_until_jobs_done(6000)
	for i in 2:
		Game.hire("guard")
	Game.hire("cook")
	print("after stage 2: money $%d day %d" % [Game.money, Game.day])

func _run_until_jobs_done(max_steps: int) -> void:
	var n = 0
	while not Game.jobs.is_empty() and n < max_steps * 10:
		Game._step(0.5)
		n += 1

func _build(at: Vector2i, obj: String) -> void:
	var e: String = Game.add_job("build_obj", at, {"obj": obj})
	if e != "":
		print("BUILD REFUSED %s at %s: %s" % [obj, str(at), e])
