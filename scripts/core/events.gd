class_name Events
extends RefCounted
## The events library: things that happen to your prison, each with real choices and consequences,
## plus recurring inspections (published checklist) and the court.
## Choices come back through Game.popup_choice("ev:<id>:<choice>").

const EVENTS := {
	# id: weight, cooldown (days), earliest day after opening
	"outbreak": {"w": 3.0, "cd": 8, "min": 4},
	"hunger_strike": {"w": 3.0, "cd": 7, "min": 4},
	"staff_strike": {"w": 3.0, "cd": 8, "min": 5},
	"journalist": {"w": 2.0, "cd": 6, "min": 3},
	"celebrity": {"w": 1.0, "cd": 14, "min": 6},
	"gang_war": {"w": 3.0, "cd": 6, "min": 5},
	"charity": {"w": 1.5, "cd": 10, "min": 5},
	"contract": {"w": 2.0, "cd": 8, "min": 3},
	"grid_offer": {"w": 2.0, "cd": 12, "min": 3},
	"heatwave": {"w": 1.5, "cd": 9, "min": 4},
	"lawsuit": {"w": 2.5, "cd": 7, "min": 5},
	"tipoff": {"w": 3.0, "cd": 5, "min": 3},
	"supplier_strike": {"w": 1.5, "cd": 10, "min": 4},
	"family_complaint": {"w": 3.0, "cd": 5, "min": 2},
	"drone": {"w": 2.0, "cd": 8, "min": 6},
	"budget_cut": {"w": 1.5, "cd": 12, "min": 6},
}

var queue: Array = []        # {"day": int, "id": String, "data": Dictionary}
var last: Dictionary = {}    # event id -> day last fired
var history: Array = []      # {"day", "title", "choice"}

# ------------------------------------------------------------------ engine
func daily() -> void:
	if Game.phase != "open":
		return
	var day: int = Game.day
	for e in queue.duplicate():
		if day >= int(e.day):
			queue.erase(e)
			call("_due_" + String(e.id), e.data)
	_court_check()
	if not queue.any(func(e): return e.id in ["inspection", "inspection_notice"]) and day - int(last.get("inspection", Game.open_day)) >= 9:
		schedule(day + 0, "inspection_notice", {})
	if not Game.flags.get("vip_done", false) and day - Game.open_day >= 14:
		Game.flags.vip_done = true
		schedule(day, "vip_notice", {})
	if randf() > 0.55:
		return
	var elapsed: int = day - Game.open_day
	var pool := []
	var total := 0.0
	for id in EVENTS:
		var d: Dictionary = EVENTS[id]
		if elapsed < int(d.min) or day - int(last.get(id, -999)) < int(d.cd):
			continue
		if not call("_can_" + id):
			continue
		pool.append(id)
		total += float(d.w)
	if pool.is_empty():
		return
	var r := randf() * total
	for id in pool:
		r -= float(EVENTS[id].w)
		if r <= 0.0:
			fire(id)
			return

func fire(id: String) -> void:
	last[id] = Game.day
	call("_fire_" + id)

func schedule(day: int, id: String, data: Dictionary) -> void:
	queue.append({"day": day, "id": id, "data": data})

func choose(id: String, choice: String) -> void:
	history.append({"day": Game.day, "id": id, "choice": choice})
	call("_res_" + id, choice)

func _pop(id: String, title: String, body: String, speaker: String, choices: Array) -> void:
	var cs := []
	for c in choices:
		cs.append({"label": c[0], "id": "ev:%s:%s" % [id, c[1]]})
	Game.popup.emit(title, body, speaker, cs)

func _alive() -> Array:
	return Game.prisoners.values().filter(func(p): return p.alive and not p.gone and not p.leftover)

func _anger_all(v: float) -> void:
	for p in _alive():
		p.change("anger", v)

func upcoming() -> Array:
	## For the UI: [{"day","text"}]
	var out := []
	for e in queue:
		var t: String = {"inspection": "Government inspection", "court": "Court hearing", "vip": "The Representative's tour", "contract_end": "Workshop contract deadline"}.get(e.id, "")
		if t != "":
			out.append({"day": int(e.day), "text": t})
	out.sort_custom(func(a, b): return a.day < b.day)
	return out

