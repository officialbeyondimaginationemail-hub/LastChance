extends Node
## The predictive brain: needs, emotions, memory, relationships, gangs, fights, riots, escapes and staff AI.
## Cheap, always-on simulation for every inmate. (The generative LLM brain lives in Dialogue and only runs in conversations.)

const RIVALS := {
	"iron_saints": ["cuervos", "kings"], "cuervos": ["iron_saints", "bratva"], "kings": ["moretti", "iron_saints"],
	"moretti": ["kings", "bratva", "ledger"], "bratva": ["moretti", "cuervos"], "ledger": ["moretti"],
}
var _payphones := 0
var _yard_kit := 0
var fight_log: Array = []        # {"pos": Vector2, "t": game minute} for the danger overlay
var _cams: Array = []            # powered camera positions (tile centres)
var _cams_ver := -1
var stats_cam_spots := 0
var stats_md_hits := 0
var _haul_full_logged := false
var stats_patdowns := 0
const SOCIAL := ["yard", "common", "free", "chores", "muster", "work", "visit", "eat", "shower", "program"]
const CONTRABAND := ["shiv", "drugs", "phone", "tools", "cash"]

var gang_power := {}        # gang id -> 0..1
var gang_members := {}      # gang id -> [prisoner]
var dest := {}              # agent id -> room id they are heading for
var manhunts: Array = []
var _tick := 0
var _tunnel_rooms := {}     # room id -> true
var _fence_spots: Array = []
var _fence_version := -1
var _shake_found := 0
var _unsafe_logged := {}
var fight_causes := {}      # debug: why fights start

# ================================================================== main step
func step(dt: float) -> void:
	_tick += 1
	for p in Game.prisoners.values():
		_prisoner_step(p, dt)
	for s in Game.staff.values():
		_staff_step(s, dt)
	for a in Game.squatters:
		if not a.gone:
			_pest_step(a, dt)
	if _tick % 2 == 0:
		_contacts(dt * 2.0)
		update_doors()
	if _tick % 4 == 0:
		_update_incidents()
	_update_riot(dt)

# ================================================================== prisoners
func _prisoner_step(p: Prisoner, dt: float) -> void:
	if not p.alive or p.gone:
		return
	# a locked door stops prisoners (rioters smash through, escapees use staff routes)
	if not p.path.is_empty() and p.activity != "riot" and p.activity != "escape":
		var nxt: Vector2i = p.path[0]
		if Game.map.door_locked(nxt) and p.tile() != nxt:
			p.path.clear()
	p.step(dt)
	p.state_time += dt
	if p.bubble_time > 0.0:
		p.bubble_time -= dt
		if p.bubble_time <= 0.0:
			p.bubble = ""
	if p.leftover:
		_wander_leftover(p, dt)
		return
	p.days_left -= dt / 1440.0
	_decay(p, dt)
	_metal_detector(p)
	p.think_cd -= dt
	match p.activity:
		"restrained":
			p.restrained_for -= dt
			if p.restrained_for <= 0.0:
				_after_restraint(p)
		"solitary", "locked_pen":
			p.solitary_for -= dt
			p.change("depression", 0.03 * dt)
			if p.solitary_for <= 0.0:
				_set_act(p, "free")
				p.think_cd = 0.0
		"cower":
			p.solitary_for -= dt
			p.path.clear()
			if p.solitary_for <= 0.0:
				_set_act(p, "free")
				p.think_cd = 0.0
		"fight":
			_fight_step(p, dt)
		"protest":
			_protest_step(p, dt)
		"riot":
			_riot_step(p, dt)
		"escape":
			_escape_step(p, dt)
		_:
			_apply_activity(p, dt)
			if p.think_cd <= 0.0:
				p.think_cd = randf_range(2.5, 7.0)
				_think(p)

func _wander_leftover(p: Prisoner, _dt: float) -> void:
	if not p.has_path() and randf() < 0.01:
		var t := Game.map.nearest_walkable(p.tile() + Vector2i(randi_range(-3, 3), randi_range(-1, 1)))
		p.go_to(Game.map, t)

func _set_act(p: Prisoner, act: String) -> void:
	if p.activity != act:
		p.activity = act
		p.state = "idle"
		p.state_time = 0.0

func _decay(p: Prisoner, dt: float) -> void:
	var n: Dictionary = p.needs
	var asleep := p.activity == "sleep" and not p.moving
	n.hunger = maxf(0.0, n.hunger - 0.10 * dt)
	# locked up at mealtime (solitary, lockdown, lockup): a tray comes to the door
	if p.activity == "heal":
		n.sleep = minf(100.0, n.sleep + 0.15 * dt)
	if (p.activity in ["solitary", "locked_pen", "locked", "restrained", "heal"]) and (Game.regime_act(p.security) == "eat" or Game.mode == "lockdown" or p.activity == "heal") and n.hunger < 70.0:
		var hour := int(Game.total_min / 60.0)
		if int(p.get_meta("tray_hour", -1)) != hour:
			p.set_meta("tray_hour", hour)
			n.hunger = minf(100.0, n.hunger + 45.0)
			Game.add_money(-0.6, "food")
	if not asleep:
		n.sleep = maxf(0.0, n.sleep - 0.045 * dt)
	n.hygiene = maxf(0.0, n.hygiene - 0.035 * dt)
	n.fun = maxf(0.0, n.fun - 0.035 * dt)
	n.family = maxf(0.0, n.family - 0.0065 * dt)
	n.freedom = maxf(0.0, n.freedom - 0.006 * dt)
	n.safety = clampf(n.safety + (55.0 - n.safety) * 0.004 * dt, 0.0, 100.0)
	var unmet := 0.0
	for k in ["hunger", "sleep", "hygiene", "fun", "family"]:
		unmet += clampf((45.0 - n[k]) / 45.0, 0.0, 1.0) * (2.5 if k == "hunger" else 1.0)   # starving counts most
	var e: Dictionary = p.emo
	# anger drifts toward a target set by temperament and unmet needs (events add temporary spikes)
	var target_anger: float = p.agg * 15.0 + unmet * 19.0 + maxf(0.0, 40.0 - e.hope) * 0.3
	if Game.total_min < float(Game.flags.get("heat_until", 0.0)):
		target_anger += 10.0
		if not Game.flags.get("heat_showers", false):
			n.hygiene = maxf(0.0, n.hygiene - 0.02 * dt)
	e.anger = clampf(e.anger + (target_anger - e.anger) * 0.006 * dt, 0.0, 100.0)
	p.change("depression", ((100.0 - n.fun) / 100.0 * 0.008 + (100.0 - n.family) / 100.0 * 0.004 - 0.009) * dt)
	if e.fear > 8.0:
		p.change("fear", -0.008 * dt)
	e.hope = clampf(e.hope + (40.0 - e.hope) * 0.001 * dt, 0.0, 100.0)
	if n.hunger <= 0.0:
		p.health -= 0.02 * dt
	if p.health < 100.0 and p.activity != "heal":
		p.health = minf(100.0, p.health + 0.004 * dt)
	if p.health <= 0.0:
		Game.kill_prisoner(p, "died of his injuries")
	var t := p.tile()
	if Game.map.inb(t):
		var i := Game.map.idx(t)
		Game.map.dirt[i] = minf(1.0, Game.map.dirt[i] + 0.0003 * dt)

func _in_room(p: Prisoner, rtype: String) -> bool:
	var r: Dictionary = Game.map.room_at(p.tile())
	if r.is_empty():
		return false
	if rtype == "cell":
		return r.id == p.cell_id
	return r.type == rtype

func _has_functional(rtype: String) -> bool:
	for r in Game.map.rooms_of_type(rtype):
		if Game.map.room_functional(r):
			return true
	return false

func _want(p: Prisoner) -> Dictionary:
	var m: String = Game.mode
	var act: String = Game.regime_act(p.security)
	var mp: PrisonMap = Game.map
	if m == "lockdown" or m == "riot_response":
		return {"act": "locked", "room": "cell"}
	if m == "evacuation":
		return {"act": "muster", "room": "yard"}
	if m == "shakedown" and act != "sleep":
		return {"act": "muster", "room": "yard"}
	if m == "curfew" and act in ["free", "yard", "programs", "visits"]:
		return {"act": "locked", "room": "cell"}
	if m == "visitation" and act in ["yard", "free", "work"]:
		act = "visits"
	var yard_ok := not mp.rooms_of_type("yard").is_empty()
	match act:
		"sleep":
			return {"act": "sleep", "room": "cell"}
		"lockup":
			return {"act": "locked", "room": "cell"}
		"shower":
			return {"act": "shower", "room": "shower"}
		"eat":
			return {"act": "eat", "room": "canteen"}
		"work":
			var job := work_room(p)
			if job != "":
				return {"act": "work", "room": job}
			return {"act": "chores", "room": "canteen"}
		"yard":
			if yard_ok:
				return {"act": "yard", "room": "yard"}
			return _free_choice(p)
		"programs":
			var pr := program_room(p)
			if pr != "":
				return {"act": "program", "room": pr}
			return _free_choice(p)
		"visits":
			if not mp.rooms_of_type("visitation").is_empty():
				return {"act": "visit", "room": "visitation"}
			return _free_choice(p)
	return _free_choice(p)

func _free_choice(p: Prisoner) -> Dictionary:
	## Free time: prisoners pick what they need most.
	var mp: PrisonMap = Game.map
	if p.needs.hygiene < 45.0 and not mp.rooms_of_type("shower").is_empty():
		return {"act": "shower", "room": "shower"}
	var yard_ok := not mp.rooms_of_type("yard").is_empty()
	var common_ok := not mp.rooms_of_type("common").is_empty()
	var slot := (p.id + int(Game.tod / 60.0)) % 3
	if yard_ok and (p.needs.freedom < 40.0 or slot == 0) and Game.tod < 20.0 * 60.0:
		return {"act": "yard", "room": "yard"}
	if common_ok and slot != 2:
		return {"act": "common", "room": "common"}
	return {"act": "free", "room": "corridor"}

func work_room(p: Prisoner) -> String:
	## Where this prisoner works (spread across functional job rooms).
	var opts := []
	if _has_functional("workshop") and Game.logi.powered("workbench"):
		opts.append("workshop")
	if _has_functional("laundry") and Game.logi.powered("laundry"):
		opts.append("laundry")
	if p.security < 2 and Game.meal_hot():
		opts.append("kitchen")       # kitchen hands (not maximum security: knives)
	if p.security == 0:
		opts.append("corridor")      # cleaning crew
	if opts.is_empty():
		return ""
	return opts[p.id % opts.size()]

func program_room(p: Prisoner) -> String:
	## The room of the first enrolled, unfinished program that has a teacher, a room and a free seat right now.
	if Game.pol("enrollment") == "auto":
		for id in p.recommended_programs():
			if not p.enrolled.has(id) and not p.program_done(id):
				p.enrolled.append(id)
	for id in p.enrolled:
		if p.program_done(id):
			continue
		var d: Dictionary = Data.PROGRAMS[id]
		if not _has_functional(d.room) or not Game.staff_of(d.staff).any(func(s): return s.available()):
			continue
		var seats := 0
		for r in Game.map.rooms_of_type(d.room):
			seats += Game.map.find_object(d.seat, r).size() * int(d.per_seat)
		var taken := 0
		for o in Game.prisoners.values():
			if o != p and o.activity == "program" and String(o.get_meta("prog", "")) == id:
				taken += 1
		if taken >= seats:
			continue
		p.set_meta("prog", id)
		return d.room
	return ""

func _goto_room(p: Agent, rtype: String, staff_nav := false) -> bool:
	var mp: PrisonMap = Game.map
	var r: Dictionary = {}
	if rtype == "cell" and p is Prisoner:
		r = mp.rooms.get(p.cell_id, {})
	else:
		var opts := mp.rooms_of_type(rtype)
		if opts.is_empty():
			return false
		r = opts[(p.id + int(Game.total_min / 90.0)) % opts.size()] if rtype != "yard" else opts[0]
	if r.is_empty():
		return false
	var cur: Dictionary = mp.room_at(p.tile())
	if not cur.is_empty() and cur.id == r.id:
		dest[p.id] = r.id
		return true
	if dest.get(p.id, -1) == r.id and p.has_path():
		return true
	var t := mp.random_tile_in_room(r, staff_nav)
	if t.x < 0:
		return false
	var ok := p.go_to(mp, t, staff_nav)
	if ok:
		dest[p.id] = r.id
	return ok

func _wander_in_room(p: Agent, staff_nav := false) -> void:
	var r: Dictionary = Game.map.room_at(p.tile())
	if r.is_empty():
		return
	var t := Game.map.random_tile_in_room(r, staff_nav)
	if t.x >= 0:
		p.go_to(Game.map, t, staff_nav)

func _think(p: Prisoner) -> void:
	if p.activity in ["fight", "restrained", "solitary", "escape", "dead", "escaped", "riot", "protest"]:
		return
	if Game.riot.get("active", false) and _riot_join_check(p):
		return
	_consider_escape(p)
	if p.escape_plan == "fence" and p.activity in ["yard", "muster"] and _in_room(p, "yard"):
		if _guard_near(p.pos, 10.0) == null and randf() < 0.35 and _begin_fence_attempt(p):
			return
	if p.escape_plan == "rush" or (p.escape_plan != "" and Game.mode == "evacuation" and randf() < 0.4):
		if _begin_gate_rush(p):
			return
	_voice(p)
	if p.emo.anger > 62.0 and randf() < 0.05:
		_vandalize(p)
	if p.health < 55.0 and Game.doctor_ready():
		_set_act(p, "heal")
		_goto_room(p, "infirmary")
		return
	var w := _want(p)
	_set_act(p, w.act)
	if not _goto_room(p, w.room):
		if not p.has_path() and randf() < 0.4:
			_wander_in_room(p)
	elif not p.has_path() and w.act in ["yard", "common", "free", "chores", "muster", "visit"] and randf() < 0.55:
		_wander_in_room(p)

