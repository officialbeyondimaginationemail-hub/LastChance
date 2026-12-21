class_name Hud
extends Control
## The management HUD: top bar, tabbed side panel, inspector, log, riot controls and popups.

signal walk_requested
signal chat_requested(prisoner)
signal goto_requested(prisoner)
signal menu_requested

const TABS := ["Overview", "Build", "Staff", "Inmates", "Gangs", "Modes", "Regime", "Policy", "Operations", "Security"]
const TAB_TIPS := {"Overview": "Goals, funding and what needs attention", "Build": "Furniture, structure and rooms", "Staff": "Hire, train and manage staff",
	"Inmates": "Everyone inside", "Gangs": "Who runs the yard", "Modes": "Lockdown, shakedown, visitation...", "Regime": "Daily schedule per security level (R)",
	"Policy": "Punishments, privileges, menu, security rules", "Operations": "Power, food supply, programs", "Security": "Deployment, CCTV, detectors, informants"}
const TAB_ICONS := ["tasks", "build", "staff", "inmates", "gangs", "modes", "regime", "policy", "ops", "security"]

var view: MapView
var _kpi_boxes := {}
var _rail: PanelContainer
var _tab_title: Label
var _tab_icon: IconRect
var _lbl_tension: Label
var _bus_card: PanelContainer
var _bus_lbl: Label
var _lbl_power: Label
var _lbl_food: Label
var intake: IntakeWindow
var regime_win: RegimeWindow
var report_win: ReportWindow
var _scrim: ColorRect
var _advisor: PanelContainer
var _advisor_box: VBoxContainer
var _advisor_sig := ""
var _overlay_bar: PanelContainer
var _overlay_btns := {}
var _morning: PanelContainer
var _morning_lbl: Label
var _morning_t := 0.0
var chat: ChatWindow
var tab := 0

var _lbl_clock: Label
var _lbl_money: Label
var _lbl_pop: Label
var _lbl_mode: Label
var _lbl_rating: Label
var _rating_bar: ProgressBar
var _speed_btns: Array = []
var _intake_btn: Button
var _hint: Label
var _tab_btns: Array = []
var _tab_box: VBoxContainer
var _tab_sig := ""
var _staff_tree: Tree
var _staff_items := {}
var _pris_tree: Tree
var _pris_items := {}
var _insp: PanelContainer
var _insp_box: VBoxContainer
var _insp_agent: Agent = null
var _insp_refs := {}
var _log: RichTextLabel
var _toast: Label
var _toast_t := 0.0
var _riot_panel: PanelContainer
var _riot_lbl: Label
var _popup: PanelContainer
var _pop_speaker: Label
var _pop_title: Label
var _pop_body: RichTextLabel
var _pop_choices: HBoxContainer
var _popup_queue: Array = []
var _acc := 0.0
var _minimal := false
var wheel: RadialMenu
var _wheel_ctx := {}
var _top_panel: Control
var _side_panel: Control
var _log_panel: Control
var _wing_n := 6
var _wing_sec := 1
var _room_type := "cell"
var _room_sec := 0

func setup(map_view: MapView) -> void:
	view = map_view
	theme = UIKit.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top()
	_build_side()
	_build_inspector()
	_build_log()
	_build_misc()
	intake = IntakeWindow.new()
	intake.hide()
	intake.toast.connect(show_toast)
	add_child(intake)
	intake.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	regime_win = RegimeWindow.new()
	regime_win.hide()
	add_child(regime_win)
	_scrim = ColorRect.new()
	_scrim.color = Color(0.01, 0.015, 0.02, 0.6)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_scrim.hide()
	_scrim.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: _close_modals())
	add_child(_scrim)
	move_child(_scrim, intake.get_index())
	report_win = ReportWindow.new()
	report_win.hide()
	add_child(report_win)
	for w in [intake, regime_win, report_win]:
		w.visibility_changed.connect(_update_scrim)
	_build_advisor()
	_build_overlay_bar()
	_build_morning_card()
	_build_bus_card()
	Game.morning_report.connect(_on_morning_report)
	Game.bus_arrived.connect(_on_bus)
	chat = ChatWindow.new()
	chat.hide()
	add_child(chat)
	chat.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	chat.position.y -= 30
	wheel = RadialMenu.new()
	add_child(wheel)
	wheel.chosen.connect(_on_wheel)
	wheel.chosen.connect(func(_id): Sfx.play("click", -8.0))
	view.context_requested.connect(open_context)
	view.agent_clicked.connect(select_agent)
	view.tile_clicked.connect(_on_tile_clicked)
	view.status.connect(show_toast)
	Game.log_added.connect(_on_log)
	Game.popup.connect(_on_popup)
	Game.phase_changed.connect(func(_p): _tab_sig = ""; _show_tab(0))
	_show_tab(0)
	for n in [_popup, _toast]:
		move_child(n, get_child_count() - 1)
	for e in Game.log_entries.slice(maxi(0, Game.log_entries.size() - 12)):
		_on_log(e.text, e.kind)

# ================================================================== top bar
func _kpi(parent: Node, icon_name: String, caption: String, col: Color, min_w := 92.0) -> Label:
	## A top-bar readout: icon, small caption, value. Returns the value label.
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	h.custom_minimum_size.x = min_w
	h.add_child(UIKit.icon(icon_name, col, 20))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_child(v)
	var c := UIKit.label(caption.to_upper(), 10, UIKit.DIM)
	c.add_theme_constant_override("line_spacing", -2)
	v.add_child(c)
	var val := UIKit.head("", 15, UIKit.TEXT)
	val.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(val)
	parent.add_child(h)
	_kpi_boxes[caption] = h
	return val

func _build_top() -> void:
	var top := PanelContainer.new()
	_top_panel = top
	var st := UIKit.box(Color(0.04, 0.05, 0.065, 0.96), UIKit.LINE, 0, 0, 0, 12)
	st.border_width_bottom = 1
	st.content_margin_left = 12
	st.content_margin_right = 10
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	top.add_theme_stylebox_override("panel", st)
	add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.custom_minimum_size.y = 52
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	top.add_child(h)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 8)
	h.add_child(brand)
	brand.add_child(UIKit.icon("security", UIKit.AMBER, 26))
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 0)
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.add_child(bv)
	bv.add_child(UIKit.head("WESTMARK", 11, UIKit.AMBER))
	_lbl_clock = UIKit.head("", 16, UIKit.TEXT)
	_lbl_clock.custom_minimum_size.x = 120
	bv.add_child(_lbl_clock)
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 0)
	h.add_child(seg)
	for i in 3:
		var sp_v: int = i + 1
		var b := UIKit.button("%d×" % sp_v, func(): Game.set_speed(sp_v), "Game speed. There is no pause.", 36)
		b.toggle_mode = true
		var l := 6 if i == 0 else 0
		var r := 6 if i == 2 else 0
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var sb: StyleBoxFlat = (get_theme_stylebox(state, "Button") as StyleBoxFlat).duplicate() if has_theme_stylebox(state, "Button") else UIKit.btn_box(UIKit.BG3, UIKit.LINE)
			sb = UIKit.btn_box(Color(0.3, 0.21, 0.07) if state.begins_with("pressed") or state == "hover_pressed" else UIKit.BG3, UIKit.AMBER if state in ["pressed", "hover_pressed"] else UIKit.LINE)
			sb.corner_radius_top_left = l
			sb.corner_radius_bottom_left = l
			sb.corner_radius_top_right = r
			sb.corner_radius_bottom_right = r
			b.add_theme_stylebox_override(state, sb)
		b.add_theme_font_override("font", UIKit.head_font())
		_speed_btns.append(b)
		seg.add_child(b)
	h.add_child(VSeparator.new())
	_lbl_money = _kpi(h, "money", "Funds", UIKit.GREEN, 104)
	_lbl_money.tooltip_text = "Money. The Overview tab and the daily report break it down."
	var rbox := VBoxContainer.new()
	rbox.custom_minimum_size.x = 170
	rbox.add_theme_constant_override("separation", 1)
	rbox.alignment = BoxContainer.ALIGNMENT_CENTER
	rbox.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_child(rbox)
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", 6)
	rrow.mouse_filter = Control.MOUSE_FILTER_PASS
	rbox.add_child(rrow)
	rrow.add_child(UIKit.icon("rating", UIKit.GREEN, 16))
	_lbl_rating = UIKit.head("", 13, UIKit.TEXT)
	_lbl_rating.mouse_filter = Control.MOUSE_FILTER_PASS
	rrow.add_child(_lbl_rating)
	_rating_bar = UIKit.bar(70.0, UIKit.GREEN, 6)
	rbox.add_child(_rating_bar)
	_lbl_pop = _kpi(h, "inmates", "Inmates", UIKit.BLUE, 84)
	_lbl_power = _kpi(h, "power", "Power", UIKit.AMBER, 92)
	_lbl_power.mouse_filter = Control.MOUSE_FILTER_PASS
	_lbl_food = _kpi(h, "food", "Food", UIKit.GREEN, 92)
	_lbl_food.mouse_filter = Control.MOUSE_FILTER_PASS
	_lbl_tension = _kpi(h, "danger", "Tension", UIKit.RED, 92)
	_lbl_tension.mouse_filter = Control.MOUSE_FILTER_PASS
	_lbl_mode = UIKit.chip("", UIKit.DIM, 11)
	h.add_child(_lbl_mode)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	_intake_btn = UIKit.button("INTAKE", func(): open_intake(), "Read files and stamp security levels (I)")
	_intake_btn.add_theme_font_override("font", UIKit.head_font())
	h.add_child(_intake_btn)
	h.add_child(UIKit.button("Reports", func(): open_reports(), "Daily report, problems and history graphs"))
	h.add_child(UIKit.button("Walk mode [TAB]", func(): walk_requested.emit(), "Walk the halls in 3D: talk, search, taze, punch, shoot."))
	h.add_child(UIKit.button("Menu", func(): menu_requested.emit()))
	_hint = UIKit.label("", 13, UIKit.AMBER)
	var hs := UIKit.box(Color(0.1, 0.075, 0.03, 0.94), UIKit.AMBER.darkened(0.3), 8, 1, 8, 8)
	hs.content_margin_left = 14
	hs.content_margin_right = 14
	_hint.add_theme_stylebox_override("normal", hs)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 560
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hint.position.y = 60
	_hint.position.x -= 40

# ================================================================== side panel
const NAV := [[0, "tasks"], [1, "build"], [2, "staff"], [3, "inmates"], [4, "gangs"], [6, "regime"], [7, "policy"], [8, "ops"], [9, "security"], [5, "modes"]]

