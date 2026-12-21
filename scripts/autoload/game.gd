extends Node
## Global game state: clock, economy, Government Rating, restoration jobs, intake, modes, story, save/load.

signal log_added(text: String, kind: String)
signal regime_changed
signal bus_arrived(n: int)
signal phase_changed(new_phase: String)
signal game_ended(reason: String, summary: Dictionary)
signal intake_changed
signal popup(title: String, body: String, speaker: String, choices: Array)
signal secret_found(id: String)

const SAVE_PATH := "user://last_chance_save.json"
var save_path := SAVE_PATH   # tests point this at a scratch copy

func _enter_tree() -> void:
	# anything run with --script (tests, tools) must never touch the player's real save
	if OS.get_cmdline_args().has("--script"):
		save_path = "user://test_save.json"
const MIN_PER_SEC := 2.4          # game minutes per real second at 1x (a day is 10 real minutes)
const STEP := 0.5                 # simulation step in game minutes
const MAX_STEPS_PER_FRAME := 40

const JOB_TIME := {"clear": 8.0, "repair_wall": 14.0, "build_tile": 3.0, "build_obj": 6.0, "demolish": 5.0,
	"evict": 2.0, "repair_gen": 40.0, "seal": 20.0, "haul": 1.5, "fix_power": 20.0, "repair_obj": 8.0}
const REPAIRABLE := {"toilet_broken": "toilet", "shower_broken": "shower", "stove_broken": "stove", "camera_broken": "camera"}
const WALL_COST := 12
const FLOOR_COST := 5
const DOOR_COST := 40
const REPAIR_WALL_COST := 40
const SEAL_COST := 300

const SECRETS := {
	"files_1998": {"title": "Sealed files: 1998",
		"body": "Behind a collapsed shelf: a steel box of case files stamped WESTMARK CORRECTIONAL, 1998. This prison did not close for budget reasons. Forty inmates were 'transferred' the same night. Nobody remembers where. Somebody wanted this place forgotten."},
	"old_tunnel": {"title": "A tunnel under the bunk",
		"body": "Under the rusted bunk in Cell 9: a sealed tunnel mouth. Dry, wide enough to crawl, and it runs under the fence. Someone dug this on purpose and nobody ever filled it in. Seal it before you put a prisoner in that cell."},
	"ledger_files": {"title": "A server you recognise",
		"body": "The obsolete rack carries a logo you know: The Ledger. Your own organization kept a backup here, years before you ever took the Representative's deal. Someone in the government has been watching you for much longer than you thought."},
}

# ------------------------------------------------------------------ state
var running := false
var phase := "restoration"        # restoration | open
var total_min := 360.0            # absolute game minutes; the game starts at 06:00 on day 1
var speed := 1
var money := 10000.0
var rating := 70.0
var mode := "normal"
var mode_since := 0.0
var map: PrisonMap
var prisoners := {}               # id -> Prisoner (inside the prison)
var staff := {}                   # id -> Staff
var squatters: Array = []         # Agent (squatters + vermin)
var warden := {}
var next_id := 1
var jobs: Array = []
var next_job_id := 1
var intake_queue: Array = []
var intake_arrival := {}          # prisoner id -> arrival minute
var interview_results := {}       # prisoner id -> {"crimes","gang","psych": bool}
var parole_queue: Array = []      # prisoner ids
var incidents: Array = []
var next_incident_id := 1
var riot := {}
var flags := {}
var secrets_found: Array = []
var log_entries: Array = []
var stats := {}
var daily := {}
var last_summary := {}
var open_day := 0
var next_bus_min := 0.0
var intake_plan := {"per_bus": 4, "accept": [true, true, true], "auto": false}
var protest := {}                # active sit-in: {"room","ids","cause","start","handled"}
var promises: Array = []         # {"need","due"} made to protesters
var approval_requested := false
var abuse_score := 0.0
var pending_reoffend: Array = []  # {"day","name","hit"}
var returning_next: Array = []    # names of reoffenders who will be on the next bus
var incidents_today := 0
var rating_parts: Array = []     # [[label, delta]] from the last daily evaluation
var regime: Array = []           # [security 0..2] -> Array of 24 activity ids (see Data.REGIME_ACTS)
var policy := {}                 # policy id -> option id (see Data.POLICIES)
var logi := Logistics.new()      # power grid and food supply
var deploy := {}                 # room id -> number of guards posted there
var events := Events.new()
var objectives := Objectives.new()
var history: Array = []          # one snapshot per day (graphs)
var report := {}                 # yesterday's morning report
signal morning_report
var _power_ver := -1
var deaths_recent: Array = []     # days of recent deaths (for grant checks)
var search_queue: Array = []      # room ids still to be searched during a shakedown
var _acc := 0.0
var _last_save_hour := -1

var day: int:
	get: return int(total_min / 1440.0) + 1
var tod: float:
	get: return fmod(total_min, 1440.0)

# ------------------------------------------------------------------ lifecycle
func _reset_state() -> void:
	loan = {}
	regime = []
	for i in 3:
		regime.append(Array(Data.REGIME_PRESETS.standard.hours).duplicate())
	stagger_regime(false)
	logi = Logistics.new()
	_power_ver = -1
	deploy = {}
	events = Events.new()
	objectives = Objectives.new()
	history = []
	report = {}
	policy = {}
	for k in Data.POLICIES:
		policy[k] = Data.POLICIES[k].default
	phase = "restoration"
	total_min = 360.0
	speed = 1
	money = 10000.0
	rating = 70.0
	mode = "normal"
	mode_since = total_min
	prisoners.clear()
	staff.clear()
	squatters.clear()
	jobs.clear()
	next_job_id = 1
	intake_queue.clear()
	intake_arrival.clear()
	interview_results.clear()
	parole_queue.clear()
	incidents.clear()
	riot = {"active": false}
	flags = {"dirty": 0}
	secrets_found.clear()
	log_entries.clear()
	open_day = 0
	next_bus_min = 0.0
	intake_plan = {"per_bus": 4, "accept": [true, true, true], "auto": false}
	protest = {}
	promises = []
	approval_requested = false
	abuse_score = 0.0
	pending_reoffend.clear()
	returning_next.clear()
	incidents_today = 0
	deaths_recent.clear()
	search_queue.clear()
	next_id = 1
	_acc = 0.0
	_last_save_hour = -1
	stats = {"arrived": 0, "released": 0, "deaths": 0, "escapes": 0, "riots": 0, "fights": 0, "days": 0, "peak_pop": 0,
		"salvaged": 0, "rating_low": 70.0}
	daily = {"gov": 0.0, "wages": 0.0, "hiring": 0.0, "food": 0.0, "labor": 0.0, "other": 0.0, "built": 0.0}
	last_summary = {}

func nid() -> int:
	next_id += 1
	return next_id - 1

func new_game(wname: String, wlook: Dictionary) -> void:
	_reset_state()
	map = PrisonMap.new()
	map.generate_old_prison()
	warden = {"name": wname, "look": wlook, "hp": 100.0, "pos": Vector2(map.L(25, 22)) + Vector2(0.5, 0.5),
		"facing": Vector2.DOWN, "alive": true, "mode3d": false}
	_init_kit()
	# squatters, rats and a few leftover inmates still living in the cells
	for i in 4:
		var a := Agent.new()
		a.id = nid()
		a.kind = "squatter"
		a.name = "Squatter"
		a.look = Agent.random_look()
		a.speed = 0.6
		a.place(_random_building_tile())
		squatters.append(a)
	for i in 5:
		var r := Agent.new()
		r.id = nid()
		r.kind = "rat"
		r.name = "Rat"
		r.speed = 1.4
		r.place(_random_building_tile())
		squatters.append(r)
	var cells := map.cells_by_security(0)
	for i in 3:
		var p := Prisoner.generate(0, nid())
		p.leftover = true
		p.security = 0
		var c: Dictionary = cells[i]
		p.cell_id = c.id
		c.occupant = p.id
		p.place(c.tiles[2] if c.tiles.size() > 2 else c.tiles[0])
		p.activity = "free"
		p.name = "Old " + p.name
		prisoners[p.id] = p
	running = true
	phase_changed.emit(phase)
	add_log("You are the new Warden of Westmark Correctional. Ten thousand dollars and a prison that smells like regret.", "story")

func intro_popup() -> void:
	## Shown by the HUD owner after the HUD exists (signals emitted earlier would be lost).
	popup.emit("The Deal", "The Representative drove you out to Westmark himself. Weeds through the cracks in the road, a rusted gate, and a deed in his hand.\n\n\"A small prison, ten thousand dollars, and a government that will not look too closely until you open the gates. Strip it. Repair it. Hire a crew. When it is ready, ask me for approval and the hardcore part begins. I will check in.\"\n\nHe hands you the keys. \"You have an opportunity, %s.\"" % warden.name, "The Representative", [{"label": "Get to work", "id": "intro_done"}])

func _init_kit() -> void:
	## The Warden's personal kit: what's in hand, pistol rounds in the magazine, spare magazines, taser cartridges.
	warden["equip"] = "hands"
	warden["ammo"] = 15
	warden["mags"] = 2
	warden["charges"] = 4

func buy_kit(item: String) -> String:
	match item:
		"mag":
			if money < 60:
				return "A magazine costs $60."
			add_money(-60, "other")
			warden.mags = int(warden.mags) + 1
			return "Armory: +1 pistol magazine (%d spare)." % warden.mags
		"cartridge":
			if money < 35:
				return "Taser cartridges cost $35."
			add_money(-35, "other")
			warden.charges = int(warden.charges) + 2
			return "Armory: +2 taser cartridges (%d)." % warden.charges
	return ""

func _random_building_tile() -> Vector2i:
	for i in 60:
		var p := map.L(randi_range(3, 28), randi_range(7, 23))
		if not map.astar_staff.is_point_solid(p):
			return p
	return map.L(6, 18)

func tick(delta: float) -> void:
	if not running:
		return
	_acc += delta * MIN_PER_SEC * speed
	var n := 0
	while _acc >= STEP and n < MAX_STEPS_PER_FRAME:
		_acc -= STEP
		_step(STEP)
		n += 1
		if not running:
			return
	if _acc > STEP * MAX_STEPS_PER_FRAME:
		_acc = 0.0

func set_speed(s: int) -> void:
	speed = clampi(s, 1, 3)

func _step(dt: float) -> void:
	var prev_hour := int(tod / 60.0)
	var prev_day := day
	total_min += dt
	refresh_power()
	Brain.step(dt)
	_service_events(dt)
	if not running:
		return
	if int(tod / 60.0) != prev_hour:
		_hourly()
	if day != prev_day and running:
		_daily()

func _service_events(_dt: float) -> void:
	if phase == "open" and total_min >= next_bus_min and next_bus_min > 0.0:
		_bus_arrives()
	if rating <= 0.0:
		end_game("The Government Rating hit zero. The Representative arrives with the execution order. You and the prison burn.")
	elif warden.hp <= 0.0:
		end_game("The Warden is dead. Westmark Correctional is no longer your problem.")

# ------------------------------------------------------------------ logging / popups
var last_log_pos := Vector2i(-1, -1)

func add_log(text: String, kind := "info", pos := Vector2i(-1, -1)) -> void:
	log_entries.append({"t": total_min, "text": text, "kind": kind})
	if log_entries.size() > 250:
		log_entries.remove_at(0)
	last_log_pos = pos
	log_added.emit(text, kind)
	last_log_pos = Vector2i(-1, -1)

