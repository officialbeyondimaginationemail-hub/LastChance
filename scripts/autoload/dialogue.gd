extends Node
## The generative brain: free-form conversation with one prisoner at a time.
## A local LLM (NobodyWho + a small Qwen GGUF) speaks in character; a keyword layer feeds what the Warden says
## back into the predictive Brain (fear, respect, anger, memory, leaks). Falls back to scripted lines if the LLM is unavailable.

signal status_changed(text: String)
signal reply_streaming(prisoner_id: int, partial: String)
signal reply_finished(prisoner_id: int, text: String, effects: Array)

const MODEL_PATH := "res://models/prisoner-brain.gguf"
const BRIDGE_PATH := "res://scripts/core/llm_bridge.gd"
const IDLE_UNLOAD_SEC := 240.0
const MAX_TOKENS := 90

var state := "idle"          # idle, loading, ready, unavailable
var force_off := false        # tests: keep the LLM off regardless of the player's saved options
var _use_llm := true
var use_llm: bool:
	get: return _use_llm and not force_off
	set(v): _use_llm = v
var generating := false
var current_id := -1
var _bridge = null
var _idle := 0.0
var _loaded_once := false

func _process(delta: float) -> void:
	if state == "ready" and not generating:
		_idle += delta
		if _idle > IDLE_UNLOAD_SEC:
			unload()
	elif generating:
		_idle = 0.0

func status_text() -> String:
	match state:
		"loading": return "Reaching into his head... (loading the local AI, ~15 s)"
		"ready": return "Local AI online"
		"unavailable": return "Scripted replies (local AI unavailable)"
		_: return "Local AI sleeping"

func available() -> bool:
	return use_llm and ClassDB.class_exists("NobodyWhoModel") and FileAccess.file_exists(MODEL_PATH)

## Starts loading the model in the background (safe to call repeatedly).
func warm_up() -> void:
	if state != "idle" and state != "unavailable":
		return
	if not available():
		state = "unavailable"
		status_changed.emit(status_text())
		return
	state = "loading"
	status_changed.emit(status_text())
	var script = load(BRIDGE_PATH)
	_bridge = script.new()
	var ok: bool = await _bridge.load_model(ProjectSettings.globalize_path(MODEL_PATH), true)
	if not ok:
		ok = await _bridge.load_model(ProjectSettings.globalize_path(MODEL_PATH), false)
	if ok:
		state = "ready"
		_loaded_once = true
		_idle = 0.0
	else:
		state = "unavailable"
		_bridge = null
		push_warning("Dialogue: local model failed to load; using scripted replies.")
	status_changed.emit(status_text())

func unload() -> void:
	if _bridge != null:
		_bridge.release()
	_bridge = null
	current_id = -1
	if state == "ready":
		state = "idle"
		status_changed.emit(status_text())

# ------------------------------------------------------------------ talking
## Say something to a prisoner. Asynchronous: listen for reply_streaming / reply_finished.
func say(p: Prisoner, text: String) -> void:
	if generating:
		return
	text = text.strip_edges()
	if text == "":
		return
	generating = true
	_idle = 0.0
	p.chat_log.append({"who": "warden", "text": text})
	var effects := apply_effects(p, text)
	var reply := ""
	if use_llm and state == "idle":
		warm_up()
	if state == "loading":
		while state == "loading":
			await get_tree().create_timer(0.25).timeout
	if state == "ready" and _bridge != null:
		reply = await _llm_reply(p, text)
	if reply == "":
		reply = scripted_reply(p, text)
		var fake := ""
		for w in reply.split(" "):
			fake += w + " "
			reply_streaming.emit(p.id, fake.strip_edges())
			await get_tree().create_timer(0.03).timeout
	p.chat_log.append({"who": "me", "text": reply})
	p.remember(Game.day, "The Warden told me: \"%s\"" % text.left(80), 0.4)
	generating = false
	reply_finished.emit(p.id, reply, effects)

func _llm_reply(p: Prisoner, text: String) -> String:
	if current_id != p.id:
		var ok: bool = await _bridge.begin_chat(build_system_prompt(p))
		if not ok:
			return ""
		current_id = p.id
	var stream = await _bridge.ask("Warden: " + text)
	if stream == null:
		return ""
	var out := ""
	var n := 0
	while true:
		var tok = await stream.next_token()
		if tok == null:
			break
		out += str(tok)
		n += 1
		reply_streaming.emit(p.id, _clean(out))
		if n >= MAX_TOKENS:
			_bridge.stop()
			break
	return _clean(out)