func _build_side() -> void:
	# icon rail
	var rail := PanelContainer.new()
	var rs := UIKit.box(Color(0.04, 0.05, 0.065, 0.96), UIKit.LINE, 10, 1, 4, 10)
	rail.add_theme_stylebox_override("panel", rs)
	add_child(rail)
	rail.anchor_bottom = 1.0
	rail.offset_left = 8
	rail.offset_top = 60
	rail.offset_right = 76
	rail.offset_bottom = -8
	_rail = rail
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 2)
	rail.add_child(rv)
	for e in NAV:
		var idx: int = e[0]
		var b := Button.new()
		b.text = TABS[idx]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(60, 52)
		b.add_theme_font_size_override("font_size", 10)
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.clip_text = true
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var sb := UIKit.box(Color(0, 0, 0, 0) if state == "normal" else (Color(1, 1, 1, 0.05) if state == "hover" else Color(0.97, 0.68, 0.24, 0.13)), Color(0, 0, 0, 0), 8, 0)
			if state in ["pressed", "hover_pressed"]:
				sb.border_width_left = 3
				sb.border_color = UIKit.AMBER
			sb.content_margin_top = 30
			sb.content_margin_bottom = 4
			b.add_theme_stylebox_override(state, sb)
		b.add_theme_color_override("font_color", UIKit.DIM)
		b.add_theme_color_override("font_hover_color", UIKit.TEXT)
		b.add_theme_color_override("font_pressed_color", UIKit.AMBER)
		var ic := UIKit.icon(e[1], UIKit.DIM, 22)
		ic.size = Vector2(22, 22)
		b.add_child(ic)
		b.resized.connect(func(): ic.position = Vector2((b.size.x - 22.0) * 0.5, 6.0))
		b.toggled.connect(func(on): ic.color = UIKit.AMBER if on else UIKit.DIM)
		b.pressed.connect(func(): _show_tab(idx))
		b.pressed.connect(func(): Sfx.play("click", -10.0))
		b.tooltip_text = TAB_TIPS.get(TABS[idx], "")
		while _tab_btns.size() <= idx:
			_tab_btns.append(null)
		_tab_btns[idx] = b
		rv.add_child(b)
	# content panel
	var side := PanelContainer.new()
	_side_panel = side
	side.add_theme_stylebox_override("panel", UIKit.box(UIKit.BG, UIKit.LINE, 10, 1, 12, 12))
	add_child(side)
	side.anchor_bottom = 1.0
	side.offset_left = 82
	side.offset_top = 60
	side.offset_right = 452
	side.offset_bottom = -8
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	side.add_child(v)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 8)
	v.add_child(th)
	_tab_icon = UIKit.icon("tasks", UIKit.AMBER, 22)
	th.add_child(_tab_icon)
	_tab_title = UIKit.head("", 19, UIKit.TEXT)
	th.add_child(_tab_title)
	v.add_child(UIKit.hline())
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_tab_box = VBoxContainer.new()
	_tab_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_box.add_theme_constant_override("separation", 6)
	sc.add_child(_tab_box)

func _show_tab(i: int) -> void:
	tab = i
	for k in _tab_btns.size():
		if _tab_btns[k] != null:
			_tab_btns[k].set_pressed_no_signal(k == i)
			var ic = _tab_btns[k].get_child(0) if _tab_btns[k].get_child_count() > 0 else null
			if ic is IconRect:
				ic.color = UIKit.AMBER if k == i else UIKit.DIM
	if _tab_title != null:
		_tab_title.text = TABS[i].to_upper()
		_tab_icon.icon = TAB_ICONS[i]
	_tab_sig = ""
	_staff_tree = null
	_pris_tree = null
	_refresh_tab()

func _refresh_tab() -> void:
	match tab:
		0: _tab_tasks()
		1: _tab_build()
		2: _tab_staff()
		3: _tab_people()
		4: _tab_gangs()
		5: _tab_modes()
		6: _tab_regime()
		7: _tab_policy()
		8: _tab_ops()
		9: _tab_security()

func _sig_rebuild(sig: String) -> bool:
	if sig == _tab_sig:
		return false
	_tab_sig = sig
	UIKit.clear(_tab_box)
	_staff_tree = null
	_pris_tree = null
	return true

func _head(text: String) -> void:
	if _tab_box.get_child_count() > 0:
		_tab_box.add_child(UIKit.sep(4))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var acc := ColorRect.new()
	acc.color = UIKit.AMBER
	acc.custom_minimum_size = Vector2(3, 14)
	acc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(acc)
	h.add_child(UIKit.head(text, 13, UIKit.AMBER))
	_tab_box.add_child(h)

func _note(text: String, col: Color = UIKit.DIM) -> void:
	_tab_box.add_child(UIKit.wrap_label(text, 12, col))

# ------------------------------------------------------------------ tasks tab
func _tab_tasks() -> void:
	var open: bool = Game.phase == "open"
	var jobs_n: int = Game.jobs.size()
	var sig := "t%s|%d|%s|%d|%d|%s" % [str(Game.phase), jobs_n, str(Game.restoration_status().map(func(i): return i.text)), int(Game.money / 50.0), Game.stats.days, str(Game.flags.get("tunnel_known", false)) + str(Game.flags.get("tunnel_sealed", false))]
	sig += "|" + str(Game.loan) + str(Game.flags.get("grant_state", false)) + str(Game.flags.get("grant_fed_day", 0)) + str(int(Game.rating))
	if open:
		sig += "|" + str(Game.objectives.active.map(func(o): return [o.id, int(Game.objectives.progress(o) * 20.0)])) + str(Game.objectives.done) + str(Game.intake_plan) + str(Game.map.count_free_cells()) + str(Game.next_steps().map(func(x): return x.done))
		sig += "|%d|%d|%s|%d" % [Game.population(), Game.intake_queue.size(), str(Game.rating_parts), Game.rating]
	if not _sig_rebuild(sig):
		return
	if not open:
		_head("RESTORATION  (warden is safe)")
		_note("Get Westmark approved for intake. Hardcore starts when the gates open.")
		for it in Game.restoration_status():
			var l := UIKit.label(("[x] " if it.done else "[ ] ") + it.text, 12, UIKit.GREEN if it.done else UIKit.TEXT)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_tab_box.add_child(l)
		_tab_box.add_child(UIKit.sep(4))
		var ready: bool = Game.restoration_complete()
		var rb := UIKit.button("REQUEST APPROVAL", func(): Game.request_approval())
		rb.disabled = not ready
		rb.custom_minimum_size.y = 34
		_tab_box.add_child(rb)
		_tab_box.add_child(UIKit.hline())
		_head("TOOLS")
		_tab_box.add_child(UIKit.button("Clear / Repair / Evict   (click or drag)", func(): _tool("clear"), "Salvage junk for cash, repair cracked walls, repair the generator, seal tunnels, evict squatters and pests."))
		_tab_box.add_child(UIKit.button("Cancel queued jobs (refund)", func(): _tool("cancel")))
		if Game.flags.get("tunnel_known", false) and not Game.flags.get("tunnel_sealed", false):
			_tab_box.add_child(UIKit.label("An open tunnel runs under Cell 9. Nobody can be housed there until it is sealed.", 12, UIKit.RED))
			_tab_box.add_child(UIKit.button("Seal the tunnel ($300)", func(): _seal_tunnel()))
		_note("Queued jobs: %d.  Workers: %d." % [jobs_n, Game.staff_of("worker").size()])
		_note("Salvage so far: %s" % UIKit.money(Game.stats.salvaged), UIKit.GREEN)
		_funding_section()
		return
	var steps: Array = Game.next_steps()
	if steps.any(func(st): return not st.done):
		_head("NEXT STEPS")
		var sc2 := UIKit.card(10)
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 4)
		sc2.add_child(sv)
		var first := true
		for st in steps:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var mark := UIKit.label("✓" if st.done else ("▶" if first else "•"), 12, UIKit.GREEN if st.done else (UIKit.AMBER if first else UIKit.DIM))
			mark.custom_minimum_size.x = 14
			row.add_child(mark)
			var l := UIKit.label(String(st.text), 12, UIKit.DIM if st.done else (UIKit.TEXT if first else UIKit.DIM))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = 250
			row.add_child(l)
			sv.add_child(row)
			if not st.done:
				first = false
		_tab_box.add_child(sc2)
	_head("GROW YOUR PRISON")
	var gc := UIKit.card(10)
	var gv := VBoxContainer.new()
	gv.add_theme_constant_override("separation", 6)
	gc.add_child(gv)
	var cells_total := Game.map.rooms_of_type("cell").size()
	var gtop := HBoxContainer.new()
	gv.add_child(gtop)
	var big := UIKit.head("%d / %d" % [Game.population(), cells_total], 26, UIKit.TEXT)
	gtop.add_child(big)
	var gsub := UIKit.label("  inmates / cells\n  %d free (%d Min · %d Med · %d Max)" % [Game.map.count_free_cells(), Game.free_cells_for(0), Game.free_cells_for(1), Game.free_cells_for(2)], 11, UIKit.DIM)
	gtop.add_child(gsub)
	var out_of_action := cells_total - Game.population() - Game.map.count_free_cells()
	if out_of_action > 0:
		gv.add_child(UIKit.label("%d cell%s out of action (broken fixtures): repair with CLEAR." % [out_of_action, "" if out_of_action == 1 else "s"], 12, UIKit.AMBER))
	gv.add_child(UIKit.wrap_label("A bus comes every morning at 09:00 and brings up to %d inmates, never more than your free cells of the levels you accept. Each inmate pays: Min $45, Med $65, Max $95 a day." % int(Game.intake_plan.per_bus), 11, UIKit.DIM))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 6)
	gv.add_child(prow)
	prow.add_child(UIKit.label("Per bus", 12, UIKit.TEXT))
	prow.add_child(UIKit.button("−", func(): Game.intake_plan.per_bus = maxi(1, int(Game.intake_plan.per_bus) - 1); _tab_sig = "", "", 28))
	prow.add_child(UIKit.head(str(int(Game.intake_plan.per_bus)), 15, UIKit.AMBER))
	prow.add_child(UIKit.button("+", func(): Game.intake_plan.per_bus = mini(12, int(Game.intake_plan.per_bus) + 1); _tab_sig = "", "", 28))
	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 4)
	gv.add_child(arow)
	arow.add_child(UIKit.label("Accept", 12, UIKit.TEXT))
	for lvl in 3:
		var ab := UIKit.button(Data.SECURITY_NAMES[lvl], func(): Game.intake_plan.accept[lvl] = not Game.intake_plan.accept[lvl]; _tab_sig = "")
		ab.toggle_mode = true
		ab.button_pressed = Game.intake_plan.accept[lvl]
		ab.add_theme_color_override("font_pressed_color", Data.SECURITY_COLORS[lvl])
		ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		arow.add_child(ab)
	var auto := UIKit.button("Records office stamps arrivals automatically", func(): Game.intake_plan.auto = not Game.intake_plan.auto; _tab_sig = "", "Skips the intake interviews. Files can lie: dangerous men may land in soft wings.")
	auto.toggle_mode = true
	auto.button_pressed = Game.intake_plan.auto
	gv.add_child(auto)
	if Game.map.count_free_cells() <= 1:
		gv.add_child(UIKit.label("You're full. Build more cells to grow:", 12, UIKit.AMBER))
	if not Game.flags.get("wing_built", false):
		gv.add_child(UIKit.button("Build the South Cell Wing (+9 cells)  ~%s" % UIKit.money(Game.wing_cost(9)), func(): _show_tab(1), "Prefab wing in the south lot (Build tab)."))
	else:
		gv.add_child(UIKit.wrap_label("More cells: buy land (Build tab), draw walls and doors, designate Cell rooms and add a bunk + toilet to each.", 11, UIKit.DIM))
	_tab_box.add_child(gc)
	_head("GOVERNMENT DIRECTIVES")
	var ob: Objectives = Game.objectives
	if ob.active.is_empty():
		_note("New directives arrive each morning.")
	for o in ob.active:
		var c := UIKit.card(8)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 3)
		c.add_child(v)
		var hr := HBoxContainer.new()
		v.add_child(hr)
		var tl := UIKit.label(ob.text(o), 13, UIKit.TEXT)
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.custom_minimum_size.x = 150
		hr.add_child(tl)
		hr.add_child(UIKit.chip("day %d" % int(o.due), UIKit.AMBER if int(o.due) - Game.day <= 1 else UIKit.DIM, 10))
		var pb := UIKit.bar(ob.progress(o) * 100.0, UIKit.GREEN, 6)
		v.add_child(pb)
		v.add_child(UIKit.label("Reward: " + ob.reward_text(o), 11, UIKit.DIM))
		_tab_box.add_child(c)
	_note("Met %d, missed %d." % [ob.done, ob.failed])
	_head("PRISON STATUS")
	var cells := Game.map.rooms_of_type("cell").size()
	_note("Inmates: %d    Cells: %d (%d free)    Waiting at intake: %d" % [Game.population(), cells, Game.map.count_free_cells(), Game.intake_queue.size()], UIKit.TEXT)
	_note("Government Rating: %d  (%s)" % [int(Game.rating), Game.rating_word()], UIKit.mood_color("Okay") if Game.rating >= 40 else UIKit.RED)
	if not Game.rating_parts.is_empty():
		_note("Yesterday's rating factors:")
		for e in Game.rating_parts:
			var d: float = e[1]
			_tab_box.add_child(UIKit.label("  %s%.1f  %s" % ["+" if d >= 0 else "", d, e[0]], 12, UIKit.GREEN if d >= 0 else UIKit.RED))
	_tab_box.add_child(UIKit.hline())
	_head("YESTERDAY'S MONEY")
	var ls: Dictionary = Game.last_summary
	if ls.is_empty():
		_note("Books close at midnight.")
	else:
		_tab_box.add_child(UIKit.label("  Government pay   +%s" % UIKit.money(ls.get("gov", 0)), 12, UIKit.GREEN))
		_tab_box.add_child(UIKit.label("  Prison labor        +%s" % UIKit.money(ls.get("labor", 0)), 12, UIKit.GREEN))
		_tab_box.add_child(UIKit.label("  Wages               %s" % UIKit.money(float(ls.get("wages", 0))), 12, UIKit.RED))
		_tab_box.add_child(UIKit.label("  Food                  %s" % UIKit.money(ls.get("food", 0)), 12, UIKit.RED))
		if float(ls.get("hiring", 0)) != 0.0:
			_tab_box.add_child(UIKit.label("  Hiring & training  %s" % UIKit.money(ls.get("hiring", 0)), 12, UIKit.RED))
		if float(ls.get("built", 0)) != 0.0:
			_tab_box.add_child(UIKit.label("  Construction       %s" % UIKit.money(ls.get("built", 0)), 12, UIKit.RED))
		_tab_box.add_child(UIKit.label("  Utilities              %s" % UIKit.money(-float(ls.get("utilities", 0))), 12, UIKit.RED))
		if float(ls.get("loan", 0)) > 0.0:
			_tab_box.add_child(UIKit.label("  Loan repayment    %s" % UIKit.money(-float(ls.get("loan", 0))), 12, UIKit.RED))
		_tab_box.add_child(UIKit.label("  NET                    %s" % UIKit.money(ls.get("net", 0)), 13, UIKit.AMBER))
	_funding_section()
	_tab_box.add_child(UIKit.hline())
	_head("WATCH LIST")
	var any := false
	for p in Game.prisoners.values():
		if p.alive and not p.gone and p.plan_known and p.escape_plan != "":
			any = true
			_tab_box.add_child(UIKit.label("  ESCAPE PLAN: %s (%s)" % [p.display_name(), p.escape_plan], 12, UIKit.RED))
	if Game.flags.get("tunnel_known", false) and not Game.flags.get("tunnel_sealed", false):
		any = true
		_tab_box.add_child(UIKit.label("  Unsealed tunnel under Cell 9 (use the Clear tool on it)", 12, UIKit.RED))
		_tab_box.add_child(UIKit.button("Seal the tunnel ($300)", func(): _seal_tunnel()))
	for t in Brain.manhunts:
		any = true
		_tab_box.add_child(UIKit.label("  Manhunt: %s (at large)" % t.p.display_name(), 12, UIKit.AMBER))
	if not any:
		_note("Nothing urgent.")

