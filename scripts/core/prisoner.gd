class_name Prisoner
extends Agent
## A prisoner with a predictive "brain": needs, emotions, memory, relationships, gang, plans.

const NEEDS := ["hunger", "sleep", "hygiene", "fun", "family", "safety", "freedom"]
const EMOS := ["anger", "fear", "hope", "depression", "respect", "loyalty"]

var nickname := ""
var age := 30
var hometown := ""
var crimes: Array = []          # true crimes (ids)
var file_crimes: Array = []     # what the file says (may lie)
var file_gang := ""             # what the file says
var file_psych := ""
var true_psych := ""
var lies := false
var family := ""
var history := ""
var tattoo := ""
var sentence_years := 1
var days_left := 1.0            # game days until release (1 day == 1 month of sentence, compressed)
var death_row := false
var security := -1              # assigned security level
var cell_id := -1
var gang := ""
var leader := false
var traits: Array = []
var quirk := "none"
var agg := 0.3
var cun := 0.3
var greed := 0.3
var esc := 0.3
var inf := 0.3
var targeted := 0.0
var needs := {}
var emo := {}
var memories: Array = []        # {"day","text","w"}
var relations := {}             # prisoner id -> -100..100
var contraband: Array = []
var escape_plan := ""           # "", "tunnel", "fence", "rush"
var escape_progress := 0.0
var old_rival := false
var leftover := false
var informant := false
var plan_known := false         # the warden knows about the escape plan
var goal := Vector2i(-1, -1)    # current escape target tile
var seen := false               # a guard has spotted the escape attempt
var last_fight := -9999.0       # game minute of the last fight (cooldown)
var think_cd := 0.0
var activity := "free"          # sleep, eat, work, yard, shower, free, fight, riot, escape, locked, restrained, solitary, muster, visit
var fight_target := -1
var restrained_for := 0.0
var solitary_for := 0.0
var chat_log: Array = []        # [{"who":"warden"/"me","text"}]
var voice_seed := 0
var misconducts := 0            # offences on record
var deterrence := 0.0           # 0..0.6, from punishments; lowers fight/escape chance, decays
var priv_until := 0.0           # game minute until privileges return
var offence := ""               # pending punishment after restraint
var programs := {}              # program id -> {"h": hours attended, "done": bool, "tries": int}
var enrolled: Array = []        # program ids
var reform := 0.0               # 0..100, from programs; the strongest lever on reoffending
var returning := false          # came back after reoffending
var sick := false               # fever (outbreak event)

