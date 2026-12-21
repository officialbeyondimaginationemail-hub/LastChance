class_name UIKit
extends RefCounted
## Design system: dark glass panels, amber accent, Bahnschrift headings + Segoe UI body (system fonts, nothing
## bundled), vector icons, and small widget factories. Everything in the UI is built from these.

const BG := Color(0.055, 0.07, 0.09, 0.94)        # panels
const BG2 := Color(0.085, 0.105, 0.135, 0.97)     # cards, popups
const BG3 := Color(0.13, 0.155, 0.195, 1.0)       # buttons, inputs
const LINE := Color(0.18, 0.22, 0.28)
const TEXT := Color(0.89, 0.91, 0.94)
const DIM := Color(0.55, 0.6, 0.68)
const AMBER := Color(0.97, 0.68, 0.24)
const RED := Color(0.95, 0.36, 0.36)
const GREEN := Color(0.33, 0.84, 0.56)
const BLUE := Color(0.38, 0.68, 0.98)
const CYAN := Color(0.35, 0.85, 0.9)
const SHADOW := Color(0, 0, 0, 0.45)

static var _body: Font = null
static var _head: Font = null
static var _mono: Font = null

static func body_font() -> Font:
	if _body == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "Sans-Serif"])
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		f.hinting = TextServer.HINTING_LIGHT
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		_body = f
	return _body

static func head_font() -> Font:
	if _head == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Sans-Serif"])
		f.font_weight = 600
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		var v := FontVariation.new()
		v.base_font = f
		v.spacing_glyph = 1
		_head = v
	return _head

static func mono_font() -> Font:
	if _mono == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Consolas", "Monospace"])
		f.font_weight = 500
		_mono = f
	return _mono

static func box(bg: Color, border: Color = LINE, radius := 6, bw := 1, pad := 0.0, shadow := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	if pad > 0.0:
		s.set_content_margin_all(pad)
	if shadow > 0:
		s.shadow_size = shadow
		s.shadow_color = SHADOW
		s.shadow_offset = Vector2(0, 3)
	return s

static func modal_box(pad := 16.0) -> StyleBoxFlat:
	## Big windows and dialogs: rounded card, amber top edge, deep shadow.
	var s := box(BG2, LINE, 12, 1, pad, 18)
	s.border_width_top = 3
	s.border_color = AMBER
	return s

static func btn_box(bg: Color, border: Color, bw := 1) -> StyleBoxFlat:
	var s := box(bg, border, 6, bw)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	return s

static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = body_font()
	t.set_default_font_size(13)
	# buttons
	t.set_stylebox("normal", "Button", btn_box(BG3, LINE))
	t.set_stylebox("hover", "Button", btn_box(Color(0.17, 0.2, 0.25), Color(0.36, 0.42, 0.5)))
	t.set_stylebox("pressed", "Button", btn_box(Color(0.3, 0.21, 0.07), AMBER))
	t.set_stylebox("hover_pressed", "Button", btn_box(Color(0.36, 0.25, 0.08), AMBER))
	t.set_stylebox("disabled", "Button", btn_box(Color(0.08, 0.095, 0.115), Color(0.13, 0.15, 0.18)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_pressed_color", "Button", AMBER)
	t.set_color("font_hover_pressed_color", "Button", AMBER.lightened(0.2))
	t.set_color("font_disabled_color", "Button", Color(0.34, 0.37, 0.42))
	# panels / labels
	t.set_stylebox("panel", "PanelContainer", box(BG, LINE, 8, 1, 10, 10))
	t.set_stylebox("panel", "Panel", box(BG, LINE, 8, 1, 0, 10))
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("normal_font", "RichTextLabel", body_font())
	# inputs
	t.set_stylebox("normal", "LineEdit", btn_box(Color(0.04, 0.05, 0.065), LINE))
	t.set_stylebox("focus", "LineEdit", btn_box(Color(0.04, 0.05, 0.065), AMBER))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", AMBER)
	t.set_stylebox("normal", "OptionButton", btn_box(BG3, LINE))
	t.set_stylebox("hover", "OptionButton", btn_box(Color(0.17, 0.2, 0.25), Color(0.36, 0.42, 0.5)))
	t.set_stylebox("pressed", "OptionButton", btn_box(Color(0.17, 0.2, 0.25), AMBER))
	t.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_stylebox("panel", "PopupMenu", box(BG2, LINE, 6, 1, 6, 8))
	t.set_stylebox("hover", "PopupMenu", box(Color(0.3, 0.21, 0.07), AMBER, 4, 0, 3))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color(1, 1, 1))
	# progress bars
	t.set_stylebox("background", "ProgressBar", box(Color(0.03, 0.04, 0.05), Color(0.14, 0.17, 0.21), 4, 1))
	t.set_stylebox("fill", "ProgressBar", box(AMBER, AMBER, 4, 0))
	# tree
	t.set_stylebox("panel", "Tree", box(Color(0.035, 0.045, 0.06), LINE, 6, 1, 2))
	t.set_stylebox("selected", "Tree", box(Color(0.3, 0.21, 0.07), AMBER, 4, 1))
	t.set_stylebox("selected_focus", "Tree", box(Color(0.3, 0.21, 0.07), AMBER, 4, 1))
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("title_button_normal", "Tree", box(BG3, LINE, 0, 1, 4))
	t.set_stylebox("title_button_hover", "Tree", box(Color(0.17, 0.2, 0.25), LINE, 0, 1, 4))
	t.set_color("font_color", "Tree", TEXT)
	t.set_color("title_button_color", "Tree", AMBER)
	t.set_font("title_button_font", "Tree", head_font())
	t.set_constant("v_separation", "Tree", 3)
	# scroll bars
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 4, 0))
	t.set_stylebox("grabber", "VScrollBar", box(Color(0.26, 0.3, 0.37), Color(0, 0, 0, 0), 4, 0))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(Color(0.4, 0.45, 0.54), Color(0, 0, 0, 0), 4, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(AMBER, AMBER, 4, 0))
	t.set_stylebox("scroll", "HScrollBar", box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 4, 0))
	t.set_stylebox("grabber", "HScrollBar", box(Color(0.26, 0.3, 0.37), Color(0, 0, 0, 0), 4, 0))
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.04, 0.05, 0.065, 0.98), Color(0.3, 0.35, 0.42), 6, 1, 8, 6))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("separator", "HSeparator", box(LINE, LINE, 0, 0))
	t.set_constant("separation", "HSeparator", 10)
	return t

