extends CanvasLayer
## Walk-mode HUD, built entirely in code (dark grey + amber).  Owned and driven by WalkWorld.

const AMBER := UIKit.AMBER
const PANEL_BG := Color(0.04, 0.05, 0.065, 0.88)
const TEXT := UIKit.TEXT
const DIM := UIKit.DIM
const RED := UIKit.RED
const GREEN := UIKit.GREEN

const KEYS_1 := "WASD move   SHIFT sprint   V camera   TAB 2D map   ESC mouse   F1 hide help"
const KEYS_2 := "LMB use item   RMB aim   E talk   HOLD E action wheel   HOLD Q weapon wheel   1-6 / scroll select   R reload"

class Hotbar extends Control:
	var slots: Array = []
	var current := ""
	var _font: Font = UIKit.body_font()
	func _draw() -> void:
		var n := slots.size()
		if n == 0:
			return
		var sw := 62.0
		var gap := 6.0
		var x0 := (size.x - (n * sw + (n - 1) * gap)) * 0.5
		for i in n:
			var sl: Dictionary = slots[i]
			var r := Rect2(x0 + i * (sw + gap), 0, sw, sw)
			var sel: bool = sl.id == current
			draw_style_box(UIKit.box(Color(0.04, 0.05, 0.065, 0.92 if sel else 0.75), UIKit.AMBER if sel else UIKit.LINE, 8, 2 if sel else 1), r)
			var col := UIKit.AMBER if sel else Color(0.85, 0.87, 0.9)
			if sl.get("empty", false):
				col = Color(0.5, 0.3, 0.3)
			RadialIcons.draw(self, String(sl.icon), r.get_center() + Vector2(0, -7), 30.0, col)
			draw_string(_font, r.position + Vector2(5, 13), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.6, 0.6))
			var lbl := String(sl.label)
			var lw := _font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_string(_font, Vector2(r.get_center().x - lw * 0.5, r.end.y - 6), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
			var cnt := String(sl.get("count", ""))
			if cnt != "":
				var cw := _font.get_string_size(cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				draw_string(_font, Vector2(r.end.x - cw - 4, r.position.y + 13), cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 0.85, 0.5))

class Crosshair extends Control:
	var col := Color(1, 1, 1, 0.85)
	var spread := 0.0
	func _draw() -> void:
		var c := size * 0.5
		var g := 5.0 + spread
		draw_circle(c, 1.6, col)
		for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			draw_line(c + d * g, c + d * (g + 6.0), Color(0, 0, 0, 0.6), 4.0)
			draw_line(c + d * g, c + d * (g + 6.0), col, 2.0)

var root: Control
var _tag_clock: Label
var _tag_rating: Label
var _tag_note: Label
var _tag_view: Label
var _hp_bar: ProgressBar
var _hp_label: Label
var _hp_fill: StyleBoxFlat
var _riot: PanelContainer
var _legend: PanelContainer
var _toasts: VBoxContainer
var _prompt: PanelContainer
var _p_name: Label
var _p_chip: ColorRect
var _p_sec: Label
var _p_info: Label
var _p_keys: Label
var _fire: Label
var _cross: Crosshair
var _flash: ColorRect
var _vignette: TextureRect
var _dead: Control
var _dead_label: Label
var _mouse_hint: Label
var _toast_items: Array = []
var _t := 0.0
var _flash_a := 0.0
var _vig_a := 0.0
var _hp := 100.0
var _riot_on := false
var _legend_on := true
var hotbar: Hotbar
var wheel: RadialMenu
var _equip_label: Label

func _init() -> void:
	layer = 10
	root = Control.new()
	root.theme = UIKit.make_theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build()
	hotbar = Hotbar.new()
	hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hotbar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hotbar.offset_left = -300
	hotbar.offset_right = 300
	hotbar.offset_top = -138
	hotbar.offset_bottom = -76
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hotbar)
	_equip_label = _lbl("", 15, AMBER)
	_equip_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_equip_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_equip_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_equip_label.offset_right = -18
	_equip_label.offset_bottom = -16
	_equip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(_equip_label)
	wheel = RadialMenu.new()
	root.add_child(wheel)

# ------------------------------------------------------------------ builders
func _style(border := AMBER, left_bar := 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_color = UIKit.LINE
	sb.border_width_left = left_bar
	if left_bar > 1:
		sb.border_color = border
	sb.set_corner_radius_all(8)
	sb.shadow_size = 8
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb

func _panel(border := AMBER, left_bar := 3) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style(border, left_bar))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

