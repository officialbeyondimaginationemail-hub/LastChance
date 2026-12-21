extends SceneTree
## End-to-end: chat window -> Dialogue -> NobodyWho -> streamed reply -> predictive-brain effects.
var Game: Node
var Dialogue: Node
var main

func _initialize() -> void:
	_run()

func _run() -> void:
	Game = root.get_node("Game")
	Dialogue = root.get_node("Dialogue")
	seed(8)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.4).timeout
	main.start_new("Chat Tester", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})
	await create_timer(0.3).timeout
	main.hud._popup.hide()
	main.hud._popup_queue.clear()
	Game.phase = "open"
	var p = Game._queue_arrival(2, false)
	Game.intake_queue.erase(p)
	p.security = 2
	Game.prisoners[p.id] = p
	p.place(Game.map.nearest_walkable(Game.map.L(6, 18), false))
	p.emo.fear = 20.0
	p.emo.respect = 40.0
	print("prisoner: ", p.display_name(), " crimes=", p.crime_names(p.crimes), " traits=", p.traits, " quirk=", p.quirk)
	print("llm available: ", Dialogue.available(), " state=", Dialogue.state)
	main.open_chat(p)
	var t0 := Time.get_ticks_msec()
	var lines := ["How are you holding up in here?", "Step out of line again and you'll regret it. I'll put you in the hole.", "I'm sorry about the food. I'm trying to fix it. Please bear with me."]
	for line in lines:
		var f0: float = p.emo.fear
		var r0: float = p.emo.respect
		var a0: float = p.emo.anger
		main.hud.chat._send(line)
		var waited := 0.0
		while Dialogue.generating and waited < 90.0:
			await create_timer(0.1).timeout
			waited += 0.1
		var reply: String = p.chat_log[-1].text if not p.chat_log.is_empty() else "<none>"
		print("YOU: ", line)
		print("HIM: ", reply)
		print("     state=%s generating=%s took=%.1fs | fear %.0f->%.0f respect %.0f->%.0f anger %.0f->%.0f" % [Dialogue.state, Dialogue.generating, (Time.get_ticks_msec() - t0) / 1000.0, f0, p.emo.fear, r0, p.emo.respect, a0, p.emo.anger])
		t0 = Time.get_ticks_msec()
	print("chat_log entries: ", p.chat_log.size(), "  memories: ", p.memories.size())
	print("system prompt preview: ", Dialogue.build_system_prompt(p).left(420))
	root.get_texture().get_image().save_png("C:/Users/crewd/AppData/Local/Temp/claude/s/556628099818/scratchpad/40_chat_llm.png")
	Dialogue.unload()
	print("unloaded: state=", Dialogue.state)
	quit(0)