# ------------------------------------------------------------------ inspections (recurring, checklist published ahead)
func checklist() -> Array:
	var mp: PrisonMap = Game.map
	var pop: int = Game.population()
	var cells_ok := true
	for r in mp.rooms_of_type("cell"):
		if r.get("occupant", -1) != -1 and not mp.room_functional(r):
			cells_ok = false
	var deaths: int = int(Game.stats.deaths) - int(Game.flags.get("insp_deaths0", 0))
	return [
		{"text": "Food for a full day in storage", "ok": Game.logi.meals_stored(mp) >= pop * 3},
		{"text": "A doctor on staff", "ok": not Game.staff_of("doctor").is_empty()},
		{"text": "At least one guard per 6 inmates", "ok": Game.guards().size() * 6 >= pop},
		{"text": "The prison is clean", "ok": Brain.avg_dirt() < 0.35},
		{"text": "Every occupied cell has a bed and a toilet", "ok": cells_ok},
		{"text": "No more than one death since the last inspection", "ok": deaths <= 1},
		{"text": "No abuse complaints on file", "ok": Game.abuse_score < 8.0},
		{"text": "Hot meals (cook, kitchen, power)", "ok": Game.meal_hot()},
	]

func _due_inspection_notice(_d: Dictionary) -> void:
	var day: int = Game.day + 3
	schedule(day, "inspection", {})
	var lines := ""
	for c in checklist():
		lines += "\n  •  " + c.text
	_pop("notice", "Inspection on day %d" % day, "The Department of Corrections will inspect Westmark on day %d. They will check:%s\n\nPass everything for a $1,000 bonus. Fail half and expect a fine." % [day, lines], "Department of Corrections", [["Understood", "ok"]])

func _res_notice(_c: String) -> void:
	pass

func _due_inspection(_d: Dictionary) -> void:
	last["inspection"] = Game.day
	var list := checklist()
	var passed := list.filter(func(c): return c.ok).size()
	var score := float(passed) / float(list.size())
	var report := ""
	for c in list:
		report += "\n  %s  %s" % ["✔" if c.ok else "✘", c.text]
	var delta := (score - 0.6) * 10.0
	Game.change_rating(delta, "Inspection: %d/%d" % [passed, list.size()])
	var money := ""
	if passed == list.size():
		Game.add_money(1000, "gov")
		money = "\n\nA perfect score. $1,000 bonus."
	elif score < 0.5:
		Game.add_money(-1500, "other")
		money = "\n\nFailed. $1,500 fine."
	# black-market evidence
	var dirty := int(Game.flags.get("dirty", 0))
	if dirty > 0 and randf() < 0.35 * dirty:
		Game.flags.dirty = 0
		money += "\n\nThe inspectors also found evidence of your black-market dealings. You will answer for it in court."
		schedule(Game.day + 3, "court", {"reason": "black-market dealings found by inspectors", "evidence": 3})
	Game.flags.insp_deaths0 = int(Game.stats.deaths)
	Game.add_log("INSPECTION: %d of %d checks passed (rating %+.1f)." % [passed, list.size(), delta], "good" if score >= 0.75 else "warn")
	_pop("notice", "Inspection results: %d / %d" % [passed, list.size()], "The inspectors walked every wing.%s%s" % [report, money], "Department of Corrections", [["Noted", "ok"]])

# ------------------------------------------------------------------ the Representative's tour
func _due_vip_notice(_d: Dictionary) -> void:
	schedule(Game.day + 2, "vip", {})
	_pop("notice", "The Representative is coming", "\"I'll tour Westmark in two days. Show me order. Show me that the state's money is well spent.\"\n\nHe'll want a calm prison (no fights on the day), hot food and inmates in programs.", "The Representative", [["He'll see order", "ok"]])

func _due_vip(_d: Dictionary) -> void:
	var calm: bool = int(Game.flags.get("incidents_yday", 1)) <= 1
	var prog: int = int(Game.stats.get("programs_passed", 0))
	var good := int(calm) + int(Game.meal_hot()) + int(prog > 0)
	if good == 3:
		Game.change_rating(4.0, "The Representative was impressed")
		Game.add_money(2000, "gov")
		_pop("notice", "The tour went well", "\"Order, warm food, men learning a trade. Maybe you're not a waste of a pardon after all.\" He signs a $2,000 discretionary grant.", "The Representative", [["Thank you", "ok"]])
	else:
		Game.change_rating(-2.0 * (3 - good), "The Representative's tour")
		_pop("notice", "The tour", "He walked fast and wrote a lot. \"I expected more, Warden.\"", "The Representative", [["...", "ok"]])