func _apply_activity(p: Prisoner, dt: float) -> void:
	if p.has_path():
		return
	var n: Dictionary = p.needs
	match p.activity:
		"sleep":
			if _in_room(p, "cell"):
				n.sleep = minf(100.0, n.sleep + 0.28 * dt)
				p.change("anger", -0.01 * dt)
		"eat":
			if _in_room(p, "canteen"):
				_eat(p, dt)
		"shower":
			if _in_room(p, "shower"):
				var good := _has_functional("shower")
				n.hygiene = minf(100.0, n.hygiene + (3.0 if good else 0.5) * dt)
		"yard":
			if _in_room(p, "yard"):
				n.fun = minf(100.0, n.fun + (0.6 + (0.35 if _yard_kit > 0 else 0.0)) * dt)
				n.freedom = minf(100.0, n.freedom + 0.15 * dt)
		"common":
			if _in_room(p, "common"):
				var tv := Game.pol("tv") == "on" and Game.privileged(p) and Game.logi.powered("tv")
				n.fun = minf(100.0, n.fun + (0.9 if tv else 0.3) * dt)
				_phone_time(p, dt)
		"free", "chores", "muster":
			n.fun = minf(100.0, n.fun + (0.28 if p.activity == "free" else 0.12) * dt)
			if p.activity == "free":
				_phone_time(p, dt)
		"work":
			var room: Dictionary = Game.map.room_at(p.tile())
			if not room.is_empty() and room.type == "corridor":
				# cleaning crew scrubs the floor around them
				var t := p.tile()
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						var q := t + Vector2i(dx, dy)
						if Game.map.inb(q):
							var i := Game.map.idx(q)
							Game.map.dirt[i] = maxf(0.0, Game.map.dirt[i] - 0.004 * dt)
			elif not room.is_empty() and room.type == "kitchen":
				Game.flags.kitchen_hands = int(Game.flags.get("kitchen_hands", 0)) + 1
				if randf() < 0.0003 * dt * p.agg:
					_give_contraband(p, "shiv")   # a knife walks out of the kitchen
			var ct: Dictionary = Game.flags.get("contract", {})
			Game.add_money(0.1 * dt * (1.3 if p.program_done("trade") else 1.0) * (2.0 if not ct.is_empty() else 1.0), "labor")
			if not ct.is_empty():
				ct.hours = float(ct.hours) + dt / 60.0
			n.fun = minf(100.0, n.fun + 0.1 * dt)
			p.change("depression", -0.01 * dt)
			if randf() < 0.0004 * dt * p.greed:
				_give_contraband(p, "tools")
		"visit":
			n.family = minf(100.0, n.family + (3.5 if Game.pol("visits") == "contact" else 2.2) * dt)
		"program":
			_attend(p, dt)
			p.change("anger", -0.05 * dt)
		"heal":
			if _in_room(p, "infirmary") and Game.doctor_ready():
				p.health = minf(100.0, p.health + 0.7 * dt)
				if p.health >= 95.0:
					_set_act(p, "free")
		"locked":
			if p.escape_plan == "tunnel":
				_dig(p, dt)
	if p.activity == "sleep" and p.escape_plan == "tunnel" and _in_room(p, "cell"):
		_dig(p, dt)

const MENU := {"basic": {"cost": 0.7, "fill": 1.9, "anger": 0.02, "hope": -0.01},
	"standard": {"cost": 1.5, "fill": 2.4, "anger": -0.04, "hope": 0.02},
	"good": {"cost": 2.6, "fill": 2.9, "anger": -0.09, "hope": 0.05}}

func _eat(p: Prisoner, dt: float) -> void:
	var hot: bool = Game.meal_hot()
	var m: Dictionary = MENU[Game.pol("menu")]
	if Game.flags.get("hunger_strike", false):
		return
	if p.state != "eating":
		p.state = "eating"
		p.state_time = 0.0
		if not hot:
			Game.flags.cold_meals_today = int(Game.flags.get("cold_meals_today", 0)) + 1
		if hot and Game.logi.take_meal(Game.map):
			p.set_meta("hot", true)
		else:
			p.set_meta("hot", false)
			Game.add_money(-0.6, "food")      # emergency cold ration
	hot = bool(p.get_meta("hot", false))
	if p.needs.hunger < 98.0 and p.state_time < 30.0:
		p.needs.hunger = minf(100.0, p.needs.hunger + (float(m.fill) if hot else 1.15) * dt)
		p.change("anger", (float(m.anger) if hot else 0.15) * dt)
		p.change("hope", (float(m.hope) if hot else -0.02) * dt)
		if hot and Game.pol("menu") == "good" and p.health < 100.0:
			p.health = minf(100.0, p.health + 0.02 * dt)

func _attend(p: Prisoner, dt: float) -> void:
	var id := String(p.get_meta("prog", ""))
	if id == "" or not Data.PROGRAMS.has(id):
		return
	var d: Dictionary = Data.PROGRAMS[id]
	if not _in_room(p, d.room):
		return
	var teacher := false
	var r: Dictionary = Game.map.room_at(p.tile())
	for s in Game.staff_of(d.staff):
		if s.available() and not r.is_empty() and Game.map.room_at(s.tile()).get("id", -1) == r.id:
			teacher = true
			break
	if not teacher:
		return
	var st: Dictionary = p.programs.get(id, {"h": 0.0, "done": false, "tries": 0})
	st.h = float(st.h) + dt / 60.0
	p.programs[id] = st
	p.needs.fun = minf(100.0, p.needs.fun + 0.05 * dt)
	p.change("hope", 0.01 * dt)
	if float(st.h) >= float(d.hours):
		_program_exam(p, id)

func _program_exam(p: Prisoner, id: String) -> void:
	var d: Dictionary = Data.PROGRAMS[id]
	var st: Dictionary = p.programs[id]
	st.tries = int(st.tries) + 1
	var chance := clampf(0.55 + p.cun * 0.25 + p.emo.hope / 400.0 - p.emo.anger / 250.0 - p.emo.depression / 300.0, 0.15, 0.95)
	if randf() < chance:
		st.done = true
		p.enrolled.erase(id)
		p.reform = minf(100.0, p.reform + float(d.reform))
		p.change("hope", 15.0)
		p.change("respect", 5.0)
		match id:
			"anger":
				p.agg = maxf(0.05, p.agg * 0.75)
			"substance":
				p.contraband.erase("drugs")
				p.traits.erase("addict")
			"faith":
				p.change("anger", -15.0)
				p.change("hope", 10.0)
		Game.stats.programs_passed = int(Game.stats.get("programs_passed", 0)) + 1
		Game.add_money(Data.PROGRAM_GRANT, "gov")
		Game.change_rating(0.25, "")
		p.remember(Game.day, "I passed %s. First thing I ever finished." % d.name, 0.9)
		Game.add_log("%s passed %s. The state pays a $%d results grant." % [p.display_name(), d.name, Data.PROGRAM_GRANT], "good")
	else:
		st.h = float(d.hours) * 0.4
		p.change("hope", -6.0)
		Game.add_log("%s failed the %s exam and will retake it." % [p.display_name(), d.name], "info")
	p.programs[id] = st

# ------------------------------------------------------------------ security
func monitoring() -> bool:
	## Cameras only matter if someone watches them: a powered console in a Security Room with a guard posted there.
	if not Game.logi.powered("cctv_console"):
		return false
	for r in Game.map.rooms_of_type("security"):
		if not Game.map.room_functional(r):
			continue
		for g in Game.guards():
			if g.available() and g.post == r.id and Game.map.room_at(g.tile()).get("id", -1) == r.id:
				return true
	return false

func _refresh_cams() -> void:
	if _cams_ver == Game.map.version:
		return
	_cams_ver = Game.map.version
	_cams.clear()
	for t in Game.map.find_object("camera"):
		_cams.append(Vector2(t) + Vector2(0.5, 0.5))

func _camera_sees(pos: Vector2) -> bool:
	if not Game.logi.powered("camera") or not monitoring():
		return false
	_refresh_cams()
	for c in _cams:
		if c.distance_to(pos) <= 6.5:
			return true
	return false

func camera_tiles() -> Array:
	_refresh_cams()
	return _cams

func is_watched(pos: Vector2) -> bool:
	return _guard_near(pos, 8.0) != null or _camera_sees(pos)

func assign_posts() -> void:
	## Fill the deployment plan with available guards (lowest ids first); the rest roam.
	var guards: Array = Game.guards().filter(func(g): return g.alive and not g.gone)
	guards.sort_custom(func(a, b): return a.id < b.id)
	for g in guards:
		if not Game.deploy.has(g.post) or not Game.map.rooms.has(g.post):
			g.post = -1
	for rid in Game.deploy:
		if not Game.map.rooms.has(rid):
			continue
		var want: int = Game.deploy[rid]
		var have := guards.filter(func(g): return g.post == rid)
		while have.size() > want:
			have.pop_back().post = -1
		for g in guards:
			if have.size() >= want:
				break
			if g.post == -1:
				g.post = rid
				have.append(g)

func _metal_detector(p: Prisoner) -> void:
	var t := p.tile()
	if p.get_meta("md_tile", Vector2i(-9, -9)) == t:
		return
	p.set_meta("md_tile", t)
	var mp: PrisonMap = Game.map
	if not mp.objects.has(t) or mp.objects[t].type != "metal_detector" or not Game.logi.powered("metal_detector"):
		return
	var metal := p.contraband.filter(func(c): return c in ["shiv", "tools", "phone"])
	if metal.is_empty():
		return
	stats_md_hits += 1
	var g := _guard_near(p.pos, 10.0)
	if g != null:
		for m in metal:
			p.contraband.erase(m)
		Game.add_log("METAL DETECTOR: %s caught %s with %s." % [g.name, p.display_name(), ", ".join(metal)], "good")
		Game.punish(p, "contraband")
	else:
		Game.add_log("METAL DETECTOR alarm: %s walked through carrying metal. No guard nearby." % p.display_name(), "warn")
		_add_incident("patdown", t, [p.id])

func _disease_hour() -> void:
	var sick: Array = Game.prisoners.values().filter(func(p): return p.alive and not p.gone and p.sick)
	if sick.is_empty():
		return
	var doc: bool = Game.doctor_ready() or Game.total_min < float(Game.flags.get("emergency_doctor_until", 0.0))
	var dirt := avg_dirt()
	var all_p: Array = Game.prisoners.values().filter(func(p): return p.alive and not p.gone and not p.sick)
	for p in sick:
		p.health -= 0.5
		p.needs.fun = maxf(0.0, p.needs.fun - 4.0)
		if p.health <= 0.0:
			Game.kill_prisoner(p, "died of fever")
			continue
		if randf() < (0.3 if doc else 0.06):
			p.sick = false
			continue
		if not all_p.is_empty() and randf() < 0.06 * (1.0 + dirt * 2.0) * (0.3 if Game.mode == "lockdown" else 1.0):
			all_p[randi() % all_p.size()].sick = true

func _drug_hour(p: Prisoner) -> void:
	## Drugs: a high now, addiction and overdoses later. Addicts without drugs crave them.
	var addict := p.traits.has("addict")
	if p.contraband.has("drugs") and randf() < 0.35:
		p.contraband.erase("drugs")
		p.needs.fun = minf(100.0, p.needs.fun + 25.0)
		p.change("anger", -8.0)
		p.change("depression", -5.0)
		Game.stats.drug_use = int(Game.stats.get("drug_use", 0)) + 1
		if not addict and randf() < 0.12:
			p.traits.append("addict")
		if randf() < (0.05 if addict else 0.02):
			p.health -= 55.0
			Game.stats.overdoses = int(Game.stats.get("overdoses", 0)) + 1
			Game.add_log("OVERDOSE: %s collapsed. Get him to a doctor." % p.display_name(), "bad", p.tile())
			Game.change_rating(-0.8, "Drug overdose")
			if p.health <= 0.0:
				Game.kill_prisoner(p, "died of an overdose")
	elif addict and not p.contraband.has("drugs"):
		p.change("anger", 0.6)
		p.needs.fun = maxf(0.0, p.needs.fun - 1.5)

func recruit_informant(p: Prisoner) -> String:
	if p.informant:
		return "%s already informs for you." % p.display_name()
	if p.leader:
		return "A gang leader will never inform."
	var chance := informant_chance(p)
	if randf() < chance:
		p.informant = true
		p.remember(Game.day, "I agreed to tell the Warden things. If they find out, I'm dead.", 1.0)
		Game.add_log("%s agreed to be an informant ($30 a day)." % p.display_name(), "story")
		return "%s will talk. Keep it quiet." % p.display_name()
	p.change("anger", 10.0)
	p.add_rel(-1, -20.0)
	if p.gang != "" and randf() < 0.4:
		for o in Game.prisoners.values():
			if o.gang == p.gang:
				o.change("anger", 3.0)
		Game.add_log("%s refused and told his gang the Warden is fishing for snitches." % p.display_name(), "warn")
	return "%s refused." % p.display_name()

func informant_chance(p: Prisoner) -> float:
	return clampf(0.15 + p.emo.fear / 250.0 + p.emo.hope / 300.0 + p.greed * 0.25 - p.emo.anger / 200.0 - (0.15 if p.gang != "" else 0.0) - p.agg * 0.15, 0.03, 0.85)

func _informant_hour(p: Prisoner) -> void:
	## Tips: escape plans (above), contraband stashes and gang trouble.
	if randf() < 0.12:
		var holders := Game.prisoners.values().filter(func(o): return o != p and o.alive and not o.gone and not o.contraband.is_empty() and o.rel(p.id) > -60.0)
		if not holders.is_empty():
			var o: Prisoner = holders[randi() % holders.size()]
			Game.add_log("INFORMANT: %s says %s is hiding %s. Guards will toss his cell." % [p.display_name(), o.display_name(), o.contraband[0]], "story")
			if o.cell_id >= 0 and not Game.search_queue.has(o.cell_id):
				Game.search_queue.append(o.cell_id)

# ------------------------------------------------------------------ visible emotions
const COMPLAINTS := {
	"hunger": ["I'm STARVING in here!", "When do we eat?!", "This slop isn't food!", "Feed us!"],
	"sleep": ["Can't sleep. Can't think.", "Let us sleep, man!", "I'm dead on my feet."],
	"hygiene": ["I stink. We ALL stink.", "When's the last time we showered?", "This place is filthy!"],
	"fun": ["So. Bored.", "Nothing to do in this hole.", "I'm losing my mind in here."],
	"family": ["I haven't seen my kids in weeks.", "Let me call my mom!", "No visits, no letters, nothing."],
	"safety": ["Somebody's gonna get shanked.", "I don't feel safe here.", "Watch your back, man."],
	"freedom": ["Let us OUT already!", "I need some air!", "Caged like animals!"],
}

