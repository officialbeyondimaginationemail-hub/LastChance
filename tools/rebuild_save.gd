extends SceneTree
## Rebuilds a lost restoration save from known facts. Writes to the path given as the first argument.
var Game: Node
func _initialize() -> void:
	_run()
func _run() -> void:
	Game = root.get_node("Game")
	var out: String = OS.get_cmdline_user_args()[0]
	Game.new_game("Marcus Vance", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": true})
	var mp = Game.map
	var Data = root.get_node("Data")
	# 1. junk: everything stripped and sold except one debris pile and one rat nest
	var kept_debris := false
	var kept_nest := false
	var salvage := 0
	for p in mp.objects.keys():
		var t := String(mp.objects[p].type)
		if not Data.OBJECTS.get(t, {}).get("junk", false):
			continue
		if t == "debris" and not kept_debris:
			kept_debris = true
			continue
		if t == "rat_nest" and not kept_nest:
			kept_nest = true
			continue
		if t == "generator_broken":
			mp.remove_object(p)
			mp.place_object(p, "generator")
			continue
		salvage += int(Data.OBJECTS[t].get("salvage", 0))
		mp.remove_object(p)
	# 2. walls repaired
	for x in PrisonMap.W:
		for y in PrisonMap.H:
			var v := Vector2i(x, y)
			if mp.get_t(v) == PrisonMap.T.WALL_DMG:
				mp.set_t(v, PrisonMap.T.WALL)
	# 3. secrets found, tunnel sealed
	for sp in mp.secrets.keys():
		var id: String = mp.secrets[sp]
		mp.secrets.erase(sp)
		Game.secrets_found.append(id)
		Game.flags[id] = true
		if id == "old_tunnel":
			Game.flags.tunnel_known = true
			Game.flags.tunnel_pos = [sp.x, sp.y]
			Game.flags.tunnel_sealed = true
	mp.tunnels.clear()
	# 4. fitted rooms
	var placed := {}
	for rt in ["cell", "kitchen", "shower", "reception", "office", "infirmary", "canteen"]:
		for r in mp.rooms_of_type(rt):
			for need in mp.room_missing(r):
				for t in r.tiles:
					if not mp.objects.has(t) and not mp.tile_solid(mp.get_t(t)) and mp.get_t(t) != PrisonMap.T.DOOR:
						mp.place_object(t, need)
						placed[need] = int(placed.get(need, 0)) + 1
						break
	# 16 canteen tables in total
	var canteen: Dictionary = mp.rooms_of_type("canteen")[0]
	var tables := 0
	for t in canteen.tiles:
		if mp.objects.has(t) and String(mp.objects[t].type) == "table":
			tables += 1
	var mn := Vector2i(999, 999)
	for t in canteen.tiles:
		mn = Vector2i(mini(mn.x, t.x), mini(mn.y, t.y))
	for t in canteen.tiles:
		if tables >= 16:
			break
		var o: Vector2i = t - mn
		if o.x % 2 == 1 and o.y % 2 == 1 and not mp.objects.has(t) and mp.get_t(t) != PrisonMap.T.DOOR and not mp.would_split(t):
			mp.place_object(t, "table")
			tables += 1
	mp.rebuild_nav()
	# 5. pests: 4 squatters and 5 rats left, no leftover inmates
	var sq := 0
	var rats := 0
	for a in Game.squatters:
		var k := String(a.kind)
		if k == "rat" and rats < 5:
			rats += 1
		elif k != "rat" and sq < 4:
			sq += 1
		else:
			a.gone = true
	Game.squatters = Game.squatters.filter(func(a): return not a.gone)
	for p in Game.prisoners.values():
		p.gone = true
	Game.prisoners.clear()
	Game.staff.clear()
	Game.jobs.clear()
	# 6. clock, money, log
	Game.total_min = 3240.0
	Game.money = 210.0
	Game.stats.days = 2
	Game.stats.salvaged = 1570
	Game.flags.gen_refund = true
	Game.add_money(1800, "other")
	Game.log_entries.clear()
	Game.add_log("Your Day 3 restoration was restored after a test overwrote the save.", "story")
	Game.add_log("Accounting found a duplicate generator repair invoice. $1,800 refunded.", "good")
	Game.save_path = out
	Game.save_game()
	print("REBUILT: money %d  tables %d  placed %s  squatters %d rats %d  pests %d  junk %d  status:" % [int(Game.money), tables, str(placed), sq, rats, Game.count_pests(), mp.count_junk()])
	for it in Game.restoration_status():
		print("  [%s] %s" % ["x" if it.done else " ", it.text])
	quit(0)