func _funding_section() -> void:
	_tab_box.add_child(UIKit.hline())
	_head("FUNDING")
	if Game.phase != "open":
		_note("No income until the prison opens. Short on cash? Sell spare items (Build tab) or take funding:")
	for o in Game.funding_options():
		var b := UIKit.button(o.title, func(): _confirm_funding(o))
		b.disabled = not o.ok
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_tab_box.add_child(b)
		var l := UIKit.label(o.text, 11, UIKit.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 160
		_tab_box.add_child(l)

func _confirm_funding(o: Dictionary) -> void:
	_on_popup(String(o.title), String(o.text) + "\n\nAccept?", "Funding", [{"label": "Accept", "id": "fund:" + String(o.id)}, {"label": "Not now", "id": "ok"}])

func _seal_tunnel() -> void:
	if Game.flags.has("tunnel_pos"):
		var tp: Array = Game.flags.tunnel_pos
		var err := Game.add_job("seal", Vector2i(int(tp[0]), int(tp[1])))
		show_toast(err if err != "" else "A worker will pour concrete over it.")

func _tool(name: String, arg := {}) -> void:
	view.set_tool(name, arg)
	var msg := {"clear": "CLEAR tool: click or drag over junk, cracked walls, squatters, tunnels. Right-click cancels.",
		"cancel": "CANCEL tool: drag over queued jobs to refund them.", "build_obj": "%s goes in: %s (glowing green on the map). Click a tile; drag for several. Right-click cancels." % [String(Data.OBJECTS.get(String(arg.get("obj", "")), {}).get("name", "It")), Data.object_rooms_text(String(arg.get("obj", "")))],
		"wall": "Drag to draw a wall line. Hold Shift for a box outline.", "door": "Click a wall tile to build a door.",
		"floor": "Drag a rectangle to lay floor.", "demolish": "Drag over walls/objects to demolish (placed items refund 50%)." if Game.phase == "open" else "SELL: click or drag over items you placed. A worker removes them; you get 50% back.", "room": "Drag a rectangle to designate the room."}
	show_toast(msg.get(name, "Tool: " + name))

# ------------------------------------------------------------------ build tab
func _tab_build() -> void:
	var open: bool = Game.phase == "open"
	if not _sig_rebuild("b%s|%d|%d|%d" % [str(open), _wing_n, _wing_sec, int(Game.flags.get("wing_built", false))]):
		return
	_head("FIT OUT & FURNISH")
	if not open:
		_note("Restoration: you may only furnish rooms that need it (bunks, toilets, tables, stove, fridge, showers, desks).")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	_tab_box.add_child(grid)
	for o in Data.BUILD_OBJECTS:
		var d: Dictionary = Data.OBJECTS[o]
		var b := UIKit.button("%s  $%d\n> %s" % [d.name, int(d.cost), Data.object_rooms_text(o)], func(): _tool("build_obj", {"obj": o}), "%s, $%d. Goes in: %s" % [d.name, int(d.cost), Data.object_rooms_text(o)])
		b.clip_text = true
		b.custom_minimum_size.x = 150
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 12)
		grid.add_child(b)
	_tab_box.add_child(UIKit.hline())
	_head("STRUCTURE" + ("" if open else "  (locked)"))
	var sg := GridContainer.new()
	sg.columns = 3
	_tab_box.add_child(sg)
	var items := [["Wall $%d" % Game.WALL_COST, "wall", {}], ["Door $%d" % Game.DOOR_COST, "door", {}],
		["Floor $%d" % Game.FLOOR_COST, "floor", {"tile": PrisonMap.T.FLOOR}], ["Cell floor", "floor", {"tile": PrisonMap.T.CELLFLOOR}],
		["Tiles", "floor", {"tile": PrisonMap.T.TILEF}], ["Demolish", "demolish", {}]]
	for it in items:
		var b2 := UIKit.button(it[0], func(): _tool(it[1], it[2]))
		b2.disabled = not open
		b2.add_theme_font_size_override("font_size", 12)
		b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sg.add_child(b2)
	if not open:
		var sb := UIKit.button("Sell placed items  (50% back, click or drag)", func(): _tool("demolish"), "A worker removes items you placed and you get half the price back.")
		_tab_box.add_child(sb)
	var cb := UIKit.button("Cancel queued jobs (refund)", func(): _tool("cancel"))
	_tab_box.add_child(cb)
	_tab_box.add_child(UIKit.hline())
	_head("LAND")
	if not open:
		_note("Buy more land once the prison is open.")
	else:
		_note("Expand the property. The fence moves out; build new wings, yards and work areas on the new ground. Hover to preview.")
		for dir in ["east", "west", "north"]:
			var price: int = Game.map.plot_price(dir)
			if price <= 0:
				continue
			var r: Rect2i = Game.map.plot_rect(dir)
			var lb := UIKit.button("Buy %s plot  (%d×%d)   %s" % [dir, r.size.x, r.size.y, UIKit.money(price)], func(): show_toast(Game.buy_land(dir)); _tab_sig = ""; view.land_preview = Rect2i())
			lb.mouse_entered.connect(func(): view.land_preview = Game.map.plot_rect(dir))
			lb.mouse_exited.connect(func(): view.land_preview = Rect2i())
			lb.disabled = Game.money < price
			lb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			_tab_box.add_child(lb)
	_head("DESIGNATE A ROOM" + ("" if open else "  (locked)"))
	var rrow := HBoxContainer.new()
	_tab_box.add_child(rrow)
	var ob := OptionButton.new()
	ob.disabled = not open
	var rtypes := ["cell", "canteen", "kitchen", "storage", "deliveries", "shower", "yard", "workshop", "laundry", "common", "classroom", "chapel", "infirmary", "solitary", "visitation", "security", "reception", "office", "corridor"]
	for i in rtypes.size():
		ob.add_item(Data.ROOMS[rtypes[i]].name, i)
		if rtypes[i] == _room_type:
			ob.select(i)
	ob.item_selected.connect(func(i): _room_type = rtypes[i])
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rrow.add_child(ob)
	var sb := OptionButton.new()
	sb.disabled = not open
	for i in 3:
		sb.add_item(Data.SECURITY_NAMES[i], i)
	sb.select(_room_sec)
	sb.item_selected.connect(func(i): _room_sec = i)
	rrow.add_child(sb)
	var db := UIKit.button("Designate (drag a box)", func(): _tool("room", {"room": _room_type, "sec": _room_sec}))
	db.disabled = not open
	_tab_box.add_child(db)
	_note("Rooms need their objects (shown in the Rooms overlay). A cell needs a bunk and a toilet and walls on every side.")
	_tab_box.add_child(UIKit.hline())
	_head("SOUTH CELL WING" + ("" if open else "  (locked)"))
	if Game.flags.get("wing_built", false):
		_note("The wing is built. Extend it with the structure tools.")
	else:
		_note("A prefab wing in the south lot, attached to the service passage. Workers build it tile by tile.")
		var wr := HBoxContainer.new()
		_tab_box.add_child(wr)
		wr.add_child(UIKit.label("Cells", 12, UIKit.DIM))
		var nb := OptionButton.new()
		nb.disabled = not open
		var ns := [3, 6, 9]
		for i in ns.size():
			nb.add_item("%d" % ns[i], i)
			if ns[i] == _wing_n:
				nb.select(i)
		nb.item_selected.connect(func(i): _wing_n = ns[i]; _tab_sig = "")
		wr.add_child(nb)
		wr.add_child(UIKit.label("Security", 12, UIKit.DIM))
		var wb := OptionButton.new()
		wb.disabled = not open
		for i in 3:
			wb.add_item(Data.SECURITY_NAMES[i], i)
		wb.select(_wing_sec)
		wb.item_selected.connect(func(i): _wing_sec = i)
		wr.add_child(wb)
		var buy := UIKit.button("Order the wing  ~%s" % UIKit.money(Game.wing_cost(_wing_n)), func(): _order_wing())
		buy.disabled = not open
		_tab_box.add_child(buy)

func _order_wing() -> void:
	var err := Game.place_wing(_wing_n, _wing_sec)
	show_toast(err if err != "" else "Wing ordered. Workers will start building.")
	_tab_sig = ""