func worst_need(p: Prisoner) -> String:
	var w := ""
	var v := 999.0
	for k in COMPLAINTS:
		var x: float = float(p.needs[k])
		if x < v:
			v = x
			w = k
	return w

func _voice(p: Prisoner) -> void:
	## Inmates say what's wrong. The angrier they are, the louder and more often.
	if p.bubble != "" or randf() > 0.08 + p.emo.anger / 400.0:
		return
	var wn := worst_need(p)
	var low := float(p.needs[wn]) < 35.0
	if p.emo.anger > 70.0:
		p.say(Data.rand_from(["I'm gonna burn this place down!", "Screw this place!", "Somebody's gonna pay!", "WE'RE NOT ANIMALS!"]), 3.5)
	elif low:
		p.say(Data.rand_from(COMPLAINTS[wn]), 3.5)
	elif p.activity in ["locked", "solitary", "locked_pen"] and p.emo.anger > 45.0:
		p.say(Data.rand_from(["LET ME OUT!", "*rattles the bars*", "Open this door!"]), 3.0)

func _vandalize(p: Prisoner) -> void:
	## Furious inmates smash things when nobody is watching.
	if _guard_near(p.pos, 6.0) != null:
		return
	var mp: PrisonMap = Game.map
	var t := p.tile()
	var breakable := {"toilet": "toilet_broken", "shower": "shower_broken", "stove": "stove_broken", "camera": "camera_broken", "tv": "", "table": "", "bench": "", "phone": ""}
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var q := t + Vector2i(dx, dy)
			if mp.objects.has(q) and breakable.has(mp.objects[q].type):
				var ot: String = mp.objects[q].type
				var nt: String = breakable[ot]
				mp.remove_object(q)
				if nt != "":
					mp.place_object(q, nt)
				mp.rebuild_nav()
				p.say(Data.rand_from(["*SMASH*", "Take THAT!", "How do you like it now?!"]), 3.0)
				p.change("anger", -12.0)
				p.misconducts += 1
				dirty_area(q, 2, 0.15)
				Game.stats.vandalism = int(Game.stats.get("vandalism", 0)) + 1
				Game.add_log("VANDALISM: %s smashed the %s in the %s." % [p.display_name(), Data.OBJECTS[ot].name.to_lower(), Data.ROOMS[mp.room_at(q).get("type", "corridor")].name], "bad", q)
				return

func _protest_check() -> void:
	## Three or more furious inmates in the same room stage a sit-in. Handle it before it becomes a riot.
	if Game.riot.get("active", false) or Game.phase != "open" or not Game.protest.is_empty():
		return
	if Game.tension() < 35.0 or Game.total_min - float(Game.flags.get("last_protest", -99999.0)) < 1440.0:
		return
	var by_room := {}
	for p in Game.prisoners.values():
		if p.alive and not p.gone and p.emo.anger > 60.0 and p.activity in SOCIAL:
			var r: Dictionary = Game.map.room_at(p.tile())
			if not r.is_empty() and r.type in ["canteen", "yard", "common", "corridor", "shower"]:
				if not by_room.has(r.id):
					by_room[r.id] = []
				by_room[r.id].append(p)
	for rid in by_room:
		var group: Array = by_room[rid]
		if group.size() >= 3 and randf() < 0.5:
			var counts := {}
			for p in group:
				var w := worst_need(p)
				counts[w] = int(counts.get(w, 0)) + 1
			var cause := ""
			var best := 0
			for k in counts:
				if counts[k] > best:
					best = counts[k]
					cause = k
			if best < 2 or float(group[0].needs[cause]) > 45.0 and best < 3:
				continue     # no shared grievance, no sit-in
			Game.flags.last_protest = Game.total_min
			Game.start_protest(rid, group, cause)
			return

const LIFE_NEWS := [
	{"text": "%s's wife filed for divorce. He found out by letter.", "anger": 30.0, "dep": 20.0, "say": "She's leaving me... and I'm stuck in HERE!"},
	{"text": "%s's appeal was denied.", "anger": 35.0, "dep": 10.0, "say": "Denied?! I'm innocent, man!"},
	{"text": "%s's mother passed away. He can't go to the funeral.", "anger": 15.0, "dep": 40.0, "say": "I couldn't even say goodbye..."},
	{"text": "Someone stole %s's commissary stash.", "anger": 30.0, "dep": 0.0, "say": "Who took my stuff?! Somebody's gonna bleed.", "grudge": true},
	{"text": "%s heard his cellmate talking about him behind his back.", "anger": 25.0, "dep": 0.0, "say": "You got something to say to me?", "grudge": true},
	{"text": "%s got a letter from his daughter. He keeps reading it.", "anger": -20.0, "dep": -15.0, "say": "My little girl drew me a picture.", "hope": 15.0},
	{"text": "%s's parole lawyer says his case looks good.", "anger": -15.0, "dep": -10.0, "say": "I might actually get out of here.", "hope": 20.0},
	{"text": "%s lost a bet on the game and owes the wrong people.", "anger": 20.0, "dep": 10.0, "say": "I'll pay, I'll pay, just give me time...", "grudge": true},
]

func _life_news() -> void:
	## Personal news: drama that happens even in a well-run prison.
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover or randf() > 0.06:
			continue
		var n: Dictionary = LIFE_NEWS[randi() % LIFE_NEWS.size()]
		p.change("anger", float(n.anger))
		p.change("depression", float(n.dep))
		if n.has("hope"):
			p.change("hope", float(n.hope))
		p.say(String(n.say), 6.0)
		p.remember(Game.day, String(n.text) % p.display_name(), 0.7)
		Game.add_log(String(n.text) % p.display_name(), "bad" if float(n.anger) > 0.0 else "good", p.tile())
		if n.get("grudge", false):
			var others: Array = Game.prisoners.values().filter(func(o): return o != p and o.alive and not o.gone and not o.leftover)
			if not others.is_empty():
				var o: Prisoner = others[randi() % others.size()]
				p.add_rel(o.id, -45.0)
		return    # at most one piece of news per day keeps it readable

func _protest_step(p: Prisoner, dt: float) -> void:
	p.path.clear()
	if p.bubble == "" and randf() < 0.02 * dt:
		p.say(Data.rand_from(["WE WANT CHANGE!", "No justice, no peace!", "We're not moving!", String(Data.rand_from(COMPLAINTS.get(String(Game.protest.get("cause", "fun")), ["We want change!"])))]), 3.0)

func _phone_time(p: Prisoner, dt: float) -> void:
	var ph := Game.pol("phone")
	if ph == "off":
		p.needs.family = maxf(0.0, p.needs.family - 0.006 * dt)
	elif Game.privileged(p) and _payphones > 0:
		p.needs.family = minf(100.0, p.needs.family + 0.05 * dt)

func _dig(p: Prisoner, dt: float) -> void:
	var open_tunnel: bool = _tunnel_rooms.has(p.cell_id)
	if not open_tunnel and not p.contraband.has("tools"):
		return
	p.escape_progress += (1.4 if open_tunnel else 0.12) * dt
	if p.escape_progress >= 100.0:
		_do_escape(p, "through a tunnel under the cell")

# ------------------------------------------------------------------ memory, relations
func init_relations(p: Prisoner) -> void:
	for o in Game.prisoners.values():
		if o == p or not o.alive or o.gone or o.leftover:
			continue
		var r := 0.0
		if p.gang != "" and p.gang == o.gang:
			r += 35.0
		elif p.gang != "" and o.gang != "" and RIVALS.get(p.gang, []).has(o.gang):
			r -= 30.0
		if p.hometown == o.hometown:
			r += 12.0
		if p.old_rival and o.gang == "ledger":
			r -= 60.0
		if o.old_rival and p.gang == "ledger":
			r -= 60.0
		if r != 0.0:
			p.add_rel(o.id, r)
			o.add_rel(p.id, r)

func on_death(p: Prisoner) -> void:
	dest.erase(p.id)
	for o in Game.prisoners.values():
		if o == p or not o.alive or o.gone:
			continue
		var r: float = o.rel(p.id)
		if r > 25.0:
			o.change("anger", 12.0 + r * 0.15)
			o.change("depression", 6.0)
			o.remember(Game.day, "%s was killed in this prison." % p.display_name(), 0.9)
		elif o.pos.distance_to(p.pos) < 8.0:
			o.change("fear", 8.0)
		o.relations.erase(p.id)
	if p.leader and p.gang != "":
		_leader_lost(p.gang)

func _leader_lost(g: String) -> void:
	var members: Array = gang_members.get(g, []).filter(func(m): return m.alive and not m.gone)
	for m in members:
		m.leader = false
		m.change("anger", 8.0)
	if members.size() >= 4:
		Game.add_log("The %s lost their leader and split apart." % Data.GANGS[g].name, "warn")
		for i in range(0, members.size(), 2):
			members[i].gang = ""
	else:
		Game.add_log("The %s are in disarray without their leader." % Data.GANGS[g].name, "info")

func dirty_area(tile: Vector2i, radius: int, amount: float) -> void:
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var q := tile + Vector2i(dx, dy)
			if Game.map.inb(q):
				var i := Game.map.idx(q)
				Game.map.dirt[i] = minf(1.0, Game.map.dirt[i] + amount)

func avg_dirt() -> float:
	var s := 0.0
	var n := 0
	for y in range(3, 25):
		for x in range(2, 30):
			s += Game.map.dirt[Game.map.idx(Game.map.L(x, y))]
			n += 1
	return s / maxf(1.0, n)

# ------------------------------------------------------------------ contacts & fights
func _contacts(dt: float) -> void:
	var buckets := {}
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover or not (p.activity in SOCIAL):
			continue
		var key := Vector2i(floori(p.pos.x / 3.0), floori(p.pos.y / 3.0))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(p)
	for key in buckets:
		var list: Array = buckets[key]
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var k2: Vector2i = key + Vector2i(dx, dy)
				if not buckets.has(k2):
					continue
				var other: Array = buckets[k2]
				for a in list:
					for b in other:
						if a.id < b.id and a.pos.distance_to(b.pos) < 1.9:
							_pair(a, b, dt)

func _pair(a: Prisoner, b: Prisoner, dt: float) -> void:
	var same := a.gang != "" and a.gang == b.gang
	var rival: bool = a.gang != "" and b.gang != "" and RIVALS.get(a.gang, []).has(b.gang)
	if same:
		a.add_rel(b.id, 0.04 * dt)
		b.add_rel(a.id, 0.04 * dt)
	elif rival:
		a.add_rel(b.id, -0.05 * dt)
		b.add_rel(a.id, -0.05 * dt)
	else:
		var d := 0.01 * dt if a.quirk == b.quirk and a.quirk != "none" else 0.003 * dt
		a.add_rel(b.id, d)
		b.add_rel(a.id, d)
	if a.activity == "fight" or b.activity == "fight":
		return
	_maybe_fight(a, b, dt)
	if a.activity != "fight":
		_maybe_fight(b, a, dt)

func _maybe_fight(a: Prisoner, b: Prisoner, dt: float) -> void:
	if Game.total_min - a.last_fight < 240.0 or Game.total_min - b.last_fight < 240.0:
		return
	var base := 0.0
	var cause := ""
	var r: float = a.rel(b.id)
	if r < -40.0:
		base += 0.0012
		cause = "enemies"
	if a.gang != "" and b.gang != "" and RIVALS.get(a.gang, []).has(b.gang):
		base += 0.0008
		cause = "rival gangs"
	if b.targeted > 0.5 and a.agg > 0.4:
		base += 0.0015 * b.targeted
		cause = "targeted inmate"
	if a.old_rival and b.gang == "ledger":
		base += 0.004
		cause = "old rival"
	if a.security > b.security and b.security >= 0 and a.agg > 0.4:
		# your regime put different security levels in the same room: the dangerous one preys on the softer one
		base += 0.0007 * float(a.security - b.security) * a.agg
		b.needs.safety = maxf(0.0, b.needs.safety - 0.05 * dt)
		if cause == "":
			cause = "security levels mixed"
	if base <= 0.0:
		return
	base *= (a.emo.anger / 60.0 + a.agg)
	# a dangerous inmate in a softer wing preys on the people around him: the cost of a bad stamp at intake
	base *= 1.0 + 0.6 * float(maxi(0, Game.ideal_security(a) - a.security))
	if Game.mode == "shakedown":
		base *= 1.4
	base *= 1.0 - a.deterrence
	if Game.logi.dark:
		base *= 1.5
	if _guard_near(a.pos, 7.0) != null:
		base *= 0.3
	if randf() < base * dt:
		fight_causes[cause] = int(fight_causes.get(cause, 0)) + 1
		_start_fight(a, b)

func _start_fight(a: Prisoner, b: Prisoner) -> void:
	fight_log.append({"pos": a.pos, "t": Game.total_min})
	if fight_log.size() > 200:
		fight_log.pop_front()
	a.last_fight = Game.total_min
	b.last_fight = Game.total_min
	a.activity = "fight"
	b.activity = "fight"
	a.fight_target = b.id
	b.fight_target = a.id
	a.state_time = 0.0
	b.state_time = 0.0
	a.path.clear()
	b.path.clear()
	a.say("You're dead!" if a.agg > 0.5 else "Back off!", 4.0)
	Game.stats.fights += 1
	Game.incidents_today += 1
	var where: Dictionary = Game.map.room_at(a.tile())
	var place: String = Data.ROOMS[where.type].name if not where.is_empty() else "the halls"
	Game.add_log("FIGHT in %s: %s vs %s." % [place, a.display_name(), b.display_name()], "warn", a.tile())
	_add_incident("fight", a.tile(), [a.id, b.id])
	for o in Game.prisoners.values():
		if o == a or o == b or not o.alive or o.gone or o.leftover:
			continue
		var d: float = o.pos.distance_to(a.pos)
		if d > 9.0:
			continue
		o.change("fear", 4.0)
		o.needs.safety = maxf(0.0, o.needs.safety - 6.0)
		var ra: float = o.rel(a.id)
		var rb: float = o.rel(b.id)
		if (ra > 40.0 or rb > 40.0) and o.activity in SOCIAL and o.agg > 0.45 and randf() < 0.18 and d < 5.0:
			# friends and gang-mates pile in against the other side
			var enemy: Prisoner = b if ra >= rb else a
			o.activity = "fight"
			o.fight_target = enemy.id
			o.state_time = 0.0
			o.path.clear()
			_add_incident("fight", a.tile(), [o.id])