# ------------------------------------------------------------------ court
func _court_check() -> void:
	if Game.rating < 25.0 and not Game.flags.get("court_pending", false) and Game.day - int(Game.flags.get("court_last", -99)) > 8:
		schedule(Game.day + 3, "court", {"reason": "the prison is failing (rating in the danger zone)", "evidence": 2})

func _due_court(d: Dictionary) -> void:
	if Game.flags.get("court_pending", false):
		return
	Game.flags.court_pending = true
	Game.flags.court_data = d
	_pop("court", "Court hearing", "You are summoned to answer for %s.\n\nEvidence against you: %s. Your staff may be called as witnesses; disloyal ones will testify against you.\n\nChoose your counsel." % [d.reason, _evidence_text()],
		"Westmark District Court", [["Public defender (free)  %d%% to win" % int(court_odds("public") * 100.0), "public"], ["Lawyer ($1,500)  %d%%" % int(court_odds("lawyer") * 100.0), "lawyer"], ["Top firm ($5,000)  %d%%" % int(court_odds("firm") * 100.0), "firm"]])

func _evidence_text() -> String:
	var bits := []
	if Game.abuse_score > 6.0:
		bits.append("abuse complaints")
	if int(Game.stats.deaths) > 2:
		bits.append("%d deaths in custody" % int(Game.stats.deaths))
	if int(Game.stats.escapes) > 0:
		bits.append("%d escapes" % int(Game.stats.escapes))
	if bits.is_empty():
		bits.append("thin")
	return ", ".join(bits)

func court_odds(choice: String) -> float:
	var d: Dictionary = Game.flags.get("court_data", {"evidence": 2})
	var base: float = {"public": 0.25, "lawyer": 0.5, "firm": 0.72}.get(choice, 0.25)
	base -= float(d.get("evidence", 2)) * 0.06
	base -= Game.abuse_score / 100.0
	base -= float(int(Game.stats.deaths)) * 0.02
	var disloyal := 0
	for s in Game.staff.values():
		if s.alive and not s.gone and s.loyalty < 35.0:
			disloyal += 1
	base -= disloyal * 0.03
	base += (Game.rating - 30.0) / 200.0
	return clampf(base, 0.05, 0.9)

func _res_court(choice: String) -> void:
	var cost: int = {"public": 0, "lawyer": 1500, "firm": 5000}.get(choice, 0)
	Game.add_money(-cost, "other")
	var odds := court_odds(choice)
	Game.flags.court_pending = false
	Game.flags.court_last = Game.day
	var r := randf()
	if r < odds:
		Game.change_rating(5.0, "Acquitted in court")
		_pop("notice", "Acquitted", "The judge finds the evidence insufficient. You walk out of court a free warden, for now.", "Westmark District Court", [["Back to work", "ok"]])
	elif r < odds + (1.0 - odds) * 0.55:
		var fine := 2000 + randi() % 4000
		Game.add_money(-fine, "other")
		Game.change_rating(-3.0, "Convicted: fined")
		_pop("notice", "Guilty: fined", "Guilty. The court fines you $%d." % fine, "Westmark District Court", [["Pay", "ok"]])
	elif Game.rating < 15.0 and float(Game.flags.get("court_data", {}).get("evidence", 2)) >= 3.0:
		Game.end_game("The court found you guilty. The pardon is revoked, and the sentence you escaped is carried out.")
	else:
		Game.flags.reform_until = Game.day + 10
		Game.policy["force"] = "minimal"
		Game.policy["solitary"] = "humane"
		Game.change_rating(2.0, "Court-ordered reform")
		_pop("notice", "Court-ordered reform", "Guilty, with a sentence of reform: for ten days your guards use minimal force and solitary must be humane. A monitor will check.", "Westmark District Court", [["Comply", "ok"]])

# ------------------------------------------------------------------ outbreak
func _can_outbreak() -> bool:
	return Brain.avg_dirt() > 0.32 or Game.staff_of("doctor").is_empty()