func clock_text() -> String:
	var m := int(tod)
	return "Day %d  %02d:%02d" % [day, m / 60, m % 60]

func popup_choice(id: String) -> void:
	if id.begins_with("fund:"):
		take_funding(id.substr(5))
		return
	if id.begins_with("protest:"):
		resolve_protest(id.substr(8))
		return
	if id.begins_with("ev:"):
		var parts := id.split(":")
		events.choose(parts[1], parts[2])
		return
	match id:
		"open_prison":
			open_prison()
		"crew_accept":
			add_money(2500, "other")
			flags.dirty = int(flags.get("dirty", 0)) + 1
			flags.crew_deal = true
			add_log("You took the crew's package: $2,500 and a favor you'll regret. It won't stay quiet forever.", "warn")
		"crew_refuse":
			add_log("You turned the crew down. They did not take it well.", "info")
			flags.crew_refused = true
		"journalist_talk":
			var good := rating > 55.0 and abuse_score < 10.0
			if good:
				change_rating(3.0, "Favorable press")
				add_log("The journalist wrote a glowing piece: 'A Warden With Method'.", "good")
			else:
				change_rating(-4.0, "Damaging press")
				add_log("The article was titled 'Westmark: Order or Obscurity?'. Ouch.", "bad")
		"journalist_deny":
			add_log("You showed the journalist the door. The headline is 'WARDEN HIDING SOMETHING?'.", "warn")
			change_rating(-1.5, "Press snub")
		_:
			pass

# ------------------------------------------------------------------ money / rating
func add_money(amount: float, cat := "other") -> void:
	money += amount
	if daily.has(cat):
		daily[cat] += amount
	else:
		daily["other"] += amount

func can_afford(cost: float) -> bool:
	return money >= cost

# ------------------------------------------------------------------ funding (grants and loans: never a dead end)
const GRANT_STATE := 2500
const GRANT_FED := 1500
const LOAN_AMOUNT := 3000
const LOAN_DAILY := 180
const LOAN_DAYS := 20
var loan := {}          # {"left": float, "daily": float, "late": int}

func funding_options() -> Array:
	var out := []
	if phase != "open" and not flags.get("grant_state", false):
		out.append({"id": "grant_state", "title": "State Restoration Grant   +$%d" % GRANT_STATE,
			"text": "The Representative wires it today. Strings: the state remembers bailouts. Your rating drops 5 the day you open.", "ok": true})
	if phase == "open":
		var next_fed := int(flags.get("grant_fed_day", 0))
		if rating >= 65.0 and day >= next_fed:
			out.append({"id": "grant_fed", "title": "Federal Rehabilitation Grant   +$%d" % GRANT_FED,
				"text": "Offered because your rating is 65+. Strings: a surprise audit inspection within 3 days. Renews every 10 days.", "ok": true})
		else:
			out.append({"id": "grant_fed", "title": "Federal Rehabilitation Grant   +$%d" % GRANT_FED,
				"text": ("Needs a rating of 65+." if rating < 65.0 else "Next one on day %d." % next_fed), "ok": false})
	if loan.is_empty():
		out.append({"id": "loan", "title": "Emergency loan   +$%d" % LOAN_AMOUNT,
			"text": "From a quiet lender your old organization trusts. You repay $%d a day for %d days ($%d total), starting tomorrow. Miss payments and the debt grows." % [LOAN_DAILY, LOAN_DAYS, LOAN_DAILY * LOAN_DAYS], "ok": true})
	else:
		out.append({"id": "loan", "title": "Loan: $%d still owed" % int(loan.left),
			"text": "Paying $%d a day.%s" % [int(loan.daily), ("  Late payments: %d." % int(loan.late)) if int(loan.get("late", 0)) > 0 else ""], "ok": false})
	return out

func take_funding(id: String) -> String:
	for o in funding_options():
		if o.id == id and not o.ok:
			return "Not available right now."
	match id:
		"grant_state":
			flags.grant_state = true
			add_money(GRANT_STATE, "gov")
			add_log("State Restoration Grant received: +$%d. The state will remember it when you open." % GRANT_STATE, "story")
			return "Grant received: +$%d" % GRANT_STATE
		"grant_fed":
			flags.grant_fed_day = day + 10
			flags.audit_day = day + 1 + randi() % 3
			add_money(GRANT_FED, "gov")
			add_log("Federal Rehabilitation Grant received: +$%d. Auditors will visit within 3 days." % GRANT_FED, "story")
			return "Grant received: +$%d. Expect an audit." % GRANT_FED
		"loan":
			loan = {"left": float(LOAN_DAILY * LOAN_DAYS), "daily": float(LOAN_DAILY), "late": 0}
			add_money(LOAN_AMOUNT, "other")
			add_log("Took an emergency loan: +$%d. Repayments of $%d a day start tomorrow." % [LOAN_AMOUNT, LOAN_DAILY], "warn")
			return "Loan received: +$%d" % LOAN_AMOUNT
	return "Unknown option."

func _pay_loan() -> float:
	if loan.is_empty():
		return 0.0
	var pay := minf(float(loan.daily), float(loan.left))
	if money < pay:
		# can't cover it: the unpaid part is added back with a 15% penalty
		var paid := maxf(0.0, money)
		loan.left = float(loan.left) - paid + (pay - paid) * 0.15
		loan.late = int(loan.late) + 1
		add_money(-paid, "other")
		add_log("Missed a loan payment. The lender adds a penalty ($%d still owed)." % int(loan.left), "bad")
		if int(loan.late) >= 3:
			change_rating(-2.0, "Creditors are calling the government about you")
		return paid
	loan.left = float(loan.left) - pay
	add_money(-pay, "other")
	if float(loan.left) <= 0.5:
		loan = {}
		add_log("The emergency loan is paid off.", "good")
	return pay

func change_rating(d: float, why := "") -> void:
	var before := rating
	rating = clampf(rating + d, 0.0, 100.0)
	stats.rating_low = min(float(stats.rating_low), rating)
	if why != "" and absf(d) >= 1.5:
		add_log("Government Rating %s%.1f: %s" % ["+" if d > 0 else "", d, why], "good" if d > 0 else "bad")
	if before > 0.0 and rating <= 0.0 and running:
		pass

func rating_word() -> String:
	if rating >= 80: return "Exemplary"
	if rating >= 60: return "Satisfactory"
	if rating >= 40: return "Under review"
	if rating >= 25: return "Failing"
	return "DANGER ZONE"

func in_danger() -> bool:
	return rating < 25.0

# ------------------------------------------------------------------ helpers
func population() -> int:
	var n := 0
	for p in prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			n += 1
	return n

func active_prisoners() -> Array:
	var out := []
	for p in prisoners.values():
		if p.alive and not p.gone:
			out.append(p)
	return out

func staff_of(role: String) -> Array:
	var out := []
	for s in staff.values():
		if s.role == role and s.alive and not s.gone:
			out.append(s)
	return out

func guards() -> Array:
	return staff_of("guard")

func find_agent(id: int) -> Agent:
	if prisoners.has(id): return prisoners[id]
	if staff.has(id): return staff[id]
	for a in squatters:
		if a.id == id: return a
	return null

func count_pests() -> int:
	var n := 0
	for a in squatters:
		if not a.gone: n += 1
	for p in prisoners.values():
		if p.leftover and not p.gone: n += 1
	return n

func meal_hot() -> bool:
	if not logi.powered("stove") or logi.meals_stored(map) <= 0:
		return false
	var cook_ok := false
	for s in staff_of("cook"):
		if s.available(): cook_ok = true
	if not cook_ok: return false
	for r in map.rooms_of_type("kitchen"):
		if map.room_functional(r): return true
	return false

func doctor_ready() -> bool:
	for s in staff_of("doctor"):
		if s.available():
			for r in map.rooms_of_type("infirmary"):
				if map.room_functional(r): return true
	return false

func warden_tile() -> Vector2i:
	return Vector2i(floori(warden.pos.x), floori(warden.pos.y))

func regime_act(sec: int, hour := -1) -> String:
	## What prisoners of this security level do at this hour.
	if hour < 0:
		hour = int(tod / 60.0)
	if regime.size() < 3:
		return "free"
	return String(regime[clampi(sec, 0, 2)][posmod(hour, 24)])

func set_regime_slot(sec: int, hour: int, act: String) -> void:
	if Data.REGIME_ACTS.has(act) and sec >= 0 and sec < 3 and hour >= 0 and hour < 24:
		regime[sec][hour] = act
		regime_changed.emit()

# ------------------------------------------------------------------ policies
signal policy_changed

func pol(id: String) -> String:
	return String(policy.get(id, Data.POLICIES[id].default))

func set_policy(id: String, opt: String) -> void:
	if not Data.POLICIES.has(id) or pol(id) == opt:
		return
	if id in ["force", "solitary"] and day < int(flags.get("reform_until", -1)):
		add_log("Court-ordered reform: you can't change %s until day %d." % [Data.POLICIES[id].name.to_lower(), int(flags.reform_until)], "warn")
		policy_changed.emit()
		return
	var before := pol(id)
	policy[id] = opt
	var d: Dictionary = Data.POLICIES[id]
	var nm: String = Data.PUNISH[opt].name if d.get("punish", false) else d.options[opt].name
	add_log("Policy: %s set to %s." % [d.name, nm], "info")
	# inmates react to rules getting harsher or softer
	var harsher := _policy_rank(id, opt) - _policy_rank(id, before)
	if harsher != 0 and phase == "open":
		for p in prisoners.values():
			if p.alive and not p.gone:
				p.change("anger", 3.0 * harsher)
				p.change("hope", -1.5 * harsher)
	policy_changed.emit()

func _policy_rank(id: String, opt: String) -> int:
	## Positive = harsher for inmates.
	if Data.POLICIES[id].get("punish", false):
		return Data.PUNISH_ORDER.find(opt)
	var ranks := {"menu": {"good": 0, "standard": 1, "basic": 2}, "tv": {"on": 0, "off": 1}, "phone": {"on": 0, "monitored": 1, "off": 2},
		"mail": {"open": 0, "screened": 1, "none": 2}, "commissary": {"on": 0, "off": 1}, "visits": {"contact": 0, "glass": 1},
		"patdowns": {"none": 0, "random": 1, "frequent": 2}, "force": {"minimal": 0, "standard": 1, "heavy": 2},
		"intake_search": {"off": 0, "on": 1}, "solitary": {"humane": 0, "harsh": 1}, "parole": {"lenient": 0, "manual": 1, "strict": 2}}
	return int(ranks.get(id, {}).get(opt, 0))

func privileged(p) -> bool:
	return total_min >= float(p.priv_until)

func punish(p, offence: String) -> String:
	## Apply the policy punishment for an offence. Returns a short description for the log.
	if p == null or not p.alive or p.gone:
		return ""
	var opt := pol("punish_" + offence)
	var d: Dictionary = Data.PUNISH[opt]
	p.misconducts += 1
	var harsh := pol("solitary") == "harsh" and opt.begins_with("solitary")
	p.change("anger", float(d.anger))
	p.deterrence = minf(0.6, p.deterrence + float(d.deter) * (1.5 if harsh else 1.0))
	abuse_score += float(d.abuse) * (2.0 if harsh else 1.0)
	stats.misconduct = int(stats.get("misconduct", 0)) + 1
	match opt:
		"privileges":
			p.priv_until = total_min + 1440.0
		"solitary_short", "solitary_long":
			Brain.send_to_solitary(p, float(d.mins))
			if harsh:
				p.change("depression", 10.0)
		"extend":
			p.days_left += float(d.days)
			p.change("hope", -20.0)
			p.remember(day, "They added ten days to my sentence.", 0.8)
	var what: String = {"fight": "fighting", "assault": "assault", "contraband": "contraband", "escape": "an escape attempt"}.get(offence, offence)
	add_log("%s punished for %s: %s." % [p.display_name(), what, d.name], "info")
	return d.name