func _lbl(text: String, size := 15, col := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _build() -> void:
	# ---- top-left tag
	var tag := _panel()
	tag.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 12)
	root.add_child(tag)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 1)
	tag.add_child(tv)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 10)
	tv.add_child(th)
	th.add_child(_lbl("WALK MODE", 17, AMBER))
	_tag_view = _lbl("3RD PERSON", 12, DIM)
	_tag_view.size_flags_vertical = Control.SIZE_SHRINK_END
	th.add_child(_tag_view)
	_tag_clock = _lbl("Day 1  06:00", 15)
	tv.add_child(_tag_clock)
	_tag_rating = _lbl("Rating 70.0", 14)
	tv.add_child(_tag_rating)
	_tag_note = _lbl("Sim x1", 12, DIM)
	tv.add_child(_tag_note)

	# ---- bottom-left health
	var hp := _panel(RED)
	hp.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)
	hp.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(hp)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 3)
	hp.add_child(hv)
	_hp_label = _lbl("WARDEN  100", 13, TEXT)
	hv.add_child(_hp_label)
	_hp_bar = ProgressBar.new()
	_hp_bar.min_value = 0.0
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(240, 14)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.04, 0.05, 0.9)
	bg.set_corner_radius_all(5)
	_hp_fill = StyleBoxFlat.new()
	_hp_fill.bg_color = GREEN
	_hp_fill.set_corner_radius_all(5)
	_hp_bar.add_theme_stylebox_override("background", bg)
	_hp_bar.add_theme_stylebox_override("fill", _hp_fill)
	hv.add_child(_hp_bar)

	# ---- riot banner
	_riot = _panel(RED, 1)
	_riot.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 14)
	_riot.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_riot.add_child(_lbl("!!  RIOT IN PROGRESS  !!", 22, RED))
	_riot.visible = false
	root.add_child(_riot)

	# ---- legend
	_legend = _panel(Color(0.4, 0.4, 0.4), 1)
	_legend.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 10)
	_legend.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_legend.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_legend)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 1)
	_legend.add_child(lv)
	var l1 := _lbl(KEYS_1, 12, DIM)
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_child(l1)
	var l2 := _lbl(KEYS_2, 12, TEXT)
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_child(l2)

	# ---- toasts
	_toasts = VBoxContainer.new()
	_toasts.add_theme_constant_override("separation", 4)
	_toasts.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toasts.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toasts.offset_bottom = -150
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)

	# ---- crosshair
	_cross = Crosshair.new()
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	_cross.custom_minimum_size = Vector2(60, 60)
	_cross.size = Vector2(60, 60)
	_cross.position = Vector2(-30, -30)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_cross)

	# ---- target prompt (right of crosshair)
	_prompt = _panel(AMBER)
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_END
	_prompt.grow_vertical = Control.GROW_DIRECTION_BOTH
	_prompt.offset_left = 44
	_prompt.offset_top = 8
	_prompt.visible = false
	root.add_child(_prompt)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 2)
	_prompt.add_child(pv)
	_p_name = _lbl("Name", 19, TEXT)
	pv.add_child(_p_name)
	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 6)
	pv.add_child(chip_row)
	_p_chip = ColorRect.new()
	_p_chip.custom_minimum_size = Vector2(12, 12)
	_p_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_p_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_row.add_child(_p_chip)
	_p_sec = _lbl("MEDIUM", 13, TEXT)
	chip_row.add_child(_p_sec)
	_p_info = _lbl("", 13, DIM)
	pv.add_child(_p_info)
	_p_keys = _lbl("", 12, AMBER)
	pv.add_child(_p_keys)

	_fire = _lbl("PRESS B AGAIN TO FIRE", 26, RED)
	_fire.set_anchors_preset(Control.PRESET_CENTER)
	_fire.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_fire.offset_top = 60
	_fire.visible = false
	root.add_child(_fire)

	# ---- screen effects
	var gt := GradientTexture2D.new()
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.55, 1.0])
	grad.colors = PackedColorArray([Color(0.7, 0.0, 0.0, 0.0), Color(0.7, 0.0, 0.0, 0.8)])
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 256
	gt.height = 256
	_vignette = TextureRect.new()
	_vignette.texture = gt
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	root.add_child(_vignette)

	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 1)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.modulate.a = 0.0
	root.add_child(_flash)

	_mouse_hint = _lbl("Mouse released - click the view to look around again", 14, AMBER)
	_mouse_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_mouse_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_mouse_hint.offset_top = 70
	_mouse_hint.visible = false
	root.add_child(_mouse_hint)

	_dead = Control.new()
	_dead.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dead.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dead.add_child(dim)
	_dead_label = _lbl("YOU ARE DEAD", 54, RED)
	_dead_label.set_anchors_preset(Control.PRESET_CENTER)
	_dead_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dead_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_dead_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dead.add_child(_dead_label)
	root.add_child(_dead)