func _fire_outbreak() -> void:
	var ps := _alive()
	if ps.is_empty():
		return
	var n := maxi(1, ps.size() / 6)
	for i in n:
		ps[randi() % ps.size()].sick = true
	_pop("outbreak", "Outbreak", "%d inmates have a fever and it's spreading. Dirt and crowding make it worse; a doctor cures it." % n, "Infirmary",
		[["Quarantine: lockdown for a day", "lock"], ["Emergency doctor ($900, 3 days)", "doc"], ["Let it run its course", "none"]])

func _res_outbreak(c: String) -> void:
	match c:
		"lock":
			Game.set_mode("lockdown")
			Game.flags.outbreak_lock_until = Game.total_min + 1440.0
		"doc":
			Game.add_money(-900, "other")
			Game.flags.emergency_doctor_until = Game.total_min + 3 * 1440.0
		"none":
			Game.add_log("The fever spreads.", "warn")

# ------------------------------------------------------------------ hunger strike
func _can_hunger_strike() -> bool:
	return Game.pol("menu") == "basic" or int(Game.flags.get("cold_meals_yday", 0)) > Game.population()

func _fire_hunger_strike() -> void:
	Game.flags.hunger_strike = true
	_pop("hunger_strike", "Hunger strike", "The inmates are refusing food. Their spokesman: \"Real food or no food.\" The press will love this.", "Canteen",
		[["Good menu for a week", "menu"], ["Force-feed the leaders", "force"], ["Wait them out", "wait"]])

func _res_hunger_strike(c: String) -> void:
	match c:
		"menu":
			Game.set_policy("menu", "good")
			Game.flags.hunger_strike = false
			Game.change_rating(1.0, "Ended the hunger strike")
			_anger_all(-10.0)
		"force":
			Game.flags.hunger_strike = false
			Game.record_abuse(4.0)
			_anger_all(12.0)
			Game.change_rating(-2.0, "Force-feeding")
		"wait":
			Game.flags.hunger_strike_until = Game.day + 2
			Game.change_rating(-2.5, "Hunger strike in the papers")
			_anger_all(6.0)

# ------------------------------------------------------------------ staff strike
func _can_staff_strike() -> bool:
	var m := 0.0
	var n := 0
	for s in Game.staff.values():
		if s.alive and not s.gone:
			m += s.morale
			n += 1
	return n >= 4 and m / n < 45.0

func _fire_staff_strike() -> void:
	_pop("staff_strike", "Staff walkout", "Your staff say they're overworked and underpaid. Unless something changes, they walk out tomorrow for half a day, guards included.", "Union rep",
		[["Raise all wages 15%", "raise"], ["One-off bonus ($80 each)", "bonus"], ["Call their bluff", "bluff"]])

func _res_staff_strike(c: String) -> void:
	match c:
		"raise":
			for s in Game.staff.values():
				s.wage = int(s.wage * 1.15)
				s.morale = minf(100.0, s.morale + 25.0)
		"bonus":
			Game.add_money(-80 * Game.staff.size(), "wages")
			for s in Game.staff.values():
				s.morale = minf(100.0, s.morale + 15.0)
		"bluff":
			Game.flags.strike_until = Game.total_min + 1440.0 + 12.0 * 60.0
			for s in Game.staff.values():
				s.morale = maxf(0.0, s.morale - 5.0)
			Game.add_log("STRIKE tomorrow: staff will walk out for 12 hours.", "bad")

# ------------------------------------------------------------------ journalist
func _can_journalist() -> bool:
	return true

func _fire_journalist() -> void:
	var bad := Game.abuse_score > 6.0 or int(Game.stats.deaths) > 2
	_pop("journalist", "A journalist calls", "A reporter from the Ashport Herald wants a tour. %s" % ("She's heard rumours about violence in Westmark." if bad else "She's writing about prison reform."), "Reception",
		[["Give her the tour", "tour"], ["Pay her to drop it ($1,200)", "bribe"], ["No comment", "deny"]])