static func generate(tier: int, new_id: int) -> Prisoner:
	var p := Prisoner.new()
	p.id = new_id
	p.kind = "prisoner"
	p.look = Agent.random_look()
	p.voice_seed = randi()
	p.name = "%s %s" % [Data.rand_from(Data.FIRST_NAMES), Data.rand_from(Data.LAST_NAMES)]
	if randf() < 0.45:
		p.nickname = Data.rand_from(Data.NICKNAMES)
	p.age = randi_range(19, 62)
	p.hometown = Data.rand_from(Data.HOMETOWNS)
	# crimes: primary from tier pool, maybe a secondary from a lower tier
	var t := clampi(tier, 0, 3)
	var pool_t := t if randf() < 0.65 else randi_range(0, t)
	var primary: String = Data.rand_from(Data.CRIME_TIERS[pool_t])
	p.crimes = [primary]
	if randf() < 0.45:
		var sec: String = Data.rand_from(Data.CRIME_TIERS[randi_range(0, max(0, pool_t - 1))])
		if sec != primary:
			p.crimes.append(sec)
	var c: Dictionary = Data.CRIMES[primary]
	p.agg = c.agg + randf_range(-0.15, 0.15)
	p.cun = c.cun + randf_range(-0.15, 0.15)
	p.greed = c.greed + randf_range(-0.15, 0.15)
	p.esc = c.esc + randf_range(-0.15, 0.15)
	p.inf = c.inf + randf_range(-0.15, 0.15)
	p.targeted = c.get("targeted", 0.0)
	var yrs: Array = c.years
	p.sentence_years = randi_range(yrs[0], yrs[1])
	p.death_row = randf() < c.get("death_row", 0.0)
	p.days_left = p.sentence_years * 12.0 * randf_range(0.6, 1.0)  # one game day = one month served
	# traits
	var tkeys := Data.TRAITS.keys()
	for i in randi_range(1, 2):
		var tr: String = tkeys[randi() % tkeys.size()]
		if not p.traits.has(tr):
			p.traits.append(tr)
	for tr in p.traits:
		var m: Dictionary = Data.TRAITS[tr]
		p.agg += m.get("agg", 0.0)
		p.cun += m.get("cun", 0.0)
		p.greed += m.get("greed", 0.0)
		p.inf += m.get("inf", 0.0)
	p.agg = clampf(p.agg, 0.0, 1.0)
	p.cun = clampf(p.cun, 0.0, 1.0)
	p.greed = clampf(p.greed, 0.0, 1.0)
	p.esc = clampf(p.esc, 0.0, 1.0)
	p.inf = clampf(p.inf, 0.0, 1.0)
	var qk := Data.QUIRKS.keys()
	p.quirk = qk[randi() % qk.size()] if randf() < 0.55 else "none"
	# gang
	for g in Data.GANGS:
		var gd: Dictionary = Data.GANGS[g]
		var chance := 0.0
		if gd.towns.has(p.hometown): chance += 0.45
		if gd.crimes.has(primary): chance += 0.3
		if g == "ledger": chance *= 0.5
		if randf() < chance:
			p.gang = g
			break
	p.tattoo = Data.GANGS[p.gang].tattoo if p.gang != "" else ("None" if randf() < 0.5 else Data.rand_from(["Teardrop", "Mother's name", "Barbed wire", "Dice", "A clock with no hands", "Praying hands"]))
	p.true_psych = Data.rand_from(Data.PSYCH_NOTES)
	p.family = Data.rand_from(Data.FAMILY_LINES)
	if p.family.contains("%s"):
		p.family = p.family % p.hometown
	p.history = Data.rand_from(Data.HISTORY_LINES)
	# the file can lie or leave things out
	p.file_crimes = p.crimes.duplicate()
	p.file_gang = p.gang
	p.file_psych = p.true_psych
	if randf() < 0.25:
		p.lies = true
		var roll := randi() % 3
		if roll == 0 and Data.CRIMES[primary].sev >= 3:
			p.file_crimes = [Data.rand_from(Data.CRIME_TIERS[0])]
		elif roll == 1 and p.gang != "":
			p.file_gang = ""
			p.tattoo = "Covered by a fresh, unrelated tattoo"
		else:
			p.file_psych = "Cooperative during evaluation."
	# needs & emotions
	for n in NEEDS:
		p.needs[n] = randf_range(55, 85)
	p.emo = {"anger": randf_range(5, 30) + p.agg * 20, "fear": randf_range(10, 40), "hope": randf_range(20, 60),
		"depression": randf_range(5, 35), "respect": 50.0, "loyalty": 30.0}
	for tr in p.traits:
		var m2: Dictionary = Data.TRAITS[tr]
		p.emo.fear += m2.get("fear", 0.0)
		p.emo.hope += m2.get("hope", 0.0)
	p.speed = randf_range(0.65, 0.85)
	return p

func recommended_programs() -> Array:
	## What his file says he needs. Education for most; trade for property crime; anger for violence; substance for drugs.
	var out := []
	var violent := ["murder", "manslaughter", "assault", "domestic", "gang_violence", "armed_robbery", "kidnapping", "rape", "sexual_assault"]
	var property := ["burglary", "car_theft", "drug_poss", "vandalism", "fraud", "embezzlement", "drone_smuggle"]
	var drugs := ["drug_poss", "drug_traffic", "dui_death"]
	if cun < 0.62:
		out.append("education")
	if crimes.any(func(c): return property.has(c)) or greed > 0.6:
		out.append("trade")
	if crimes.any(func(c): return violent.has(c)) or agg > 0.55:
		out.append("anger")
	if crimes.any(func(c): return drugs.has(c)) or traits.has("addict"):
		out.append("substance")
	if emo.hope < 35.0 or out.is_empty():
		out.append("faith")
	return out

func program_done(id: String) -> bool:
	return bool(programs.get(id, {}).get("done", false))

func display_name() -> String:
	if nickname != "":
		var parts := name.split(" ")
		return "%s \"%s\" %s" % [parts[0], nickname, parts[1]]
	return name

func primary_crime() -> String:
	return crimes[0]

func crime_names(list: Array) -> String:
	var out := []
	for c in list:
		out.append(Data.CRIMES[c].name)
	return ", ".join(out)

func danger() -> float:
	## 0..1 true danger rating (used for misclassification consequences)
	var sev: float = Data.CRIMES[primary_crime()].sev / 5.0
	return clampf(sev * 0.5 + agg * 0.3 + esc * 0.2, 0.0, 1.0)

func file_danger() -> float:
	var sev: float = Data.CRIMES[file_crimes[0]].sev / 5.0
	return clampf(sev * 0.6 + 0.2, 0.0, 1.0)

