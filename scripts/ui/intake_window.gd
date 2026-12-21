class_name IntakeWindow
extends PanelContainer
## The "deciphering" game: read a prisoner's file, optionally interview him, then stamp a security level.
## Files can lie or leave things out. Getting it wrong gets people killed.

signal toast(text: String)
signal closed

var _list: VBoxContainer
var _file: VBoxContainer
var _sel: Prisoner = null
var _sig := ""
var _portrait: Control

func _ready() -> void:
	custom_minimum_size = Vector2(900, 620)
	var st := UIKit.box(UIKit.BG2, UIKit.LINE, 12, 1, 16, 18)
	st.border_width_top = 3
	st.border_color = UIKit.AMBER
	add_theme_stylebox_override("panel", st)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var head := HBoxContainer.new()
	root.add_child(head)
	head.add_child(UIKit.icon("intake", UIKit.AMBER, 22))
	var t := UIKit.head("INTAKE  —  THE BUS IS AT THE GATE", 19, UIKit.TEXT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(UIKit.button("Close", func(): hide(); closed.emit()))
	root.add_child(UIKit.wrap_label("Read the file. Files can lie or leave things out. An interview may reveal more. Then stamp a security level: a dangerous man in a soft wing is a body count with a delay. Time keeps running.", 12, UIKit.DIM))
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 210
	body.add_child(left)
	left.add_child(UIKit.label("Waiting (%s)" % "reception", 12, UIKit.DIM))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(sc)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_stylebox_override("panel", UIKit.box(UIKit.BG, UIKit.LINE, 3, 1, 10))
	body.add_child(right)
	var rsc := ScrollContainer.new()
	rsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(rsc)
	_file = VBoxContainer.new()
	_file.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_file.add_theme_constant_override("separation", 4)
	rsc.add_child(_file)
	visibility_changed.connect(func(): if visible: refresh(true))

func _process(_d: float) -> void:
	if visible:
		refresh(false)
		if _portrait != null:
			_portrait.queue_redraw()

func refresh(force: bool) -> void:
	var sig := str(Game.intake_queue.map(func(p): return p.id)) + str(_sel.id if _sel else -1) + str(Game.interview_results.size())
	sig += str(Game.map.count_free_cells())
	if not force and sig == _sig:
		return
	_sig = sig
	if _sel != null and not Game.intake_queue.has(_sel):
		_sel = null
	if _sel == null and not Game.intake_queue.is_empty():
		_sel = Game.intake_queue[0]
	UIKit.clear(_list)
	reset_size.call_deferred()
	for p in Game.intake_queue:
		var b := Button.new()
		b.text = p.display_name()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = true
		b.button_pressed = p == _sel
		b.clip_text = true
		b.pressed.connect(func(): _sel = p; refresh(true))
		_list.add_child(b)
		var hrs := int((Game.total_min - float(Game.intake_arrival.get(p.id, Game.total_min))) / 60.0)
		_list.add_child(UIKit.label("   waiting %dh (leaves at 24h)" % hrs, 10, UIKit.DIM))
	if Game.intake_queue.is_empty():
		_list.add_child(UIKit.wrap_label("Nobody waiting. The next bus arrives on schedule.", 12))
	_build_file()

func _row(k: String, v: String, vcol: Color = UIKit.TEXT) -> void:
	var h := HBoxContainer.new()
	var kl := UIKit.label(k, 12, UIKit.DIM)
	kl.custom_minimum_size.x = 92
	h.add_child(kl)
	var vl := UIKit.label(v, 12, vcol)
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vl.custom_minimum_size.x = 240
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(vl)
	_file.add_child(h)

func _build_file() -> void:
	UIKit.clear(_file)
	_portrait = null
	var p := _sel
	if p == null:
		_file.add_child(UIKit.wrap_label("Select a prisoner on the left.", 13))
		return
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	_file.add_child(top)
	var pc := Control.new()
	pc.custom_minimum_size = Vector2(84, 84)
	pc.draw.connect(func(): _draw_mugshot(pc, p))
	_portrait = pc
	top.add_child(pc)
	var nm := VBoxContainer.new()
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	nm.add_child(UIKit.label(p.display_name().to_upper(), 18, UIKit.AMBER))
	nm.add_child(UIKit.label("Age %d   From: %s" % [p.age, p.hometown], 12, UIKit.TEXT))
	if p.old_rival:
		nm.add_child(UIKit.label("!! HE KNOWS YOU. Old rival of your organization.", 12, UIKit.RED))
	_file.add_child(UIKit.hline())
	var ir: Dictionary = Game.interview_results.get(p.id, {})
	var crimes := p.file_crimes
	var cl := UIKit.TEXT
	if ir.get("crimes", false):
		crimes = p.crimes
		cl = UIKit.RED
	_row("Crimes", p.crime_names(crimes) + ("  (interview: file was wrong)" if ir.get("crimes", false) else ""), cl)
	_row("Sentence", "%d years" % p.sentence_years)
	_row("Family", p.family)
	_row("History", p.history)
	var psych := p.file_psych
	var pl := UIKit.TEXT
	if ir.get("psych", false):
		psych = p.true_psych
		pl = UIKit.RED
	_row("Psych notes", psych + ("  (interview)" if ir.get("psych", false) else ""), pl)
	_row("Tattoos", p.tattoo)
	var gang := p.file_gang
	if ir.get("gang", false):
		gang = p.gang
	_row("Affiliation", Data.GANGS[gang].name if gang != "" else "None on file", UIKit.RED if ir.get("gang", false) else UIKit.TEXT)
	var fd := p.file_danger()
	var hb := HBoxContainer.new()
	var dl := UIKit.label("Records estimate", 12, UIKit.DIM)
	dl.custom_minimum_size.x = 92
	hb.add_child(dl)
	hb.add_child(UIKit.bar(fd * 100.0, UIKit.AMBER if fd < 0.7 else UIKit.RED, 10))
	_file.add_child(hb)
	_file.add_child(UIKit.hline())
	if ir.is_empty():
		_file.add_child(UIKit.button("Interview him (reveals things the file hides)", func(): Game.interview(p); _sig = ""; refresh(true), "Costs nothing but the clock keeps running."))
	else:
		for qa in ir.lines:
			_file.add_child(UIKit.wrap_label("Q: %s" % qa[0], 11, UIKit.DIM))
			_file.add_child(UIKit.wrap_label("\"%s\"" % qa[1], 12, UIKit.TEXT))
	_file.add_child(UIKit.hline())
	_file.add_child(UIKit.label("STAMP A SECURITY LEVEL", 13, UIKit.AMBER))
	var stamps := HBoxContainer.new()
	stamps.add_theme_constant_override("separation", 6)
	_file.add_child(stamps)
	for lvl in 3:
		var free := _free_count(lvl)
		var b := UIKit.button("%s\n(%d free)" % [Data.SECURITY_NAMES[lvl], free], func(): _stamp(p, lvl))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 46
		b.disabled = free == 0
		b.add_theme_color_override("font_color", Data.SECURITY_COLORS[lvl])
		stamps.add_child(b)
	var ref := UIKit.button("Refuse the transfer (-0.6 rating)", func(): Game.refuse_prisoner(p); toast.emit("Sent back on the bus."))
	_file.add_child(ref)

func _free_count(level: int) -> int:
	var n := 0
	for r in Game.map.cells_by_security(level):
		if r.occupant == -1 and Game.map.room_functional(r) and Game.map._cell_enclosed(r) and not Game.map._has_open_tunnel(r):
			n += 1
	return n

func _stamp(p: Prisoner, lvl: int) -> void:
	var err := Game.stamp(p, lvl)
	if err != "":
		toast.emit(err)
		return
	var ideal := Game.ideal_security(p)
	if lvl < ideal:
		toast.emit("%s stamped %s. (A nagging doubt: he might be too much for that wing.)" % [p.name, Data.SECURITY_NAMES[lvl]])
	else:
		toast.emit("%s stamped %s." % [p.name, Data.SECURITY_NAMES[lvl]])
	_sel = null
	_sig = ""
	refresh(true)
	if Game.intake_queue.is_empty():
		hide()
		closed.emit()

func _draw_mugshot(c: Control, p: Prisoner) -> void:
	var look: Dictionary = p.look
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.22, 0.26, 0.32))
	for i in range(1, 6):
		c.draw_line(Vector2(0, i * 14), Vector2(c.size.x, i * 14), Color(0.3, 0.34, 0.42), 1.0)
	var skin: Color = look.get("skin", Color.WHITE)
	var hair: Color = look.get("hair", Color.BLACK)
	c.draw_rect(Rect2(12, 62, 60, 22), Color(0.92, 0.5, 0.15))
	c.draw_rect(Rect2(28, 52, 28, 14), skin.darkened(0.1))
	c.draw_rect(Rect2(22, 18, 40, 38), skin)
	match int(look.get("hair_style", 0)):
		0: c.draw_rect(Rect2(22, 15, 40, 6), hair)
		1: c.draw_rect(Rect2(20, 10, 44, 14), hair)
		2:
			c.draw_rect(Rect2(20, 10, 44, 12), hair)
			c.draw_rect(Rect2(18, 20, 8, 34), hair)
			c.draw_rect(Rect2(58, 20, 8, 34), hair)
		3: c.draw_circle(Vector2(42, 20), 25, hair)
	c.draw_rect(Rect2(30, 33, 6, 4), Color(0.1, 0.08, 0.08))
	c.draw_rect(Rect2(48, 33, 6, 4), Color(0.1, 0.08, 0.08))
	c.draw_rect(Rect2(34, 48, 16, 3), skin.darkened(0.35))
	if look.get("beard", false):
		c.draw_rect(Rect2(26, 42, 32, 14), hair.darkened(0.1))
	c.draw_rect(Rect2(4, 66, 76, 14), Color(0.95, 0.95, 0.9))
	c.draw_string(ThemeDB.fallback_font, Vector2(8, 77), "#%05d" % (p.id * 137 % 99999), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.1, 0.1, 0.1))