func _res_journalist(c: String) -> void:
	match c:
		"tour":
			var good := Game.rating >= 60.0 and Game.abuse_score < 6.0
			Game.change_rating(3.0 if good else -4.0, "Press coverage")
			Game.add_log("The Herald story is %s." % ("glowing" if good else "brutal"), "good" if good else "bad")
		"bribe":
			Game.add_money(-1200, "other")
			Game.flags.dirty = int(Game.flags.get("dirty", 0)) + 1
		"deny":
			Game.change_rating(-1.5, "'Warden refuses to comment'")

# ------------------------------------------------------------------ celebrity
func _can_celebrity() -> bool:
	return Game.map.count_free_cells() > 0

func _fire_celebrity() -> void:
	var p: Prisoner = Game._queue_arrival(1, false)
	p.nickname = "The Influencer"
	p.history = "A famous streamer convicted of fraud. Two million followers are watching."
	p.crimes = ["fraud"]
	p.file_crimes = ["fraud"]
	p.agg = 0.1
	p.targeted = 0.6
	_pop("celebrity", "A celebrity inmate", "%s, a streamer with two million followers, is on today's bus. Everyone will want a piece of him: inmates and press." % p.display_name(), "Intake Officer",
		[["Protective custody: Maximum wing", "protect"], ["Treat him like anyone else", "normal"], ["Sell exclusive interviews ($2,000)", "sell"]])
	Game.flags.celebrity_id = p.id

func _res_celebrity(c: String) -> void:
	match c:
		"protect":
			Game.change_rating(1.0, "Kept the celebrity safe")
		"normal":
			Game.add_log("The celebrity goes to general population. Fans are watching.", "info")
		"sell":
			Game.add_money(2000, "other")
			Game.change_rating(-1.5, "Selling access to an inmate")

# ------------------------------------------------------------------ gang war
func _can_gang_war() -> bool:
	var strong := 0
	for g in Brain.gang_power:
		if float(Brain.gang_power[g]) > 0.2:
			strong += 1
	return strong >= 2

func _fire_gang_war() -> void:
	var gs: Array = Brain.gang_power.keys().filter(func(g): return float(Brain.gang_power[g]) > 0.2)
	if gs.size() < 2:
		gs = Brain.gang_power.keys()
	if gs.size() < 2:
		return
	var a: String = gs[0]
	var b: String = gs[1]
	Game.flags.gang_war = [a, b]
	_pop("gang_war", "Gang war brewing", "Your informants say the %s and the %s are arming up. Something big is coming in the next day or two." % [Data.GANGS[a].name, Data.GANGS[b].name], "Chief of Security",
		[["Lockdown for a day", "lock"], ["Transfer the %s leader out" % Data.GANGS[a].name, "transfer"], ["Double the guards and wait", "wait"]])

func _res_gang_war(c: String) -> void:
	var gw: Array = Game.flags.get("gang_war", [])
	match c:
		"lock":
			Game.set_mode("lockdown")
			Game.flags.outbreak_lock_until = Game.total_min + 1440.0
			_anger_all(5.0)
		"transfer":
			for p in _alive():
				if not gw.is_empty() and p.gang == gw[0] and p.leader:
					p.gone = true
					Game._free_cell(p)
					Game.add_log("%s was transferred out in chains." % p.display_name(), "info")
					Game.change_rating(-1.0, "Transferred an inmate")
					break
		"wait":
			for p in _alive():
				if p.gang in gw:
					p.change("anger", 15.0)
			Game.add_log("The gangs smell blood.", "warn")

# ------------------------------------------------------------------ charity
func _can_charity() -> bool:
	return Game.rating >= 60.0

func _fire_charity() -> void:
	_pop("charity", "A church offers help", "A local church will donate $1,500 for books and run weekly prayer meetings. Volunteers coming and going means more contraband.", "Chaplaincy",
		[["Accept the money and the volunteers", "yes"], ["Accept only the money", "money"], ["Decline", "no"]])

func _res_charity(c: String) -> void:
	match c:
		"yes":
			Game.add_money(1500, "gov")
			Game.flags.volunteers = true
			_anger_all(-5.0)
		"money":
			if randf() < 0.5:
				Game.add_money(1500, "gov")
				Game.add_log("They gave the money anyway. God is generous.", "good")
			else:
				Game.add_log("No volunteers, no money.", "info")

# ------------------------------------------------------------------ workshop contract
func _can_contract() -> bool:
	return Brain._has_functional("workshop") or Brain._has_functional("laundry")