func buy_land(dir: String) -> String:
	var price := map.plot_price(dir)
	if price <= 0:
		return "No more land that way."
	if phase != "open":
		return "Buy land once the prison is open."
	if not can_afford(price):
		return "Not enough money (%s)." % UIKit.money(price)
	if not map.expand(dir):
		return "No more land that way."
	add_money(-price, "built")
	add_log("Bought the %s plot for %s. The fence has been moved out." % [dir, UIKit.money(price)], "good")
	return "Bought the %s plot." % dir

func set_deploy(room_id: int, n: int) -> void:
	if n <= 0:
		deploy.erase(room_id)
	else:
		deploy[room_id] = n
	Brain.assign_posts()

func informant_cost() -> int:
	var n := 0
	for p in prisoners.values():
		if p.alive and not p.gone and p.informant:
			n += 1
	return n * 30

func _policy_daily(pop: int) -> void:
	## Daily money effects of policies.
	if pop <= 0:
		return
	if pol("commissary") == "on":
		add_money(1.2 * pop, "labor")
	if pol("phone") == "monitored":
		add_money(-0.5 * pop, "other")
	if pol("mail") == "screened":
		add_money(-0.4 * pop, "other")
	if informant_cost() > 0:
		add_money(-informant_cost(), "other")

# ------------------------------------------------------------------ logistics
func refresh_power(force := false) -> void:
	if force or map.version != _power_ver:
		_power_ver = map.version
		var was_dark := logi.dark
		var was_shed := logi.shed.size()
		logi.update_power(map)
		if phase == "open" and logi.shed.size() > was_shed:
			add_log("POWER OVERLOAD: %.0f kW needed, %.0f kW available. Cut: %s." % [logi.demand, logi.supply, ", ".join(logi.shed.keys().map(func(t): return Data.OBJECTS[t].name))], "bad")
		if logi.dark and not was_dark and phase == "open":
			add_log("BLACKOUT: not even the lights have power. Build or repair a generator.", "bad")

func supply_delivery(free := false) -> int:
	## The morning truck. Buys food for `order_days` days at the current menu price.
	var pop := population()
	var n := logi.crates_needed(maxi(pop, 6 if free else pop), map)
	if n <= 0:
		return 0
	if not free and day <= int(flags.get("no_delivery_until", -1)):
		add_log("No delivery today: the supplier is on strike.", "warn")
		return 0
	var per_meal: float = {"basic": 0.7, "standard": 1.5, "good": 2.6}[pol("menu")]
	if day <= int(flags.get("food_premium_until", -1)):
		per_meal *= 1.5
	var crate_cost := per_meal * Logistics.MEALS_PER_CRATE
	if not free:
		var afford := int(floor(maxf(0.0, money) / crate_cost))
		if afford < n:
			if afford <= 0:
				add_log("The supply truck left: you can't pay for food. Cold rations only.", "bad")
				return 0
			add_log("Short on cash: only %d of %d food crates bought." % [afford, n], "warn")
			n = afford
		add_money(-crate_cost * n, "food")
	var tiles := logi.drop_tiles(map, n)
	for t in tiles:
		logi.crates[t] = Logistics.MEALS_PER_CRATE
		map.place_object(t, "crate")
		add_job("haul", t)
	logi.delivered_total += tiles.size()
	logi.truck_until = total_min + 90.0
	Sfx.play("horn", -14.0)
	add_log("Supply truck: %d crates of food (%d meals)%s. Workers will carry them to storage." % [tiles.size(), tiles.size() * Logistics.MEALS_PER_CRATE, "" if free else " for %s" % UIKit.money(crate_cost * tiles.size())], "info")
	return tiles.size()

func haul_reserved() -> Dictionary:
	var out := {}
	for j in jobs:
		if j.type == "haul" and j.data.has("to"):
			out[j.data.to] = true
	return out

# ------------------------------------------------------------------ history, advisor, morning report
func _snapshot() -> void:
	var ps: Array = prisoners.values().filter(func(p): return p.alive and not p.gone and not p.leftover)
	var needs := {}
	for n in Prisoner.NEEDS:
		var s := 0.0
		for p in ps:
			s += float(p.needs[n])
		needs[n] = s / maxf(1.0, ps.size())
	var stress := 0.0
	for p in ps:
		stress += p.stress()
	var prev: Dictionary = history.back() if not history.is_empty() else {}
	var snap := {"day": day - 1, "rating": rating, "money": money, "pop": ps.size(), "needs": needs,
		"stress": stress / maxf(1.0, ps.size()), "fights": int(stats.fights) - int(prev.get("fights_total", 0)), "fights_total": int(stats.fights),
		"deaths": int(stats.deaths) - int(prev.get("deaths_total", 0)), "deaths_total": int(stats.deaths),
		"escapes": int(stats.escapes) - int(prev.get("escapes_total", 0)), "escapes_total": int(stats.escapes),
		"net": float(last_summary.get("net", 0.0)), "passed": int(stats.get("programs_passed", 0)), "reoffended": int(stats.get("reoffended", 0))}
	history.append(snap)
	if history.size() > 120:
		history.pop_front()
	report = {"day": day - 1, "snap": snap, "money": last_summary.duplicate(), "rating_parts": rating_parts.duplicate(),
		"problems": problems().slice(0, 5), "upcoming": events.upcoming()}
	morning_report.emit()

func problems() -> Array:
	## The advisor: what is wrong right now and what to do about it, most severe first.
	var out := []
	if phase != "open":
		return out
	var ps: Array = prisoners.values().filter(func(p): return p.alive and not p.gone and not p.leftover)
	var n: int = maxi(1, ps.size())
	var avg := func(k: String) -> float:
		var s := 0.0
		for p in ps:
			s += float(p.needs[k])
		return s / n
	var add := func(sev: int, text: String, fix: String): out.append({"sev": sev, "text": text, "fix": fix})
	for e in events.upcoming():
		if e.text == "Government inspection":
			var failing := events.checklist().filter(func(c): return not c.ok).map(func(c): return c.text)
			if not failing.is_empty():
				add.call(3, "Inspection on day %d: failing %d check%s." % [e.day, failing.size(), "" if failing.size() == 1 else "s"], "Fix: " + "; ".join(failing))
		elif e.text == "Court hearing":
			add.call(3, "Court hearing on day %d." % e.day, "Raise your rating, keep staff loyal, and budget for a lawyer.")
	if logi.dark:
		add.call(3, "Blackout: no power at all.", "Repair the generator or build another (Build tab).")
	elif not logi.shed.is_empty():
		add.call(2, "Power overload: %s cut off." % ", ".join(logi.shed.keys().map(func(t): return Data.OBJECTS[t].name)), "Build another generator or remove power-hungry objects.")
	var meals := logi.meals_stored(map)
	if meals < ps.size() * 3:
		add.call(3 if meals == 0 else 2, "Food stock is low (%d meals)." % meals, "Order more days of food (Ops), make sure crates are hauled indoors, hire a worker.")
	if not meal_hot():
		add.call(2, "Meals are cold rations.", "Needs a cook, a powered stove and food stock.")
	if ps.size() > 0 and guards().size() * 6 < ps.size():
		add.call(2, "Too few guards (%d for %d inmates)." % [guards().size(), ps.size()], "Hire guards (Staff tab): about one per six inmates.")
	if not map.find_object("camera").is_empty() and not Brain.monitoring():
		add.call(1, "Cameras are not monitored.", "Build a Security Room with a CCTV console and post a guard there (Security tab).")
	for k in [["hunger", "Inmates are hungry.", "Add Eat hours to the regime or improve the menu."], ["sleep", "Inmates are exhausted.", "Give at least 7 Sleep hours in the regime."],
			["hygiene", "Inmates are filthy.", "Add Shower hours and build more showers."], ["fun", "Inmates are bored.", "Common room with TV, yard time, Free time in the regime."],
			["family", "Inmates miss their families.", "Visitation room + Visits hours, payphones, open mail."], ["safety", "Inmates feel unsafe.", "Stop mixing security levels; post guards where they gather."],
			["freedom", "Inmates feel caged.", "More Yard and Free time; less Lockup."]]:
		var v: float = avg.call(k[0])
		if v < 35.0:
			add.call(2 if v < 20.0 else 1, "%s (avg %d)" % [k[1], int(v)], k[2])
	for w in regime_warnings().slice(0, 2):
		add.call(1, String(w), "Open the regime editor (R).")
	if Brain.avg_dirt() > 0.45:
		add.call(1, "The prison is dirty. Disease follows dirt.", "Hire janitors.")
	if not parole_queue.is_empty():
		add.call(2, "%d parole hearing%s waiting." % [parole_queue.size(), "" if parole_queue.size() == 1 else "s"], "Decide them (People tab) or set a parole board (Policy).")
	if not intake_queue.is_empty():
		add.call(2, "%d inmates waiting at intake." % intake_queue.size(), "Open INTAKE (I) and stamp them before the bus leaves.")
	var addicts := ps.filter(func(p): return p.traits.has("addict")).size()
	if addicts >= 3:
		add.call(1, "%d addicts. Drugs are getting in." % addicts, "Screen mail, glass visits, Substance Abuse program, metal detectors.")
	var broken_n := 0
	for t in map.objects:
		if REPAIRABLE.has(String(map.objects[t].type)) and map.is_owned(t):
			broken_n += 1
	if broken_n > 0:
		add.call(2, "%d smashed fixture%s (toilets, showers...)." % [broken_n, "" if broken_n == 1 else "s"], "Use the CLEAR tool on them: a worker repairs each for 40% of the price. Broken toilets put cells out of action.")
	var hurt := ps.filter(func(p): return p.health < 40.0).size()
	if hurt > 0 and not doctor_ready():
		add.call(3 if hurt >= 3 else 2, "%d badly injured inmate%s and no doctor." % [hurt, "" if hurt == 1 else "s"], "Hire a doctor and fit out the infirmary (medical bed).")
	var sick := ps.filter(func(p): return p.sick).size()
	if sick > 0:
		add.call(2, "%d inmates have a fever." % sick, "Hire a doctor; keep the place clean.")
	if money < 500.0:
		add.call(3 if money < 0 else 2, "Money is tight (%s)." % UIKit.money(money), "Funding (Tasks tab), commissary, work hours, a labor contract.")
	out.sort_custom(func(a, b): return a.sev > b.sev)
	return out

func stagger_regime(notify := true) -> void:
	## Minimum runs one hour ahead of Medium and Maximum one hour behind, so Minimum and Maximum never share rooms.
	var med: Array = regime[1]
	var mn := []
	var mx := []
	for h in 24:
		mn.append(med[posmod(h + 1, 24)])
		mx.append(med[posmod(h - 1, 24)])
	regime[0] = mn
	regime[2] = mx
	if notify:
		regime_changed.emit()

func apply_regime_preset(preset: String, sec := -1) -> void:
	var hours: Array = Data.REGIME_PRESETS[preset].hours
	for s in 3:
		if sec == -1 or sec == s:
			regime[s] = hours.duplicate()
	regime_changed.emit()