# ------------------------------------------------------------------ API
func set_info(clock: String, rating: float, sim_speed: int, view_fp: bool) -> void:
	_tag_clock.text = clock
	_tag_rating.text = "Gov. Rating %.1f" % rating
	var rc := GREEN if rating >= 60.0 else (AMBER if rating >= 30.0 else RED)
	_tag_rating.add_theme_color_override("font_color", rc)
	_tag_note.text = "Sim x%d   walk 3.2 m/s  sprint 5.5" % sim_speed
	_tag_view.text = "1ST PERSON" if view_fp else "3RD PERSON"

func set_health(hp: float) -> void:
	_hp = hp
	_hp_bar.value = hp
	_hp_label.text = "WARDEN  %d" % int(ceil(hp))
	_hp_fill.bg_color = GREEN if hp >= 60.0 else (AMBER if hp >= 30.0 else RED)

func set_riot(active: bool) -> void:
	_riot_on = active
	_riot.visible = active

func set_target(info: Dictionary) -> void:
	if info.is_empty():
		_prompt.visible = false
		_cross.col = Color(1, 1, 1, 0.85)
		_cross.queue_redraw()
		_fire.visible = false
		return
	_prompt.visible = true
	_p_name.text = String(info.get("name", ""))
	if info.get("staff", false):
		_p_chip.visible = false
		_p_sec.text = String(info.get("title", "Staff"))
		_p_info.text = String(info.get("activity", ""))
		_p_keys.text = String(info.get("keys", ""))
		_cross.col = Color(0.6, 0.8, 1.0, 0.95)
	else:
		var sec := int(info.get("sec", -1))
		_p_chip.visible = true
		_p_chip.color = Data.SECURITY_COLORS[sec] if sec >= 0 and sec < Data.SECURITY_COLORS.size() else Color(0.5, 0.5, 0.5)
		_p_sec.text = (String(Data.SECURITY_NAMES[sec]) + " security") if sec >= 0 and sec < Data.SECURITY_NAMES.size() else "Unclassified"
		_p_sec.text += "   -   " + String(info.get("mood", ""))
		_p_info.text = "Doing: %s    Health: %d" % [String(info.get("activity", "")), int(info.get("hp", 100))]
		_p_keys.text = String(info.get("keys", ""))
		_cross.col = Color(1.0, 0.45, 0.2, 1.0)
	_cross.queue_redraw()

func set_fire_prompt(on: bool, text := "") -> void:
	_fire.visible = on
	if text != "":
		_fire.text = text

func set_equipment(slots: Array, current: String, label: String) -> void:
	hotbar.slots = slots
	hotbar.current = current
	hotbar.queue_redraw()
	_equip_label.text = label

func toast(text: String) -> void:
	var p := _panel(AMBER, 3)
	p.add_child(_lbl(text, 16, TEXT))
	_toasts.add_child(p)
	_toast_items.append({"node": p, "t": 0.0})
	while _toast_items.size() > 4:
		var old: Dictionary = _toast_items.pop_front()
		(old.node as Control).queue_free()

func flash_white(a: float) -> void:
	_flash_a = maxf(_flash_a, a)

func flash_red(a: float) -> void:
	_vig_a = maxf(_vig_a, a)

func set_dead(on: bool, text := "YOU ARE DEAD") -> void:
	if _dead.visible != on:
		_dead.visible = on
	if on:
		_dead_label.text = text

func toggle_legend() -> void:
	_legend_on = not _legend_on
	_legend.visible = _legend_on

func set_mouse_hint(on: bool) -> void:
	_mouse_hint.visible = on

func set_spread(v: float) -> void:
	_cross.spread = v
	_cross.queue_redraw()

func tick(dt: float) -> void:
	_t += dt
	# toasts fade out
	var i := _toast_items.size() - 1
	while i >= 0:
		var it: Dictionary = _toast_items[i]
		it.t += dt
		var life: float = it.t
		var node: Control = it.node
		if life > 3.0:
			node.modulate.a = clampf(1.0 - (life - 3.0) / 0.6, 0.0, 1.0)
			if life > 3.6:
				node.queue_free()
				_toast_items.remove_at(i)
		i -= 1
	# screen effects
	_flash_a = maxf(0.0, _flash_a - dt * 3.5)
	_flash.modulate.a = _flash_a
	_vig_a = maxf(0.0, _vig_a - dt * 1.6)
	var low := 0.0
	if _hp < 30.0 and _hp > 0.0:
		low = (0.5 + 0.5 * sin(_t * 5.0)) * 0.5
	_vignette.modulate.a = maxf(_vig_a, low)
	if _riot_on:
		_riot.modulate.a = 0.65 + 0.35 * sin(_t * 6.0)
	if _hp < 30.0:
		_hp_bar.modulate = Color(1, 1, 1, 0.6 + 0.4 * sin(_t * 8.0))
	else:
		_hp_bar.modulate = Color(1, 1, 1, 1)
