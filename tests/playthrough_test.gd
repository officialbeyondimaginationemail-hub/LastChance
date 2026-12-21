extends SceneTree
## A full playthrough driven only through the UI (button clicks, map clicks/drags, keys), like a player would.
## Only the clock is fast-forwarded (Game._step) where a player would simply wait.
##   godot --path . --script res://tests/playthrough_test.gd -- <screenshot dir>
var Game: Node
var Data: Node
var main
var fails := 0
var out := "user://"
var shot_n := 0

func _initialize() -> void:
	_run()

func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1

func _shot(n: String) -> void:
	await process_frame
	await process_frame
	shot_n += 1
	root.get_texture().get_image().save_png(out.path_join("pt_%02d_%s.png" % [shot_n, n]))

func _buttons(node: Node, acc: Array) -> void:
	if node is Button and (node as Button).is_visible_in_tree():
		acc.append(node)
	for c in node.get_children():
		_buttons(c, acc)

func _find(text: String) -> Button:
	var acc := []
	_buttons(root, acc)
	for b in acc:
		if (b as Button).text == text and not (b as Button).disabled:
			return b
	for b in acc:
		if (b as Button).text.contains(text) and not (b as Button).disabled:
			return b
	for b in acc:
		if (b as Button).text.contains(text):
			return b
	return null

func _click_at(p: Vector2, btn := MOUSE_BUTTON_LEFT) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	root.push_input(mm)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = btn
		e.pressed = down
		e.position = p
		e.global_position = p
		root.push_input(e)
		await process_frame

func _press(text: String) -> bool:
	var b := _find(text)
	if b == null and text not in ["Noted", "Got it", "Understood", "Get to work"]:
		await _dismiss_popups()     # a queued story popup may be hiding the button, like it would for a player
		b = _find(text)
	if b == null:
		print("      (button not found: '%s')" % text)
		return false
	if b.disabled:
		print("      (button disabled: '%s')" % text)
		return false
	# scroll it into view first, like a player would
	var par := b.get_parent()
	while par != null and not (par is ScrollContainer):
		par = par.get_parent()
	if par != null:
		(par as ScrollContainer).ensure_control_visible(b)
		await process_frame
		await process_frame
	var sc_v := -1
	if par != null:
		sc_v = (par as ScrollContainer).scroll_vertical
	print("      PRESS '%s' -> '%s' rect=%s scroll=%d queued_del=%s" % [text, b.text.replace("\n", " | "), b.get_global_rect(), sc_v, b.is_queued_for_deletion()])
	await _click_at(b.get_global_rect().get_center())
	print("        hovered after click: %s" % (root.gui_get_hovered_control().get("text") if root.gui_get_hovered_control() != null else "null"))
	await process_frame
	return true

func _screen(tile: Vector2i) -> Vector2:
	return main.view.get_canvas_transform() * ((Vector2(tile) + Vector2(0.5, 0.5)) * 16.0)

func _dismiss_popups() -> void:
	for i in 8:
		var hit := false
		for t in ["Noted", "Got it", "Understood", "Get to work"]:
			var b := _find(t)
			if b != null:
				await _click_at(b.get_global_rect().get_center())
				hit = true
		if not hit:
			return

func _ensure_visible(tile: Vector2i) -> void:
	## Pan like a player would if the tile is hidden under a panel or off-screen.
	var p := _screen(tile)
	if p.x < 480 or p.x > 1140 or p.y < 70 or p.y > 690:
		main.view.focus_tile(tile)
		await process_frame
		await process_frame

func _drag(a: Vector2i, b: Vector2i) -> void:
	var pa := _screen(a)
	var pb := _screen(b)
	var mm := InputEventMouseMotion.new()
	mm.position = pa
	root.push_input(mm)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = pa
	root.push_input(e)
	await process_frame
	mm = InputEventMouseMotion.new()
	mm.position = pb
	root.push_input(mm)
	await process_frame
	e = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = pb
	root.push_input(e)
	await process_frame