func _fire_contract() -> void:
	_pop("contract", "Labor contract", "A company wants 120 work-hours of license plates and laundry over the next 7 days. They pay double for prison labor, but miss the quota and you pay a $2,000 penalty.", "Business office",
		[["Sign it", "sign"], ["Pass", "no"]])

func _res_contract(c: String) -> void:
	if c == "sign":
		Game.flags.contract = {"until": Game.day + 7, "hours": 0.0, "quota": 120.0}
		schedule(Game.day + 7, "contract_end", {})

func _due_contract_end(_d: Dictionary) -> void:
	var ct: Dictionary = Game.flags.get("contract", {})
	if ct.is_empty():
		return
	if float(ct.hours) >= float(ct.quota):
		Game.add_money(1500, "labor")
		_pop("notice", "Contract delivered", "%d work-hours delivered. The company adds a $1,500 bonus and wants to work with you again." % int(ct.hours), "Business office", [["Good", "ok"]])
	else:
		Game.add_money(-2000, "other")
		_pop("notice", "Contract missed", "Only %d of %d work-hours. $2,000 penalty." % [int(ct.hours), int(ct.quota)], "Business office", [["Ouch", "ok"]])
	Game.flags.erase("contract")

# ------------------------------------------------------------------ power grid offer
func _can_grid_offer() -> bool:
	return Game.logi.grid_kw <= 0.0 and Game.logi.demand > Game.logi.supply * 0.6

func _fire_grid_offer() -> void:
	_pop("grid_offer", "Power company offer", "The utility can connect Westmark to the grid: 60 kW of steady power, no fuel, no breakdowns. $4,000 to connect, then $70 a day.", "Ashport Power & Light",
		[["Connect ($4,000)", "yes"], ["Stay on generators", "no"]])

func _res_grid_offer(c: String) -> void:
	if c == "yes":
		Game.add_money(-4000, "built")
		Game.logi.grid_kw = 60.0
		Game.refresh_power(true)
		Game.add_log("Westmark is on the grid: +60 kW.", "good")

# ------------------------------------------------------------------ heatwave
func _can_heatwave() -> bool:
	return true

func _fire_heatwave() -> void:
	Game.flags.heat_until = Game.total_min + 3 * 1440.0
	_pop("heatwave", "Heatwave", "It's 41°C in the cells. Tempers are short and the showers are packed.", "Weather service",
		[["Buy fans for every wing ($700)", "fans"], ["Extra shower time (open the showers all day)", "showers"], ["Tough it out", "none"]])

func _res_heatwave(c: String) -> void:
	match c:
		"fans":
			Game.add_money(-700, "other")
			Game.flags.heat_until = Game.total_min + 1440.0 * 0.5
		"showers":
			Game.flags.heat_showers = true
		"none":
			pass

# ------------------------------------------------------------------ lawsuit
func _can_lawsuit() -> bool:
	var lockup := 0
	for a in Game.regime[2]:
		if a == "lockup":
			lockup += 1
	return Game.pol("solitary") == "harsh" or lockup > 8 or Game.abuse_score > 5.0

func _fire_lawsuit() -> void:
	_pop("lawsuit", "An inmate sues", "A prisoners' rights lawyer has filed suit over conditions at Westmark: harsh solitary, long lockups, use of force.", "Legal",
		[["Settle quietly ($2,500)", "settle"], ["Fight it in court", "court"], ["Change the conditions (humane solitary, minimal force)", "reform"]])

func _res_lawsuit(c: String) -> void:
	match c:
		"settle":
			Game.add_money(-2500, "other")
		"court":
			schedule(Game.day + 3, "court", {"reason": "inhumane conditions (civil suit)", "evidence": 1})
		"reform":
			Game.set_policy("solitary", "humane")
			Game.set_policy("force", "minimal")
			Game.change_rating(1.5, "Reformed conditions")

# ------------------------------------------------------------------ tip-off
func _can_tipoff() -> bool:
	return _alive().any(func(p): return p.escape_plan != "" and not p.plan_known)