func stress() -> float:
	var unmet := 0.0
	for n in NEEDS:
		unmet += 100.0 - needs[n]
	unmet /= NEEDS.size()
	return clampf(unmet * 0.5 + emo.anger * 0.35 + emo.depression * 0.15, 0.0, 100.0)

func mood_word() -> String:
	var s := stress()
	if emo.anger > 75: return "Furious"
	if emo.fear > 75: return "Terrified"
	if emo.depression > 75: return "Hopeless"
	if s > 65: return "Miserable"
	if s > 45: return "Tense"
	if s > 25: return "Okay"
	return "Content"

func remember(day: int, text: String, weight: float) -> void:
	memories.append({"day": day, "text": text, "w": weight})
	if memories.size() > 24:
		memories.remove_at(0)

func change(key: String, amt: float) -> void:
	if needs.has(key):
		needs[key] = clampf(needs[key] + amt, 0.0, 100.0)
	elif emo.has(key):
		emo[key] = clampf(emo[key] + amt, 0.0, 100.0)

func rel(other_id: int) -> float:
	return relations.get(other_id, 0.0)

func add_rel(other_id: int, amt: float) -> void:
	relations[other_id] = clampf(rel(other_id) + amt, -100.0, 100.0)

func is_free() -> bool:
	## Can act on their own (not locked down, restrained, or in solitary)
	return alive and not gone and not activity in ["restrained", "solitary", "escaped", "dead"]

func to_dict() -> Dictionary:
	var d := base_dict()
	var rels := {}
	for k in relations:
		rels[str(k)] = relations[k]
	d.merge({"nickname": nickname, "age": age, "hometown": hometown, "crimes": crimes, "file_crimes": file_crimes,
		"file_gang": file_gang, "file_psych": file_psych, "true_psych": true_psych, "lies": lies, "family": family,
		"history": history, "tattoo": tattoo, "sentence_years": sentence_years, "days_left": days_left,
		"death_row": death_row, "security": security, "cell_id": cell_id, "gang": gang, "leader": leader,
		"traits": traits, "quirk": quirk, "agg": agg, "cun": cun, "greed": greed, "esc": esc, "inf": inf,
		"targeted": targeted, "needs": needs, "emo": emo, "memories": memories, "relations": rels,
		"contraband": contraband, "escape_plan": escape_plan, "escape_progress": escape_progress,
		"old_rival": old_rival, "leftover": leftover, "informant": informant, "plan_known": plan_known, "activity": activity,
		"chat_log": chat_log.slice(max(0, chat_log.size() - 20)), "voice_seed": voice_seed, "speed": speed,
		"misconducts": misconducts, "deterrence": deterrence, "priv_until": priv_until, "offence": offence,
		"programs": programs, "enrolled": enrolled, "reform": reform, "returning": returning, "sick": sick})
	return d

static func from_dict(d: Dictionary) -> Prisoner:
	var p := Prisoner.new()
	p.base_from(d)
	for k in ["nickname", "hometown", "file_gang", "file_psych", "true_psych", "family", "history", "tattoo", "gang",
			"quirk", "escape_plan", "activity"]:
		p.set(k, d[k])
	for k in ["age", "sentence_years", "security", "cell_id", "voice_seed"]:
		p.set(k, int(d[k]))
	for k in ["days_left", "agg", "cun", "greed", "esc", "inf", "targeted", "escape_progress", "speed"]:
		p.set(k, float(d[k]))
	for k in ["lies", "death_row", "leader", "old_rival", "leftover", "informant"]:
		p.set(k, bool(d[k]))
	p.crimes = Array(d.crimes)
	p.file_crimes = Array(d.file_crimes)
	p.traits = Array(d.traits)
	p.needs = d.needs
	p.emo = d.emo
	p.memories = Array(d.memories)
	p.contraband = Array(d.contraband)
	p.chat_log = Array(d.chat_log)
	p.plan_known = bool(d.get("plan_known", false))
	p.misconducts = int(d.get("misconducts", 0))
	p.deterrence = float(d.get("deterrence", 0.0))
	p.priv_until = float(d.get("priv_until", 0.0))
	p.offence = String(d.get("offence", ""))
	p.programs = d.get("programs", {})
	p.enrolled = Array(d.get("enrolled", []))
	p.reform = float(d.get("reform", 0.0))
	p.returning = bool(d.get("returning", false))
	p.sick = bool(d.get("sick", false))
	for k in d.relations:
		p.relations[int(k)] = float(d.relations[k])
	if p.activity in ["fight", "riot", "escape"]:
		p.activity = "free"
	return p