func _attack_warden(p: Prisoner) -> void:
	if p.activity in ["restrained", "solitary", "locked_pen", "dead"] or not Game.warden.get("mode3d", false):
		return
	p.activity = "fight"
	p.fight_target = -2
	p.state_time = 0.0
	p.path.clear()
	p.say(Data.rand_from(["You're done, Warden!", "Big mistake.", "Come on then!"]), 3.0)
	Game.add_log("%s attacks the Warden!" % p.display_name(), "bad")
	_add_incident("fight", p.tile(), [p.id])

func _fight_warden_step(p: Prisoner, dt: float) -> void:
	var w: Dictionary = Game.warden
	if not w.get("mode3d", false) or not w.get("alive", true) or p.health < 35.0 or p.state_time > 14.0:
		_end_fight(p, false)
		return
	var wp: Vector2 = w.pos
	if p.pos.distance_to(wp) > 1.3:
		if not p.has_path() or int(p.state_time * 2.0) % 4 == 0:
			p.go_to(Game.map, Vector2i(floori(wp.x), floori(wp.y)), true)
		return
	p.path.clear()
	p.facing = (wp - p.pos).normalized()
	var weapon := 1.8 if p.contraband.has("shiv") else 1.0
	Game.damage_warden((0.25 + p.agg * 0.5) * weapon * dt, p.display_name())

func _fight_step(p: Prisoner, dt: float) -> void:
	if p.fight_target == -2:
		_fight_warden_step(p, dt)
		return
	var t: Prisoner = Game.prisoners.get(p.fight_target)
	if t == null or not t.alive or t.gone or t.activity in ["restrained", "solitary", "dead"]:
		_end_fight(p, false)
		return
	if p.pos.distance_to(t.pos) > 1.6:
		if p.state_time > 25.0:
			_end_fight(p, false)
		elif not p.has_path():
			p.go_to(Game.map, t.tile())
		return
	p.path.clear()
	var weapon := 1.9 if p.contraband.has("shiv") else 1.0
	var dmg := (0.35 + p.agg * 0.7) * weapon * dt * randf_range(0.6, 1.3)
	t.health -= dmg
	t.change("fear", 0.15 * dt)
	t.needs.safety = maxf(0.0, t.needs.safety - 0.8 * dt)
	if t.health <= 0.0:
		var killer := p.display_name()
		Game.kill_prisoner(t, "killed in a fight with %s" % killer)
		p.remember(Game.day, "I killed %s." % t.display_name(), 1.0)
		p.change("respect", 0.0)
		_end_fight(p, true)
		return
	if t.health < 32.0 and randf() < 0.06 * dt:
		t.change("fear", 25.0)
		t.add_rel(p.id, -30.0)
		p.add_rel(t.id, -10.0)
		t.remember(Game.day, "%s beat me badly." % p.display_name(), 0.8)
		_end_fight(p, true)
		_end_fight(t, true)
		return
	if p.state_time > 14.0:
		_end_fight(p, false)

func _end_fight(p: Prisoner, _decisive: bool) -> void:
	if p.activity != "fight":
		return
	p.fight_target = -1
	_set_act(p, "free")
	p.think_cd = randf_range(1.0, 3.0)
	p.change("anger", -10.0)

func _after_restraint(p: Prisoner) -> void:
	var off := p.offence
	p.offence = ""
	if off != "" and p.alive:
		Game.punish(p, off)
	if p.activity == "restrained":
		_set_act(p, "free")
		p.think_cd = 0.0

func send_to_solitary(p: Prisoner, mins: float) -> void:
	var cell: Dictionary = {}
	for r in Game.map.rooms_of_type("solitary"):
		cell = r
		break
	if not cell.is_empty() and p.alive:
		_set_act(p, "solitary")
		p.solitary_for = mins
		var t := Game.map.random_tile_in_room(cell)
		if t.x >= 0:
			p.go_to(Game.map, t)
		else:
			p.activity = "locked_pen"
	else:
		_set_act(p, "locked_pen")
		p.solitary_for = mins
		var r: Dictionary = Game.map.rooms.get(p.cell_id, {})
		if not r.is_empty():
			var t2 := Game.map.random_tile_in_room(r)
			if t2.x >= 0:
				p.go_to(Game.map, t2)

func restrain(p: Prisoner, minutes: float, offence := "") -> void:
	if offence != "":
		p.offence = offence
	p.path.clear()
	_set_act(p, "restrained")
	p.restrained_for = minutes
	p.fight_target = -1
	p.escape_progress = 0.0 if p.escape_plan == "fence" else p.escape_progress
	p.seen = false

# ------------------------------------------------------------------ contraband
func _give_contraband(p: Prisoner, item: String) -> void:
	if p.contraband.size() < 3 and not p.contraband.has(item):
		p.contraband.append(item)

func _guard_near(pos: Vector2, r: float) -> Staff:
	for s in Game.staff.values():
		if s.role == "guard" and s.available() and s.pos.distance_to(pos) <= r:
			return s
	return null

# ------------------------------------------------------------------ escapes
func _consider_escape(p: Prisoner) -> void:
	if p.escape_plan != "" or Game.phase != "open":
		return
	var gap := maxi(0, Game.ideal_security(p) - p.security)
	var chance: float = p.esc * (0.4 + p.cun) * 0.00018 * (1.0 + gap * 0.8) * (1.4 - p.emo.hope / 100.0)
	if _tunnel_rooms.has(p.cell_id):
		chance *= 6.0
	if Game.mode == "lockdown":
		chance *= 0.3
	chance *= 1.0 - p.deterrence * 0.8
	if Game.pol("phone") == "on":
		chance *= 1.15
	if randf() < chance:
		if _tunnel_rooms.has(p.cell_id):
			p.escape_plan = "tunnel"
		elif p.contraband.has("tools") and randf() < 0.5:
			p.escape_plan = "tunnel"
		else:
			p.escape_plan = "fence"
		p.escape_progress = 0.0
		p.plan_known = false
		p.remember(Game.day, "I'm getting out of here. One way or another.", 0.9)

func _refresh_fence() -> void:
	if _fence_version == Game.map.version:
		return
	_fence_version = Game.map.version
	_fence_spots.clear()
	var mp: PrisonMap = Game.map
	for r in mp.rooms_of_type("yard"):
		for t in r.tiles:
			if mp.get_t(t + Vector2i.RIGHT) == PrisonMap.T.FENCE and t.x + 1 == mp.owned.end.x - 1:
				if not mp.astar_pris.is_point_solid(t):
					_fence_spots.append(t)

func _begin_fence_attempt(p: Prisoner) -> bool:
	_refresh_fence()
	if _fence_spots.is_empty():
		return false
	var spot: Vector2i = _fence_spots[randi() % _fence_spots.size()]
	p.goal = spot
	_set_act(p, "escape")
	p.seen = false
	return p.go_to(Game.map, spot)

func _begin_gate_rush(p: Prisoner) -> bool:
	var gate: Vector2i = Game.map.L(6, 30)
	p.goal = gate
	_set_act(p, "escape")
	p.seen = false
	return p.go_to(Game.map, gate, true)

func _escape_step(p: Prisoner, dt: float) -> void:
	if p.goal.x < 0:
		_set_act(p, "free")
		return
	if p.tile() != p.goal:
		if not p.has_path():
			if not p.go_to(Game.map, p.goal, true):
				_set_act(p, "free")
				return
		return
	var gate_rush: bool = p.goal == Game.map.L(6, 30)
	var g := _guard_near(p.pos, 3.0 if gate_rush else 8.0)
	var cam := not gate_rush and _camera_sees(p.pos)
	if (g != null or cam) and not p.seen:
		if cam and g == null:
			stats_cam_spots += 1
		p.seen = true
		p.plan_known = true
		_add_incident("escape", p.tile(), [p.id])
		Game.add_log("%s is trying to escape!" % p.display_name(), "bad", p.tile())
	p.escape_progress += (6.0 if gate_rush else 2.5) * dt
	if p.escape_progress >= 100.0:
		_do_escape(p, "through the gate" if gate_rush else "over the fence")

func _do_escape(p: Prisoner, how: String) -> void:
	p.gone = true
	p.activity = "escaped"
	p.escape_plan = ""
	p.path.clear()
	Game._free_cell(p)
	var sev: int = Data.CRIMES[p.primary_crime()].sev
	Game.stats.escapes += 1
	Game.incidents_today += 2
	Game.change_rating(-(2.0 + sev * 2.0), "%s escaped %s" % [p.display_name(), how])
	Game.add_log("ESCAPE! %s (%s) got out %s." % [p.display_name(), Data.CRIMES[p.primary_crime()].name, how], "bad")
	manhunts.append({"p": p, "end": Game.day + 4, "sev": sev})
	for inc in Game.incidents.duplicate():
		if inc.type == "escape" and inc.ids.has(p.id):
			Game.incidents.erase(inc)

func _resolve_manhunts() -> void:
	for m in manhunts.duplicate():
		var chance := 0.25 + minf(0.3, Game.guards().size() * 0.04)
		if randf() < chance:
			manhunts.erase(m)
			var p: Prisoner = m.p
			Game.add_log("MANHUNT: %s was recaptured. He needs to be processed again." % p.display_name(), "good")
			Game.change_rating(1.0 + m.sev * 0.5, "")
			p.gone = false
			p.alive = true
			p.escape_plan = ""
			p.escape_progress = 0.0
			p.security = -1
			p.cell_id = -1
			p.activity = "free"
			p.health = 60.0
			p.change("anger", 20.0)
			Game.prisoners.erase(p.id)
			Game.intake_queue.append(p)
			Game.intake_arrival[p.id] = Game.total_min
			Game.intake_changed.emit()
		elif Game.day >= m.end:
			manhunts.erase(m)
			Game.add_log("The trail went cold. %s is still out there." % m.p.display_name(), "bad")

# ================================================================== doors
func lights_out(sec := 1) -> bool:
	return Game.regime_act(sec) in ["sleep", "lockup"] or Game.mode in ["lockdown", "curfew", "riot_response"]

func _cell_lock_time(door: Vector2i) -> bool:
	## A cell door locks when its occupant's regime says sleep/lockup (empty cells follow Medium).
	var r: Dictionary = Game.map.door_room(door)
	var sec := 1
	if not r.is_empty():
		var p: Prisoner = Game.prisoners.get(int(r.get("occupant", -1)))
		if p != null and p.alive and not p.gone:
			sec = p.security
	return lights_out(sec)

func update_doors() -> void:
	## Doors open for whoever is next to them; cell doors lock at lights-out once their occupant is home.
	var mp: PrisonMap = Game.map
	if mp == null or mp.doors.is_empty():
		return
	var people: Array = []
	for p in Game.prisoners.values():
		if p.alive and not p.gone:
			people.append(p)
	for s in Game.staff.values():
		if s.alive and not s.gone and not s.hostage:
			people.append(s)
	for a in Game.squatters:
		if not a.gone and a.kind != "rat":
			people.append(a)
	var wpos: Vector2 = Game.warden.get("pos", Vector2(-99, -99))
	for p in mp.doors:
		var d: Dictionary = mp.doors[p]
		var want_lock := false
		match String(d.mode):
			"locked":
				want_lock = true
			"open":
				want_lock = false
			_:
				if d.kind == "cell":
					want_lock = _cell_lock_time(p) and _cell_settled(p)
				elif d.kind == "solitary":
					want_lock = _solitary_occupied(p)
		mp.set_door_locked(p, want_lock)
		var c := Vector2(p) + Vector2(0.5, 0.5)
		var open := wpos.distance_squared_to(c) < 1.8
		if not open:
			for a in people:
				if a.pos.distance_squared_to(c) < 1.4:
					# a locked door only opens for staff (keys) and rioters (they break it)
					if want_lock and a is Prisoner and a.activity != "riot":
						continue
					open = true
					break
		d.open = open

func _cell_settled(door: Vector2i) -> bool:
	var r: Dictionary = Game.map.door_room(door)
	if r.is_empty():
		return true
	var occ: int = int(r.get("occupant", -1))
	if occ == -1:
		return true
	var p: Prisoner = Game.prisoners.get(occ)
	if p == null or not p.alive or p.gone:
		return true
	var here: Dictionary = Game.map.room_at(p.tile())
	return not here.is_empty() and here.id == r.id

func _solitary_occupied(door: Vector2i) -> bool:
	var r: Dictionary = Game.map.door_room(door)
	if r.is_empty():
		return false
	for p in Game.prisoners.values():
		if p.alive and not p.gone and p.activity in ["solitary", "locked_pen"]:
			var here: Dictionary = Game.map.room_at(p.tile())
			if not here.is_empty() and here.id == r.id:
				return true
	return false

func set_door_mode(p: Vector2i, mode: String) -> String:
	var mp: PrisonMap = Game.map
	if not mp.doors.has(p):
		return "That is not a door."
	mp.doors[p].mode = mode
	update_doors()
	match mode:
		"locked": return "Door locked. Prisoners can't pass; staff have keys."
		"open": return "Door held unlocked, even at lights-out."
		_: return "Door back on automatic (cells lock at lights-out)."

# ================================================================== incidents
func _add_incident(type: String, pos: Vector2i, ids: Array) -> void:
	for inc in Game.incidents:
		if inc.type == type and Vector2(inc.pos).distance_to(Vector2(pos)) < 6.0:
			for i in ids:
				if not inc.ids.has(i):
					inc.ids.append(i)
			return
	var known: bool = type in ["riot", "body", "patdown"] or is_watched(Vector2(pos) + Vector2(0.5, 0.5))
	Game.incidents.append({"id": Game.next_incident_id, "type": type, "pos": pos, "ids": ids, "t0": Game.total_min, "claimed": [], "known": known})
	Game.next_incident_id += 1

func _incident(id: int) -> Dictionary:
	for inc in Game.incidents:
		if inc.id == id:
			return inc
	return {}