func _fire_tipoff() -> void:
	var cand := _alive().filter(func(q): return q.escape_plan != "" and not q.plan_known)
	if cand.is_empty():
		return
	var p: Prisoner = cand[0]
	Game.flags.tipoff_id = p.id
	_pop("tipoff", "Police tip-off", "Ashport police intercepted a phone call: someone in Westmark is planning to break out. They don't know who, but they mention the %s." % ("fence" if p.escape_plan == "fence" else ("gate" if p.escape_plan == "rush" else "cells")), "Ashport PD",
		[["Shakedown now", "shake"], ["Post extra guards in the yard", "yard"], ["Pay an informant to find out ($300)", "pay"]])

func _res_tipoff(c: String) -> void:
	var p: Prisoner = Game.prisoners.get(int(Game.flags.get("tipoff_id", -1)))
	match c:
		"shake":
			Game.set_mode("shakedown")
		"yard":
			var y: Array = Game.map.rooms_of_type("yard")
			if not y.is_empty():
				Game.set_deploy(y[0].id, int(Game.deploy.get(y[0].id, 0)) + 2)
		"pay":
			Game.add_money(-300, "other")
			if p != null and randf() < 0.75:
				p.plan_known = true
				Game.add_log("INFORMANT: it's %s, planning a %s escape." % [p.display_name(), p.escape_plan], "story")

# ------------------------------------------------------------------ supplier strike
func _can_supplier_strike() -> bool:
	return true

func _fire_supplier_strike() -> void:
	_pop("supplier_strike", "Food supplier strike", "Your food supplier's drivers are on strike. A backup supplier can deliver for the next 3 days at 50% more.", "Supplies",
		[["Pay the premium", "pay"], ["Skip deliveries, live on stock", "skip"]])

func _res_supplier_strike(c: String) -> void:
	if c == "pay":
		Game.flags.food_premium_until = Game.day + 3
	else:
		Game.flags.no_delivery_until = Game.day + 3

# ------------------------------------------------------------------ family complaint
func _can_family_complaint() -> bool:
	return int(Game.stats.deaths) > int(Game.flags.get("deaths_complained", 0))

func _fire_family_complaint() -> void:
	Game.flags.deaths_complained = int(Game.stats.deaths)
	_pop("family_complaint", "A grieving family", "The family of an inmate who died in your custody is at the gate. They want answers, and a lawyer is with them.", "Reception",
		[["Meet them and apologise", "meet"], ["Offer compensation ($1,500)", "pay"], ["Refuse to meet", "refuse"]])

func _res_family_complaint(c: String) -> void:
	match c:
		"meet":
			Game.change_rating(0.5 if randf() < 0.6 else -1.5, "Met a grieving family")
		"pay":
			Game.add_money(-1500, "other")
			Game.change_rating(1.0, "Compensated a family")
		"refuse":
			Game.change_rating(-2.0, "Refused a grieving family")
			if randf() < 0.4:
				schedule(Game.day + 3, "court", {"reason": "a death in custody", "evidence": 2})

# ------------------------------------------------------------------ drone drops
func _can_drone() -> bool:
	return not Game.flags.get("drone_net", false) and not Game.map.rooms_of_type("yard").is_empty()

func _fire_drone() -> void:
	Game.flags.drones = true
	_pop("drone", "Drones over the yard", "Guards saw a drone drop a package over the yard fence last night. Drugs and phones are coming in from the sky.", "Chief of Security",
		[["Install anti-drone netting ($1,800)", "net"], ["Ignore it", "ignore"]])

func _res_drone(c: String) -> void:
	if c == "net":
		Game.add_money(-1800, "built")
		Game.flags.drone_net = true
		Game.flags.drones = false

# ------------------------------------------------------------------ budget cut
func _can_budget_cut() -> bool:
	return Game.rating < 75.0

func _fire_budget_cut() -> void:
	Game.flags.budget_cut_until = Game.day + 7
	_pop("budget_cut", "Budget cuts", "The state is cutting the per-inmate payment by 15% for a week. \"Prisons that rate above 75 are exempt,\" says the memo.", "Department of Finance",
		[["Tighten belts", "ok"]])

func _res_budget_cut(_c: String) -> void:
	pass

# ------------------------------------------------------------------ save
func to_dict() -> Dictionary:
	return {"queue": queue, "last": last, "history": history.slice(maxi(0, history.size() - 40))}

func from_dict(d: Dictionary) -> void:
	queue = Array(d.get("queue", []))
	last = d.get("last", {})
	history = Array(d.get("history", []))