# ------------------------------------------------------------------ staff tab
func _tab_staff() -> void:
	if _sig_rebuild("s%s" % str(Game.phase)):
		_head("HIRE")
		var roles := ["worker", "guard", "cook", "janitor", "doctor", "teacher", "psychologist", "foreman", "chaplain"]
		for r in roles:
			var d: Dictionary = Data.STAFF[r]
			var b := UIKit.button("%s   $%d  (wage $%d/day)" % [d.name, d.hire, d.wage], func(): _hire(r), d.desc)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			_tab_box.add_child(b)
		_note("Guards fight best when promoted: select one and use Train. Workers do all building and repairs.")
		_tab_box.add_child(UIKit.hline())
		_head("STAFF")
		_staff_tree = Tree.new()
		_staff_tree.columns = 4
		_staff_tree.column_titles_visible = true
		_staff_tree.hide_root = true
		_staff_tree.custom_minimum_size.y = 300
		_staff_tree.set_column_title(0, "Name")
		_staff_tree.set_column_title(1, "Role")
		_staff_tree.set_column_title(2, "Mor")
		_staff_tree.set_column_title(3, "Doing")
		_staff_tree.set_column_expand(0, true)
		_staff_tree.set_column_expand(2, false)
		_staff_tree.set_column_custom_minimum_width(2, 34)
		_staff_tree.set_column_custom_minimum_width(1, 80)
		_staff_tree.item_selected.connect(func():
			var it := _staff_tree.get_selected()
			if it:
				select_agent(Game.staff.get(int(it.get_metadata(0)))))
		_tab_box.add_child(_staff_tree)
		_staff_items.clear()
		_staff_tree.create_item()
	if _staff_tree == null:
		return
	var seen := {}
	for s in Game.staff.values():
		if not s.alive or s.gone:
			continue
		seen[s.id] = true
		var it: TreeItem = _staff_items.get(s.id)
		if it == null:
			it = _staff_tree.create_item(_staff_tree.get_root())
			it.set_metadata(0, s.id)
			_staff_items[s.id] = it
		it.set_text(0, s.name)
		it.set_text(1, s.title())
		it.set_text(2, str(int(s.morale)))
		it.set_text(3, s.activity)
		it.set_custom_color(2, UIKit.GREEN if s.morale > 55 else (UIKit.AMBER if s.morale > 30 else UIKit.RED))
	for id in _staff_items.keys():
		if not seen.has(id):
			_staff_items[id].free()
			_staff_items.erase(id)

func _train(s: Staff) -> void:
	var err := Game.train_guard(s.id)
	show_toast(err if err != "" else "Training started.")
	select_agent(s)

func _hire(role: String) -> void:
	var err := Game.hire(role)
	show_toast(err if err != "" else "Hired.")