func _update_incidents() -> void:
	for inc in Game.incidents.duplicate():
		if not inc.get("known", true):
			var c := Vector2(inc.pos) + Vector2(0.5, 0.5)
			if _guard_near(c, 8.0) != null:
				inc.known = true
			elif _camera_sees(c):
				inc.known = true
				stats_cam_spots += 1
				Game.add_log("CCTV: the security room spotted a %s." % inc.type, "info")
			elif inc.type == "fight" and Game.total_min - inc.t0 > 5.0:
				inc.known = true       # the shouting carries
		match inc.type:
			"fight":
				var live := false
				for i in inc.ids:
					var q: Prisoner = Game.prisoners.get(i)
					if q != null and q.alive and q.activity == "fight":
						live = true
						inc.pos = q.tile()
				if not live:
					Game.incidents.erase(inc)
			"escape":
				var live2 := false
				for i in inc.ids:
					var q2: Prisoner = Game.prisoners.get(i)
					if q2 != null and q2.alive and not q2.gone and q2.activity == "escape":
						live2 = true
				if not live2:
					Game.incidents.erase(inc)
			"body":
				if Game.total_min - inc.t0 > 120.0:
					for i in inc.ids:
						var b: Prisoner = Game.prisoners.get(i)
						if b != null:
							b.gone = true
					Game.incidents.erase(inc)
	if Game.mode == "shakedown" and Game.search_queue.is_empty():
		var busy := false
		for s in Game.staff.values():
			if s.activity == "search":
				busy = true
		if not busy:
			Game.add_log("SHAKEDOWN complete: %d contraband items and tools found." % _shake_found, "good" if _shake_found > 0 else "info")
			_shake_found = 0
			Game.set_mode("normal")

# ================================================================== riots
func start_riot(center: Vector2, cause: String) -> void:
	if Game.riot.get("active", false) or Game.phase != "open":
		return
	Game.riot = {"active": true, "start": Game.total_min, "center": center, "peak": 0, "deaths": 0, "damage": 0.0,
		"hostages": 0, "cooldown": 0.0, "cause": cause}
	Game.stats.riots += 1
	Game.incidents_today += 3
	Game.add_log("RIOT! %s. Decide fast." % cause, "bad", Vector2i(center))
	if not Game.warden.get("mode3d", false):
		# managing from the office: your guards walk you out to the gatehouse
		Game.warden.pos = Vector2(Game.map.L(6, 29)) + Vector2(0.5, 0.5)
		Game.add_log("Your guards escort you to the gatehouse until it's over.", "info")
	var joined := 0
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover:
			continue
		if p.pos.distance_to(center) < 14.0 and p.emo.anger > 35.0 and p.activity not in ["restrained", "solitary", "locked_pen"]:
			_join_riot(p)
			joined += 1
	if joined == 0:
		for p in Game.prisoners.values():
			if p.alive and not p.gone and not p.leftover and p.activity not in ["restrained", "solitary", "locked_pen"]:
				_join_riot(p)
				joined += 1
				if joined >= 3:
					break
	_add_incident("riot", Vector2i(center), [])

func _join_riot(p: Prisoner) -> void:
	p.path.clear()
	p.fight_target = -1
	_set_act(p, "riot")
	p.goal = Vector2i(-1, -1)
	p.say("RIOT!", 4.0)

func _riot_join_check(p: Prisoner) -> bool:
	if p.activity in ["restrained", "solitary", "locked_pen"]:
		return false
	if Game.mode in ["lockdown", "riot_response"] and _in_room(p, "cell"):
		return false
	var centre: Vector2 = Game.riot.center
	var nearest := 1e9
	for o in Game.prisoners.values():
		if o.alive and not o.gone and o.activity == "riot":
			nearest = minf(nearest, o.pos.distance_to(p.pos))
	var chance := 0.0
	if nearest < 7.0:
		chance = 0.12 + p.emo.anger / 400.0 + p.agg * 0.1
	elif p.pos.distance_to(centre) < 10.0:
		chance = 0.05
	if p.gang != "" and _gang_riot_members(p.gang) > 1:
		chance += 0.1
	if randf() < chance and p.emo.anger > 30.0 and p.agg > 0.2:
		_join_riot(p)
		return true
	return false

func _gang_riot_members(g: String) -> int:
	var n := 0
	for o in gang_members.get(g, []):
		if o.alive and o.activity == "riot":
			n += 1
	return n

func _update_riot(dt: float) -> void:
	var rt: Dictionary = Game.riot
	if not rt.get("active", false):
		return
	var parts := 0
	var centre := Vector2.ZERO
	for p in Game.prisoners.values():
		if p.alive and not p.gone and p.activity == "riot":
			parts += 1
			centre += p.pos
	if parts > 0:
		rt.center = centre / parts
	rt.peak = maxi(int(rt.peak), parts)
	rt.cooldown = maxf(0.0, float(rt.cooldown) - dt)
	for inc in Game.incidents:
		if inc.type == "riot":
			inc.pos = Vector2i(rt.center)
	var hostages := 0
	for s in Game.staff.values():
		if s.hostage and s.alive:
			hostages += 1
	rt.hostages = hostages
	if parts == 0 and hostages == 0:
		_end_riot()
	elif parts == 0 and hostages > 0:
		for s in Game.staff.values():
			s.hostage = false
			if s.activity == "hostage":
				s.activity = "idle"
		rt.hostages = 0

func evacuate_warden() -> String:
	if not Game.riot.get("active", false):
		return "There is no riot."
	if Game.warden.get("evacuated", false):
		return "You're already outside the fence."
	Game.warden.evacuated = true
	Game.change_rating(-3.0, "The Warden fled his own prison")
	Game.add_log("The Warden was driven out past the fence. The press will love that.", "warn")
	return "You're safe outside the fence. The riot is your guards' problem now."

func _end_riot() -> void:
	Game.warden.evacuated = false
	Game.flags.last_riot_end = Game.total_min
	var rt: Dictionary = Game.riot
	var mins: float = Game.total_min - float(rt.start)
	var damage: float = float(rt.damage)
	var penalty := 3.0 + float(rt.peak) * 0.35 + mins / 60.0 * 0.8 + float(rt.deaths) * 1.5 + damage / 400.0
	penalty = minf(penalty, 25.0)
	Game.add_money(-damage, "other")
	Game.change_rating(-penalty, "The riot (%d inmates, %d min, $%d damage)" % [int(rt.peak), int(mins), int(damage)])
	Game.add_log("The riot is over. Repairs cost $%d. Everyone is on edge." % int(damage), "warn")
	for p in Game.prisoners.values():
		if p.alive and not p.gone:
			p.change("anger", 5.0)
			p.change("fear", 6.0)
			p.change("hope", -5.0)
	for s in Game.staff.values():
		s.hostage = false
		if s.activity == "hostage":
			s.activity = "idle"
	Game.riot = {"active": false}
	for inc in Game.incidents.duplicate():
		if inc.type == "riot":
			Game.incidents.erase(inc)
	if Game.mode == "riot_response":
		Game.set_mode("lockdown")

func _riot_step(p: Prisoner, dt: float) -> void:
	if not Game.riot.get("active", false):
		_set_act(p, "free")
		return
	if p.health < 25.0:
		p.say("I give up!", 3.0)
		_stand_down(p)
		return
	var rt: Dictionary = Game.riot
	rt.damage = float(rt.damage) + 0.4 * dt
	var elapsed: float = Game.total_min - float(rt.start)
	# riots burn out: exhaustion, fear and the hours wear rioters down
	var tired: float = 0.0015 + elapsed / 60.0 * 0.0012 + p.emo.fear / 100.0 * 0.004
	if randf() < tired * dt:
		p.say(Data.rand_from(["I'm done.", "Forget this.", "Not worth it."]), 3.0)
		_stand_down(p)
		return
	var target: Agent = null
	var tkind := ""
	# priority: warden (after a while), nearest free guard, nearest hated inmate, else smash things
	if elapsed > 360.0 and p.agg > 0.45 and bool(Game.warden.alive) and not Game.warden.get("evacuated", false):
		if p.pos.distance_to(Game.warden.pos) < 40.0:
			tkind = "warden"
	if tkind == "":
		var bd := 1e9
		for s in Game.staff.values():
			if s.role == "guard" and s.alive and not s.gone and not s.hostage and s.available():
				var d: float = s.pos.distance_to(p.pos)
				if d < bd and d < 12.0:
					bd = d
					target = s
					tkind = "guard"
	if tkind == "" and p.esc > 0.55 and p.escape_plan != "" and randf() < 0.01:
		_begin_gate_rush(p)
		return
	if tkind == "":
		if not p.has_path() and randf() < 0.08:
			var o := Game.map.nearest_walkable(p.tile() + Vector2i(randi_range(-6, 6), randi_range(-4, 4)), true)
			p.go_to(Game.map, o, true)
		dirty_area(p.tile(), 1, 0.01 * dt)
		return
	var goal_pos: Vector2 = Game.warden.pos if tkind == "warden" else target.pos
	var dist := p.pos.distance_to(goal_pos)
	if dist > 1.5:
		if not p.has_path() or p.state_time > 3.0:
			p.state_time = 0.0
			p.go_to(Game.map, Vector2i(floori(goal_pos.x), floori(goal_pos.y)), true)
		return
	p.path.clear()
	if tkind == "warden":
		Game.damage_warden((0.3 + p.agg * 0.5) * dt, "a rioter")
	elif tkind == "guard":
		var s: Staff = target
		var armor := 0.4 if s.tier >= 3 else 1.0
		s.health -= (0.3 + p.agg * 0.6) * dt * armor
		var crowd := 0
		for o in Game.prisoners.values():
			if o.alive and o.activity == "riot" and o.pos.distance_to(s.pos) < 2.5:
				crowd += 1
		if s.health <= 0.0:
			Game.kill_staff(s, "beaten by rioters")
			rt.deaths = int(rt.deaths) + 1
		elif (s.health < 35.0 or crowd >= 3) and randf() < 0.03 * dt:
			s.hostage = true
			s.activity = "hostage"
			s.path.clear()
			Game.add_log("%s was taken hostage!" % s.name, "bad")

func _stand_down(p: Prisoner) -> void:
	if p.activity == "riot":
		_set_act(p, "free")
		p.change("anger", -20.0)
		p.think_cd = 1.0

func riot_negotiate() -> String:
	var rt: Dictionary = Game.riot
	if not rt.get("active", false):
		return "There is no riot."
	if rt.cooldown > 0.0:
		return "They won't talk again yet (%d min)." % int(rt.cooldown)
	rt.cooldown = 30.0
	var respect := 0.0
	var n := 0
	var hope := 0.0
	for p in Game.prisoners.values():
		if p.alive and p.activity == "riot":
			respect += p.emo.respect
			hope += p.emo.hope
			n += 1
	if n == 0:
		return "Nobody to negotiate with."
	var chance := clampf(0.2 + (respect / n) / 220.0 + (hope / n) / 300.0, 0.1, 0.8)
	if Game.money < 500.0:
		chance *= 0.7
	Game.add_money(-500.0, "other")
	if randf() < chance:
		var k := 0
		for p in Game.prisoners.values():
			if p.alive and p.activity == "riot" and randf() < 0.65:
				_stand_down(p)
				k += 1
		Game.add_log("NEGOTIATION worked: %d inmates stood down. Concessions cost $500." % k, "good")
		return "%d inmates stood down." % k
	Game.add_log("NEGOTIATION failed. They laughed. $500 in concessions wasted.", "bad")
	return "They laughed in your face."

func riot_tear_gas() -> String:
	var rt: Dictionary = Game.riot
	if not rt.get("active", false):
		return "There is no riot."
	if rt.cooldown > 0.0:
		return "The canisters are still being reloaded (%d min)." % int(rt.cooldown)
	rt.cooldown = 45.0
	var k := 0
	for p in Game.prisoners.values():
		if p.alive and p.activity == "riot" and p.pos.distance_to(rt.center) < 12.0:
			p.health -= randf_range(4.0, 9.0)
			p.change("fear", 30.0)
			if randf() < 0.7:
				_stand_down(p)
				restrain(p, 15.0, "fight")
				k += 1
	Game.record_abuse(5.0)
	Game.change_rating(-1.5, "Tear gas used on inmates")
	Game.add_log("TEAR GAS: %d rioters choked and cuffed." % k, "warn")
	return "%d rioters subdued." % k

func riot_team() -> String:
	var rt: Dictionary = Game.riot
	if not rt.get("active", false):
		return "There is no riot."
	var elite := 0
	for s in Game.guards():
		if s.tier >= 3 and s.available():
			elite += 1
	if elite < 2:
		return "You need at least 2 First Responders (tier 4 guards) for a response team."
	if rt.cooldown > 0.0:
		return "The team is regrouping (%d min)." % int(rt.cooldown)
	rt.cooldown = 40.0
	var k := 0
	for p in Game.prisoners.values():
		if p.alive and p.activity == "riot" and randf() < 0.3 + elite * 0.12:
			restrain(p, 25.0, "fight")
			k += 1
	Game.add_log("RIOT TEAM: %d rioters restrained." % k, "good")
	return "%d rioters restrained." % k

# ================================================================== staff AI
func _staff_step(s: Staff, dt: float) -> void:
	if not s.alive or s.gone:
		return
	s.step(dt * (1.8 if s.activity == "respond" else 1.0))
	s.cooldown = maxf(0.0, s.cooldown - dt)
	s.state_time += dt
	if s.training_until > Game.total_min:
		s.activity = "training"
		s.path.clear()
		return
	if s.hostage:
		s.path.clear()
		return
	s.think_cd -= dt
	match s.role:
		"worker": _worker_step(s, dt)
		"guard": _guard_step(s, dt)
		"cook":
			if not s.task.is_empty() or (not _meal_hour() and Game.jobs.any(func(j): return j.type == "haul" and j.worker == -1)):
				_worker_step(s, dt)
			else:
				_station_step(s, "kitchen")
		"doctor": _station_step(s, "infirmary")
		"teacher", "psychologist": _station_step(s, "classroom")
		"chaplain": _station_step(s, "chapel")
		"foreman": _station_step(s, "workshop")
		"janitor": _janitor_step(s, dt)