func _clean(s: String) -> String:
	s = s.strip_edges()
	for prefix in ["Prisoner:", "Me:", "Inmate:"]:
		if s.begins_with(prefix):
			s = s.substr(prefix.length()).strip_edges()
	var re := RegEx.new()
	re.compile("\\*[^*]*\\*")
	s = re.sub(s, "", true)
	s = s.replace("\"", "").replace("\n", " ").strip_edges()
	return s

func build_system_prompt(p: Prisoner) -> String:
	var crimes := p.crime_names(p.crimes)
	var traits := ", ".join(p.traits)
	var quirk: String = Data.QUIRKS.get(p.quirk, "")
	var mood := p.mood_word().to_lower()
	var feels := []
	if p.needs.hunger < 35.0: feels.append("hungry")
	if p.needs.sleep < 35.0: feels.append("exhausted")
	if p.needs.hygiene < 35.0: feels.append("filthy")
	if p.needs.fun < 25.0: feels.append("bored out of your mind")
	if p.needs.family < 25.0: feels.append("lonely for your family")
	if p.health < 60.0: feels.append("hurting from your injuries")
	var s := "You are %s, a %d-year-old prisoner at Westmark Correctional, a gritty near-future American prison. You are talking to the Warden, who runs the place and decides how your life goes. " % [p.display_name(), p.age]
	s += "Stay fully in character as this person. Reply with 1 to 3 short spoken sentences only. No stage directions, no narration, no quotation marks, never mention being an AI. "
	s += "You are from %s. You were convicted of: %s. Personality: %s. " % [p.hometown, crimes.to_lower(), traits if traits != "" else "ordinary"]
	if quirk != "":
		s += "Quirk: %s. " % quirk
	s += "Right now you feel %s" % mood
	if not feels.is_empty():
		s += " and you are " + ", ".join(feels)
	s += ". Anger %d/100, fear %d/100, respect for the Warden %d/100. " % [int(p.emo.anger), int(p.emo.fear), int(p.emo.respect)]
	if p.gang != "":
		s += "You belong to the %s but you do not admit it unless you fear or respect the Warden a lot. " % Data.GANGS[p.gang].name
	if p.escape_plan != "":
		s += "You are secretly planning to escape; deny it unless badly scared. "
	if p.leader:
		s += "You lead your gang and act like it. "
	if not p.memories.is_empty():
		var mem := []
		for m in p.memories.slice(maxi(0, p.memories.size() - 4)):
			mem.append(m.text)
		s += "Things you remember: " + " ".join(mem) + " "
	if p.quirk != "none" and Data.QUIRK_LINES.has(p.quirk):
		s += "Example of how you talk: \"%s\" " % Data.rand_from(Data.QUIRK_LINES[p.quirk])
	if p.emo.fear > 60.0 and p.agg < 0.5:
		s += "You are scared and speak nervously. "
	elif p.agg > 0.6 or p.emo.anger > 60.0:
		s += "You are aggressive and sarcastic. "
	return s

# ------------------------------------------------------------------ feedback into the predictive brain
func classify(text: String) -> Dictionary:
	var t := " " + text.to_lower() + " "
	var d := {"threat": false, "kind": false, "escape": false, "gang": false, "contra": false, "bribe": false, "insult": false}
	for w in ["kill", "hurt", "beat", "punish", "shut up", "solitary", "regret", "or else", "break your", "the hole", "teach you", "threat", "lock you", "make you"]:
		if t.contains(w): d.threat = true
	for w in ["please", "thank", "sorry", "help you", "understand", "respect", "trust", "fair", "promise", "glad", "care about", "appreciate", "good job"]:
		if t.contains(w): d.kind = true
	for w in ["escape", "tunnel", "fence", "plan", "breakout", "get out", "run away"]:
		if t.contains(w): d.escape = true
	for w in ["gang", "crew", "who runs", "your boss", "leader", "tattoo", "patch"]:
		if t.contains(w): d.gang = true
	for w in ["contraband", "knife", "shiv", "drugs", "phone", "weapon", "stash", "smuggl"]:
		if t.contains(w): d.contra = true
	for w in ["bribe", "pay you", "cash", "money", "a deal", "favor", "cigarette", "reward"]:
		if t.contains(w): d.bribe = true
	for w in ["idiot", "stupid", "scum", "garbage", "pathetic", "loser", "animal"]:
		if t.contains(w): d.insult = true
	return d