# ------------------------------------------------------------------ people tab
func _tab_people() -> void:
	var parole_sig := str(Game.parole_queue)
	if _sig_rebuild("p%s" % parole_sig):
		if Game.phase != "open":
			_note("No inmates yet.")
		_head("PAROLE HEARINGS (%d)" % Game.parole_queue.size())
		if Game.parole_queue.is_empty():
			_note("Nobody is up for parole.")
		for id in Game.parole_queue:
			var p: Prisoner = Game.prisoners.get(id)
			if p == null:
				continue
			var row := HBoxContainer.new()
			var l := UIKit.label(p.display_name(), 12, UIKit.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.clip_text = true
			row.add_child(l)
			row.add_child(UIKit.button("Grant", func(): Brain.resolve_parole(id, true); _tab_sig = ""))
			row.add_child(UIKit.button("Deny", func(): Brain.resolve_parole(id, false); _tab_sig = ""))
			_tab_box.add_child(row)
		_note("Paroled inmates who reoffend hurt your rating. Mood and respect predict success.")
		_tab_box.add_child(UIKit.hline())
		_head("INMATES")
		_pris_tree = Tree.new()
		_pris_tree.columns = 5
		_pris_tree.column_titles_visible = true
		_pris_tree.hide_root = true
		_pris_tree.custom_minimum_size.y = 420
		for i in 5:
			_pris_tree.set_column_title(i, ["Name", "Sec", "Gng", "Mood", "Doing"][i])
		_pris_tree.set_column_expand(0, true)
		_pris_tree.set_column_custom_minimum_width(0, 128)
		for i in range(1, 5):
			_pris_tree.set_column_expand(i, false)
		_pris_tree.set_column_custom_minimum_width(1, 32)
		_pris_tree.set_column_custom_minimum_width(2, 34)
		_pris_tree.set_column_custom_minimum_width(3, 62)
		_pris_tree.set_column_custom_minimum_width(4, 62)
		_pris_tree.item_selected.connect(func():
			var it := _pris_tree.get_selected()
			if it:
				select_agent(Game.prisoners.get(int(it.get_metadata(0)))))
		_tab_box.add_child(_pris_tree)
		_pris_items.clear()
		_pris_tree.create_item()
	if _pris_tree == null:
		return
	var seen := {}
	for p in Game.prisoners.values():
		if not p.alive or p.gone or p.leftover:
			continue
		seen[p.id] = true
		var it: TreeItem = _pris_items.get(p.id)
		if it == null:
			it = _pris_tree.create_item(_pris_tree.get_root())
			it.set_metadata(0, p.id)
			_pris_items[p.id] = it
		it.set_text(0, p.display_name())
		it.set_text(1, Data.SECURITY_NAMES[p.security].substr(0, 3))
		it.set_custom_color(1, Data.SECURITY_COLORS[p.security])
		var gname := ""
		if p.file_gang != "":
			gname = Data.GANGS[p.file_gang].name.substr(0, 3)
		it.set_text(2, gname)
		var mw: String = p.mood_word()
		it.set_text(3, mw)
		it.set_custom_color(3, UIKit.mood_color(mw))
		it.set_text(4, p.activity)
	for id in _pris_items.keys():
		if not seen.has(id):
			_pris_items[id].free()
			_pris_items.erase(id)

# ------------------------------------------------------------------ gangs tab
func _tab_gangs() -> void:
	var sig := "g%s" % str(Brain.gang_members.keys().map(func(g): return [g, Brain.gang_members[g].size()]))
	if not _sig_rebuild(sig + str(view.overlay)):
		return
	_head("GANGS & POWER")
	_note("Gangs form from hometown, crime and friendships. Leaders grow powerful; too much power and you lose control of the yard. Take out a leader and the gang splits.")
	if Brain.gang_members.is_empty():
		_note("No organized gangs yet.")
	for g in Brain.gang_members:
		var list: Array = Brain.gang_members[g]
		var gd: Dictionary = Data.GANGS[g]
		var head := HBoxContainer.new()
		var chip := ColorRect.new()
		chip.color = gd.color
		chip.custom_minimum_size = Vector2(14, 14)
		head.add_child(chip)
		var nm := UIKit.label("  %s (%d)" % [gd.name, list.size()], 13, UIKit.TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(nm)
		_tab_box.add_child(head)
		var pw: float = float(Brain.gang_power.get(g, 0.0)) * 100.0
		_tab_box.add_child(UIKit.bar(minf(100.0, pw * 1.6), UIKit.GREEN if pw < 30 else (UIKit.AMBER if pw < 40 else UIKit.RED), 8))
		var leader := ""
		for m in list:
			if m.leader:
				leader = m.display_name()
		_note("  Type: %s.%s" % [gd.type, ("  Leader: " + leader) if leader != "" else ""])
	_tab_box.add_child(UIKit.hline())
	_head("MAP OVERLAY")
	var ov := HBoxContainer.new()
	_tab_box.add_child(ov)
	for o in [["None", ""], ["Rooms", "rooms"], ["Gangs", "gangs"], ["Stress", "stress"]]:
		var b := UIKit.button(o[0], func(): view.overlay = o[1]; _tab_sig = "")
		b.toggle_mode = true
		b.button_pressed = view.overlay == o[1]
		ov.add_child(b)

# ------------------------------------------------------------------ modes tab
func _tab_modes() -> void:
	if not _sig_rebuild("m%s|%s|%s" % [Game.mode, str(Game.phase), str([Game.warden.get("ammo"), Game.warden.get("mags"), Game.warden.get("charges")])]):
		return
	_head("PRISON MODE")
	if Game.phase != "open":
		_note("Modes unlock when the prison opens.")
	for m in Data.MODES:
		var d: Dictionary = Data.MODES[m]
		var b := UIKit.button(d.name + ("   (ACTIVE)" if Game.mode == m else ""), func(): Game.set_mode(m); _tab_sig = "", d.desc)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = Game.phase != "open" or Game.mode == m
		_tab_box.add_child(b)
		_tab_box.add_child(UIKit.wrap_label(d.desc, 11, UIKit.DIM))
	_tab_box.add_child(UIKit.hline())
	_head("ARMORY (your sidearm and taser)")
	_note("Pistol: %d rounds loaded, %d spare magazines.   Taser: %d cartridges." % [int(Game.warden.get("ammo", 0)), int(Game.warden.get("mags", 0)), int(Game.warden.get("charges", 0))], UIKit.TEXT)
	var ar := HBoxContainer.new()
	_tab_box.add_child(ar)
	ar.add_child(UIKit.button("Magazine $60", func(): show_toast(Game.buy_kit("mag")); _tab_sig = ""))
	ar.add_child(UIKit.button("2 cartridges $35", func(): show_toast(Game.buy_kit("cartridge")); _tab_sig = ""))
	_tab_box.add_child(UIKit.hline())
	_head("OVERLAYS")
	var ov := HBoxContainer.new()
	_tab_box.add_child(ov)
	for o in [["None", ""], ["Rooms", "rooms"], ["Gangs", "gangs"], ["Stress", "stress"]]:
		var b2 := UIKit.button(o[0], func(): view.overlay = o[1])
		ov.add_child(b2)

# ================================================================== radial menus (2D)
func open_context(agent, tile: Vector2i, at: Vector2) -> void:
	_wheel_ctx = {"agent": agent, "tile": tile}
	if agent is Prisoner and not agent.leftover and agent.alive:
		var p: Prisoner = agent
		select_agent(p)
		wheel.open([
			{"id": "inspect", "label": "Inspect", "icon": "info", "hint": "open his file"},
			{"id": "talk", "label": "Talk", "icon": "talk", "color": Color(0.45, 0.75, 1.0), "hint": "free conversation"},
			{"id": "goto", "label": "Go there", "icon": "3d", "hint": "walk up to him in 3D"},
			{"id": "patdown", "label": "Pat down", "icon": "patdown", "hint": "send a guard"},
			{"id": "search_cell", "label": "Toss cell", "icon": "cell", "hint": "send a guard to search his cell"},
			{"id": "punish", "label": "Solitary", "icon": "solitary", "hint": "two hours in the hole"},
			{"id": "focus", "label": "Watch", "icon": "eye", "hint": "centre the camera on him"},
		], at, p.display_name())
	elif agent is Staff and agent.alive:
		var s: Staff = agent
		select_agent(s)
		var items := [
			{"id": "inspect", "label": "Inspect", "icon": "info"},
			{"id": "goto", "label": "Go there", "icon": "3d", "hint": "walk up to him in 3D"},
			{"id": "report", "label": "Report", "icon": "report"},
			{"id": "fire", "label": "Fire", "icon": "demolish", "color": Color(1, 0.4, 0.3), "hint": "let him go"},
		]
		if s.role == "guard" and s.tier < Data.GUARD_TIERS.size() - 1:
			var nxt: Dictionary = Data.GUARD_TIERS[s.tier + 1]
			items.insert(3, {"id": "train", "label": "Train", "icon": "guard", "hint": "%s, $%d" % [nxt.name, nxt.train], "disabled": Game.money < nxt.train})
		wheel.open(items, at, "%s (%s)" % [s.name, s.title()])
	elif Game.map.doors.has(tile):
		var st: Dictionary = Game.map.doors[tile]
		wheel.open([
			{"id": "door_locked", "label": "Lock", "icon": "lock", "color": Color(1, 0.4, 0.3), "hint": "prisoners can't pass"},
			{"id": "door_open", "label": "Hold open", "icon": "unlock", "color": Color(0.5, 0.9, 0.5), "hint": "never locks"},
			{"id": "door_auto", "label": "Automatic", "icon": "auto", "hint": "cells lock at lights-out"},
			{"id": "goto_tile", "label": "Go there", "icon": "3d"},
		], at, "%s door - %s" % [String(st.kind).capitalize(), "LOCKED" if st.locked else "unlocked"])
	else:
		open_tool_wheel(at)

func open_tool_wheel(at: Vector2) -> void:
	Sfx.play("wheel", -8.0)
	_wheel_ctx = {"tile": view.hover}
	var open: bool = Game.phase == "open"
	var lock_hint := "" if open else "unlocks after restoration"
	wheel.open([
		{"id": "t_select", "label": "Select", "icon": "select"},
		{"id": "t_clear", "label": "Clear", "icon": "clear", "hint": "salvage junk, repair walls, evict"},
		{"id": "t_build", "label": "Furnish", "icon": "build", "hint": "place objects"},
		{"id": "t_wall", "label": "Wall", "icon": "wall", "disabled": not open, "hint": lock_hint if not open else "drag a line, Shift = box"},
		{"id": "t_door", "label": "Door", "icon": "door", "disabled": not open, "hint": lock_hint},
		{"id": "t_floor", "label": "Floor", "icon": "floor", "disabled": not open, "hint": lock_hint},
		{"id": "t_room", "label": "Room", "icon": "room", "disabled": not open, "hint": lock_hint if not open else "designate a room type"},
		{"id": "t_demolish", "label": "Demolish" if open else "Sell item", "icon": "demolish", "hint": "walls, objects" if open else "50% back"},
		{"id": "t_cancel", "label": "Cancel jobs", "icon": "cancel", "hint": "refund queued work"},
		{"id": "t_intake", "label": "Intake", "icon": "intake", "disabled": Game.intake_queue.is_empty(), "hint": "%d waiting" % Game.intake_queue.size()},
	], at, "TOOLS")

func _open_build_wheel(at: Vector2) -> void:
	var items := []
	for o in ["bed", "toilet", "table", "stove", "fridge", "shower", "desk", "medbed", "tv", "weights", "workbench", "camera"]:
		var d: Dictionary = Data.OBJECTS[o]
		items.append({"id": "obj_" + o, "label": d.name.split(" ")[-1] if d.name.length() > 10 else d.name, "icon": "build",
			"hint": "%s  $%d" % [d.name, int(d.cost)], "disabled": Game.money < float(d.cost)})
	items.append({"id": "obj_more", "label": "More...", "icon": "info", "hint": "the full list in the Build tab"})
	wheel.open(items, at, "FURNISH")

func _on_wheel(id: String) -> void:
	var a = _wheel_ctx.get("agent")
	var tile: Vector2i = _wheel_ctx.get("tile", Vector2i(-1, -1))
	var at := get_viewport().get_mouse_position()
	match id:
		"inspect": select_agent(a)
		"talk": chat_requested.emit(a)
		"goto": goto_requested.emit(a)
		"goto_tile":
			Game.warden.pos = Vector2(Game.map.nearest_walkable(tile + Vector2i(0, 1), true)) + Vector2(0.5, 0.5)
			walk_requested.emit()
		"patdown": show_toast(Brain.order_patdown(a))
		"search_cell": show_toast(Brain.order_cell_search(a))
		"punish": show_toast(Brain.warden_action("punish", a))
		"focus": view.focus_tile(a.tile())
		"report": show_toast(Brain.staff_report(a))
		"train": _train(a)
		"fire":
			Game.fire(a.id)
			select_agent(null)
		"door_locked", "door_open", "door_auto": show_toast(Brain.set_door_mode(tile, id.substr(5)))
		"t_select": view.set_tool("select")
		"t_clear": _tool("clear")
		"t_build": _open_build_wheel.call_deferred(at)
		"t_wall": _tool("wall")
		"t_door": _tool("door")
		"t_floor": _tool("floor", {"tile": PrisonMap.T.FLOOR})
		"t_room": _show_tab(1)
		"t_demolish": _tool("demolish")
		"t_cancel": _tool("cancel")
		"t_intake": open_intake()
		"obj_more": _show_tab(1)
		_:
			if id.begins_with("obj_"):
				_tool("build_obj", {"obj": id.substr(4)})

# ================================================================== inspector
func _build_inspector() -> void:
	_insp = PanelContainer.new()
	_insp.add_theme_stylebox_override("panel", UIKit.box(UIKit.BG, UIKit.LINE, 10, 1, 12, 12))
	add_child(_insp)
	_insp.anchor_left = 1.0
	_insp.anchor_right = 1.0
	_insp.anchor_bottom = 1.0
	_insp.offset_left = -360
	_insp.offset_right = -8
	_insp.offset_top = 60
	_insp.offset_bottom = -212
	_insp.hide()
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(330, 0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_insp.add_child(sc)
	_insp_box = VBoxContainer.new()
	_insp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_insp_box.add_theme_constant_override("separation", 3)
	sc.add_child(_insp_box)

func _on_tile_clicked(t: Vector2i) -> void:
	if view.selected != null:
		return
	var r: Dictionary = Game.map.room_at(t)
	if not r.is_empty() and r.type == "cell" and int(r.occupant) != -1:
		var p: Prisoner = Game.prisoners.get(int(r.occupant))
		if p != null:
			select_agent(p)
			view.selected = p

func set_minimal(on: bool) -> void:
	## In 3D walk mode the management panels hide; chat, popups, toasts and the riot panel stay.
	_minimal = on
	for n in [_top_panel, _side_panel, _log_panel, _hint, _rail, _overlay_bar]:
		if n != null:
			n.visible = not on
	if on:
		_insp.hide()
		_advisor.hide()
		_morning.hide()

func select_agent(a) -> void:
	_insp_agent = a
	_insp_refs.clear()
	UIKit.clear(_insp_box)
	if a == null:
		_insp.hide()
		return
	if not _minimal:
		_insp.show()
	if view.selected != a:
		view.selected = a
	if a is Prisoner:
		_build_prisoner_panel(a)
	elif a is Staff:
		_build_staff_panel(a)
	else:
		_insp_box.add_child(UIKit.label("Squatter", 16, UIKit.AMBER))
		_insp_box.add_child(UIKit.wrap_label("Trespassing on state property. Use the CLEAR tool on him to evict.", 12))
		_insp_box.add_child(UIKit.button("Close", func(): select_agent(null)))

func _kv(parent: Node, k: String, v: String, col: Color = UIKit.TEXT) -> Label:
	var h := HBoxContainer.new()
	var kl := UIKit.label(k, 11, UIKit.DIM)
	kl.custom_minimum_size.x = 74
	h.add_child(kl)
	var vl := UIKit.label(v, 12, col)
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(vl)
	parent.add_child(h)
	return vl

func _bar_row(parent: Node, key: String, label: String) -> void:
	var h := HBoxContainer.new()
	var kl := UIKit.label(label, 11, UIKit.DIM)
	kl.custom_minimum_size.x = 64
	h.add_child(kl)
	var b := UIKit.bar(50.0, UIKit.AMBER, 7)
	h.add_child(b)
	parent.add_child(h)
	_insp_refs[key] = b

func _build_prisoner_panel(p: Prisoner) -> void:
	var head := HBoxContainer.new()
	_insp_box.add_child(head)
	var t := UIKit.label(p.display_name(), 15, UIKit.AMBER)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(t)
	head.add_child(UIKit.button("x", func(): select_agent(null)))
	if p.leftover:
		_insp_box.add_child(UIKit.wrap_label("An old resident still squatting in the cells. Use CLEAR to evict him.", 12, UIKit.DIM))
		return
	var chip := UIKit.label("%s security   Age %d   %s" % [Data.SECURITY_NAMES[p.security], p.age, p.hometown], 11, UIKit.sec_color(p.security))
	_insp_box.add_child(chip)
	_insp_box.add_child(UIKit.hline())
	var ir: Dictionary = Game.interview_results.get(p.id, {})
	_kv(_insp_box, "Crimes", p.crime_names(p.crimes if ir.get("crimes", false) else p.file_crimes))
	_kv(_insp_box, "Sentence", "%d yrs   (%.0f days left)" % [p.sentence_years, maxf(0.0, p.days_left)])
	_kv(_insp_box, "Family", p.family)
	_kv(_insp_box, "Psych", p.true_psych if ir.get("psych", false) else p.file_psych)
	_kv(_insp_box, "Tattoo", p.tattoo)
	var gname := ""
	if p.file_gang != "":
		gname = Data.GANGS[p.file_gang].name
	_kv(_insp_box, "Gang", gname if gname != "" else "(none known)", UIKit.TEXT if gname == "" else Data.GANGS[p.file_gang].color)
	if p.quirk != "none":
		_kv(_insp_box, "Quirk", Data.QUIRKS[p.quirk], UIKit.BLUE)
	_kv(_insp_box, "Traits", ", ".join(p.traits))
	if p.plan_known and p.escape_plan != "":
		_insp_box.add_child(UIKit.label("ESCAPE PLAN KNOWN: %s" % p.escape_plan, 12, UIKit.RED))
	_insp_refs["state"] = _kv(_insp_box, "State", "")
	_kv(_insp_box, "Record", "%d offence%s%s" % [p.misconducts, "" if p.misconducts == 1 else "s", ("   (returning reoffender)" if p.returning else "")], UIKit.RED if p.misconducts >= 3 else UIKit.TEXT)
	_kv(_insp_box, "Reform", "%d / 100   parole odds %d%%" % [int(p.reform), int(Brain.parole_success(p) * 100.0)], UIKit.GREEN if p.reform >= 40 else UIKit.TEXT)
	var rec: Array = p.recommended_programs()
	var prow := HFlowContainer.new()
	prow.add_theme_constant_override("h_separation", 3)
	prow.add_theme_constant_override("v_separation", 3)
	for id in Data.PROGRAM_ORDER:
		var d: Dictionary = Data.PROGRAMS[id]
		var done := p.program_done(id)
		var hrs := float(p.programs.get(id, {}).get("h", 0.0))
		var txt := "%s%s" % [d.name.split(" ")[0], " ✓" if done else (" %d/%dh" % [int(hrs), int(d.hours)] if p.enrolled.has(id) else "")]
		var b := UIKit.button(txt, func():
			if p.enrolled.has(id):
				p.enrolled.erase(id)
			elif not p.program_done(id):
				p.enrolled.append(id)
			select_agent(p), ("Recommended. " if rec.has(id) else "") + d.desc)
		b.toggle_mode = true
		b.button_pressed = p.enrolled.has(id) or done
		b.disabled = done
		b.add_theme_font_size_override("font_size", 11)
		if rec.has(id) and not done:
			b.add_theme_color_override("font_color", UIKit.AMBER)
		prow.add_child(b)
	_insp_box.add_child(prow)
	_insp_box.add_child(UIKit.hline())
	_bar_row(_insp_box, "health", "Health")
	for n in Prisoner.NEEDS:
		_bar_row(_insp_box, "n_" + n, n.capitalize())
	_insp_box.add_child(UIKit.hline())
	for e in Prisoner.EMOS:
		_bar_row(_insp_box, "e_" + e, e.capitalize())
	_insp_box.add_child(UIKit.hline())
	var ml := UIKit.wrap_label("", 11, UIKit.DIM)
	_insp_box.add_child(ml)
	_insp_refs["mem"] = ml
	var btns := GridContainer.new()
	btns.columns = 2
	_insp_box.add_child(btns)
	btns.add_child(UIKit.button("Talk (type)", func(): chat_requested.emit(p), "Free conversation with this inmate."))
	if not p.informant and not p.leader:
		btns.add_child(UIKit.button("Recruit informant (%d%%)" % int(Brain.informant_chance(p) * 100.0), func(): show_toast(Brain.recruit_informant(p)); select_agent(p), "Pay him $30 a day for information. Refusals make enemies."))
	btns.add_child(UIKit.button("Go there (3D)", func(): goto_requested.emit(p), "Walk to him in 3D."))
	btns.add_child(UIKit.button("Solitary 2h", func(): show_toast(Brain.warden_action("punish", p)), "Send to the hole. Angers him; witnesses notice."))
	btns.add_child(UIKit.button("Focus camera", func(): view.focus_tile(p.tile())))
	_update_inspector()

func _build_staff_panel(s: Staff) -> void:
	var head := HBoxContainer.new()
	_insp_box.add_child(head)
	var t := UIKit.label(s.name, 15, UIKit.AMBER)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(UIKit.button("x", func(): select_agent(null)))
	_insp_box.add_child(UIKit.label(s.title(), 13, UIKit.TEXT))
	_kv(_insp_box, "Wage", "$%d / day" % s.wage)
	_kv(_insp_box, "Quirk", s.quirk, UIKit.BLUE)
	_insp_refs["state"] = _kv(_insp_box, "Doing", "")
	_bar_row(_insp_box, "morale", "Morale")
	_bar_row(_insp_box, "loyalty", "Loyalty")
	_bar_row(_insp_box, "health", "Health")
	if s.turned:
		_insp_box.add_child(UIKit.label("(suspiciously well-off lately...)", 11, UIKit.RED))
	var btns := HBoxContainer.new()
	_insp_box.add_child(btns)
	if s.role == "guard" and s.tier < Data.GUARD_TIERS.size() - 1:
		var nxt: Dictionary = Data.GUARD_TIERS[s.tier + 1]
		btns.add_child(UIKit.button("Train: %s ($%d)" % [nxt.name, nxt.train], func(): _train(s), nxt.gear))
	btns.add_child(UIKit.button("Fire", func(): Game.fire(s.id); select_agent(null)))
	_update_inspector()

func _update_inspector() -> void:
	var a = _insp_agent
	if a == null:
		return
	if a.gone or (a is Staff and not Game.staff.has(a.id)):
		select_agent(null)
		return
	var r := _insp_refs
	if a is Prisoner and not a.leftover:
		var p: Prisoner = a
		var st := ""
		if not p.alive:
			st = "DEAD"
		else:
			st = "%s (%s)" % [p.mood_word(), p.activity]
		(r["state"] as Label).text = st
		(r["state"] as Label).add_theme_color_override("font_color", UIKit.mood_color(p.mood_word()))
		_set_bar(r["health"], p.health, true)
		for n in Prisoner.NEEDS:
			_set_bar(r["n_" + n], p.needs[n], true)
		for e in Prisoner.EMOS:
			var good: bool = e in ["hope", "respect", "loyalty"]
			_set_bar(r["e_" + e], p.emo[e], good)
		var mem := ""
		for m in p.memories.slice(maxi(0, p.memories.size() - 3)):
			mem += "- " + m.text + "\n"
		(r["mem"] as Label).text = "Remembers:\n" + (mem if mem != "" else "- nothing notable")
	elif a is Staff:
		var s: Staff = a
		(r["state"] as Label).text = s.activity
		_set_bar(r["morale"], s.morale, true)
		_set_bar(r["loyalty"], s.loyalty, true)
		_set_bar(r["health"], s.health, true)

func _set_bar(b: ProgressBar, v: float, high_good: bool) -> void:
	b.value = v
	var good := v if high_good else 100.0 - v
	var c := UIKit.GREEN if good > 60.0 else (UIKit.AMBER if good > 30.0 else UIKit.RED)
	UIKit.set_bar_color(b, c)

# ================================================================== log, toast, riot, popups
func _build_log() -> void:
	var p := PanelContainer.new()
	_log_panel = p
	p.add_theme_stylebox_override("panel", UIKit.box(Color(0.04, 0.05, 0.065, 0.86), UIKit.LINE, 10, 1, 10, 8))
	add_child(p)
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = -452
	p.offset_right = -8
	p.offset_top = -200
	p.offset_bottom = -8
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	p.add_child(lv)
	var lh := HBoxContainer.new()
	lh.add_theme_constant_override("separation", 6)
	lv.add_child(lh)
	lh.add_child(UIKit.icon("info", UIKit.DIM, 14))
	lh.add_child(UIKit.head("EVENT LOG", 11, UIKit.DIM))
	_log = RichTextLabel.new()
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.add_theme_font_size_override("normal_font_size", 12)
	_log.meta_underlined = false
	_log.meta_clicked.connect(func(meta):
		var xy := String(meta).split(",")
		if xy.size() == 2:
			view.focus_tile(Vector2i(int(xy[0]), int(xy[1]))))
	lv.add_child(_log)

func _on_log(text: String, kind: String) -> void:
	var col := "d7dae0"
	match kind:
		"good": col = "6bd68c"
		"warn": col = "f5ab38"
		"bad": col = "ef6a6a"
		"story": col = "7fb3ff"
	var clean := text.replace("[", "(").replace("]", ")")
	var lp: Vector2i = Game.last_log_pos
	if lp.x >= 0:
		clean = "[url=%d,%d]%s  ⌖[/url]" % [lp.x, lp.y, clean]
	_log.append_text("[color=#6b7280]%s[/color] [color=#%s]%s[/color]\n" % [Game.clock_text().substr(4), col, clean])

func _build_misc() -> void:
	_toast = UIKit.label("", 14, UIKit.TEXT)
	var ts := UIKit.box(Color(0.05, 0.06, 0.08, 0.96), UIKit.LINE, 8, 1, 10, 12)
	ts.border_width_left = 4
	ts.border_color = UIKit.AMBER
	ts.content_margin_left = 16
	ts.content_margin_right = 16
	_toast.add_theme_stylebox_override("normal", ts)
	_toast.hide()
	add_child(_toast)
	# riot panel
	_riot_panel = PanelContainer.new()
	_riot_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.2, 0.04, 0.05, 0.96), UIKit.RED, 10, 2, 12, 16))
	add_child(_riot_panel)
	_riot_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_riot_panel.position.y = 108
	_riot_panel.hide()
	var rv := VBoxContainer.new()
	_riot_panel.add_child(rv)
	_riot_lbl = UIKit.label("", 15, UIKit.RED)
	rv.add_child(_riot_lbl)
	var rr := HBoxContainer.new()
	rv.add_child(rr)
	rr.add_child(UIKit.button("Negotiate ($500)", func(): show_toast(Brain.riot_negotiate()), "Success depends on their respect and hope for you."))
	rr.add_child(UIKit.button("Tear gas", func(): show_toast(Brain.riot_tear_gas()), "Subdues many. Counts as abuse of force."))
	rr.add_child(UIKit.button("Riot team", func(): show_toast(Brain.riot_team()), "Needs 2+ First Responder guards."))
	rr.add_child(UIKit.button("Lethal force", func(): Game.set_mode("riot_response"), "Guards may kill rioters. Scrutiny follows."))
	rr.add_child(UIKit.button("Lockdown", func(): Game.set_mode("lockdown")))
	rr.add_child(UIKit.danger("Evacuate the Warden", func(): show_toast(Brain.evacuate_warden()), "Leave the prison until it's over. Safe, but the state notices (rating -3)."))
	# popup
	_popup = PanelContainer.new()
	var pst := UIKit.box(UIKit.BG2, UIKit.LINE, 12, 1, 22, 24)
	pst.border_width_top = 3
	pst.border_color = UIKit.AMBER
	_popup.add_theme_stylebox_override("panel", pst)
	_popup.custom_minimum_size = Vector2(600, 0)
	add_child(_popup)
	_popup.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_popup.hide()
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	_popup.add_child(pv)
	_pop_speaker = UIKit.chip("", UIKit.BLUE, 11)
	_pop_speaker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pv.add_child(_pop_speaker)
	_pop_title = UIKit.head("", 22, UIKit.TEXT)
	pv.add_child(_pop_title)
	_pop_body = RichTextLabel.new()
	_pop_body.fit_content = true
	_pop_body.bbcode_enabled = false
	_pop_body.custom_minimum_size = Vector2(560, 60)
	_pop_body.add_theme_font_size_override("normal_font_size", 14)
	_pop_body.add_theme_color_override("default_color", Color(0.8, 0.83, 0.88))
	pv.add_child(_pop_body)
	pv.add_child(UIKit.sep(4))
	_pop_choices = HBoxContainer.new()
	_pop_choices.add_theme_constant_override("separation", 8)
	_pop_choices.alignment = BoxContainer.ALIGNMENT_END
	pv.add_child(_pop_choices)

