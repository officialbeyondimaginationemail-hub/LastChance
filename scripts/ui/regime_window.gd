class_name RegimeWindow
extends PanelContainer
## The daily regime editor: paint what each security level does every hour.
## Left-drag paints with the selected activity, right-click picks the activity under the cursor.

signal closed

const CELL_W := 34.0
const ROW_H := 44.0
const LEFT := 96.0
const TOP := 26.0

var brush := "work"
var _grid: Control
var _palette: HBoxContainer
var _warn: VBoxContainer
var _desc: Label
var _now: Label
var _painting := false
var _sig := ""

func _ready() -> void:
	custom_minimum_size = Vector2(LEFT + CELL_W * 24 + 40, 600)
	add_theme_stylebox_override("panel", UIKit.modal_box())
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var head := HBoxContainer.new()
	root.add_child(head)
	var t := UIKit.head("DAILY REGIME", 18, UIKit.AMBER)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(UIKit.button("Close", func(): hide(); closed.emit()))
	root.add_child(UIKit.wrap_label("Paint what each security level does, hour by hour. Left-drag paints with the selected activity, right-click picks one up. Changes apply immediately. Levels sharing the yard, canteen or showers at the same hour will mix, and the dangerous ones prey on the soft ones.", 12, UIKit.DIM))
	_palette = HBoxContainer.new()
	_palette.add_theme_constant_override("separation", 4)
	root.add_child(_palette)
	_desc = UIKit.label("", 12, UIKit.TEXT)
	root.add_child(_desc)
	_grid = Control.new()
	_grid.custom_minimum_size = Vector2(LEFT + CELL_W * 24 + 4, TOP + ROW_H * 3 + 6)
	_grid.mouse_filter = Control.MOUSE_FILTER_STOP
	_grid.draw.connect(_draw_grid)
	_grid.gui_input.connect(_grid_input)
	root.add_child(_grid)
	var presets := HBoxContainer.new()
	presets.add_theme_constant_override("separation", 6)
	root.add_child(presets)
	presets.add_child(UIKit.label("Presets:", 12, UIKit.DIM))
	for s in 3:
		var ob := OptionButton.new()
		ob.add_item("%s: choose..." % Data.SECURITY_NAMES[s])
		var ids: Array = Data.REGIME_PRESETS.keys()
		for k in ids:
			ob.add_item(Data.REGIME_PRESETS[k].name)
		ob.item_selected.connect(func(i): if i > 0: Game.apply_regime_preset(ids[i - 1], s); ob.select(0))
		ob.add_theme_font_size_override("font_size", 12)
		presets.add_child(ob)
	presets.add_child(UIKit.button("Copy Medium to all", func():
		for s2 in [0, 2]:
			Game.regime[s2] = Game.regime[1].duplicate()
		Game.regime_changed.emit()))
	presets.add_child(UIKit.button("Stagger levels", func(): Game.stagger_regime(), "Shift Minimum one hour earlier and Maximum one hour later so they don't share rooms."))
	_now = UIKit.label("", 12, UIKit.BLUE)
	root.add_child(_now)
	root.add_child(UIKit.label("Problems", 13, UIKit.AMBER))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)
	_warn = VBoxContainer.new()
	_warn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_warn)
	_build_palette()
	Game.regime_changed.connect(_on_changed)
	visibility_changed.connect(func(): if visible: _on_changed())

func _build_palette() -> void:
	UIKit.clear(_palette)
	for a in Data.REGIME_ORDER:
		var d: Dictionary = Data.REGIME_ACTS[a]
		var b := Button.new()
		b.text = d.name
		b.toggle_mode = true
		b.button_pressed = a == brush
		b.custom_minimum_size = Vector2(84, 30)
		b.add_theme_font_size_override("font_size", 12)
		var col: Color = d.color
		b.add_theme_stylebox_override("normal", UIKit.box(col.darkened(0.25), col.darkened(0.5), 3, 1, 4))
		b.add_theme_stylebox_override("hover", UIKit.box(col.darkened(0.1), col.lightened(0.2), 3, 1, 4))
		b.add_theme_stylebox_override("pressed", UIKit.box(col, Color(1, 1, 1), 3, 2, 4))
		b.tooltip_text = d.desc
		b.pressed.connect(func(): brush = a; _build_palette(); _desc.text = "%s: %s" % [d.name, d.desc])
		_palette.add_child(b)