func apply_effects(p: Prisoner, text: String) -> Array:
	var c := classify(text)
	var fx: Array = []
	var coward: bool = p.agg < 0.4 or p.traits.has("cowardly")
	if c.threat:
		p.change("fear", 12.0)
		p.change("anger", 6.0)
		p.change("respect", -6.0 if p.agg > 0.5 else 1.0)
		p.remember(Game.day, "The Warden threatened me.", 0.6)
		fx.append("He flinches. (+fear)" if coward else "His jaw tightens. (+fear, +anger)")
	if c.insult:
		p.change("anger", 14.0)
		p.change("respect", -8.0)
		fx.append("He glares. (+anger, -respect)")
	if c.kind:
		p.change("respect", 6.0)
		p.change("anger", -6.0)
		p.change("hope", 4.0)
		p.remember(Game.day, "The Warden was decent to me.", 0.5)
		fx.append("He softens a little. (+respect)")
	if c.bribe:
		if Game.money >= 100.0:
			Game.add_money(-100.0, "other")
			p.change("respect", 8.0)
			p.change("loyalty", 8.0)
			fx.append("You slide him $100. (+loyalty)")
		else:
			fx.append("You can't afford that.")
	var open: bool = p.emo.respect > 55.0 or p.emo.fear > 65.0
	if c.escape and open:
		for o in Game.prisoners.values():
			if o != p and o.alive and not o.gone and o.escape_plan != "" and not o.plan_known and randf() < 0.6:
				o.plan_known = true
				Game.add_log("%s let slip that %s is planning to escape (%s)." % [p.display_name(), o.display_name(), o.escape_plan], "story")
				fx.append("He lets something slip about an escape. (see log)")
				break
		if p.escape_plan != "" and p.emo.fear > 75.0 and not p.plan_known:
			p.plan_known = true
			fx.append("He cracks: he WAS planning to escape.")
	if c.gang and open and p.gang != "" and p.file_gang == "":
		p.file_gang = p.gang
		fx.append("He admits he runs with the %s. (file updated)" % Data.GANGS[p.gang].name)
	if c.contra and open and not p.contraband.is_empty() and p.emo.fear > 60.0:
		fx.append("His eyes flick toward his bunk. (try searching his cell)")
	return fx

# ------------------------------------------------------------------ scripted fallback
func scripted_reply(p: Prisoner, text: String) -> String:
	var c := classify(text)
	var coward: bool = p.agg < 0.4 or p.traits.has("cowardly")
	var angry: bool = p.emo.anger > 55.0
	var scared: bool = p.emo.fear > 60.0
	if c.threat:
		if scared or coward:
			return Data.rand_from(["Okay, okay! I'll behave, Warden. Easy.", "No need for that. I'm not looking for trouble.", "Alright. Message received. Loud and clear."])
		return Data.rand_from(["Try it. See what happens in the yard.", "You think I haven't heard worse?", "Big words for a man who needs guards to walk him around."])
	if c.insult:
		return Data.rand_from(["Real classy, Warden.", "Say that again without the badge.", "You first."])
	if c.kind:
		return Data.rand_from(["Huh. Didn't expect that from you.", "...Thanks. I mean it. Don't make it weird.", "I'll remember that, Warden."])
	if c.escape:
		if p.escape_plan != "" and scared:
			return "Fine! Yes! I thought about the fence. Just keep me away from the hole."
		return Data.rand_from(["Escape? Where would I even go? Nice try.", "I don't know nothing about nothing.", "You've been watching too many movies, Warden."])
	if c.gang:
		if p.gang != "" and (p.emo.respect > 55.0 or scared):
			return "Yeah. I run with the %s. Everybody knows. Don't make it a thing." % Data.GANGS[p.gang].name
		return Data.rand_from(["I'm my own man.", "Gangs? I just do my time.", "Ask somebody who cares."])
	if c.contra:
		return Data.rand_from(["Contraband? In this place? Perish the thought.", "I got nothing but the clothes on my back.", "Search me. Go ahead."])
	if c.bribe:
		return Data.rand_from(["Now we're talking.", "A man could get used to this kind of management.", "Money talks. What do you need?"])
	if p.quirk != "none" and Data.QUIRK_LINES.has(p.quirk) and randf() < 0.5:
		return Data.rand_from(Data.QUIRK_LINES[p.quirk])
	if angry:
		return Data.rand_from(["What do you want, Warden?", "This place is a joke. The food, the guards, all of it.", "Don't push me today."])
	if p.needs.hunger < 30.0:
		return "I'd talk better with a hot meal in me."
	if p.emo.depression > 60.0:
		return Data.rand_from(["I don't sleep much. The walls are loud.", "What's the point of any of it?", "Doing time. One day at a time."])
	return Data.rand_from(["Doing alright, Warden. Could be worse.", "Just passing the time. What's up?", "Yeah? You wanted something?"])