func show_toast(text: String, _kind := "info") -> void:
	_toast.text = text
	_toast.show()
	_toast_t = 4.0
	_toast.reset_size()
	_toast.position = Vector2((size.x - _toast.size.x) / 2.0, size.y - 74)

func _on_popup(title: String, body: String, speaker: String, choices: Array) -> void:
	_popup_queue.append({"title": title, "body": body, "speaker": speaker, "choices": choices})
	if not _popup.visible:
		_next_popup()

func _next_popup() -> void:
	if _popup_queue.is_empty():
		_popup.hide()
		return
	var d: Dictionary = _popup_queue.pop_front()
	_pop_speaker.text = d.speaker.to_upper()
	_pop_title.text = d.title
	_pop_body.text = d.body
	UIKit.clear(_pop_choices)
	var first := true
	for c in d.choices:
		var cb := func():
			Game.popup_choice(c.id)
			_next_popup()
		var b := UIKit.primary(c.label, cb) if first else UIKit.button(c.label, cb)
		b.custom_minimum_size.y = 34
		_pop_choices.add_child(b)
		first = false
	_popup.show()
	_popup.reset_size()
	_popup.set_anchors_and_offsets_preset(Control.PRESET_CENTER)

func _update_scrim() -> void:
	_scrim.visible = intake.visible or regime_win.visible or report_win.visible

func _close_modals() -> void:
	for w in [regime_win, report_win, intake]:
		w.hide()

func open_reports() -> void:
	Game.flags.seen_report = true
	report_win.show()
	report_win.refresh()
	_center_win.call_deferred(report_win)

func _center_win(w: Control) -> void:
	w.reset_size()
	w.position = ((size - w.size) / 2.0).max(Vector2(0, 56))

func _build_advisor() -> void:
	_advisor = PanelContainer.new()
	_advisor.add_theme_stylebox_override("panel", UIKit.box(Color(0.04, 0.05, 0.065, 0.9), UIKit.LINE, 10, 1, 10, 10))
	add_child(_advisor)
	_advisor.anchor_left = 1.0
	_advisor.anchor_right = 1.0
	_advisor.offset_left = -330
	_advisor.offset_right = -8
	_advisor.offset_top = 60
	_advisor.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_advisor.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	h.add_child(UIKit.icon("alert", UIKit.AMBER, 14))
	var t := UIKit.head("NEEDS ATTENTION", 11, UIKit.AMBER)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var more := UIKit.button("All", func(): open_reports(), "Open the daily report")
	more.add_theme_font_size_override("font_size", 10)
	h.add_child(more)
	_advisor_box = VBoxContainer.new()
	_advisor_box.add_theme_constant_override("separation", 4)
	v.add_child(_advisor_box)
	_advisor.hide()