func regime_warnings() -> Array:
	## Plain-language problems with the current regime (shown in the editor and the morning report).
	var out := []
	for s in 3:
		var nm: String = Data.SECURITY_NAMES[s]
		var cnt := {}
		for a in regime[s]:
			cnt[a] = int(cnt.get(a, 0)) + 1
		if int(cnt.get("sleep", 0)) < 7:
			out.append("%s: only %dh of sleep (7+ recommended)." % [nm, int(cnt.get("sleep", 0))])
		if int(cnt.get("eat", 0)) < 2:
			out.append("%s: only %d meal(s) a day. Hunger will drive fights." % [nm, int(cnt.get("eat", 0))])
		if int(cnt.get("shower", 0)) == 0 and int(cnt.get("free", 0)) < 2:
			out.append("%s: no shower time. Hygiene will collapse." % nm)
		if int(cnt.get("yard", 0)) + int(cnt.get("free", 0)) < 2:
			out.append("%s: almost no yard or free time. Freedom and fun will fall." % nm)
		if int(cnt.get("lockup", 0)) > 8:
			out.append("%s: %dh of lockup a day. Expect anger." % [nm, int(cnt.get("lockup", 0))])
	for h in 24:
		for room_act in ["yard", "eat", "shower"]:
			var lv := []
			for s in 3:
				if regime[s][h] == room_act:
					lv.append(s)
			if lv.has(0) and lv.has(2):
				out.append("%02d:00 Minimum and Maximum share the %s. Predators meet prey." % [h, {"yard": "yard", "eat": "canteen", "shower": "showers"}[room_act]])
	return out

func schedule_block() -> String:
	var h := tod / 60.0
	if h >= 22.0 or h < 6.0: return "sleep"
	if h < 7.0: return "wake"
	if h < 8.0: return "breakfast"
	if h < 12.0: return "work"
	if h < 13.0: return "lunch"
	if h < 17.0: return "yard"
	if h < 18.0: return "dinner"
	if h < 21.0: return "free"
	return "cells"

func yard_group() -> int:
	## Only one security wing is allowed in the yard at a time.
	return int((tod - 13.0 * 60.0) / 80.0) % 3

func sector_safe(p: Vector2i) -> bool:
	if riot.get("active", false):
		return false
	var c := Vector2(p) + Vector2(0.5, 0.5)
	for pr in prisoners.values():
		if pr.alive and not pr.gone and pr.activity in ["fight", "riot", "escape"] and pr.pos.distance_to(c) < 10.0:
			return false
	return true

# ------------------------------------------------------------------ restoration
func restoration_status() -> Array:
	var out := []
	var junk := map.count_junk()
	out.append({"text": "Strip out all the junk (%d left)" % junk, "done": junk == 0})
	var dmg := map.count_damaged_walls()
	out.append({"text": "Repair damaged walls (%d left)" % dmg, "done": dmg == 0})
	var pests := count_pests()
	out.append({"text": "Clear squatters, vermin and old inmates (%d left)" % pests, "done": pests == 0})
	var cells_ok := 0
	for r in map.rooms_of_type("cell"):
		if map.room_functional(r): cells_ok += 1
	out.append({"text": "Fit out at least 6 cells with bunk + toilet (%d/6)" % cells_ok, "done": cells_ok >= 6})
	for rt in ["canteen", "kitchen", "shower", "reception", "office"]:
		var ok := false
		for r in map.rooms_of_type(rt):
			if map.room_functional(r): ok = true
		var need: Array = Data.ROOMS[rt].need
		var needs_txt := ", ".join(need.map(func(n): return Data.OBJECTS[n].name))
		out.append({"text": "%s ready (%s)" % [Data.ROOMS[rt].name, needs_txt], "done": ok})
	var gen_ok := map.find_object("generator").size() > 0
	out.append({"text": "Repair the generator", "done": gen_ok})
	var g := guards().size()
	var cooks := staff_of("cook").size()
	out.append({"text": "Hire 2 guards and a cook (%d guards, %d cook)" % [g, cooks], "done": g >= 2 and cooks >= 1})
	return out

func restoration_complete() -> bool:
	for it in restoration_status():
		if not it.done: return false
	return true

func hint() -> String:
	if not running:
		return ""
	if phase == "restoration":
		if staff_of("worker").is_empty():
			return "Open STAFF and hire a Restoration Worker. They do all the stripping, repairing and building."
		if map.count_junk() > 0 or count_pests() > 0:
			return "Pick the CLEAR tool and click junk or squatters (drag a box for many). Salvage pays you cash."
		if map.count_damaged_walls() > 0:
			return "Pick CLEAR and click cracked walls to repair them ($40 each)."
		if map.find_object("generator").is_empty():
			return "Click the seized generator with CLEAR to repair it ($1,800). The prison needs power."
		var needs_fit := false
		for it in restoration_status():
			if not it.done and not it.text.begins_with("Hire"):
				needs_fit = true
		if needs_fit:
			return "Use BUILD to place bunks, toilets, tables, stoves and desks in the empty rooms. Stay under budget."
		if guards().size() < 2 or staff_of("cook").is_empty():
			return "Hire 2 Security Officers and a Cook in STAFF."
		return "Everything is ready. Press REQUEST APPROVAL in the Restoration panel."
	if not intake_queue.is_empty():
		return "A bus is waiting. Open INTAKE, read each file, and stamp a security level."
	if bool(riot.get("active", false)):
		return "RIOT! Use the Riot panel: negotiate, tear gas, lethal force, or walk in yourself (TAB)."
	if not protest.is_empty():
		return "A sit-in is underway. Hear them out, break it up, or ignore it (risky)."
	if population() == 0:
		return "The first bus arrives at 09:00. Stamp the inmates at INTAKE when it comes."
	return ""

# ------------------------------------------------------------------ jobs
func _job_exists(type: String, pos: Vector2i) -> bool:
	for j in jobs:
		if j.type == type and j.pos == pos:
			return true
	return false

func add_job(type: String, pos: Vector2i, data := {}) -> String:
	if not map.inb(pos) or not map.is_owned(pos):
		return "Outside your land."
	if type == "evict":
		# several pests can share a tile, so de-duplicate by target, not by position
		for j in jobs:
			if j.type == "evict" and int(j.data.target) == int(data.target):
				return ""
	elif _job_exists(type, pos):
		return ""
	var cost := 0
	match type:
		"clear":
			if not map.objects.has(pos) or not Data.OBJECTS.get(map.objects[pos].type, {}).get("junk", false):
				return "Nothing to clear there."
			var bt: String = map.objects[pos].type
			if phase == "open" and REPAIRABLE.has(bt):
				if _job_exists("repair_obj", pos):
					return ""
				type = "repair_obj"
				cost = int(Data.OBJECTS[REPAIRABLE[bt]].cost * 0.4)
			elif map.objects[pos].type == "generator_broken":
				if _job_exists("repair_gen", pos):
					return ""
				type = "repair_gen"
				cost = int(Data.OBJECTS.generator_broken.repair)
		"repair_wall":
			if map.get_t(pos) != PrisonMap.T.WALL_DMG:
				return "That wall is fine."
			cost = REPAIR_WALL_COST
		"seal":
			if not map.tunnels.has(pos) or flags.get("tunnel_sealed", false):
				return "No open tunnel here."
			cost = SEAL_COST
		"evict":
			pass
		"build_obj":
			if phase == "open" or _room_wants(pos, data.obj):
				pass
			else:
				return "During restoration you may only fit out the rooms that need it."
			var ot: Dictionary = Data.OBJECTS[data.obj]
			if map.objects.has(pos):
				return "Something is already there."
			if map.tile_solid(map.get_t(pos)):
				return "You can't place that on a wall."
			if map.get_t(pos) == PrisonMap.T.DOOR:
				return "Don't block a doorway."
			if bool(ot.get("block", false)) and map.would_split(pos, _queued_blocks()):
				return "That would block a walkway. Leave a path around it."
			cost = int(ot.cost)
		"build_tile":
			if phase != "open":
				return "Free building unlocks once restoration is complete."
			var tt: int = data.tile
			if tt == map.get_t(pos):
				return ""
			cost = WALL_COST if tt == PrisonMap.T.WALL else (DOOR_COST if tt == PrisonMap.T.DOOR else FLOOR_COST)
		"haul":
			if not logi.crates.has(pos):
				return "No crate there."
		"fix_power":
			if not logi.broken.has(pos):
				return "That generator is running."
			cost = 150
		"demolish":
			if phase != "open":
				if not map.objects.has(pos) or Data.OBJECTS.get(map.objects[pos].type, {}).get("junk", false):
					return "During restoration you can only sell items you placed (walls unlock when the prison opens)."
			if not map.objects.has(pos) and not map.tile_solid(map.get_t(pos)) and map.get_t(pos) != PrisonMap.T.DOOR:
				return "Nothing to demolish."
			if map.tile_solid(map.get_t(pos)) and map.get_t(pos) == PrisonMap.T.FENCE:
				return "The perimeter fence is government property."
			cost = 10
		_:
			return "Unknown job."
	if cost > 0 and not can_afford(cost):
		return "Not enough money ($%d)." % cost
	if cost > 0:
		add_money(-cost, "built")
	jobs.append({"id": next_job_id, "type": type, "pos": pos, "data": data, "worker": -1, "paid": cost, "fails": 0, "unsafe": false})
	next_job_id += 1
	return ""

func check_build(pos: Vector2i, obj: String) -> String:
	## "" if the object can be placed here, else the reason (used for the green/red placement ghost).
	if not map.inb(pos) or not map.is_owned(pos):
		return "Outside your land"
	if map.objects.has(pos):
		return "Something is already here"
	var t := map.get_t(pos)
	if map.tile_solid(t):
		return "That's a wall"
	if t == PrisonMap.T.DOOR or t == PrisonMap.T.GATE:
		return "Don't block a doorway"
	for j in jobs:
		if j.pos == pos and j.type in ["build_obj", "build_tile"]:
			return "Already queued here"
	if phase != "open" and not _room_wants(pos, obj):
		var wants := []
		for rt in Data.OBJECT_ROOMS.get(obj, []):
			if Data.ROOMS[rt].need.has(obj):
				wants.append(Data.ROOMS[rt].name)
		if wants.is_empty():
			return "Can't build this until the prison opens"
		var r := map.room_at(pos)
		if r.is_empty():
			return "Restoration: put it inside a %s room" % " / ".join(wants)
		return "Restoration: the %s doesn't need a %s (try: %s)" % [Data.ROOMS[r.type].name, Data.OBJECTS[obj].name, " / ".join(wants)]
	if money < float(Data.OBJECTS[obj].cost):
		return "Not enough money ($%d)" % int(Data.OBJECTS[obj].cost)
	if bool(Data.OBJECTS[obj].get("block", false)) and map.would_split(pos, _queued_blocks()):
		return "That would block a walkway (leave a path around it)"
	return ""

func _queued_blocks() -> Dictionary:
	var out := {}
	for j in jobs:
		if j.type == "build_obj" and bool(Data.OBJECTS.get(String(j.data.get("obj", "")), {}).get("block", false)):
			out[j.pos] = true
	return out

func _room_wants(pos: Vector2i, obj: String) -> bool:
	var r := map.room_at(pos)
	if r.is_empty():
		return false
	return Data.ROOMS[r.type].need.has(obj)

