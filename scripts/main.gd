extends Node
## Root of the game: title flow, the 2D management view + HUD, optional 3D walk mode, and the end-of-run screen.

const WALK_SCRIPT := "res://scripts/view3d/walk_world.gd"

var view: MapView
var hud: Hud
var title: TitleScreen
var tint: CanvasModulate
var walk: Node = null
var state := "title"            # title, play, over
var in_walk := false
var _ui: CanvasLayer
var _title_layer: CanvasLayer
var _end_layer: CanvasLayer
var _menu: Control = null

func _ready() -> void:
	randomize()
	OptionsPanel.load_and_apply()
	tint = CanvasModulate.new()
	add_child(tint)
	view = MapView.new()
	add_child(view)
	view.active = false
	_ui = CanvasLayer.new()
	_ui.layer = 15   # above the 3D walk HUD (layer 10) so chat and popups are never covered
	add_child(_ui)
	_title_layer = CanvasLayer.new()
	_title_layer.layer = 20
	add_child(_title_layer)
	_end_layer = CanvasLayer.new()
	_end_layer.layer = 30
	add_child(_end_layer)
	title = TitleScreen.new()
	_title_layer.add_child(title)
	title.new_game.connect(_on_new_game)
	title.continue_game.connect(_on_continue)
	title.quit_game.connect(func(): get_tree().quit())
	title.options_requested.connect(func(): open_options(_title_layer))
	Game.game_ended.connect(_on_game_ended)
	get_window().min_size = Vector2i(1280, 720)
	if "autostart" in OS.get_cmdline_user_args():
		start_new("Warden Test", {"skin": Color("e0b48f"), "hair": Color("3b2414"), "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false})

# ------------------------------------------------------------------ flow
func _on_new_game(wname: String, look: Dictionary) -> void:
	start_new(wname, look)

func start_new(wname: String, look: Dictionary) -> void:
	Game.new_game(wname, look)
	_begin_play()
	Game.intro_popup()

func _on_continue() -> void:
	if Game.load_game():
		_begin_play()
	else:
		title._show_menu()

func _begin_play() -> void:
	title.hide()
	_clear_end()
	if hud != null:
		hud.queue_free()
	hud = Hud.new()
	_ui.add_child(hud)
	hud.setup(view)
	hud.walk_requested.connect(toggle_walk)
	hud.chat_requested.connect(open_chat)
	hud.goto_requested.connect(goto_prisoner)
	hud.menu_requested.connect(toggle_menu)
	hud.chat.closed.connect(func():
		if walk != null and in_walk:
			walk.set_chat_open(false))
	view.selected = null
	view.set_tool("select")
	view.overlay = ""
	view.active = true
	view.center_on_prison()
	state = "play"
	in_walk = false

func _on_game_ended(reason: String, summary: Dictionary) -> void:
	if in_walk:
		_leave_walk()
	state = "over"
	view.active = true
	_show_end(reason, summary)

func _show_end(reason: String, summary: Dictionary) -> void:
	_clear_end()
	var c := Control.new()
	c.theme = UIKit.make_theme()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_layer.add_child(c)
	var dim := ColorRect.new()
	dim.color = Color(0.1, 0, 0, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.add_child(dim)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.box(UIKit.BG2, UIKit.RED, 4, 2, 24))
	c.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var t := UIKit.label("GAME OVER", 44, UIKit.RED)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var r := UIKit.wrap_label(reason, 16, UIKit.TEXT)
	r.custom_minimum_size.x = 520
	v.add_child(r)
	v.add_child(UIKit.hline())
	var lines := ["Days survived: %d" % summary.days, "Inmates processed: %d" % summary.arrived, "Deaths on your watch: %d" % summary.deaths,
		"Escapes: %d     Riots: %d" % [summary.escapes, summary.riots], "Paroled: %d     Peak population: %d" % [summary.released, summary.peak_pop],
		"Lowest Government Rating: %d" % int(summary.rating_low)]
	for l in lines:
		v.add_child(UIKit.label(l, 14, UIKit.DIM))
	v.add_child(UIKit.wrap_label("The run is deleted. Hardcore has no second chances. Almost.", 12, UIKit.DIM))
	var b := UIKit.button("Back to the title screen", func():
		_clear_end()
		if hud != null:
			hud.queue_free()
			hud = null
		view.active = false
		tint.color = Color.WHITE
		state = "title"
		title.show()
		title._show_menu())
	b.custom_minimum_size.y = 40
	v.add_child(b)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

func _clear_end() -> void:
	UIKit.clear(_end_layer)

# ------------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	if state == "play":
		Game.tick(delta)
		tint.color = Color.WHITE if in_walk else _tint_for(Game.tod)
		Sfx.loop("ambience", true, -20.0 if in_walk else -26.0)
		Sfx.loop("alarm", bool(Game.riot.get("active", false)), -18.0)
	else:
		Sfx.loop("ambience", false)
		Sfx.loop("alarm", false)

func _tint_for(tod: float) -> Color:
	var h := tod / 60.0
	var night := Color(0.42, 0.48, 0.78)
	var dusk := Color(0.96, 0.82, 0.74)
	var day := Color.WHITE
	var keys := [[0.0, night], [5.0, night], [7.0, dusk], [8.5, day], [17.0, day], [19.0, dusk], [21.5, night], [24.0, night]]
	for i in range(keys.size() - 1):
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if h >= a[0] and h <= b[0]:
			return (a[1] as Color).lerp(b[1], (h - a[0]) / (b[0] - a[0]))
	return day

func _unhandled_key_input(event: InputEvent) -> void:
	if state != "play" or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_1: Game.set_speed(1)
		KEY_2: Game.set_speed(2)
		KEY_3: Game.set_speed(3)
		KEY_TAB:
			# in 3D the walk module owns TAB (it emits exit_requested); handling it here too would bounce straight back in
			if not in_walk:
				toggle_walk()
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if not in_walk:
				toggle_menu()
		KEY_F5:
			Game.save_game()
			hud.show_toast("Saved. (Hardcore: one slot, deleted on death.)")
		KEY_O:
			if not in_walk:
				var order := ["", "rooms", "danger", "security", "power", "needs", "gangs", "stress"]
				hud.set_overlay(order[(order.find(view.overlay) + 1) % order.size()])
				hud.show_toast("Overlay: %s" % (view.overlay if view.overlay != "" else "none"))
		KEY_I:
			if not in_walk and Game.phase == "open":
				hud.open_intake()
		KEY_R:
			if not in_walk:
				if hud.regime_win.visible:
					hud.regime_win.hide()
				else:
					hud.open_regime()
		KEY_Q:
			if not in_walk and not hud.wheel.is_open():
				hud.open_tool_wheel(get_viewport().get_mouse_position())

# ------------------------------------------------------------------ 3D walk mode
func _ensure_walk() -> bool:
	if walk != null:
		return true
	if not ResourceLoader.exists(WALK_SCRIPT):
		return false
	var s = load(WALK_SCRIPT)
	if s == null:
		return false
	walk = s.new()
	add_child(walk)
	if walk.has_signal("exit_requested"):
		walk.exit_requested.connect(func(): if in_walk: _leave_walk())
	if walk.has_signal("talk_requested"):
		walk.talk_requested.connect(open_chat)
	return true

func toggle_walk() -> void:
	if state != "play":
		return
	if hud != null and hud.chat.visible and not in_walk:
		return
	if in_walk:
		_leave_walk()
	else:
		_enter_walk()

func _enter_walk() -> void:
	if not _ensure_walk():
		hud.show_toast("3D walk mode is not available yet.")
		return
	in_walk = true
	Game.flags.seen_walk = true
	view.active = false
	tint.color = Color.WHITE
	hud.set_minimal(true)
	hud.select_agent(null)
	walk.enter()

func _leave_walk() -> void:
	if walk != null and in_walk:
		walk.leave()
	in_walk = false
	view.active = state != "title"
	if hud != null:
		hud.set_minimal(false)
		view.focus_tile(Game.warden_tile())

func goto_prisoner(p: Prisoner) -> void:
	var t := Game.map.nearest_walkable(p.tile() + Vector2i(0, 1), true)
	Game.warden.pos = Vector2(t) + Vector2(0.5, 0.5)
	_enter_walk()

func open_chat(p) -> void:
	if p == null or not (p is Prisoner):
		return
	hud.chat.open_with(p)
	if in_walk and walk != null:
		walk.set_chat_open(true)

# ------------------------------------------------------------------ options
func open_options(layer: Node) -> void:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(holder)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(dim)
	var op := OptionsPanel.new()
	holder.add_child(op)
	op.closed.connect(func(): holder.queue_free())
	op.set_anchors_and_offsets_preset.call_deferred(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

# ------------------------------------------------------------------ menu
func toggle_menu() -> void:
	if _menu != null:
		_menu.queue_free()
		_menu = null
		return
	_menu = Control.new()
	_menu.theme = UIKit.make_theme()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(_menu)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.modal_box())
	_menu.add_child(p)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 320
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	v.add_child(UIKit.head("MENU", 22, UIKit.AMBER))
	v.add_child(UIKit.wrap_label("The prison keeps running. There is no pause.", 12))
	v.add_child(UIKit.button("Resume", toggle_menu))
	v.add_child(UIKit.button("Options", func(): open_options(_ui)))
	v.add_child(UIKit.button("Save now", func(): Game.save_game(); hud.show_toast("Saved."); toggle_menu()))
	v.add_child(UIKit.button("Save and exit to title", func():
		Game.save_game()
		toggle_menu()
		Game.running = false
		if hud != null:
			hud.queue_free()
			hud = null
		view.active = false
		tint.color = Color.WHITE
		state = "title"
		title.show()
		title._show_menu()))
	v.add_child(UIKit.button("Quit game", func(): Game.save_game(); get_tree().quit()))
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