func _on_changed() -> void:
	_grid.queue_redraw()
	UIKit.clear(_warn)
	var w: Array = Game.regime_warnings()
	if w.is_empty():
		_warn.add_child(UIKit.label("No problems found. Watch the morning report to see how it plays out.", 12, UIKit.GREEN))
	for line in w:
		_warn.add_child(UIKit.label("•  " + String(line), 12, UIKit.RED if String(line).contains("Predators") or String(line).contains("meal") else UIKit.AMBER))

func _process(_d: float) -> void:
	if not visible:
		return
	var h := int(Game.tod / 60.0)
	var sig := "%d" % h
	if sig != _sig:
		_sig = sig
		_grid.queue_redraw()
		var parts := []
		for s in 3:
			parts.append("%s: %s" % [Data.SECURITY_NAMES[s], Data.REGIME_ACTS[Game.regime_act(s, h)].name])
		_now.text = "Now %02d:00   " % h + "   ".join(parts)

func _cell_at(pos: Vector2) -> Vector2i:
	var col := floori((pos.x - LEFT) / CELL_W)
	var row := floori((pos.y - TOP) / ROW_H)
	if col < 0 or col >= 24 or row < 0 or row >= 3:
		return Vector2i(-1, -1)
	return Vector2i(col, row)

func _grid_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var c := _cell_at(e.position)
		if e.button_index == MOUSE_BUTTON_LEFT:
			_painting = e.pressed
			if e.pressed and c.x >= 0:
				Game.set_regime_slot(c.y, c.x, brush)
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and c.x >= 0:
			brush = Game.regime_act(c.y, c.x)
			_build_palette()
	elif e is InputEventMouseMotion:
		var c2 := _cell_at(e.position)
		if _painting and c2.x >= 0 and Game.regime_act(c2.y, c2.x) != brush:
			Game.set_regime_slot(c2.y, c2.x, brush)
		if c2.x >= 0:
			var a: String = Game.regime_act(c2.y, c2.x)
			_desc.text = "%s  %02d:00  %s: %s" % [Data.SECURITY_NAMES[c2.y], c2.x, Data.REGIME_ACTS[a].name, Data.REGIME_ACTS[a].desc]

func paint(sec: int, hour: int, act: String) -> void:
	## Used by tests and keyboard shortcuts.
	Game.set_regime_slot(sec, hour, act)

func _draw_grid() -> void:
	var f := _grid.get_theme_default_font()
	for h in 24:
		var x := LEFT + h * CELL_W
		_grid.draw_string(f, Vector2(x + 4, TOP - 8), "%02d" % h, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UIKit.DIM)
	for s in 3:
		var y := TOP + s * ROW_H
		_grid.draw_rect(Rect2(0, y + 2, LEFT - 8, ROW_H - 4), UIKit.sec_color(s).darkened(0.55))
		_grid.draw_string(f, Vector2(8, y + ROW_H * 0.5 + 5), Data.SECURITY_NAMES[s], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UIKit.TEXT)
		for h in 24:
			var a: String = Game.regime_act(s, h)
			var d: Dictionary = Data.REGIME_ACTS[a]
			var r := Rect2(LEFT + h * CELL_W + 1, y + 2, CELL_W - 2, ROW_H - 4)
			_grid.draw_rect(r, d.color)
			_grid.draw_string(f, r.position + Vector2(5, ROW_H * 0.5 + 2), d.short, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
	# mixing markers: two or more levels in the same shared room at the same hour
	for h in 24:
		for act in ["yard", "eat", "shower", "free"]:
			var n := 0
			for s in 3:
				if Game.regime_act(s, h) == act:
					n += 1
			if n >= 2:
				_grid.draw_rect(Rect2(LEFT + h * CELL_W + 1, TOP + ROW_H * 3 + 1, CELL_W - 2, 4), UIKit.RED)
	var now := Game.tod / 60.0
	var nx := LEFT + now * CELL_W
	_grid.draw_line(Vector2(nx, TOP - 4), Vector2(nx, TOP + ROW_H * 3 + 2), Color(1, 1, 1), 2.0)