func cancel_job(job: Dictionary) -> void:
	if job.paid > 0:
		add_money(job.paid, "built")
	var w = staff.get(job.worker)
	if w:
		w.task = {}
		w.activity = "idle"
	jobs.erase(job)

func cancel_jobs_in_rect(rect: Rect2i) -> int:
	var n := 0
	for j in jobs.duplicate():
		if rect.has_point(j.pos):
			cancel_job(j)
			n += 1
	return n

func job_time(job: Dictionary) -> float:
	if job.type == "clear" and map.objects.has(job.pos):
		return 6.0 + float(Data.OBJECTS[map.objects[job.pos].type].get("salvage", 0)) / 10.0
	return float(JOB_TIME.get(job.type, 6.0))

func claim_job(worker: Staff) -> Dictionary:
	var best := {}
	var bd := 1e9
	for j in jobs:
		if j.worker != -1 or j.unsafe and phase == "open":
			continue
		if worker.role == "guard" and j.type != "evict":
			continue
		if worker.role == "cook" and j.type != "haul":
			continue
		if j.fails >= 3:
			continue
		var tgt: Vector2 = Vector2(j.pos) + Vector2(0.5, 0.5)
		if j.type == "evict":
			var a := find_agent(int(j.data.target))
			if a == null or a.gone:
				continue
			tgt = a.pos
		var d := worker.pos.distance_to(tgt)
		if d < bd:
			bd = d
			best = j
	if not best.is_empty():
		best.worker = worker.id
	return best

func complete_job(job: Dictionary, worker: Staff) -> void:
	match job.type:
		"clear":
			var ot := String(map.objects[job.pos].type) if map.objects.has(job.pos) else ""
			var sal := int(Data.OBJECTS.get(ot, {}).get("salvage", 0))
			map.remove_object(job.pos)
			if sal > 0:
				add_money(sal, "other")
				stats.salvaged += sal
				add_log("Salvaged %s for $%d." % [Data.OBJECTS[ot].name, sal], "good")
			if map.secrets.has(job.pos):
				_reveal_secret(job.pos)
		"repair_gen":
			map.remove_object(job.pos)
			map.place_object(job.pos, "generator")
			map.rebuild_nav()
			add_log("The generator coughs, shudders, and roars to life. Lights.", "good")
		"repair_wall":
			map.set_t(job.pos, PrisonMap.T.WALL)
			map.rebuild_nav()
		"repair_obj":
			if map.objects.has(job.pos) and REPAIRABLE.has(String(map.objects[job.pos].type)):
				var fixed: String = REPAIRABLE[String(map.objects[job.pos].type)]
				map.remove_object(job.pos)
				map.place_object(job.pos, fixed)
				map.rebuild_nav()
				add_log("Repaired the %s." % Data.OBJECTS[fixed].name.to_lower(), "good")
		"fix_power":
			logi.broken.erase(job.pos)
			refresh_power(true)
			add_log("A worker got the generator running again.", "good")
		"seal":
			map.tunnels.erase(job.pos)
			flags.tunnel_sealed = true
			add_log("The old tunnel is sealed with poured concrete.", "good")
		"build_obj":
			map.place_object(job.pos, job.data.obj)
			map.rebuild_nav()
		"build_tile":
			map.set_t(job.pos, int(job.data.tile))
			if int(job.data.tile) == PrisonMap.T.WALL:
				map.objects.erase(job.pos)
				map.clear_room_tiles([job.pos])
			map.rebuild_nav()
		"demolish":
			if map.objects.has(job.pos):
				var otype := String(map.objects[job.pos].type)
				var refund := int(Data.OBJECTS[otype].get("cost", 0) * 0.5)
				map.remove_object(job.pos)
				add_money(refund, "other")
			else:
				map.set_t(job.pos, PrisonMap.T.FLOOR)
				map.clear_room_tiles([job.pos])
			map.rebuild_nav()
		"evict":
			var a := find_agent(int(job.data.target))
			if a != null:
				a.gone = true
				if a is Prisoner:
					_free_cell(a)
					add_log("%s was escorted off the property." % a.name, "info")
	jobs.erase(job)
	worker.task = {}
	worker.activity = "idle"

func _reveal_secret(pos: Vector2i) -> void:
	var id: String = map.secrets[pos]
	map.secrets.erase(pos)
	if secrets_found.has(id):
		return
	secrets_found.append(id)
	flags[id] = true
	if id == "old_tunnel":
		map.tunnels[pos] = 100.0
		flags.tunnel_known = true
		flags.tunnel_pos = [pos.x, pos.y]
	if id == "ledger_files":
		add_money(1500, "other")
	var s: Dictionary = SECRETS[id]
	add_log("SECRET FOUND: %s" % s.title, "story")
	popup.emit(s.title, s.body, "Discovery", [{"label": "Noted", "id": "ok"}])
	secret_found.emit(id)

func wing_cost(n: int) -> int:
	## Rough price of a south cell wing with n cells (shell + beds + toilets).
	var width := 3 * n
	var walls := (width + 1) * 3 + 2 + 2 * (n + 1) + (n - 1) * 2 + n * 2
	var floors := (width - 1) + n * 4
	return walls * WALL_COST + floors * FLOOR_COST + (n + 1) * DOOR_COST + n * (int(Data.OBJECTS.bed.cost) + int(Data.OBJECTS.toilet.cost))

func place_wing(n: int, level: int, instant := false) -> String:
	## Orders a prefab cell wing in the south lot, attached to the service passage at (11,24).
	if phase != "open":
		return "Free building unlocks once restoration is complete."
	if flags.get("wing_built", false):
		return "The south wing already exists. Use the free-build tools to extend it."
	n = clampi(n, 1, 9)
	var o := map.L(8, 25)
	var width := 3 * n
	var tiles := []
	for x in range(0, width + 1):
		for y in range(0, 6):
			var t := -1
			match y:
				0: t = PrisonMap.T.DOOR if x == 3 else PrisonMap.T.WALL
				1: t = PrisonMap.T.WALL if (x == 0 or x == width) else PrisonMap.T.FLOOR
				2: t = PrisonMap.T.DOOR if (x % 3 == 1 and x < width) else PrisonMap.T.WALL
				3, 4: t = PrisonMap.T.WALL if x % 3 == 0 else PrisonMap.T.CELLFLOOR
				5: t = PrisonMap.T.WALL
			tiles.append([o + Vector2i(x, y), t])
	for e in tiles:
		var p: Vector2i = e[0]
		if not map.is_owned(p) or map.objects.has(p) or not (map.get_t(p) in PrisonMap.OUTDOOR):
			return "Something is in the way of the wing's footprint."
	var cost := wing_cost(n)
	if not can_afford(cost):
		return "The wing costs about $%d." % cost
	if instant:
		for e in tiles:
			map.set_t(e[0], e[1])
	else:
		for e in tiles:
			var err := add_job("build_tile", e[0], {"tile": e[1]})
			if err != "":
				return err
	var corridor := []
	for x in range(1, width):
		corridor.append(o + Vector2i(x, 1))
	map.add_room("corridor", corridor)
	for i in n:
		var cx := 1 + 3 * i
		map.add_room_rect("cell", o + Vector2i(cx, 3), o + Vector2i(cx + 1, 4), level)
		if instant:
			map.place_object(o + Vector2i(cx, 3), "bed")
			map.place_object(o + Vector2i(cx + 1, 3), "toilet")
		else:
			add_job("build_obj", o + Vector2i(cx, 3), {"obj": "bed"})
			add_job("build_obj", o + Vector2i(cx + 1, 3), {"obj": "toilet"})
	if instant:
		add_money(-cost, "built")
		map.rebuild_nav()
	flags.wing_built = true
	add_log("A %d-cell %s-security wing is going up in the south lot." % [n, Data.SECURITY_NAMES[level]], "good")
	return ""

func designate_room(type: String, a: Vector2i, b: Vector2i, security := 0) -> String:
	if phase != "open":
		return "Room design unlocks once restoration is complete."
	var cells := []
	for y in range(min(a.y, b.y), max(a.y, b.y) + 1):
		for x in range(min(a.x, b.x), max(a.x, b.x) + 1):
			var p := Vector2i(x, y)
			if not map.is_owned(p):
				return "Outside your land."
			if map.tile_solid(map.get_t(p)):
				continue
			cells.append(p)
	if cells.is_empty():
		return "Nothing to designate."
	map.add_room(type, cells, security)
	for p in cells:
		var t := map.get_t(p)
		if t in PrisonMap.OUTDOOR:
			map.set_t(p, PrisonMap.T.CELLFLOOR if type == "cell" else PrisonMap.T.FLOOR)
	map.rebuild_nav()
	return ""

# ------------------------------------------------------------------ staff
func hire(role: String) -> String:
	var def: Dictionary = Data.STAFF[role]
	if not can_afford(def.hire):
		return "Not enough money ($%d)." % def.hire
	if role != "worker" and phase == "open" and staff_of(role).size() >= 40:
		return "Staff limit reached."
	add_money(-def.hire, "hiring")
	var s := Staff.generate(role, nid(), day)
	s.place(map.L(6, 30))
	staff[s.id] = s
	add_log("Hired %s the %s." % [s.name, s.title()], "info")
	return ""

func fire(id: int) -> void:
	var s: Staff = staff.get(id)
	if s == null:
		return
	if not s.task.is_empty():
		s.task.worker = -1
	s.gone = true
	staff.erase(id)
	add_log("%s was let go." % s.name, "warn")

func train_guard(id: int) -> String:
	var s: Staff = staff.get(id)
	if s == null or s.role != "guard":
		return "Not a guard."
	if s.tier >= Data.GUARD_TIERS.size() - 1:
		return "Already at the highest rank available."
	var nxt: Dictionary = Data.GUARD_TIERS[s.tier + 1]
	if not can_afford(nxt.train):
		return "Training costs $%d." % nxt.train
	add_money(-nxt.train, "hiring")
	s.tier += 1
	s.wage = nxt.wage
	s.training_until = total_min + 720.0
	s.activity = "training"
	s.path.clear()
	add_log("%s is training to become a %s (12 hours)." % [s.name, nxt.name], "info")
	return ""

# ------------------------------------------------------------------ approval / opening
func request_approval() -> void:
	if phase != "restoration":
		return
	if not restoration_complete():
		add_log("The Representative will not inspect an unfinished prison.", "warn")
		return
	approval_requested = true
	popup.emit("Approval granted", "The Representative walks the halls with a clipboard, touches a wall, and frowns at his own fingers.\n\n\"Adequate. The government approves Westmark for prisoner intake. Buses start tomorrow. From this moment the Warden is no longer protected, there is no pause button, and one autosave follows you everywhere.\"\n\nHe smiles for the first time. \"Hardcore begins now.\"", "The Representative", [{"label": "Open the gates", "id": "open_prison"}])

func open_prison() -> void:
	phase = "open"
	open_day = day
	next_bus_min = (day) * 1440.0 + 9.0 * 60.0
	flags.opened = true
	refresh_power(true)
	supply_delivery(true)
	objectives.refill()
	if flags.get("grant_state", false):
		change_rating(-5.0, "The state bailed out your restoration")
	phase_changed.emit(phase)
	add_log("Westmark Correctional is open. The first bus arrives tomorrow at 09:00. HARDCORE: no pause, one save.", "story")
	save_game()