func _station_step(s: Staff, room_type: String) -> void:
	s.activity = {"cook": "cook", "doctor": "treat", "teacher": "teach", "psychologist": "counsel", "foreman": "supervise", "chaplain": "preach"}.get(s.role, "work")
	if s.think_cd > 0.0:
		return
	s.think_cd = randf_range(5.0, 12.0)
	if not _goto_room(s, room_type, true):
		_goto_idle(s)
	elif not s.has_path() and randf() < 0.3:
		_wander_in_room(s, true)

func _goto_idle(s: Staff) -> void:
	if s.has_path() or s.think_cd > 0.0:
		return
	s.think_cd = 8.0
	s.activity = "idle"
	s.go_to(Game.map, Game.map.L(6, 28), true)

func _stand_tile(t: Vector2i) -> Vector2i:
	if not Game.map.astar_staff.is_point_solid(t):
		return t
	return Game.map.nearest_walkable(t, true)

func _worker_step(s: Staff, dt: float) -> void:
	if s.task.is_empty():
		var j: Dictionary = Game.claim_job(s)
		if j.is_empty():
			_goto_idle(s)
			return
		if Game.phase == "open" and not Game.sector_safe(j.pos):
			j.unsafe = true
			j.worker = -1
			if not _unsafe_logged.has(j.id):
				_unsafe_logged[j.id] = true
				Game.add_log("Contractors refuse to work near unrest. Secure the area first.", "warn")
			return
		s.task = j
		s.activity = "work"
		s.work_left = Game.job_time(j)
		s.path.clear()
	var job: Dictionary = s.task
	if not Game.jobs.has(job):
		s.task = {}
		s.activity = "idle"
		return
	if job.type == "haul":
		_haul_step(s, job, dt)
		return
	var tgt: Vector2i = job.pos
	if job.type == "evict":
		var a := Game.find_agent(int(job.data.target))
		if a == null or a.gone:
			Game.jobs.erase(job)
			s.task = {}
			return
		tgt = a.tile()
	var centre := Vector2(tgt) + Vector2(0.5, 0.5)
	if s.pos.distance_to(centre) > 1.8:
		var stale: bool = job.type == "evict" and s.think_cd <= 0.0
		if not s.has_path() or stale:
			s.think_cd = 3.0
			if not s.go_to(Game.map, _stand_tile(tgt), true):
				job.fails += 1
				job.worker = -1
				s.task = {}
				s.activity = "idle"
		return
	s.path.clear()
	s.work_left -= dt
	if s.work_left <= 0.0:
		Game.complete_job(job, s)

func _meal_hour() -> bool:
	for sec in 3:
		if Game.regime_act(sec) == "eat":
			return true
	return false

func _haul_step(s: Staff, job: Dictionary, dt: float) -> void:
	## Two legs: walk to the crate and pick it up, then carry it to Storage/Kitchen and set it down.
	var mp: PrisonMap = Game.map
	if not job.data.has("carrying"):
		if not Game.logi.crates.has(job.pos):
			Game.jobs.erase(job)
			s.task = {}
			return
		var c := Vector2(job.pos) + Vector2(0.5, 0.5)
		if s.pos.distance_to(c) > 1.6:
			if not s.has_path() and not s.go_to(mp, _stand_tile(job.pos), true):
				job.fails += 1
				job.worker = -1
				s.task = {}
			return
		var dest_t := Game.logi.haul_destination(mp, Game.haul_reserved())
		if dest_t.x < 0:
			job.worker = -1
			s.task = {}
			if not _haul_full_logged:
				_haul_full_logged = true
				Game.add_log("Nowhere to put the food crates: build a Storage room with shelves (or clear kitchen floor).", "warn")
			return
		_haul_full_logged = false
		job.data.carrying = Game.logi.crates.get(job.pos, 0)
		job.data.to = dest_t
		Game.logi.crates.erase(job.pos)
		if mp.objects.has(job.pos) and mp.objects[job.pos].type == "crate":
			mp.remove_object(job.pos)
		s.carry = "crate"
		s.path.clear()
		return
	var to: Vector2i = job.data.to
	if mp.objects.has(to):
		var alt := Game.logi.haul_destination(mp, Game.haul_reserved())
		if alt.x < 0:
			return
		job.data.to = alt
		to = alt
		s.path.clear()
	if s.pos.distance_to(Vector2(to) + Vector2(0.5, 0.5)) > 1.4:
		if not s.has_path():
			s.go_to(mp, to, true)
		return
	Game.logi.crates[to] = int(job.data.carrying)
	mp.place_object(to, "crate")
	s.carry = ""
	Game.jobs.erase(job)
	s.task = {}
	s.activity = "idle"

func _janitor_step(s: Staff, dt: float) -> void:
	s.activity = "clean"
	var mp: PrisonMap = Game.map
	if s.has_path():
		return
	if s.target_id == -2:
		var i := mp.idx(s.tile())
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var q := s.tile() + Vector2i(dx, dy)
				if mp.inb(q):
					var k := mp.idx(q)
					mp.dirt[k] = maxf(0.0, mp.dirt[k] - 0.45 * dt)
		if mp.dirt[i] < 0.08:
			s.target_id = -1
		return
	if s.think_cd > 0.0:
		return
	s.think_cd = 4.0
	var best := Vector2i(-1, -1)
	var bd := 0.2
	for n in 30:
		var q := mp.L(randi_range(3, 28), randi_range(4, 23))
		if mp.astar_staff.is_point_solid(q):
			continue
		var d: float = mp.dirt[mp.idx(q)]
		if d > bd:
			bd = d
			best = q
	if best.x >= 0 and s.go_to(mp, best, true):
		s.target_id = -2
	elif best.x < 0:
		_goto_idle(s)

func _guard_step(s: Staff, dt: float) -> void:
	if not s.available():
		return
	match s.activity:
		"respond":
			_guard_respond(s, dt)
			if s.activity == "idle" and s.has_meta("escorting"):
				s.remove_meta("escorting")
				s.activity = "escort"
		"search":
			_guard_search(s, dt)
		"escort":
			_guard_escort(s, dt)
		_:
			_guard_pick(s, dt)

func _guard_pick(s: Staff, dt: float) -> void:
	# 1. incidents
	var best: Dictionary = {}
	var bd := 1e9
	for inc in Game.incidents:
		if not inc.get("known", true):
			continue
		if s.post >= 0 and Vector2(inc.pos).distance_to(s.pos) > 16.0 and inc.type != "riot":
			continue    # posted guards hold their post unless it's close
		var need := 1
		match inc.type:
			"fight": need = 2
			"escape": need = 3
			"riot": need = 5
		if inc.claimed.size() >= need:
			continue
		var d := s.pos.distance_to(Vector2(inc.pos))
		if d < bd:
			bd = d
			best = inc
	if not best.is_empty():
		best.claimed.append(s.id)
		s.incident_id = best.id
		s.activity = "respond"
		s.path.clear()
		s.work_left = 0.0
		return
	# 2. shakedown cell searches
	if not Game.search_queue.is_empty():
		var rid: int = Game.search_queue.pop_front()
		var r: Dictionary = Game.map.rooms.get(rid, {})
		if not r.is_empty():
			s.target_id = rid
			s.activity = "search"
			s.work_left = 6.0
			var t := Game.map.random_tile_in_room(r, true)
			if t.x >= 0:
				s.go_to(Game.map, t, true)
			return
	# 3. patrol
	if s.think_cd > 0.0:
		_guard_watch(s, dt)
		return
	s.think_cd = randf_range(10.0, 22.0)
	s.activity = "patrol"
	var spot := _patrol_spot(s)
	if spot.x >= 0:
		s.go_to(Game.map, spot, true)

func _room_centre(r: Dictionary) -> Vector2:
	var c := Vector2.ZERO
	for t in r.tiles:
		c += Vector2(t) + Vector2(0.5, 0.5)
	return c / maxf(1.0, r.tiles.size())

func _patrol_spot(s: Staff) -> Vector2i:
	## Posted guards walk their room. Roaming guards head for the busiest room nobody is covering.
	var mp: PrisonMap = Game.map
	if s.post >= 0 and mp.rooms.has(s.post):
		return mp.random_tile_in_room(mp.rooms[s.post], true)
	var counts := {}
	for p in Game.prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			var r: Dictionary = mp.room_at(p.tile())
			if not r.is_empty() and r.type != "cell":
				counts[r.id] = int(counts.get(r.id, 0)) + 1
	var best_room: Dictionary = {}
	var best := 0.0
	var gl: Array = Game.guards()
	for rid in counts:
		var room: Dictionary = mp.rooms[rid]
		var centre := _room_centre(room)
		var covered := 0
		for g in gl:
			if g != s and g.available() and g.pos.distance_to(centre) < 9.0:
				covered += 1
		var score: float = float(counts[rid]) - covered * 4.0 + randf()
		if room.type == "yard":
			score += 6.0   # the fence is the weak point: the yard always gets a post while inmates are in it
		if score > best:
			best = score
			best_room = room
	if best_room.is_empty():
		var opts := mp.rooms_of_type("corridor")
		if opts.is_empty():
			return Vector2i(-1, -1)
		best_room = opts[randi() % opts.size()]
	return mp.random_tile_in_room(best_room, true)

func _guard_watch(s: Staff, dt: float) -> void:
	## Standing or walking guards deter fights and spot contraband.
	if _tick % 3 != 0:
		return
	var pd_rate: float = {"none": 0.0, "random": 0.004, "frequent": 0.013}[Game.pol("patdowns")]
	if pd_rate > 0.0 and randf() < pd_rate * dt * 3.0:
		for q in Game.prisoners.values():
			if q.alive and not q.gone and q.activity in SOCIAL and q.pos.distance_to(s.pos) < 3.0:
				q.change("anger", 1.5 if pd_rate < 0.01 else 3.0)
				stats_patdowns += 1
				if not q.contraband.is_empty():
					var items := ", ".join(q.contraband)
					q.contraband.clear()
					Game.add_log("Routine pat-down: %s found %s on %s." % [s.name, items, q.display_name()], "good")
					Game.punish(q, "contraband")
				break
	var mult := 1.0 + s.tier * 0.35
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.contraband.is_empty():
			continue
		if p.pos.distance_to(s.pos) < 2.5 and randf() < 0.012 * dt * 3.0 * mult:
			var item: String = p.contraband.pop_back()
			p.change("anger", 8.0)
			Game.add_log("%s caught %s with %s." % [s.name, p.display_name(), item], "good")
			Game.change_rating(0.2, "")
			Game.punish(p, "contraband")
			if p.escape_plan == "tunnel" and item == "tools":
				p.escape_plan = ""
				p.escape_progress = 0.0

func _guard_respond(s: Staff, dt: float) -> void:
	var inc := _incident(s.incident_id)
	if inc.is_empty():
		s.activity = "idle"
		s.incident_id = -1
		return
	var tpos := Vector2(inc.pos) + Vector2(0.5, 0.5)
	if s.pos.distance_to(tpos) > 2.2:
		if not s.has_path() or s.state_time > 6.0:
			s.state_time = 0.0
			s.go_to(Game.map, Game.map.nearest_walkable(inc.pos, true), true)
		return
	s.path.clear()
	match inc.type:
		"fight":
			var fighters: Array = []
			for i in inc.ids:
				var q: Prisoner = Game.prisoners.get(i)
				if q != null and q.alive and q.activity == "fight" and q.pos.distance_to(s.pos) < 4.0:
					fighters.append(q)
			if fighters.is_empty():
				_release_incident(s, inc)
				return
			var force := Game.pol("force")
			var chance: float = 0.18 * s.power() * (1.6 if s.tier >= 1 else 1.0) * dt * {"minimal": 0.7, "standard": 1.0, "heavy": 1.5}[force]
			if randf() < chance:
				for q in fighters:
					var off := "assault" if q.fight_target == -2 else "fight"
					restrain(q, 18.0, off)
					q.change("anger", 6.0)
					q.change("respect", -2.0)
					if force == "heavy":
						q.health -= randf_range(4.0, 9.0)
						q.change("fear", 10.0)
						Game.record_abuse(0.5)
				s.say("Break it up!", 3.0)
				Game.add_log("%s broke up the fight." % s.name, "good")
				Game.incidents.erase(inc)
				s.activity = "idle"
				s.incident_id = -1
			elif randf() < 0.004 * dt:
				s.health -= 6.0
		"escape":
			var q2: Prisoner = null
			for i in inc.ids:
				var c: Prisoner = Game.prisoners.get(i)
				if c != null and c.alive and not c.gone and c.activity == "escape":
					q2 = c
			if q2 == null:
				_release_incident(s, inc)
				return
			if randf() < 0.5 * s.power() * dt:
				q2.escape_plan = ""
				q2.escape_progress = 0.0
				q2.plan_known = true
				restrain(q2, 30.0, "escape")
				q2.change("anger", 10.0)
				Game.add_log("Escape attempt by %s foiled by %s." % [q2.display_name(), s.name], "good")
				Game.change_rating(0.5, "")
				Game.incidents.erase(inc)
				s.activity = "idle"
				s.incident_id = -1
		"body":
			s.work_left += dt
			if s.work_left > 6.0:
				for i in inc.ids:
					var b: Prisoner = Game.prisoners.get(i)
					if b != null:
						b.gone = true
				Game.add_log("A body was carried to the morgue.", "info")
				Game.incidents.erase(inc)
				s.activity = "idle"
				s.incident_id = -1
		"riot":
			_guard_riot(s, dt)
		"patdown":
			var q3: Prisoner = null
			for i in inc.ids:
				q3 = Game.prisoners.get(i)
			if q3 == null or not q3.alive or q3.gone:
				_release_incident(s, inc)
				Game.incidents.erase(inc)
				return
			if s.pos.distance_to(q3.pos) > 1.6:
				inc.pos = q3.tile()
				s.go_to(Game.map, q3.tile(), true)
				return
			var found := ", ".join(q3.contraband)
			q3.contraband.clear()
			q3.change("anger", 5.0)
			s.say("Hands on the wall.", 3.0)
			Game.add_log("%s patted down %s: %s." % [s.name, q3.display_name(), found if found != "" else "clean"], "good" if found != "" else "info")
			if found != "":
				Game.punish(q3, "contraband")
			Game.incidents.erase(inc)
			s.activity = "idle"
			s.incident_id = -1