func _refresh_advisor() -> void:
	var probs: Array = Game.problems() if Game.phase == "open" else []
	var show_it := not probs.is_empty() and not _minimal and not _insp.visible
	_advisor.visible = show_it
	if not show_it:
		return
	var sig := str(probs.slice(0, 4).map(func(p): return p.text))
	if sig == _advisor_sig:
		return
	_advisor_sig = sig
	UIKit.clear(_advisor_box)
	for pr in probs.slice(0, 4):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.tooltip_text = String(pr.fix)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		var dot := ColorRect.new()
		dot.color = UIKit.sev_color(int(pr.sev))
		dot.custom_minimum_size = Vector2(4, 16)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var l := UIKit.label(String(pr.text), 12, UIKit.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 260
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		l.tooltip_text = String(pr.fix)
		row.add_child(l)
		_advisor_box.add_child(row)
	_advisor.reset_size()

const OVERLAYS := [["", "cancel", "Off"], ["rooms", "rooms", "Rooms"], ["danger", "danger", "Danger"], ["security", "camera", "Security"],
	["power", "power", "Power"], ["needs", "needs", "Needs"], ["gangs", "gangs", "Gangs"], ["stress", "alert", "Stress"]]

func _build_overlay_bar() -> void:
	_overlay_bar = PanelContainer.new()
	_overlay_bar.add_theme_stylebox_override("panel", UIKit.box(Color(0.04, 0.05, 0.065, 0.9), UIKit.LINE, 10, 1, 5, 8))
	add_child(_overlay_bar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 2)
	_overlay_bar.add_child(h)
	var cap := UIKit.head("OVERLAY", 10, UIKit.DIM)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(cap)
	h.add_child(UIKit.sep(4))
	for o in OVERLAYS:
		var id: String = o[0]
		var b := UIKit.button(o[2], func(): set_overlay(id), "Map overlay (O cycles)")
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 11)
		b.custom_minimum_size = Vector2(64, 28)
		_overlay_btns[id] = b
		h.add_child(b)
	_overlay_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_position_overlay_bar.call_deferred()

func _position_overlay_bar() -> void:
	_overlay_bar.reset_size()
	_overlay_bar.position = Vector2((size.x - _overlay_bar.size.x) / 2.0 + 110.0, size.y - _overlay_bar.size.y - 10.0)

func set_overlay(id: String) -> void:
	view.overlay = id
	for k in _overlay_btns:
		_overlay_btns[k].set_pressed_no_signal(k == id)