func _key(code: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame

func _wait_game(minutes: float) -> void:
	var n := int(minutes / 0.5)
	for i in n:
		Game._step(0.5)
		if i % 400 == 0:
			await process_frame

func _wait_jobs(max_min: float) -> void:
	var t := 0.0
	while not Game.jobs.is_empty() and t < max_min:
		for i in 60:
			Game._step(0.5)
		t += 30.0
		await process_frame

func _view_building(zoom: float) -> void:
	main.view.cam.zoom = Vector2(zoom, zoom)
	main.view.center_on_prison()
	await process_frame
	await process_frame

func _run() -> void:
	Game = root.get_node("Game")
	Data = root.get_node("Data")
	root.get_node("Dialogue").force_off = true
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	seed(2027)
	Game.delete_save()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	Game.log_added.connect(func(t, k): print("      GLOG[%s] %s" % [k, t]))
	await create_timer(0.8).timeout
	# ---------------- title -> creator -> cutscene -> game
	_check(await _press("NEW GAME"), "title: NEW GAME")
	await process_frame
	if _find("Yes, abandon") != null:
		_check(await _press("Yes, abandon"), "confirmed replacing the old run")
	await create_timer(0.3).timeout
	_check(await _press("TAKE THE DEAL"), "creator: TAKE THE DEAL")
	await create_timer(0.3).timeout
	await _shot("cutscene")
	_check(await _press("Skip"), "cutscene: Skip")
	await create_timer(0.6).timeout
	_check(main.state == "play" and Game.running, "game started")
	await _shot("the_deal")
	_check(await _press("Get to work"), "popup: Get to work")
	# ---------------- hire workers through the Staff tab
	await _dismiss_popups()
	_check(await _press("Staff"), "Staff tab")
	for i in 3:
		await _press("Restoration Worker")
	_check(Game.staff_of("worker").size() == 3, "hired 3 workers by clicking (have %d)" % Game.staff_of("worker").size())
	# ---------------- clear everything with the Clear tool (drag rectangles over the building)
	_check(await _press("Overview"), "Tasks tab")
	_check(await _press("Clear / Repair / Evict"), "Clear tool button")
	await _view_building(1.4)
	var mp: PrisonMap = Game.map
	await _drag(mp.L(1, 2), mp.L(39, 25))
	print("      queued %d jobs from one drag" % Game.jobs.size())
	_check(Game.jobs.size() > 40, "one drag over the prison queues the clearing work")
	await _shot("clearing_jobs")
	for round in 6:
		await _wait_jobs(1500.0)
		# squatters and rats wander: drag again to catch stragglers
		if Game.count_pests() > 0 or mp.count_junk() > 0 or mp.count_damaged_walls() > 0:
			await _press("Clear / Repair / Evict")
			await _drag(mp.L(0, 0), mp.L(39, 31))
	print("      after clearing: junk %d, walls %d, pests %d, money $%d, day %d" % [mp.count_junk(), mp.count_damaged_walls(), Game.count_pests(), Game.money, Game.day])
	_check(mp.count_junk() == 0 and mp.count_damaged_walls() == 0 and Game.count_pests() == 0, "the prison is stripped, repaired and empty")
	await _dismiss_popups()
	# ---------------- furnish by clicking tiles in the Build tab
	var bb := _find("Build")
	print("      DEBUG build tab btn rect=%s tab_before=%d hovered_ctrl=%s popup_vis=%s" % [bb.get_global_rect() if bb else null, main.hud.tab, root.gui_get_hovered_control(), main.hud._popup.visible])
	_check(await _press("Build"), "Build tab")
	await process_frame
	print("      DEBUG tab after=%d hovered=%s popup_vis=%s queue=%d" % [main.hud.tab, root.gui_get_hovered_control(), main.hud._popup.visible, main.hud._popup_queue.size()])
	var plan := [["Bunk", []], ["Toilet", []], ["Canteen table", [[5, 12], [9, 12]]], ["Stove", [[15, 10]]], ["Fridge", [[17, 10]]],
		["Shower head", [[22, 10], [24, 10]]], ["Office desk", [[5, 21], [22, 22]]]]
	for i in 9:
		plan[0][1].append([3 + 3 * i, 4])
		plan[1][1].append([4 + 3 * i, 4])
	await _view_building(1.4)
	for entry in plan:
		await _press(entry[0])
		for t in entry[1]:
			await _ensure_visible(mp.L(t[0], t[1]))
			await _click_at(_screen(mp.L(t[0], t[1])))
			if entry[0] != "Bunk" and entry[0] != "Toilet":
				print("      DEBUG %s at %s screen=%s tool=%s arg=%s jobs=%d toast='%s'" % [entry[0], t, _screen(mp.L(t[0], t[1])), main.view.tool, main.view.tool_arg, Game.jobs.size(), main.hud._toast.text])
	if Game.flags.get("tunnel_known", false) and not Game.flags.get("tunnel_sealed", false):
		await _press("Overview")
		await _press("Seal the tunnel")
		await _press("Build")
	await _shot("furnishing")
	print("      DEBUG jobs before waiting: ", Game.jobs.map(func(j): return "%s:%s@%s w%d f%d" % [j.type, j.data.get("obj", ""), j.pos, j.worker, j.fails]))
	await _wait_jobs(3000.0)
	_check(Game.jobs.is_empty(), "workers finished every build job (%d left)" % Game.jobs.size())
	print("      DEBUG kitchen objects: (15,10)=%s (17,10)=%s room=%s" % [mp.objects.get(mp.L(15, 10)), mp.objects.get(mp.L(17, 10)), mp.room_at(mp.L(15, 10)).get("type")])
	for e in Game.log_entries:
		if String(e.text).contains("could not") or String(e.text).contains("refuse") or String(e.text).contains("cancel"):
			print("      LOG: ", e.text)
	# ---------------- staff for approval
	await _press("Staff")
	await _press("Security Officer")
	await _press("Security Officer")
	await _press("Cook")
	await _press("Overview")
	await create_timer(0.3).timeout
	var missing := []
	for it in Game.restoration_status():
		if not it.done:
			missing.append(it.text)
	for r in mp.rooms_of_type("kitchen"):
		print("      DEBUG kitchen room id=%d tiles=%d objs=%s functional=%s" % [r.id, r.tiles.size(), mp.room_objects(r), mp.room_functional(r)])
	print("      DEBUG at check: (15,10)=%s (17,10)=%s" % [mp.objects.get(mp.L(15, 10)), mp.objects.get(mp.L(17, 10))])
	_check(missing.is_empty(), "restoration checklist complete (missing: %s)" % str(missing))
	await _shot("restoration_done")
	_check(await _press("REQUEST APPROVAL"), "REQUEST APPROVAL")
	await create_timer(0.3).timeout
	_check(await _press("Open the gates"), "popup: Open the gates")
	_check(Game.phase == "open", "prison is open (hardcore)")
	# ---------------- first bus + intake through the window
	var waited := 0
	while Game.intake_queue.is_empty() and waited < 60:
		await _wait_game(60.0)
		waited += 1
	_check(not Game.intake_queue.is_empty(), "the first bus arrived")
	await _dismiss_popups()
	_check(await _press("INTAKE"), "INTAKE button")
	await create_timer(0.4).timeout
	await _shot("intake")
	await _press("Interview him")
	var stamped := 0
	for i in 8:
		if Game.intake_queue.is_empty():
			break
		var ok := false
		for lvl in ["Medium", "Minimum", "Maximum"]:
			# the stamp buttons live in the intake window ("Medium\n(2 free)")
			var acc := []
			_buttons(main.hud.intake, acc)
			var b: Button = null
			for x in acc:
				if (x as Button).text.begins_with(lvl + "\n") and not (x as Button).disabled:
					b = x
					break
			if b != null:
				await _click_at(b.get_global_rect().get_center())
				await process_frame
				stamped += 1
				ok = true
				break
		await create_timer(0.15).timeout
		if not ok:
			break
	_check(stamped > 0 and Game.intake_queue.is_empty(), "stamped every arrival by clicking (%d)" % stamped)
	await _wait_game(240.0)
	await _view_building(2.0)
	await _shot("open_prison")
	# ---------------- 3D via the top-bar button, then back with TAB
	_check(await _press("Walk mode"), "Walk mode button")
	await create_timer(0.8).timeout
	_check(main.in_walk, "in 3D walk mode")
	await _shot("walk_mode")
	await _key(KEY_TAB)
	await create_timer(0.5).timeout
	_check(not main.in_walk, "TAB returns to the map")
	# ---------------- save & exit, then continue
	_check(await _press("Menu"), "Menu button")
	var day: int = Game.day
	var pop: int = Game.population()
	_check(await _press("Save and exit to title"), "Save and exit to title")
	await create_timer(0.4).timeout
	_check(main.state == "title", "back at the title screen")
	_check(await _press("CONTINUE"), "CONTINUE")
	await create_timer(0.6).timeout
	_check(main.state == "play" and Game.day == day and Game.population() == pop, "continued the same run (day %d, %d inmates)" % [Game.day, Game.population()])
	print("FINAL: day %d, rating %.1f, money $%d, inmates %d" % [Game.day, Game.rating, Game.money, Game.population()])
	print("RESULT: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)