func _guard_escort(s: Staff, dt: float) -> void:
	## Bodyguard duty: stay near the Warden while he walks the halls; jump on anyone fighting nearby.
	var w: Dictionary = Game.warden
	if not w.get("mode3d", false):
		s.activity = "idle"
		return
	for inc in Game.incidents:
		if inc.type == "fight" and Vector2(inc.pos).distance_to(w.pos) < 6.0 and inc.claimed.size() < 3:
			inc.claimed.append(s.id)
			s.incident_id = inc.id
			s.activity = "respond"
			s.set_meta("escorting", true)
			return
	var d: float = s.pos.distance_to(w.pos)
	if d > 2.2 and (not s.has_path() or s.state_time > 2.0):
		s.state_time = 0.0
		var t := Game.map.nearest_walkable(Vector2i(floori(w.pos.x), floori(w.pos.y)) + Vector2i(1, 0), true)
		s.go_to(Game.map, t, true)
	elif d < 1.3:
		s.path.clear()

func _release_incident(s: Staff, inc: Dictionary) -> void:
	inc.claimed.erase(s.id)
	s.activity = "idle"
	s.incident_id = -1

func _guard_riot(s: Staff, dt: float) -> void:
	if not Game.riot.get("active", false):
		s.activity = "idle"
		s.incident_id = -1
		return
	var target: Prisoner = null
	var bd := 1e9
	for p in Game.prisoners.values():
		if p.alive and not p.gone and p.activity == "riot":
			var d: float = p.pos.distance_to(s.pos)
			if d < bd:
				bd = d
				target = p
	if target == null:
		s.activity = "idle"
		return
	if bd > 1.6:
		if not s.has_path() or s.state_time > 3.0:
			s.state_time = 0.0
			s.go_to(Game.map, target.tile(), true)
		return
	s.path.clear()
	var lethal: bool = Game.mode == "riot_response"
	var armor := 1.8 if s.tier >= 3 else 1.0
	if lethal:
		if randf() < 0.3 * s.power() * dt:
			target.health -= randf_range(30.0, 60.0)
			target.change("fear", 40.0)
			Game.record_abuse(4.0)
			if target.health <= 0.0:
				Game.riot.deaths = int(Game.riot.deaths) + 1
				Game.kill_prisoner(target, "shot by guards during the riot")
			else:
				_stand_down(target)
				restrain(target, 25.0, "fight")
	elif randf() < 0.22 * s.power() * armor * dt:
		restrain(target, 25.0, "fight")
		target.change("fear", 15.0)

func _guard_search(s: Staff, dt: float) -> void:
	var r: Dictionary = Game.map.rooms.get(s.target_id, {})
	if r.is_empty():
		s.activity = "idle"
		return
	var centre: Vector2 = Vector2.ZERO
	for t in r.tiles:
		centre += Vector2(t) + Vector2(0.5, 0.5)
	centre /= maxf(1.0, r.tiles.size())
	if s.pos.distance_to(centre) > 2.5:
		if not s.has_path():
			var t := Game.map.random_tile_in_room(r, true)
			if t.x < 0 or not s.go_to(Game.map, t, true):
				s.activity = "idle"
		return
	s.path.clear()
	s.work_left -= dt
	if s.work_left <= 0.0:
		_search_cell(s, r)
		s.activity = "idle"

func _search_cell(s: Staff, r: Dictionary) -> void:
	var p: Prisoner = Game.prisoners.get(int(r.occupant))
	if p == null or not p.alive:
		return
	p.change("anger", 6.0)
	if not p.contraband.is_empty():
		_shake_found += p.contraband.size()
		Game.add_log("%s found %s in %s's cell." % [s.name, ", ".join(p.contraband), p.display_name()], "good")
		p.contraband.clear()
		Game.punish(p, "contraband")
	if p.escape_plan == "tunnel" and p.escape_progress > 0.0:
		Game.add_log("A half-dug tunnel was found in %s's cell!" % p.display_name(), "good")
		p.escape_progress = 0.0
		p.escape_plan = ""
		p.plan_known = true
		restrain(p, 20.0, "escape")
		Game.change_rating(0.5, "")
	elif p.escape_plan != "" and randf() < 0.5:
		p.plan_known = true
		Game.add_log("Notes on a fence escape were found in %s's cell." % p.display_name(), "good")
		p.escape_plan = ""
	for g in Game.staff.values():
		if g.role == "guard" and g.turned and randf() < 0.2:
			g.gone = true
			Game.staff.erase(g.id)
			Game.add_log("INTERNAL: guard %s was caught smuggling for a gang and arrested." % g.name, "bad")
			Game.change_rating(-2.0, "Corruption scandal")
			break

func _pest_step(a: Agent, dt: float) -> void:
	a.step(dt)
	if not Game.map.is_owned(a.tile()):
		# off the property: it's gone for good and no longer your problem (and can never block restoration)
		a.gone = true
		a.path = []
		if a.kind == "rat":
			Game.add_log("A rat scurried off the property.", "info")
		else:
			Game.add_log("%s slipped out past the fence and is gone for good." % a.name, "good")
		return
	if a.has_path():
		return
	# flee from the worker assigned to evict us
	for j in Game.jobs:
		if j.type == "evict" and int(j.data.target) == a.id and j.worker != -1:
			var w: Staff = Game.staff.get(j.worker)
			if w != null and w.pos.distance_to(a.pos) < 4.5:
				var away := (a.pos - w.pos).normalized() * 6.0
				var t := Game.map.nearest_walkable(Vector2i(floori(a.pos.x + away.x), floori(a.pos.y + away.y)), true)
				if Game.map.is_owned(t):
					a.go_to(Game.map, t, true)
				return
	if randf() < 0.02:
		var t2 := Game.map.nearest_walkable(a.tile() + Vector2i(randi_range(-4, 4), randi_range(-3, 3)), true)
		if Game.map.is_owned(t2):
			a.go_to(Game.map, t2, true)

# ================================================================== hourly / daily
func hourly() -> void:
	assign_posts()
	_protest_check()
	_update_gangs()
	_tunnel_rooms.clear()
	for tp in Game.map.tunnels:
		var r: Dictionary = Game.map.room_at(tp)
		if not r.is_empty():
			_tunnel_rooms[r.id] = true
	# contraband
	_payphones = Game.map.find_object("phone").size()
	_yard_kit = 0
	for r in Game.map.rooms_of_type("yard"):
		_yard_kit += Game.map.find_object("weights", r).size() + Game.map.find_object("bench", r).size()
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover:
			continue
		var c: float = 0.012 * p.greed * (1.0 + (1.0 if p.leader else 0.0))
		if p.activity == "visit":
			c *= 6.0 if Game.pol("visits") == "contact" else 1.4
		if Game.pol("mail") == "open":
			c *= 1.2
		if Game.flags.get("volunteers", false):
			c *= 1.15
		if Game.pol("commissary") == "off":
			c *= 0.85
		if p.traits.has("addict"):
			c *= 2.5
		if randf() < c:
			var items := ["drugs", "phone", "cash"]
			if p.agg > 0.5:
				items.append("shiv")
				items.append("shiv")
			if p.esc > 0.5:
				items.append("tools")
			_give_contraband(p, items[randi() % items.size()])
	_disease_hour()
	if Game.flags.has("outbreak_lock_until") and Game.total_min >= float(Game.flags.outbreak_lock_until):
		Game.flags.erase("outbreak_lock_until")
		if Game.mode == "lockdown":
			Game.set_mode("normal")
	for p in Game.prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			_drug_hour(p)
			if Game.flags.get("drones", false) and p.activity == "yard" and randf() < 0.03:
				_give_contraband(p, ["drugs", "phone"][randi() % 2])
			if p.informant:
				_informant_hour(p)
	# informants
	for p in Game.prisoners.values():
		if p.alive and not p.gone and p.informant:
			for o in Game.prisoners.values():
				if o.alive and not o.gone and o.escape_plan != "" and not o.plan_known and o.rel(p.id) > -100.0 and randf() < 0.3:
					o.plan_known = true
					Game.add_log("INFORMANT: %s says %s is planning to escape (%s)." % [p.display_name(), o.display_name(), o.escape_plan], "story")
					break
	# hostages hurt the rating
	if Game.riot.get("active", false) and int(Game.riot.hostages) > 0:
		Game.change_rating(-0.4 * int(Game.riot.hostages), "")
	# planned riots and stress-driven riots
	_riot_roll()
	# prune
	for id in Game.prisoners.keys():
		if Game.prisoners[id].gone:
			Game.prisoners.erase(id)
			dest.erase(id)

func _riot_roll() -> void:
	if Game.phase != "open" or Game.riot.get("active", false):
		return
	var pop := 0
	var anger := 0.0
	var stress := 0.0
	var worst: Prisoner = null
	var wa := 0.0
	for p in Game.prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			pop += 1
			anger += p.emo.anger
			stress += p.stress()
			if p.emo.anger > wa:
				wa = p.emo.anger
				worst = p
	if pop < 4:
		return
	var unrest := (anger / pop) / 100.0 * 0.5 + (stress / pop) / 100.0 * 0.5
	# escalation ladder: complaints, then sit-ins, and only then riots
	var chance := pow(maxf(0.0, unrest - 0.56), 2.0) * 4.0
	if Game.total_min - float(Game.flags.get("last_riot_end", -99999.0)) < 2880.0:
		return      # the aftermath: two quiet days after a riot
	if Game.guards().size() * 8 < pop:
		chance *= 1.6
	if Game.mode == "lockdown":
		chance *= 0.2
	var fighting := 0
	for p in Game.prisoners.values():
		if p.alive and p.activity == "fight":
			fighting += 1
	if fighting >= 5:
		chance += 0.25
	for g in gang_power:
		if gang_power[g] > 0.5 and unrest > 0.4 and randf() < 0.01:
			chance += 0.5
	if randf() < chance and worst != null:
		var why := "Tension boiled over in %s" % ("the yard" if _in_room(worst, "yard") else "the halls")
		start_riot(worst.pos, why)

func _update_gangs() -> void:
	gang_members.clear()
	gang_power.clear()
	var pop := 0
	for p in Game.prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			pop += 1
			if p.gang != "":
				if not gang_members.has(p.gang):
					gang_members[p.gang] = []
				gang_members[p.gang].append(p)
	for g in gang_members:
		var list: Array = gang_members[g]
		var leader: Prisoner = null
		for m in list:
			m.leader = false
			if leader == null or m.inf + m.agg * 0.2 > leader.inf + leader.agg * 0.2:
				leader = m
		if list.size() >= 2 and leader != null:
			leader.leader = true
			gang_power[g] = float(list.size()) / maxf(1.0, pop) * (0.6 + leader.inf * 0.8)
		else:
			gang_power[g] = 0.0

func daily() -> void:
	_update_gangs()
	if Game.phase == "open":
		_life_news()
	_resolve_manhunts()
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover:
			continue
		# informants can be exposed
		if p.informant and randf() < 0.03 + 0.01 * float(gang_members.get(p.gang, []).size() if p.gang != "" else 2):
			p.informant = false
			p.targeted = minf(1.0, p.targeted + 0.8)
			p.change("fear", 40.0)
			Game.add_log("Word got out that %s is an informant. He is a marked man." % p.display_name(), "bad")
		# policy effects
		p.deterrence *= 0.92
		match Game.pol("mail"):
			"open", "screened":
				p.needs.family = minf(100.0, p.needs.family + 7.0)
			"none":
				p.needs.family = maxf(0.0, p.needs.family - 4.0)
				p.change("anger", 2.0)
		if Game.pol("commissary") == "on" and Game.privileged(p):
			p.needs.fun = minf(100.0, p.needs.fun + 4.0)
			if randf() < 0.05 * p.greed:
				_give_contraband(p, "cash")
		elif Game.pol("commissary") == "off":
			p.change("anger", 1.0)
		if Game.pol("phone") == "monitored" and p.escape_plan != "" and not p.plan_known and randf() < 0.2:
			p.plan_known = true
			Game.add_log("PHONE MONITORING: a recorded call reveals %s is planning an escape (%s)." % [p.display_name(), p.escape_plan], "story")
		# parole eligibility
		if p.days_left <= 0.0 and not Game.parole_queue.has(p.id) and p.days_left > -3.0:
			var board := Game.pol("parole")
			if board != "manual":
				var s := parole_success(p)
				var grant := s >= (0.35 if board == "lenient" else 0.6)
				Game.parole_queue.append(p.id)
				Game.add_log("Parole board (%s) hears %s's case: %s (estimated %d%% chance to go straight)." % [board, p.display_name(), "granted" if grant else "denied", int(s * 100.0)], "story")
				resolve_parole(p.id, grant)
				continue
			Game.parole_queue.append(p.id)
			Game.add_log("%s has served his sentence and is up for a parole hearing." % p.display_name(), "story")
		elif p.days_left <= -3.0 and Game.parole_queue.has(p.id):
			Game.parole_queue.erase(p.id)
			p.days_left = randf_range(20, 50)
			p.change("hope", -20.0)
			p.change("anger", 15.0)
			Game.add_log("%s's hearing lapsed unanswered. He is furious." % p.display_name(), "warn")
		# gang recruitment
		if p.gang == "" and (p.emo.fear > 40.0 or p.emo.hope < 30.0) and randf() < 0.2 and not gang_members.is_empty():
			var best := ""
			var bn := 0
			for g in gang_members:
				var n: int = gang_members[g].size()
				if Data.GANGS[g].towns.has(p.hometown):
					n += 3
				if n > bn:
					bn = n
					best = g
			if best != "":
				p.gang = best
				p.change("loyalty", 25.0)
				Game.add_log("%s joined the %s." % [p.display_name(), Data.GANGS[best].name], "info")
				init_relations(p)
	# staff morale and corruption
	var pop2 := Game.population()
	for s in Game.staff.values():
		if not s.alive or s.gone:
			continue
		var d := 0.6
		if Game.guards().size() * 8 < pop2:
			d -= 2.0
		if Game.money < 0.0:
			d -= 2.0
		if Game.riot.get("active", false):
			d -= 2.0
		s.morale = clampf(s.morale + d, 0.0, 100.0)
		if s.role == "guard" and s.morale < 45.0 and s.corruption > 0.25 and not s.turned and not gang_members.is_empty():
			if randf() < s.corruption * (1.0 - s.morale / 100.0) * 0.2:
				s.turned = true
		if s.turned:
			for g in gang_members:
				var leader: Prisoner = null
				for m in gang_members[g]:
					if m.leader:
						leader = m
				if leader != null and randf() < 0.5:
					_give_contraband(leader, CONTRABAND[randi() % CONTRABAND.size()])
					break
	_refresh_fence()