func _build_bus_card() -> void:
	_bus_card = PanelContainer.new()
	var bs := UIKit.box(UIKit.BG2, UIKit.LINE, 12, 1, 14, 16)
	bs.border_width_top = 3
	bs.border_color = UIKit.AMBER
	_bus_card.add_theme_stylebox_override("panel", bs)
	add_child(_bus_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_bus_card.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	h.add_child(UIKit.icon("intake", UIKit.AMBER, 22))
	h.add_child(UIKit.head("THE BUS IS AT THE GATE", 15, UIKit.AMBER))
	_bus_lbl = UIKit.label("", 13, UIKit.TEXT)
	_bus_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bus_lbl.custom_minimum_size.x = 380
	v.add_child(_bus_lbl)
	v.add_child(UIKit.wrap_label("Read the files and stamp a security level, or let the records office do it from the paperwork (files lie, mistakes get people hurt).", 11, UIKit.DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	row.add_child(UIKit.primary("Open INTAKE", func(): _bus_card.hide(); open_intake()))
	row.add_child(UIKit.button("Records office: stamp them", func(): Game._auto_stamp(); _bus_card.hide(); show_toast("The records office stamped them from their files.")))
	row.add_child(UIKit.button("Later", func(): _bus_card.hide()))
	_bus_card.hide()

func _on_bus(n: int) -> void:
	if _minimal:
		return
	_bus_lbl.text = "%d inmate%s waiting at the gate." % [n, "" if n == 1 else "s"]
	_bus_card.show()
	_bus_card.reset_size()
	_bus_card.position = Vector2((size.x - _bus_card.size.x) / 2.0 + 110.0, 118.0)

func _build_morning_card() -> void:
	_morning = PanelContainer.new()
	var ms := UIKit.box(UIKit.BG2, UIKit.LINE, 10, 1, 12, 14)
	ms.border_width_left = 4
	ms.border_color = UIKit.BLUE
	_morning.add_theme_stylebox_override("panel", ms)
	add_child(_morning)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_morning.add_child(v)
	v.add_child(UIKit.head("MORNING REPORT", 12, UIKit.BLUE))
	_morning_lbl = UIKit.label("", 13, UIKit.TEXT)
	_morning_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_morning_lbl.custom_minimum_size.x = 300
	v.add_child(_morning_lbl)
	var h := HBoxContainer.new()
	v.add_child(h)
	h.add_child(UIKit.primary("Read report", func(): _morning.hide(); open_reports()))
	h.add_child(UIKit.button("Dismiss", func(): _morning.hide()))
	_morning.hide()

func _on_morning_report() -> void:
	var r: Dictionary = Game.report
	if r.is_empty() or _minimal:
		return
	var snap: Dictionary = r.snap
	var probs: Array = r.get("problems", [])
	_morning_lbl.text = "Day %d: %d fights, %d deaths, %d escapes. Net %s.%s" % [int(r.day), int(snap.fights), int(snap.deaths), int(snap.escapes), UIKit.money(float(snap.net)),
		("\nTop issue: " + String(probs[0].text)) if not probs.is_empty() else ""]
	_morning.show()
	_morning.reset_size()
	_morning.position = Vector2(size.x - _morning.size.x - 12.0, size.y - _morning.size.y - 214.0)
	_morning_t = 25.0

func open_regime() -> void:
	Game.flags.seen_regime = true
	regime_win.show()
	_center_regime.call_deferred()

func _center_regime() -> void:
	regime_win.reset_size()
	regime_win.position = ((size - regime_win.size) / 2.0).max(Vector2(0, 50))

func _tab_security() -> void:
	var guards: Array = Game.guards()
	var sig := "sec%s|%d|%s|%d|%d" % [str(Game.deploy), guards.size(), str(Brain.monitoring()), Game.map.version, Brain.stats_cam_spots + Brain.stats_md_hits]
	for p in Game.prisoners.values():
		if p.informant:
			sig += str(p.id)
	if not _sig_rebuild(sig):
		return
	_head("GUARD DEPLOYMENT")
	var posted := 0
	for rid in Game.deploy:
		posted += int(Game.deploy[rid])
	_note("%d guards: %d posted, %d roaming. Posted guards hold their room and only leave for nearby trouble; roaming guards go where the inmates are." % [guards.size(), mini(posted, guards.size()), maxi(0, guards.size() - posted)])
	var rooms: Array = Game.map.rooms.values().filter(func(r): return r.type not in ["cell", "corridor"])
	rooms.sort_custom(func(a, b): return Data.ROOMS[a.type].name < Data.ROOMS[b.type].name)
	for r in rooms:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var n := int(Game.deploy.get(r.id, 0))
		var l := UIKit.label(Data.ROOMS[r.type].name, 12, UIKit.TEXT if n > 0 else UIKit.DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UIKit.button("−", func(): Game.set_deploy(r.id, n - 1), "", 28))
		row.add_child(UIKit.label(str(n), 13, UIKit.AMBER if n > 0 else UIKit.DIM))
		row.add_child(UIKit.button("+", func(): Game.set_deploy(r.id, n + 1), "", 28))
		_tab_box.add_child(row)
	_tab_box.add_child(UIKit.hline())
	_head("CCTV")
	var cams: int = Game.map.find_object("camera").size()
	var mon: bool = Brain.monitoring()
	_note("%d cameras. %s" % [cams, "Monitored: the security room sees everything within 6 tiles of a camera." if mon else "NOT monitored: cameras do nothing until a guard is posted in a powered Security Room with a CCTV console."], UIKit.GREEN if mon else UIKit.AMBER)
	_note("Incidents spotted by camera: %d. Unseen fights go unanswered until the shouting carries; unseen fence climbers get away." % Brain.stats_cam_spots)
	_tab_box.add_child(UIKit.hline())
	_head("METAL DETECTORS")
	_note("%d detectors. Place them on corridor tiles that inmates walk through. Alarms: %d." % [Game.map.find_object("metal_detector").size(), Brain.stats_md_hits])
	_tab_box.add_child(UIKit.hline())
	_head("INFORMANTS")
	var inf := Game.prisoners.values().filter(func(p): return p.alive and not p.gone and p.informant)
	if inf.is_empty():
		_note("None. Recruit from a prisoner's panel. Informants report escape plans and stashes for $30 a day each, and can be exposed.")
	for p in inf:
		_tab_box.add_child(UIKit.label("  %s  (%s security)" % [p.display_name(), Data.SECURITY_NAMES[p.security]], 12, UIKit.BLUE))
	_tab_box.add_child(UIKit.hline())
	_head("DRUGS")
	var addicts := Game.prisoners.values().filter(func(p): return p.alive and not p.gone and p.traits.has("addict")).size()
	_note("Addicts: %d   Drug use: %d   Overdoses: %d" % [addicts, int(Game.stats.get("drug_use", 0)), int(Game.stats.get("overdoses", 0))], UIKit.RED if addicts > 3 else UIKit.TEXT)
	_note("Drugs come in through visits, mail and lax intake. Substance Abuse therapy (Programs) cures addiction.")

func _tab_ops() -> void:
	var lg: Logistics = Game.logi
	var sig := "ops%d|%d|%d|%d|%s|%d|%d|%d|%d" % [int(lg.demand), int(lg.supply), lg.meals_stored(Game.map), lg.meals_outside(Game.map), str(lg.broken.keys()), lg.order_days, Game.jobs.size(), int(Game.stats.get("programs_passed", 0)), Game.staff.size()]
	if not _sig_rebuild(sig):
		return
	_head("POWER")
	var pct := 0.0 if lg.supply <= 0.0 else lg.demand / lg.supply * 100.0
	_note("%.1f kW needed of %.1f kW (%d%%)" % [lg.demand, lg.supply, int(pct)], UIKit.RED if pct > 100 else UIKit.TEXT)
	var bar := UIKit.bar(minf(pct, 100.0), UIKit.RED if pct > 100 else (UIKit.AMBER if pct > 85 else UIKit.GREEN), 10)
	_tab_box.add_child(bar)
	var draws: Dictionary = lg.draw_by_type(Game.map)
	_tab_box.add_child(UIKit.label("  Lighting   %.1f kW" % lg.lights, 12, UIKit.DIM))
	for t in draws:
		var off: bool = lg.shed.has(t)
		_tab_box.add_child(UIKit.label("  %s   %.1f kW%s" % [Data.OBJECTS[t].name, float(draws[t]), "   CUT" if off else ""], 12, UIKit.RED if off else UIKit.DIM))
	var gens: Array = Game.map.find_object("generator")
	_note("Generators: %d (%d running). Each makes %d kW and burns $%d of fuel a day." % [gens.size(), lg.working_generators(Game.map), int(Logistics.GEN_OUTPUT), int(Logistics.FUEL_PER_GEN)])
	for gp in lg.broken:
		_tab_box.add_child(UIKit.label("  Generator at %s is BROKEN (repair job queued, $150)." % str(gp), 12, UIKit.RED))
	_note("Overloads cut TVs and phones first, then security gear, then work rooms, the infirmary and finally the kitchen. Build a Generator (Build tab) to add capacity.")
	_tab_box.add_child(UIKit.hline())
	_head("FOOD SUPPLY")
	var meals := lg.meals_stored(Game.map)
	var pop := maxi(1, Game.population())
	_note("In storage: %d meals (%.1f days for %d inmates)" % [meals, float(meals) / (pop * 3.0), Game.population()], UIKit.RED if meals == 0 and Game.phase == "open" else UIKit.TEXT)
	if lg.meals_outside(Game.map) > 0:
		_note("Waiting to be hauled: %d meals. Unhauled crates spoil at midnight." % lg.meals_outside(Game.map), UIKit.AMBER)
	_note("The supply truck comes at 07:00 and buys enough for:")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_tab_box.add_child(row)
	for dd in [1, 2, 3]:
		var b := UIKit.button("%d day%s" % [dd, "" if dd == 1 else "s"], func(): lg.order_days = dd; _tab_sig = "")
		b.toggle_mode = true
		b.button_pressed = lg.order_days == dd
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	_note("Menu (Policy tab) sets the price per meal. Workers carry crates to a Storage room (shelves); without one they use free kitchen floor. Cooks help between meals.")
	if Game.map.rooms_of_type("storage").is_empty():
		_note("No Storage room yet: designate one next to the kitchen and add shelves.", UIKit.AMBER)
	_note("Delivered so far: %d crates. Spoiled: %d meals." % [lg.delivered_total, lg.spoiled_total])
	if Game.phase == "open":
		_tab_box.add_child(UIKit.button("Call an extra truck now", func(): show_toast("%d crates ordered." % Game.supply_delivery())))
	_tab_box.add_child(UIKit.hline())
	_head("PROGRAMS")
	_note("Prisoners attend during Programs hours in the regime. Passing pays a $%d state grant and raises their odds of going straight." % Data.PROGRAM_GRANT)
	for id in Data.PROGRAM_ORDER:
		var d: Dictionary = Data.PROGRAMS[id]
		var enrolled := 0
		var passed := 0
		for p in Game.prisoners.values():
			if p.alive and not p.gone:
				if p.enrolled.has(id):
					enrolled += 1
				if p.program_done(id):
					passed += 1
		var seats := 0
		for r in Game.map.rooms_of_type(d.room):
			seats += Game.map.find_object(d.seat, r).size() * int(d.per_seat)
		var staff_n := Game.staff_of(d.staff).size()
		var ok := seats > 0 and staff_n > 0
		_tab_box.add_child(UIKit.label("%s   %d enrolled, %d passed" % [d.name, enrolled, passed], 12, UIKit.TEXT if ok else UIKit.DIM))
		var why := "%d seats in %s, %d %s" % [seats, Data.ROOMS[d.room].name, staff_n, Data.STAFF[d.staff].name.to_lower() + ("s" if staff_n != 1 else "")]
		_tab_box.add_child(UIKit.label("   " + why, 11, UIKit.GREEN if ok else UIKit.AMBER))
	var any_prog := false
	for s in 3:
		if Game.regime[s].has("programs"):
			any_prog = true
	if not any_prog:
		_note("No Programs hours in any regime yet: paint some in the Regime editor.", UIKit.AMBER)
	_note("Passed so far: %d   Reoffended after release: %d" % [int(Game.stats.get("programs_passed", 0)), int(Game.stats.get("reoffended", 0))])

func _tab_policy() -> void:
	var sig := "pol" + str(Game.policy) + str(Game.stats.get("misconduct", 0))
	if not _sig_rebuild(sig):
		return
	_head("POLICIES")
	_note("House rules. Harsher rules buy control and cost anger; softer rules buy calm and cost security. Inmates notice every change.")
	for g in Data.POLICY_GROUPS:
		_tab_box.add_child(UIKit.hline())
		_head(String(g).to_upper())
		for id in Data.POLICIES:
			var d: Dictionary = Data.POLICIES[id]
			if d.group != g:
				continue
			var cur := Game.pol(id)
			_tab_box.add_child(UIKit.label(d.name, 13, UIKit.TEXT))
			if d.get("punish", false):
				var ob := OptionButton.new()
				ob.add_theme_font_size_override("font_size", 12)
				for i in Data.PUNISH_ORDER.size():
					ob.add_item(Data.PUNISH[Data.PUNISH_ORDER[i]].name)
					if Data.PUNISH_ORDER[i] == cur:
						ob.select(i)
				ob.item_selected.connect(func(i): Game.set_policy(id, Data.PUNISH_ORDER[i]))
				_tab_box.add_child(ob)
				var pl := UIKit.label(Data.PUNISH[cur].desc, 11, UIKit.DIM)
				pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				pl.custom_minimum_size.x = 160
				_tab_box.add_child(pl)
				continue
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 2)
			_tab_box.add_child(row)
			for opt in d.options:
				var b := UIKit.button(d.options[opt].name, func(): Game.set_policy(id, opt), d.options[opt].desc)
				b.toggle_mode = true
				b.button_pressed = opt == cur
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.add_theme_font_size_override("font_size", 12)
				row.add_child(b)
			var dl := UIKit.label(d.options[cur].desc, 11, UIKit.DIM)
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			dl.custom_minimum_size.x = 160
			_tab_box.add_child(dl)
	_tab_box.add_child(UIKit.hline())
	_note("Offences punished so far: %d" % int(Game.stats.get("misconduct", 0)))

func _tab_regime() -> void:
	var sig := "rg" + str(Game.regime) + str(int(Game.tod / 60.0))
	if not _sig_rebuild(sig):
		return
	_head("DAILY REGIME")
	_note("Each security level follows its own 24-hour routine. This decides meals, sleep, work income, yard time, programs and who mixes with whom.")
	var ob := UIKit.button("OPEN REGIME EDITOR   (R)", func(): open_regime())
	ob.custom_minimum_size.y = 34
	_tab_box.add_child(ob)
	var h := int(Game.tod / 60.0)
	for s in 3:
		_tab_box.add_child(UIKit.label("%s  —  now: %s" % [Data.SECURITY_NAMES[s], Data.REGIME_ACTS[Game.regime_act(s, h)].name], 12, UIKit.sec_color(s)))
		var strip := HBoxContainer.new()
		strip.add_theme_constant_override("separation", 1)
		for hh in 24:
			var c := ColorRect.new()
			c.color = Data.REGIME_ACTS[Game.regime_act(s, hh)].color
			if hh == h:
				c.color = c.color.lightened(0.45)
			c.custom_minimum_size = Vector2(13, 14)
			c.tooltip_text = "%02d:00 %s" % [hh, Data.REGIME_ACTS[Game.regime_act(s, hh)].name]
			strip.add_child(c)
		_tab_box.add_child(strip)
	var w: Array = Game.regime_warnings()
	_tab_box.add_child(UIKit.hline())
	_head("PROBLEMS (%d)" % w.size())
	if w.is_empty():
		_note("None.", UIKit.GREEN)
	for line in w.slice(0, 8):
		var l := UIKit.label("•  " + String(line), 11, UIKit.AMBER)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 160
		_tab_box.add_child(l)

func open_intake() -> void:
	intake.show()
	intake.refresh(true)
	_center_intake.call_deferred()

func _center_intake() -> void:
	intake.reset_size()
	intake.position = ((size - intake.size) / 2.0).max(Vector2(0, 50))

# ================================================================== per-frame
func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			_toast.hide()
	_acc += delta
	if _acc < 0.2:
		return
	_acc = 0.0
	_refresh_top()
	_refresh_tab()
	_update_inspector()

func _refresh_top() -> void:
	if not Game.running:
		return
	_lbl_clock.text = Game.clock_text()
	for i in 3:
		_speed_btns[i].set_pressed_no_signal(Game.speed == i + 1)
	_lbl_money.text = UIKit.money(Game.money)
	_lbl_money.add_theme_color_override("font_color", UIKit.GREEN if Game.money >= 0 else UIKit.RED)
	var cells := Game.map.rooms_of_type("cell").size()
	_lbl_pop.text = "%d / %d" % [Game.population(), cells] if Game.phase == "open" else "—"
	var lg: Logistics = Game.logi
	_lbl_power.text = "%d / %d kW" % [int(lg.demand), int(lg.supply)]
	_lbl_power.add_theme_color_override("font_color", UIKit.RED if lg.dark or not lg.shed.is_empty() else (UIKit.AMBER if lg.demand > lg.supply * 0.85 else UIKit.TEXT))
	_lbl_power.tooltip_text = "Power: %.1f kW needed, %.1f kW available.%s" % [lg.demand, lg.supply, ("\nCut off: " + ", ".join(lg.shed.keys())) if not lg.shed.is_empty() else ""]
	var meals := lg.meals_stored(Game.map)
	var pop := maxi(1, Game.population())
	var days := float(meals) / float(pop * 3)
	_lbl_food.text = "%d meals" % meals
	_lbl_food.add_theme_color_override("font_color", UIKit.RED if meals == 0 and Game.phase == "open" else (UIKit.AMBER if days < 0.7 else UIKit.TEXT))
	_lbl_food.tooltip_text = "Food in storage/kitchen: %d meals (%.1f days). Waiting outside: %d meals." % [meals, days, lg.meals_outside(Game.map)]
	_lbl_rating.text = "RATING  %d  ·  %s" % [int(Game.rating), Game.rating_word().to_upper()]
	var tn: float = Game.tension()
	var tword := "CALM" if tn < 25 else ("UNEASY" if tn < 40 else ("TENSE" if tn < 55 else ("ANGRY" if tn < 70 else "BOILING")))
	_lbl_tension.text = "%d · %s" % [int(tn), tword]
	_lbl_tension.add_theme_color_override("font_color", UIKit.GREEN if tn < 25 else (UIKit.TEXT if tn < 40 else (UIKit.AMBER if tn < 55 else UIKit.RED)))
	var gr: Dictionary = Game.grievances()
	var gtip := "Prison tension: anger and stress across all inmates.\nAbove 55, sit-ins and riots start.\n\nWhat they're angry about:\n"
	for k in gr:
		gtip += "  %d inmates: %s\n" % [gr[k], k]
	if gr.is_empty():
		gtip += "  nothing serious"
	_lbl_tension.tooltip_text = gtip
	if _bus_card.visible:
		var waiting := Game.intake_queue.size()
		if waiting == 0:
			_bus_card.hide()
		else:
			_bus_lbl.text = "%d inmate%s waiting at the gate. The bus leaves with anyone you haven't stamped tomorrow morning." % [waiting, "" if waiting == 1 else "s"]
	_rating_bar.value = Game.rating
	UIKit.set_bar_color(_rating_bar, UIKit.GREEN if Game.rating >= 60 else (UIKit.AMBER if Game.rating >= 30 else UIKit.RED))
	var tip := "What moves the rating:\n"
	for e in Game.rating_parts:
		tip += "  %+.1f  %s\n" % [e[1], e[0]]
	_rating_bar.tooltip_text = tip
	_lbl_mode.text = "" if Game.mode == "normal" else Data.MODES[Game.mode].name.to_upper()
	_lbl_mode.visible = Game.mode != "normal"
	_lbl_mode.add_theme_color_override("font_color", UIKit.RED if Game.mode in ["lockdown", "riot_response"] else UIKit.AMBER)
	var n := Game.intake_queue.size()
	_intake_btn.text = "INTAKE (%d)" % n if n > 0 else "INTAKE"
	_intake_btn.visible = Game.phase == "open"
	var flash: bool = n > 0 and int(Time.get_ticks_msec() / 400) % 2 == 0
	_intake_btn.add_theme_color_override("font_color", UIKit.AMBER if flash else UIKit.TEXT)
	_refresh_advisor()
	if _morning.visible:
		_morning_t -= get_process_delta_time()
		if _morning_t <= 0.0:
			_morning.hide()
	var h := Game.hint()
	_hint.text = h
	_hint.visible = h != "" and not _minimal
	_hint.reset_size()
	var rt: Dictionary = Game.riot
	if rt.get("active", false):
		_riot_panel.show()
		var parts := 0
		for p in Game.prisoners.values():
			if p.alive and p.activity == "riot":
				parts += 1
		var mins := int(Game.total_min - float(rt.start))
		var threat := "" if Game.warden.get("evacuated", false) else ("   ·   THEY COME FOR YOU IN %dh %02dm" % [maxi(0, 360 - mins) / 60, maxi(0, 360 - mins) % 60] if mins < 360 else "   ·   THEY ARE COMING FOR YOU")
		_riot_lbl.text = "RIOT  -  %d rioters, %d hostages, %d min%s" % [parts, int(rt.hostages), mins, threat]
	else:
		_riot_panel.hide()