# ------------------------------------------------------------------ intake / buses
# ------------------------------------------------------------------ tension and protests
func tension() -> float:
	## 0..100: how close the prison is to boiling over.
	var ps: Array = prisoners.values().filter(func(p): return p.alive and not p.gone and not p.leftover)
	if ps.is_empty():
		return 0.0
	var t := 0.0
	for p in ps:
		t += p.emo.anger * 0.65 + p.stress() * 0.35
	return clampf(t / ps.size(), 0.0, 100.0)

func grievances() -> Dictionary:
	## How many inmates have each need as their worst problem (below 35).
	var out := {}
	for p in prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			var w: String = Brain.worst_need(p)
			if float(p.needs[w]) < 35.0:
				out[w] = int(out.get(w, 0)) + 1
	return out

const PROTEST_FIX := {"hunger": "Better food and an extra meal", "sleep": "More sleep in the regime", "hygiene": "More shower time",
	"fun": "TV, games and free time", "family": "Visits, phone calls and mail", "safety": "More guards and separated wings", "freedom": "More yard time"}

func start_protest(room_id: int, group: Array, cause: String) -> void:
	var r: Dictionary = map.rooms.get(room_id, {})
	var ids := []
	for p in group:
		p.activity = "protest"
		p.path.clear()
		ids.append(p.id)
	protest = {"room": room_id, "ids": ids, "cause": cause, "start": total_min, "handled": false}
	var where: String = Data.ROOMS[r.get("type", "corridor")].name
	var centre: Vector2i = group[0].tile()
	add_log("PROTEST: %d inmates are staging a sit-in in the %s over %s." % [ids.size(), where, cause], "bad", centre)
	Sfx.play("alarm", -18.0)
	popup.emit("Sit-in in the %s" % where, "%d inmates have sat down in the %s and refuse to move. Their spokesman: \"%s\"\n\nThey want: %s.\nIgnore it and it can turn into a riot." % [ids.size(), where.to_lower(), String(Data.rand_from(Brain.COMPLAINTS[cause])), PROTEST_FIX[cause]],
		"Chief of Security", [{"label": "Hear them out (promise change)", "id": "protest:hear"}, {"label": "Send guards to break it up", "id": "protest:force"}, {"label": "Ignore them", "id": "protest:ignore"}])

func _protesters() -> Array:
	var out := []
	for id in protest.get("ids", []):
		var p = prisoners.get(int(id))
		if p != null and p.alive and not p.gone and p.activity == "protest":
			out.append(p)
	return out

func resolve_protest(choice: String) -> void:
	if protest.is_empty():
		return
	var ps := _protesters()
	match choice:
		"hear":
			for p in ps:
				p.change("anger", -25.0)
				p.change("hope", 12.0)
				p.change("respect", 6.0)
			promises.append({"need": protest.cause, "due": day + 2})
			add_log("You heard the protesters out and promised: %s. They'll remember if you don't deliver." % PROTEST_FIX[protest.cause].to_lower(), "story")
			_end_protest()
		"force":
			var g := guards().filter(func(s): return s.available()).size()
			for p in ps:
				if randf() < 0.75:
					Brain.restrain(p, 15.0, "fight")
				p.change("anger", 10.0)
				p.change("fear", 15.0)
			record_abuse(1.5)
			for o in prisoners.values():
				if o.alive and not o.gone and not ps.has(o):
					o.change("anger", 3.0)
			if g * 2 < ps.size() and randf() < 0.5:
				add_log("The guards were outnumbered. The sit-in turns violent.", "bad")
				Brain.start_riot(Vector2(ps[0].pos), "A protest broke into a riot")
			else:
				add_log("Guards broke up the sit-in. The ringleaders are cuffed.", "warn")
			_end_protest()
		"ignore":
			protest.handled = true
			add_log("You let them sit. They're still chanting.", "warn")

func _end_protest() -> void:
	for p in _protesters():
		p.activity = "free"
		p.think_cd = 0.0
	protest = {}

func _protest_hourly() -> void:
	if protest.is_empty():
		return
	var ps := _protesters()
	if ps.is_empty():
		protest = {}
		return
	change_rating(-0.3, "")
	if total_min - float(protest.start) > 180.0:
		if randf() < 0.5:
			Brain.start_riot(Vector2(ps[0].pos), "An ignored protest boiled over")
		else:
			for p in ps:
				p.change("anger", 10.0)
			add_log("The sit-in broke up on its own. Nobody forgot it.", "warn")
		_end_protest()

func _check_promises() -> void:
	for pr in promises.duplicate():
		if day < int(pr.due):
			continue
		promises.erase(pr)
		var low := 0
		var n := 0
		for p in prisoners.values():
			if p.alive and not p.gone and not p.leftover:
				n += 1
				if float(p.needs[pr.need]) < 40.0:
					low += 1
		if n > 0 and float(low) / n > 0.4:
			for p in prisoners.values():
				if p.alive and not p.gone:
					p.change("anger", 15.0)
					p.change("respect", -10.0)
			add_log("BROKEN PROMISE: you said you'd fix the %s. The inmates noticed." % pr.need, "bad")
		else:
			for p in prisoners.values():
				if p.alive and not p.gone:
					p.change("respect", 5.0)
			add_log("You kept your promise about %s. Respect for the Warden is up." % pr.need, "good")

func next_steps() -> Array:
	## The first-week guide shown in Overview until everything is done.
	var common := false
	for r in map.rooms_of_type("common"):
		if map.room_functional(r):
			common = true
	var classroom := false
	for r in map.rooms_of_type("classroom"):
		if map.room_functional(r):
			classroom = true
	return [
		{"text": "Stamp your first bus at INTAKE (I)", "done": int(stats.arrived) > 0 and population() > 0},
		{"text": "Fill 6 cells (buses come every morning)", "done": population() >= 6},
		{"text": "Open the regime editor (R): meals, yard, programs", "done": flags.get("seen_regime", false)},
		{"text": "Give them something to do: a Common Room with a TV", "done": common},
		{"text": "Read the Daily Report (Reports)", "done": flags.get("seen_report", false)},
		{"text": "Walk the halls in 3D (TAB) and talk to an inmate", "done": flags.get("seen_walk", false)},
		{"text": "Open a Classroom and hire a Teacher", "done": classroom and not staff_of("teacher").is_empty()},
	]

func free_cells_for(level: int) -> int:
	var n := 0
	for r in map.cells_by_security(level):
		if r.occupant == -1 and map.room_functional(r):
			n += 1
	return n

func free_accepted_cells() -> int:
	var n := 0
	for lvl in 3:
		if intake_plan.accept[lvl]:
			n += free_cells_for(lvl)
	return n

func _bus_arrives() -> void:
	## Every morning at 09:00 a bus brings up to `per_bus` inmates of the levels you accept, never more than your
	## free cells of those levels.
	var elapsed := day - open_day
	var room := free_accepted_cells() - intake_queue.size()
	if room <= 0:
		add_log("No bus today: no free cells of the levels you accept. Build cells (Build tab) to grow.", "info")
		next_bus_min += 1440.0
		return
	var n := mini(int(intake_plan.per_bus), room)
	var tier := Data.crime_tier_for_day(elapsed)
	for i in n:
		var p := _queue_arrival(tier, false)
		# the state sends people who fit the levels you accept (as far as their records say)
		var tries := 0
		while not intake_plan.accept[clampi(_file_level(p), 0, 2)] and tries < 8:
			intake_queue.erase(p)
			stats.arrived -= 1
			p = _queue_arrival(clampi(tier + (1 if intake_plan.accept[2] and not intake_plan.accept[0] else 0), 0, 3), false)
			tries += 1
	if elapsed >= 3 and not flags.get("rival_sent", false):
		flags.rival_sent = true
		var rv := _queue_arrival(2, true)
		add_log("One of the new arrivals has a very familiar face...", "story")
		popup.emit("An old rival", "The intake manifest lists %s, convicted in the south district. You know the name. Years ago, his crew tried to take your docks.\n\nHe has requested a transfer to Westmark specifically.\n\nRead his file. Think carefully about which wing he goes to." % rv.display_name(), "Intake Officer", [{"label": "Understood", "id": "ok"}])
	Sfx.play("horn", -8.0)
	next_bus_min += 1440.0
	if intake_plan.auto:
		_auto_stamp()
	else:
		add_log("A prison bus arrives with %d inmates. Open INTAKE (I) and stamp them before it leaves tomorrow." % n, "warn")
		bus_arrived.emit(n)
	intake_changed.emit()

func _file_level(p: Prisoner) -> int:
	## The security level the paperwork suggests (files can lie).
	var fd := p.file_danger()
	if fd < 0.45: return 0
	if fd < 0.68: return 1
	return 2

func _auto_stamp() -> void:
	## Records office: stamp everyone at the level their file suggests (no interviews, so lies slip through).
	var done := 0
	for p in intake_queue.duplicate():
		var lvl := _file_level(p)
		var order := [lvl, mini(2, lvl + 1), maxi(0, lvl - 1), 0, 1, 2]
		for l in order:
			if intake_plan.accept[l] and stamp(p, l) == "":
				done += 1
				break
	add_log("A bus arrived. The records office stamped %d inmate%s from their files." % [done, "" if done == 1 else "s"], "info")

func _queue_arrival(tier: int, old_rival: bool) -> Prisoner:
	var p := Prisoner.generate(tier, nid())
	p.death_row = false
	if not old_rival and not returning_next.is_empty():
		var nm: String = returning_next.pop_front()
		var words := nm.split(" ")
		p.name = (words[0] + " " + words[words.size() - 1]) if nm.contains("\"") else nm
		p.returning = true
		p.history = "Paroled from Westmark, reoffended within weeks. Back again."
		p.change("hope", -25.0)
		p.remember(day, "Back in Westmark. Same walls, same Warden.", 1.0)
	if old_rival:
		p.old_rival = true
		p.agg = clampf(p.agg + 0.2, 0.0, 1.0)
		p.history = "Known rival of the new Warden's former organization."
		p.gang = "moretti"
		p.file_gang = "moretti"
	intake_queue.append(p)
	intake_arrival[p.id] = total_min
	stats.arrived += 1
	return p

func ideal_security(p: Prisoner) -> int:
	var d := p.danger()
	if d < 0.45: return 0
	if d < 0.68: return 1
	return 2

func stamp(p: Prisoner, level: int) -> String:
	var cell := map.free_cell(level)
	if cell.is_empty():
		return "No free, fully equipped %s-security cell." % Data.SECURITY_NAMES[level]
	intake_queue.erase(p)
	p.security = level
	p.cell_id = cell.id
	cell.occupant = p.id
	# some arrivals try to smuggle something in
	if randf() < 0.12 + p.greed * 0.15:
		var item: String = ["drugs", "shiv", "phone", "cash"][randi() % 4]
		if pol("intake_search") == "on":
			add_log("Intake search found %s on %s." % [item, p.name], "good")
			p.change("anger", 4.0)
			p.misconducts += 1
		else:
			p.contraband.append(item)
	elif pol("intake_search") == "on":
		p.change("anger", 2.0)
	prisoners[p.id] = p
	p.place(map.nearest_walkable(map.L(6, 18)))
	p.activity = "free"
	p.think_cd = randf_range(1, 4)
	p.remember(day, "Processed at intake and stamped %s security." % Data.SECURITY_NAMES[level], 1.0)
	Brain.init_relations(p)
	stats.peak_pop = maxi(int(stats.peak_pop), population())
	var gap := ideal_security(p) - level
	if gap > 0:
		p.remember(day, "Was put in a wing too soft for his record.", 0.5)
	intake_changed.emit()
	return ""