func init_after_load() -> void:
	dest.clear()
	_cams_ver = -1
	manhunts.clear()
	_tunnel_rooms.clear()
	_fence_version = -1
	for tp in Game.map.tunnels:
		var r: Dictionary = Game.map.room_at(tp)
		if not r.is_empty():
			_tunnel_rooms[r.id] = true
	_update_gangs()

# ================================================================== parole
func parole_success(p: Prisoner) -> float:
	## Chance a released inmate goes straight. Programs (reform) are the strongest lever.
	return clampf(0.35 + p.emo.respect / 100.0 * 0.25 + p.emo.hope / 100.0 * 0.2 - p.agg * 0.25 - p.emo.anger / 100.0 * 0.2
		+ p.reform * 0.004 - p.misconducts * 0.02, 0.05, 0.95)

func resolve_parole(id: int, grant: bool) -> String:
	var p: Prisoner = Game.prisoners.get(id)
	if p == null:
		Game.parole_queue.erase(id)
		return ""
	Game.parole_queue.erase(id)
	if grant:
		var success := parole_success(p)
		p.gone = true
		p.activity = "escaped"
		Game._free_cell(p)
		Game.stats.released += 1
		if randf() < success:
			Game.change_rating(1.2, "Successful parole")
			Game.add_log("%s was paroled and walked out the gate. He'll probably be fine." % p.display_name(), "good")
		else:
			Game.add_log("%s was paroled. Something about the way he smiled worries you." % p.display_name(), "warn")
			Game.pending_reoffend.append({"day": Game.day + randi_range(4, 10), "name": p.display_name()})
		for o in Game.prisoners.values():
			o.change("hope", 2.0)
		return "Paroled."
	p.days_left = randf_range(20.0, 60.0)
	p.change("anger", 20.0)
	p.change("hope", -25.0)
	p.remember(Game.day, "The Warden denied my parole.", 0.9)
	Game.add_log("Parole denied for %s." % p.display_name(), "warn")
	return "Denied."

# ================================================================== warden actions (3D mode)
func witnesses(pos: Vector2, radius: float, exclude: Prisoner = null) -> Array:
	var out := []
	for p in Game.prisoners.values():
		if p != exclude and p.alive and not p.gone and p.pos.distance_to(pos) < radius:
			out.append(p)
	return out

func _abuse(p: Prisoner, severity: float) -> void:
	Game.record_abuse(severity)
	for w in witnesses(p.pos, 9.0, p):
		w.change("fear", severity * 1.2)
		w.change("respect", -severity * 0.5)
		if w.rel(p.id) > 30.0:
			w.change("anger", severity * 2.0)
			w.remember(Game.day, "The Warden hurt my friend %s." % p.display_name(), 0.7)
	for s in Game.staff.values():
		if s.pos.distance_to(p.pos) < 9.0 and severity >= 3.0:
			s.morale = maxf(0.0, s.morale - severity * 0.4)
			s.loyalty = maxf(0.0, s.loyalty - severity * 0.3)

func _maybe_fight_back(p: Prisoner, provocation: float) -> bool:
	if not p.alive or p.activity in ["restrained", "solitary", "locked_pen", "fight"]:
		return false
	var chance: float = clampf((p.agg - 0.45) * 1.2 + (p.emo.anger - 50.0) / 120.0 - p.emo.fear / 200.0, 0.0, 0.8) * provocation
	if randf() < chance:
		_attack_warden(p)
		return true
	return false

func warden_hit_staff(kind: String, s: Staff) -> String:
	## The Warden hits or shoots one of his own staff (on purpose or by accident).
	if s == null or not s.alive:
		return ""
	var dmg := 0.0
	match kind:
		"punch", "shove": dmg = 6.0
		"baton": dmg = 10.0
		"taze": dmg = 6.0
		"shoot": dmg = randf_range(40.0, 70.0)
		"shoot_head": dmg = 140.0
	s.health -= dmg
	s.morale = maxf(0.0, s.morale - dmg * 0.8)
	s.loyalty = maxf(0.0, s.loyalty - dmg * 0.6)
	for o in Game.staff.values():
		if o != s and o.pos.distance_to(s.pos) < 10.0:
			o.morale = maxf(0.0, o.morale - dmg * 0.3)
	Game.record_abuse(dmg * 0.3)
	if s.health <= 0.0:
		Game.kill_staff(s, "killed by the Warden")
		Game.change_rating(-10.0, "The Warden killed a staff member")
		return "%s is dead. Your own officer." % s.name
	return "You hit %s (%s). Staff morale drops." % [s.name, s.title()]

func gunshot(at: Vector2, radius := 14.0) -> void:
	## Everyone who hears a shot drops and covers; the angriest might charge instead.
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover or p.activity in ["restrained", "solitary", "locked_pen", "dead"]:
			continue
		var d: float = p.pos.distance_to(at)
		if d > radius:
			continue
		p.change("fear", 18.0 * (1.0 - d / radius) + 6.0)
		if p.agg > 0.75 and p.emo.anger > 65.0 and d < 6.0 and randf() < 0.25:
			_attack_warden(p)
		elif p.activity != "fight" and p.activity != "riot":
			_set_act(p, "cower")
			p.solitary_for = randf_range(2.0, 6.0)
			p.path.clear()
			if randf() < 0.3:
				p.say(Data.rand_from(["Don't shoot!", "Jesus!", "Get down!", "Okay, okay!"]), 3.0)

func order_patdown(p: Prisoner) -> String:
	if Game.guards().is_empty():
		return "You have no guards."
	_add_incident("patdown", p.tile(), [p.id])
	return "A guard is on the way to pat down %s." % p.display_name()

func order_cell_search(p: Prisoner) -> String:
	if Game.guards().is_empty():
		return "You have no guards."
	if not Game.map.rooms.has(p.cell_id):
		return "He has no cell."
	if not Game.search_queue.has(p.cell_id):
		Game.search_queue.append(p.cell_id)
	return "A guard will toss %s's cell." % p.display_name()

func order_follow(s: Staff, on: bool) -> String:
	if s.role != "guard":
		return "%s is not a guard." % s.name
	if on:
		s.activity = "escort"
		s.incident_id = -1
		s.path.clear()
		return "%s: \"Right behind you, Warden.\"" % s.name
	s.activity = "idle"
	return "%s goes back to patrol." % s.name

func staff_report(s: Staff) -> String:
	var mood := "fine" if s.morale > 60 else ("tired" if s.morale > 35 else "fed up")
	var extra := ""
	if s.role == "guard":
		var near := 0
		for p in Game.prisoners.values():
			if p.alive and not p.gone and p.pos.distance_to(s.pos) < 10.0 and p.stress() > 55.0:
				near += 1
		extra = " %d inmates around here look ready to snap." % near if near > 0 else " Quiet around here."
	return "%s (%s): \"I'm %s, Warden.\"%s" % [s.name, s.title(), mood, extra]

func warden_action(kind: String, p: Prisoner) -> String:
	if p == null or not p.alive:
		return "Nobody there."
	var tag := p.display_name()
	match kind:
		"baton":
			p.health -= randf_range(7.0, 12.0)
			p.change("fear", 15.0)
			p.change("anger", 12.0)
			p.change("respect", -6.0)
			p.remember(Game.day, "The Warden beat me with a baton.", 0.8)
			_abuse(p, 3.0)
			if p.health <= 0.0:
				Game.kill_prisoner(p, "beaten to death by the Warden", true)
				return "%s is dead." % tag
			if p.activity == "fight" and randf() < 0.55:
				_end_fight(p, true)
				restrain(p, 15.0)
				return "Your baton drops %s. He's down." % tag
			if randf() < 0.25:
				restrain(p, 12.0)
				return "%s goes down hard." % tag
			if _maybe_fight_back(p, 0.6):
				return "%s takes the hit and comes at you!" % tag
			return "Baton strike on %s." % tag
		"cuff":
			if p.activity == "restrained":
				p.restrained_for = maxf(p.restrained_for, 40.0)
				return "%s stays cuffed." % tag
			var subdued: bool = p.emo.fear > 45.0 or p.health < 60.0 or p.activity in ["solitary", "locked_pen", "sleep"] or randf() < 0.55 - p.agg * 0.45
			if subdued:
				restrain(p, 40.0)
				p.change("anger", 6.0)
				return "Cuffed. %s isn't going anywhere." % tag
			p.change("anger", 10.0)
			if _maybe_fight_back(p, 1.0):
				return "%s twists free and swings at you!" % tag
			return "%s pulls away. Soften him up first (taser, baton) or get a guard." % tag
		"shoot_head":
			p.health -= 150.0
			p.remember(Game.day, "The Warden shot me.", 1.0)
			_abuse(p, 30.0)
			for w in witnesses(p.pos, 14.0, p):
				w.change("fear", 45.0)
				w.change("anger", 20.0)
			Game.kill_prisoner(p, "shot in the head by the Warden", true)
			return "Headshot. %s is dead." % tag
		"intimidate":
			p.change("fear", 18.0)
			if p.agg > 0.55:
				p.change("anger", 15.0)
				p.change("respect", -3.0)
			else:
				p.change("respect", 3.0)
			p.remember(Game.day, "The Warden threatened me.", 0.6)
			p.say("...", 3.0)
			if _maybe_fight_back(p, 0.25):
				return "%s doesn't scare. He comes at you!" % tag
			return "You lean in. %s goes quiet." % tag
		"shove":
			p.health -= 3.0
			p.change("fear", 10.0)
			p.change("anger", 15.0)
			p.change("respect", -5.0)
			p.remember(Game.day, "The Warden shoved me around.", 0.7)
			_abuse(p, 1.0)
			if _maybe_fight_back(p, 0.5):
				return "%s shoves back. He's coming for you!" % tag
			return "You shove %s into the wall." % tag
		"restrain":
			restrain(p, 20.0)
			p.change("anger", 8.0)
			p.change("respect", -2.0)
			_abuse(p, 0.3)
			return "%s is cuffed." % tag
		"taze":
			p.health -= 6.0
			if p.activity == "fight":
				_end_fight(p, true)
			restrain(p, 15.0)
			p.change("fear", 25.0)
			p.change("anger", 20.0)
			p.change("respect", -8.0)
			p.remember(Game.day, "The Warden tased me.", 0.8)
			_abuse(p, 3.0)
			return "Zap. %s drops." % tag
		"punch":
			p.health -= 10.0
			p.change("anger", 25.0)
			p.change("fear", 10.0)
			p.change("respect", -12.0)
			if randf() < 0.3:
				restrain(p, 10.0)
			p.remember(Game.day, "The Warden punched me.", 0.9)
			_abuse(p, 6.0)
			if p.health <= 0.0:
				Game.kill_prisoner(p, "beaten to death by the Warden", true)
				return "%s is dead." % tag
			if p.activity == "fight" and p.fight_target == -2 and randf() < 0.3:
				_end_fight(p, true)
				restrain(p, 10.0)
				return "You drop %s." % tag
			if _maybe_fight_back(p, 0.8):
				return "%s swings back!" % tag
			return "You punch %s." % tag
		"shoot":
			p.health -= 80.0
			p.remember(Game.day, "The Warden shot me.", 1.0)
			_abuse(p, 30.0)
			for w in witnesses(p.pos, 14.0, p):
				w.change("fear", 40.0)
				w.change("anger", 20.0)
			if p.health <= 0.0:
				Game.kill_prisoner(p, "shot by the Warden", true)
				return "%s is dead." % tag
			return "You shoot %s. He's still alive." % tag
		"search":
			if p.contraband.is_empty():
				p.change("anger", 4.0)
				return "You pat down %s. Clean." % tag
			var found := ", ".join(p.contraband)
			p.contraband.clear()
			p.change("anger", 10.0)
			Game.add_log("You found %s on %s." % [found, tag], "good")
			return "Found: %s." % found
		"search_cell":
			var r: Dictionary = Game.map.rooms.get(p.cell_id, {})
			var out := []
			if not p.contraband.is_empty():
				out.append(", ".join(p.contraband))
				p.contraband.clear()
			if p.escape_plan == "tunnel" and p.escape_progress > 0.0:
				out.append("a half-dug tunnel")
				p.escape_progress = 0.0
				p.escape_plan = ""
				p.plan_known = true
			p.change("anger", 7.0)
			if r.is_empty() or out.is_empty():
				return "You toss %s's cell. Nothing." % tag
			return "In %s's cell: %s." % [tag, ", ".join(out)]
		"bribe":
			if Game.money < 200.0:
				return "You can't afford a bribe."
			Game.add_money(-200.0, "other")
			p.change("respect", 10.0)
			p.change("loyalty", 10.0)
			p.change("anger", -10.0)
			if randf() < 0.6 and not p.informant:
				p.informant = true
				return "%s takes the cash and agrees to keep his ears open. He's your informant now." % tag
			return "%s pockets $200 and grins." % tag
		"punish":
			_set_act(p, "solitary")
			p.solitary_for = 120.0
			p.path.clear()
			p.change("anger", 20.0)
			p.change("fear", 10.0)
			p.change("respect", -3.0)
			_abuse(p, 1.0)
			return "%s is sent to the hole for two hours." % tag
		"order_beating":
			var gd := _guard_near(p.pos, 30.0)
			if gd == null:
				return "No guard around to carry out the order."
			p.health -= 15.0
			p.change("anger", 20.0)
			p.change("fear", 20.0)
			gd.morale = maxf(0.0, gd.morale - 5.0)
			_abuse(p, 10.0)
			if p.health <= 0.0:
				Game.kill_prisoner(p, "beaten to death on the Warden's order", true)
				return "The guard went too far. %s is dead." % tag
			return "%s works %s over." % [gd.name, tag]
	return ""
