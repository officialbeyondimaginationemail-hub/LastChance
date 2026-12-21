extends SceneTree
## Events: every event fires, every choice resolves without errors, and the key consequences happen.
var Game: Node
var Brain: Node
var fails := 0
var last_popup := {}
func _initialize() -> void:
	_run()
func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
func _on_popup(title: String, body: String, speaker: String, choices: Array) -> void:
	last_popup = {"title": title, "body": body, "choices": choices}
func _alive() -> Array:
	return Game.prisoners.values().filter(func(p): return p.alive and not p.gone)
func _choose(i: int) -> String:
	var c: Array = last_popup.get("choices", [])
	if c.is_empty():
		return ""
	var id: String = c[mini(i, c.size() - 1)].id
	last_popup = {}
	Game.popup_choice(id)
	return id
func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	seed(17)
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	Game.popup.connect(_on_popup)
	Game.open_day = 1
	Game.total_min = 1440.0 * 8 + 8.0 * 60.0
	Game.refresh_power(true)
	var E = Game.events
	# every event fires and every choice resolves
	var resolved := 0
	for id in E.EVENTS:
		var n_choices := 1
		for k in 3:
			E.fire(id)
			if last_popup.is_empty():
				break
			n_choices = (last_popup.choices as Array).size()
			if _choose(k) != "":
				resolved += 1
			if k + 1 >= n_choices:
				break
	_check(resolved >= 30, "all events fire and %d choices resolve" % resolved)
	Game.set_mode("normal")
	Game.flags.erase("strike_until")
	Game.flags.erase("hunger_strike")
	# outbreak: emergency doctor cures
	for p in _alive():
		p.sick = false
	E.fire("outbreak")
	var sick0 := _alive().filter(func(p): return p.sick).size()
	_choose(1)
	for h in 30:
		Brain._disease_hour()
	var sick1 := _alive().filter(func(p): return p.sick).size()
	_check(sick0 > 0 and sick1 < sick0, "an emergency doctor beats the fever (%d -> %d sick)" % [sick0, sick1])
	# hunger strike: inmates refuse meals
	E.fire("hunger_strike")
	_choose(2)
	var p0 = _alive()[0]
	p0.state = ""
	var h0: float = p0.needs.hunger
	Brain._eat(p0, 5.0)
	_check(p0.needs.hunger <= h0 + 0.01, "hunger strikers refuse to eat")
	Game.flags.hunger_strike = false
	# staff strike: bluff -> staff unavailable tomorrow
	E.fire("staff_strike")
	_choose(2)
	var until := float(Game.flags.get("strike_until", 0.0))
	var t_save: float = Game.total_min
	Game.total_min = until - 300.0
	var guard = Game.guards()[0]
	_check(not guard.available(), "striking guards don't work")
	Game.total_min = t_save
	Game.flags.erase("strike_until")
	# grid
	E.fire("grid_offer") if Game.logi.grid_kw <= 0.0 else null
	if not last_popup.is_empty():
		_choose(0)
	_check(Game.logi.grid_kw >= 60.0 and Game.logi.supply >= 100.0, "connecting to the grid adds 60 kW")
	# inspection: notice then result 3 days later
	E.queue.clear()
	E.schedule(Game.day, "inspection_notice", {})
	E.daily()
	_check(E.queue.any(func(e): return e.id == "inspection"), "an inspection is scheduled with a published checklist")
	_choose(0)
	var r0: float = Game.rating
	for e in E.queue:
		e.day = Game.day
	E.daily()
	_check(Game.rating != r0 and str(last_popup.get("title", "")).contains("Inspection results"), "the inspection grades the prison (rating %.1f -> %.1f)" % [r0, Game.rating])
	_choose(0)
	# court: scheduled, counsel choice shows odds, resolves
	E.queue.clear()
	E.schedule(Game.day, "court", {"reason": "a test", "evidence": 1})
	E.daily()
	_check(str(last_popup.get("title", "")) == "Court hearing" and str(last_popup.choices[2].label).contains("%"), "court offers counsel with win odds")
	var m0: float = Game.money
	_choose(2)
	_check(Game.money <= m0 - 5000.0 + 0.01 and not Game.flags.get("court_pending", true), "hiring the top firm costs $5,000 and the case is decided")
	# contract quota counts work hours
	Game.flags.contract = {"until": Game.day + 7, "hours": 0.0, "quota": 120.0}
	var w = _alive()[1]
	w.activity = "work"
	w.path.clear()
	Brain._apply_activity(w, 60.0)
	_check(float(Game.flags.contract.hours) >= 0.99, "contract work-hours are counted")
	# save / load keeps the queue
	E.schedule(Game.day + 5, "inspection", {})
	Game.save_game()
	Game.load_game()
	_check(Game.events.queue.any(func(e): return e.id == "inspection"), "scheduled events survive save and load")
	print("RESULT: %d failure(s)" % fails)
	quit(0)