func refuse_prisoner(p: Prisoner) -> void:
	intake_queue.erase(p)
	change_rating(-0.6, "Refused a government transfer")
	add_log("Sent %s back on the bus." % p.name, "warn")
	intake_changed.emit()

func interview(p: Prisoner) -> Dictionary:
	## Returns {"lines": [...], "crimes","gang","psych": bool}. Safe to call repeatedly: the result is fixed per prisoner.
	if interview_results.has(p.id):
		return interview_results[p.id]
	var res := {"lines": [], "crimes": false, "gang": false, "psych": false}
	var openness: float = 0.35 + (1.0 - p.cun) * 0.4 + (p.emo.fear / 100.0) * 0.2
	res.lines.append(["Why are you here?", _crime_answer(p, openness, res)])
	res.lines.append(["Anyone we should keep you away from?", _gang_answer(p, openness, res)])
	res.lines.append(["How are you holding up?", _psych_answer(p, openness, res)])
	interview_results[p.id] = res
	return res

func _crime_answer(p: Prisoner, openness: float, res: Dictionary) -> String:
	if p.file_crimes != p.crimes and randf() < openness:
		res.crimes = true
		return "The file says %s? ...Fine. It was %s. Don't write that down." % [p.crime_names(p.file_crimes).to_lower(), p.crime_names(p.crimes).to_lower()]
	if p.quirk == "innocent":
		return "I'm here because of a misunderstanding. Eleven of them."
	return "%s. I did it, I'm doing the time." % p.crime_names(p.crimes) if randf() < 0.5 else "Wrong place, wrong time, wrong everything."

func _gang_answer(p: Prisoner, openness: float, res: Dictionary) -> String:
	if p.gang != "" and p.file_gang == "" and randf() < openness:
		res.gang = true
		return "Keep me away from the guys who hate the %s. Yeah. I'm with them." % Data.GANGS[p.gang].name
	if p.gang != "":
		return "I keep to myself. No friends, no enemies." if randf() < 0.5 else "Some people don't like my tattoo. That's their problem."
	return "I don't run with anybody. Not yet, anyway."

func _psych_answer(p: Prisoner, openness: float, res: Dictionary) -> String:
	if p.file_psych != p.true_psych and randf() < openness:
		res.psych = true
		return "Honestly? %s" % p.true_psych
	return "Fine. Never better." if p.emo.depression < 50.0 else "I don't sleep much, Warden."

# ------------------------------------------------------------------ prison modes
func set_mode(m: String) -> void:
	if m == mode or not Data.MODES.has(m):
		return
	mode = m
	mode_since = total_min
	search_queue.clear()
	if m == "shakedown":
		for r in map.rooms_of_type("cell"):
			search_queue.append(r.id)
		add_log("SHAKEDOWN: guards are tearing the cells apart.", "warn")
	elif m == "lockdown":
		add_log("LOCKDOWN: all prisoners return to their cells.", "warn")
	elif m == "riot_response":
		add_log("RIOT RESPONSE: lethal force is authorized. The government is watching.", "bad")
	else:
		add_log("Prison mode: %s." % Data.MODES[m].name, "info")

# ------------------------------------------------------------------ events
func _drop_unreachable_jobs() -> void:
	for j in jobs.duplicate():
		if j.fails >= 3 and j.worker == -1:
			add_log("Workers could not reach a job at (%d, %d) and gave up. It was cancelled and refunded." % [j.pos.x, j.pos.y], "warn")
			cancel_job(j)

func _hourly() -> void:
	_drop_unreachable_jobs()
	_protest_hourly()
	# no worker on payroll: an outside electrician comes after six hours, at a price
	if phase == "open" and staff_of("worker").is_empty():
		for gp in logi.broken.keys():
			var since: float = float(logi.broken[gp]) if typeof(logi.broken[gp]) == TYPE_FLOAT else 0.0
			if total_min - since > 360.0:
				logi.broken.erase(gp)
				add_money(-400.0, "other")
				for j in jobs.duplicate():
					if j.type == "fix_power" and j.pos == gp:
						jobs.erase(j)
				refresh_power(true)
				add_log("An emergency electrician fixed the generator: $400. (A worker on staff does it for $150.)", "warn")
	if phase == "open":
		objectives.check_now()
	if phase == "open" and int(tod / 60.0) == Logistics.DELIVERY_HOUR:
		supply_delivery()
	Brain.hourly()
	for p in intake_queue.duplicate():
		if total_min - float(intake_arrival.get(p.id, total_min)) > 1440.0:
			intake_queue.erase(p)
			change_rating(-0.6, "")
			add_log("The transport service took %s back: nobody processed him." % p.name, "warn")
			intake_changed.emit()
	var h := int(tod / 60.0)
	if mode == "lockdown":
		var hrs := (total_min - mode_since) / 60.0
		if hrs > 6.0:
			change_rating(-0.15, "")
	if phase == "open":
		var going := []
		for sl in 3:
			if regime_act(sl, h) == "sleep" and regime_act(sl, h - 1) != "sleep":
				going.append(Data.SECURITY_NAMES[sl])
		if not going.is_empty():
			Sfx.play("buzzer", -12.0)
			add_log("Lights out (%s). Cell doors lock as each inmate gets home." % ", ".join(going), "info")
	if mode == "visitation" and h == 17:
		set_mode("normal")
	if mode == "curfew" and h == 6:
		set_mode("normal")
	if h % 3 == 0 and _last_save_hour != int(total_min / 60.0):
		_last_save_hour = int(total_min / 60.0)
		save_game()

func _daily() -> void:
	stats.days += 1
	var pop := 0
	var gov := 0.0
	for p in prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			pop += 1
			gov += float(Data.DAILY_PAY[p.security]) if p.security >= 0 else 0.0
	gov *= clampf(0.5 + rating / 100.0 * 0.6, 0.6, 1.1)
	if day <= int(flags.get("budget_cut_until", -1)) and rating < 75.0:
		gov *= 0.85
	add_money(gov, "gov")
	var wages := 0.0
	for s in staff.values():
		if s.alive and not s.gone:
			wages += s.wage
	add_money(-wages, "wages")
	var util := (60.0 + pop * 1.2 if phase == "open" else 30.0) + (logi.daily_fuel(map) if phase == "open" else 0.0)
	add_money(-util, "other")
	var loan_paid := _pay_loan()
	if logi.grid_kw > 0.0:
		add_money(-70.0, "other")
	flags.cold_meals_yday = int(flags.get("cold_meals_today", 0))
	flags.cold_meals_today = 0
	if flags.get("hunger_strike", false) and day >= int(flags.get("hunger_strike_until", 999999)):
		flags.hunger_strike = false
		flags.erase("hunger_strike_until")
		add_log("The hunger strike is over. Nobody won.", "info")
	if phase == "open":
		var lost := logi.spoil_outside(map)
		if lost > 0:
			add_log("%d meals spoiled outside overnight. Haul crates indoors (Storage or Kitchen) the day they arrive." % lost, "warn")
		for gp in logi.roll_breakdowns(map, total_min):
			add_log("A generator broke down. A worker can fix it ($150).", "bad")
			add_job("fix_power", gp)
		refresh_power(true)
	_policy_daily(pop)
	if flags.has("audit_day") and day >= int(flags.audit_day):
		flags.erase("audit_day")
		add_log("Federal auditors arrive unannounced.", "warn")
		_inspection()
	if money < 0.0:
		change_rating(-1.0, "The prison is in debt")
		for s in staff.values():
			s.morale = maxf(0.0, s.morale - 8.0)
	last_summary = daily.duplicate()
	last_summary["utilities"] = util
	last_summary["loan"] = loan_paid
	var net := 0.0
	for k in daily:
		net += float(daily[k])     # every add_money() lands in exactly one category, so this is the true daily change
	last_summary["net"] = net
	if phase == "open":
		_snapshot()
	daily = {"gov": 0.0, "wages": 0.0, "hiring": 0.0, "food": 0.0, "labor": 0.0, "other": 0.0, "built": 0.0}
	Brain.daily()
	_daily_rating()
	abuse_score = maxf(0.0, abuse_score - 6.0)
	flags.incidents_yday = incidents_today
	incidents_today = 0
	deaths_recent = deaths_recent.filter(func(d): return day - d < 4)
	if phase == "open":
		_story_events()
		_check_promises()
		events.daily()
		objectives.daily()
		_funny_event()
	for pr in pending_reoffend.duplicate():
		if day >= pr.day and not pr.get("hit", false):
			pr.hit = true
			stats.reoffended = int(stats.get("reoffended", 0)) + 1
			change_rating(-3.0, "Paroled inmate %s reoffended" % pr.name)
			add_log("NEWS: %s, paroled from Westmark, has been arrested again. He'll be back on a bus." % pr.name, "bad")
		elif pr.get("hit", false) and day >= int(pr.day) + 3 and randf() < 0.5:
			pending_reoffend.erase(pr)
			returning_next.append(pr.name)
	if phase == "open" and stats.days % 3 == 0 and randf() < 0.5:
		add_log(Data.rand_from(Data.ADVISOR_QUIPS), "info")

func _daily_rating() -> void:
	rating_parts = []
	if phase != "open":
		return
	var pop := population()
	if pop == 0:
		return
	if incidents_today == 0:
		rating_parts.append(["A calm day", 0.5])
	else:
		rating_parts.append(["%d incidents today" % incidents_today, -minf(1.5, incidents_today * 0.25)])
	var stress := 0.0
	for p in prisoners.values():
		if p.alive and not p.gone and not p.leftover:
			stress += p.stress()
	stress /= pop
	if stress > 50.0:
		rating_parts.append(["Inmate stress is high (%d)" % int(stress), -(stress - 50.0) / 12.0])
	elif stress < 35.0:
		rating_parts.append(["Inmates are calm", 0.4])
	var worst := 0.0
	var worst_g := ""
	for g in Brain.gang_power:
		if float(Brain.gang_power[g]) > worst:
			worst = float(Brain.gang_power[g])
			worst_g = g
	if worst > 0.4:
		rating_parts.append(["The %s control too much" % Data.GANGS[worst_g].name, -(worst - 0.4) * 4.0])
	if not meal_hot():
		rating_parts.append(["Cold rations (no cook or kitchen)", -0.8])
	var dirt := Brain.avg_dirt()
	if dirt > 0.55:
		rating_parts.append(["The prison is filthy", -(dirt - 0.55) * 3.0])
	var mor := 0.0
	var sn := 0
	for s in staff.values():
		mor += s.morale
		sn += 1
	if sn > 0 and mor / sn < 40.0:
		rating_parts.append(["Staff morale is low", -0.6])
	if guards().size() * 7 < pop:
		rating_parts.append(["Too few guards", -0.5])
	var total := 0.0
	for e in rating_parts:
		total += float(e[1])
	if total > 0.0 and rating > 70.0:
		# the top of the scale is earned slowly: gains shrink toward 100
		total *= clampf(1.0 - (rating - 70.0) / 30.0, 0.06, 1.0)
	change_rating(total, "")