# ------------------------------------------------------------------ widgets
static func label(text: String, size := 13, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

static func head(text: String, size := 14, color: Color = AMBER) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", head_font())
	return l

static func wrap_label(text: String, size := 12, color: Color = DIM) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(160, 0)
	return l

static func button(text: String, cb: Callable, tip := "", min_w := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if min_w > 0.0:
		b.custom_minimum_size.x = min_w
	b.pressed.connect(cb)
	b.pressed.connect(func(): Sfx.play("click", -10.0))
	return b

static func primary(text: String, cb: Callable, tip := "") -> Button:
	## The main action of a panel: solid amber.
	var b := button(text, cb, tip)
	b.add_theme_stylebox_override("normal", btn_box(AMBER.darkened(0.1), AMBER))
	b.add_theme_stylebox_override("hover", btn_box(AMBER, AMBER.lightened(0.3)))
	b.add_theme_stylebox_override("pressed", btn_box(AMBER.darkened(0.25), AMBER))
	b.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	b.add_theme_color_override("font_hover_color", Color(0.05, 0.04, 0.01))
	b.add_theme_color_override("font_pressed_color", Color(0.08, 0.06, 0.02))
	b.add_theme_font_override("font", head_font())
	b.custom_minimum_size.y = 34
	return b

static func danger(text: String, cb: Callable, tip := "") -> Button:
	var b := button(text, cb, tip)
	b.add_theme_stylebox_override("normal", btn_box(Color(0.25, 0.07, 0.07), RED.darkened(0.3)))
	b.add_theme_stylebox_override("hover", btn_box(Color(0.38, 0.09, 0.09), RED))
	b.add_theme_color_override("font_color", Color(1, 0.85, 0.85))
	return b

static func card(pad := 10.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(BG2, LINE, 8, 1, pad))
	return p

static func chip(text: String, col: Color, size := 11) -> Label:
	var l := label(text, size, col.lightened(0.25))
	var s := box(Color(col.r, col.g, col.b, 0.16), Color(col.r, col.g, col.b, 0.45), 9, 1)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	l.add_theme_stylebox_override("normal", s)
	return l

static func icon(name: String, col: Color = TEXT, px := 18.0) -> Control:
	var c := IconRect.new()
	c.icon = name
	c.color = col
	c.custom_minimum_size = Vector2(px, px)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func bar(value: float, color: Color = AMBER, h := 8.0) -> ProgressBar:
	var p := ProgressBar.new()
	p.min_value = 0.0
	p.max_value = 100.0
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(60, h)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("fill", box(color, color, 4, 0))
	return p

static func set_bar_color(p: ProgressBar, c: Color) -> void:
	p.add_theme_stylebox_override("fill", box(c, c, 4, 0))

static func sep(h := 6.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c

static func hline() -> HSeparator:
	var s := HSeparator.new()
	s.add_theme_stylebox_override("separator", box(LINE, LINE, 0, 0))
	return s

static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

static func money(v: float) -> String:
	var n := int(roundf(v))
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-$" if n < 0 else "$") + s + out

static func sec_color(level: int) -> Color:
	if level < 0:
		return DIM
	return Data.SECURITY_COLORS[clampi(level, 0, 2)]

static func mood_color(word: String) -> Color:
	match word:
		"Furious", "Terrified", "Hopeless": return RED
		"Miserable", "Tense": return AMBER
		_: return GREEN

static func sev_color(sev: int) -> Color:
	return RED if sev >= 3 else (AMBER if sev == 2 else BLUE)