func _story_events() -> void:
	var elapsed := day - open_day
	if elapsed == 1:
		popup.emit("First inmates", "\"Your first group is here. Small and easy, I promise. They'll get bigger. Stamp them carefully: a dangerous man in a soft wing is a body count with a delay.\"", "The Representative", [{"label": "Got it", "id": "ok"}])
	if elapsed == 5 and not flags.get("crew_offer", false):
		flags.crew_offer = true
		popup.emit("Your old crew calls", "A scrambled voice on the office phone. \"Boss. It's us. We heard where you landed. We can move a package through the south fence, and you take a cut. $2,500, right now.\"\n\nIt would be easy money. It would also be exactly the kind of thing that ends careers in court.", "Old crew", [{"label": "Take the package", "id": "crew_accept"}, {"label": "Refuse", "id": "crew_refuse"}])
	if elapsed == 7 and not flags.get("journalist", false):
		flags.journalist = true
		popup.emit("A journalist at the gate", "A reporter from the Ashport Herald is asking for a walkthrough. \"Warden, readers want to know if Westmark is a prison or a graveyard.\"", "Reception", [{"label": "Give a tour", "id": "journalist_talk"}, {"label": "Throw them out", "id": "journalist_deny"}])


func _inspection() -> void:
	var msg := "Government inspectors walked every wing today."
	var dirty := int(flags.get("dirty", 0))
	if dirty > 0 and randf() < 0.45 * dirty:
		change_rating(-12.0, "Inspectors found evidence of your black-market dealings")
		add_money(-2000, "other")
		flags.dirty = 0
		add_log("INSPECTION: they found the crew's package. $2,000 fine. A court date is being prepared. (Court arrives in a later update.)", "bad")
		return
	if abuse_score > 14.0:
		change_rating(-6.0, "Inspectors saw signs of abuse")
		add_log("INSPECTION: " + msg + " They did not like the bruises.", "bad")
	elif rating >= 55.0 and stats.deaths <= 1:
		change_rating(4.0, "Passed the government inspection")
		add_log("INSPECTION PASSED: " + msg, "good")
	else:
		change_rating(-2.0, "Marginal inspection")
		add_log("INSPECTION: marginal. They left a long list.", "warn")

func _funny_event() -> void:
	if randf() > 0.2:
		return
	var act := active_prisoners()
	if act.is_empty():
		return
	var ev: Dictionary = Data.rand_from(Data.FUNNY_EVENTS)
	var p: Prisoner = act[randi() % act.size()]
	add_log(ev.text % p.display_name() if ev.text.contains("%s") else ev.text, "info")
	for pr in act:
		pr.change("anger", -float(ev.mood))
		pr.change("hope", float(ev.mood))
	if ev.get("dirt", false):
		Brain.dirty_area(p.tile(), 4, 0.3)

# ------------------------------------------------------------------ deaths / game end
func record_abuse(amount: float) -> void:
	abuse_score += amount

func kill_prisoner(p: Prisoner, cause: String, by_warden := false) -> void:
	if not p.alive:
		return
	p.alive = false
	p.activity = "dead"
	p.path.clear()
	p.state = "dead"
	_free_cell(p)
	stats.deaths += 1
	deaths_recent.append(day)
	incidents_today += 1
	add_log("%s died: %s." % [p.display_name(), cause], "bad", p.tile())
	change_rating(-12.0 if by_warden else -5.0, "A prisoner died")
	Brain.on_death(p)
	incidents.append({"id": next_incident_id, "type": "body", "pos": p.tile(), "ids": [p.id], "t0": total_min, "claimed": []})
	next_incident_id += 1

func _free_cell(p: Prisoner) -> void:
	if map.rooms.has(p.cell_id) and map.rooms[p.cell_id].occupant == p.id:
		map.rooms[p.cell_id].occupant = -1

func kill_staff(s: Staff, cause: String) -> void:
	if not s.alive:
		return
	s.alive = false
	s.activity = "dead"
	s.path.clear()
	stats.deaths += 1
	incidents_today += 1
	add_log("%s (%s) was killed: %s." % [s.name, s.title(), cause], "bad")
	change_rating(-8.0, "A staff member died")
	for o in staff.values():
		o.morale = maxf(0.0, o.morale - 10.0)

func damage_warden(amount: float, source := "") -> void:
	if phase == "restoration" or not warden.alive:
		return
	warden.hp = maxf(0.0, float(warden.hp) - amount)
	if source != "" and total_min - float(warden.get("last_hit_log", -99.0)) > 3.0:
		warden["last_hit_log"] = total_min
		add_log("The Warden is hit by %s! (%d%% health)" % [source, int(warden.hp)], "bad")

func end_game(reason: String) -> void:
	if not running:
		return
	running = false
	warden.alive = false
	delete_save()
	var summary := {"days": stats.days, "arrived": stats.arrived, "deaths": stats.deaths, "escapes": stats.escapes,
		"riots": stats.riots, "released": stats.released, "peak_pop": stats.peak_pop, "rating_low": stats.rating_low}
	game_ended.emit(reason, summary)

# ------------------------------------------------------------------ save / load
func has_save() -> bool:
	return FileAccess.file_exists(save_path)

func delete_save() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))

func save_game() -> void:
	if not running or map == null:
		return
	var d := {"v": 1, "phase": phase, "total_min": total_min, "money": money, "rating": rating, "mode": mode,
		"mode_since": mode_since, "next_id": next_id, "next_job_id": next_job_id, "open_day": open_day,
		"next_bus_min": next_bus_min, "intake_plan": intake_plan, "protest": protest, "promises": promises, "approval": approval_requested, "abuse": abuse_score,
		"incidents_today": incidents_today, "loan": loan, "regime": regime, "policy": policy, "logi": logi.to_dict(), "deploy": deploy, "events": events.to_dict(), "objectives": objectives.to_dict(), "history": history, "report": report, "stats": stats, "flags": flags, "secrets_found": secrets_found,
		"log": log_entries.slice(maxi(0, log_entries.size() - 60)), "map": map.to_dict(),
		"warden": {"name": warden.name, "look": _look_out(warden.look), "hp": warden.hp, "pos": [warden.pos.x, warden.pos.y],
			"equip": warden.get("equip", "hands"), "ammo": warden.get("ammo", 15), "mags": warden.get("mags", 2), "charges": warden.get("charges", 4)},
		"prisoners": prisoners.values().map(func(p): return p.to_dict()),
		"staff": staff.values().map(func(s): return s.to_dict()),
		"squatters": squatters.map(func(a): return a.base_dict()),
		"intake": intake_queue.map(func(p): return p.to_dict()),
		"intake_arrival": intake_arrival, "interview": interview_results, "parole": parole_queue,
		"reoffend": pending_reoffend, "returning_next": returning_next, "daily": daily,
		"jobs": jobs.map(func(j): return {"id": j.id, "type": j.type, "pos": [j.pos.x, j.pos.y], "data": j.data, "paid": j.paid})}
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))
		f.close()

func _look_out(look: Dictionary) -> Dictionary:
	var out := {}
	for k in look:
		var v = look[k]
		out[k] = "#" + v.to_html() if v is Color else v
	return out

func _look_in(look: Dictionary) -> Dictionary:
	var out := {}
	for k in look:
		var v = look[k]
		out[k] = Color.html(v) if v is String and v.begins_with("#") else v
	return out

func load_game() -> bool:
	if not has_save():
		return false
	var f := FileAccess.open(save_path, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(d) != TYPE_DICTIONARY:
		return false
	_reset_state()
	phase = d.phase
	total_min = float(d.total_min)
	money = float(d.money)
	rating = float(d.rating)
	mode = d.mode
	mode_since = float(d.mode_since)
	next_id = int(d.next_id)
	next_job_id = int(d.next_job_id)
	open_day = int(d.open_day)
	next_bus_min = float(d.next_bus_min)
	protest = d.get("protest", {})
	promises = Array(d.get("promises", []))
	if d.has("intake_plan"):
		intake_plan = d.intake_plan
		intake_plan.per_bus = int(intake_plan.per_bus)
	# old saves scheduled buses every other day: move to the daily schedule
	if phase == "open" and next_bus_min - total_min > 1440.0:
		next_bus_min = floor(total_min / 1440.0) * 1440.0 + 1440.0 + 9.0 * 60.0
	approval_requested = bool(d.approval)
	abuse_score = float(d.abuse)
	incidents_today = int(d.incidents_today)
	stats = d.stats
	for k in stats:
		if k != "rating_low":
			stats[k] = int(stats[k])
	flags = d.flags
	flags.dirty = int(flags.get("dirty", 0))
	loan = d.get("loan", {})
	logi = Logistics.new()
	logi.from_dict(d.get("logi", {}))
	events = Events.new()
	events.from_dict(d.get("events", {}))
	objectives = Objectives.new()
	objectives.from_dict(d.get("objectives", {}))
	history = Array(d.get("history", []))
	report = d.get("report", {})
	deploy = {}
	for k in d.get("deploy", {}):
		deploy[int(k)] = int(d.deploy[k])
	_power_ver = -1
	if d.has("policy"):
		for k in d.policy:
			if Data.POLICIES.has(k):
				policy[k] = String(d.policy[k])
	if d.has("regime") and Array(d.regime).size() == 3:
		regime = []
		for r in d.regime:
			regime.append(Array(r))
	secrets_found = Array(d.secrets_found)
	log_entries = Array(d.log)
	daily = d.daily
	# saves from before the fix could pay for the generator twice: refund the duplicate once
	if not flags.get("gen_refund", false):
		var repairs := 0
		for e in log_entries:
			if str(e).contains("roars to life"):
				repairs += 1
		if repairs >= 2:
			flags.gen_refund = true
			money += float(Data.OBJECTS.generator_broken.repair) * (repairs - 1)
			log_entries.append({"t": total_min, "text": "Accounting found a duplicate generator repair invoice. $%d refunded." % (int(Data.OBJECTS.generator_broken.repair) * (repairs - 1)), "kind": "good"})
	map = PrisonMap.new()
	map.from_dict(d.map)
	var w: Dictionary = d.warden
	warden = {"name": w.name, "look": _look_in(w.look), "hp": float(w.hp), "pos": Vector2(w.pos[0], w.pos[1]),
		"facing": Vector2.DOWN, "alive": true, "mode3d": false}
	_init_kit()
	for k in ["equip", "ammo", "mags", "charges"]:
		if w.has(k):
			warden[k] = w[k] if k == "equip" else int(w[k])
	for pd in d.prisoners:
		var p := Prisoner.from_dict(pd)
		prisoners[p.id] = p
	for sd in d.staff:
		var s := Staff.from_dict(sd)
		staff[s.id] = s
	for ad in d.squatters:
		var a := Agent.new()
		a.base_from(ad)
		a.speed = 1.4 if a.kind == "rat" else 0.6
		squatters.append(a)
	for pd in d.intake:
		intake_queue.append(Prisoner.from_dict(pd))
	for k in d.intake_arrival:
		intake_arrival[int(k)] = float(d.intake_arrival[k])
	for k in d.interview:
		interview_results[int(k)] = d.interview[k]
	parole_queue = Array(d.parole).map(func(x): return int(x))
	pending_reoffend = Array(d.reoffend)
	returning_next = Array(d.get("returning_next", []))
	for jd in d.jobs:
		jobs.append({"id": int(jd.id), "type": jd.type, "pos": Vector2i(int(jd.pos[0]), int(jd.pos[1])), "data": jd.data,
			"worker": -1, "paid": int(jd.paid), "fails": 0, "unsafe": false})
	running = true
	Brain.init_after_load()
	phase_changed.emit(phase)
	add_log("Save loaded. The prison remembers.", "info")
	return true

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
