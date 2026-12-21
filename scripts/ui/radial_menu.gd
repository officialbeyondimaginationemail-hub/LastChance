class_name RadialMenu
extends Control
## A pie / radial menu. Point the mouse at a wedge and click (or release the key that opened it).
## Items: [{"id": String, "label": String, "icon": String, "color": Color (opt), "disabled": bool (opt), "hint": String (opt)}]

signal chosen(id: String)
signal closed

const R_OUT := 168.0
const R_IN := 54.0

var items: Array = []
var title := ""
var centre := Vector2.ZERO
var hovered := -1
var _last_mouse := Vector2.ZERO     # last pointer position seen in an input event
var _anim := 0.0
var _font: Font

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = ThemeDB.fallback_font
	hide()

func open(new_items: Array, at: Vector2, new_title := "") -> void:
	items = new_items
	title = new_title
	var vp := get_viewport_rect().size
	centre = at.clamp(Vector2(R_OUT + 20, R_OUT + 20), vp - Vector2(R_OUT + 20, R_OUT + 20))
	hovered = -1
	_last_mouse = centre
	_anim = 0.0
	show()
	move_to_front()
	set_process(true)

func is_open() -> bool:
	return visible

func close() -> void:
	if visible:
		hide()
		set_process(false)
		closed.emit()

## Choose the wedge under the mouse (used when the opening key is released). Returns true if something ran.
func commit() -> bool:
	_update_hover(_last_mouse)
	if hovered >= 0 and not items[hovered].get("disabled", false):
		var id: String = items[hovered].id
		hide()
		set_process(false)
		chosen.emit(id)      # chosen first, so listeners still know which wheel this was
		closed.emit()
		return true
	close()
	return false

func _process(delta: float) -> void:
	_anim = minf(1.0, _anim + delta * 9.0)
	queue_redraw()

func _update_hover(m: Vector2) -> void:
	var v := m - centre
	if v.length() < R_IN * 0.8 or items.is_empty():
		hovered = -1
		return
	var n := items.size()
	var a := fposmod(atan2(v.y, v.x) + PI * 0.5 + PI / n, TAU)
	hovered = int(a / (TAU / n)) % n

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_last_mouse = event.position
		_update_hover(event.position)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_last_mouse = event.position
			_update_hover(event.position)
			if hovered >= 0:
				commit()
			else:
				close()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			close()
		accept_event()

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func _draw() -> void:
	if items.is_empty():
		return
	var e := _anim * (2.0 - _anim)
	var ro := R_OUT * (0.75 + 0.25 * e)
	var ri := R_IN
	var n := items.size()
	var step := TAU / n
	draw_circle(centre, ro + 10, Color(0, 0, 0, 0.35 * e))
	for i in n:
		var it: Dictionary = items[i]
		var a0 := -PI * 0.5 - step * 0.5 + i * step + 0.012
		var a1 := a0 + step - 0.024
		var dis: bool = it.get("disabled", false)
		var accent: Color = it.get("color", Color(0.96, 0.67, 0.22))
		var bg := Color(0.09, 0.1, 0.13, 0.94 * e)
		if i == hovered:
			bg = Color(accent.r * 0.45, accent.g * 0.45, accent.b * 0.45, 0.97 * e) if not dis else Color(0.2, 0.08, 0.08, 0.95 * e)
		var pts := PackedVector2Array()
		var segs := 14
		for k in segs + 1:
			var a := lerpf(a0, a1, float(k) / segs)
			pts.append(centre + Vector2(cos(a), sin(a)) * (ro + (6.0 if i == hovered else 0.0)))
		for k in range(segs, -1, -1):
			var a2 := lerpf(a0, a1, float(k) / segs)
			pts.append(centre + Vector2(cos(a2), sin(a2)) * ri)
		draw_colored_polygon(pts, bg)
		var border := pts.duplicate()
		border.append(pts[0])
		draw_polyline(border, Color(accent, (0.95 if i == hovered else 0.35) * e), 2.0 if i == hovered else 1.0)
		var mid := (a0 + a1) * 0.5
		var ic := centre + Vector2(cos(mid), sin(mid)) * (ri + ro) * 0.5
		var icol := Color(0.45, 0.46, 0.5) if dis else (accent if i == hovered else Color(0.86, 0.88, 0.92))
		RadialIcons.draw(self, String(it.get("icon", "")), ic + Vector2(0, -9), 34.0, Color(icol, e))
		_text(String(it.label), ic + Vector2(0, 22), 12, Color(icol, e))
	# centre disc: title + hovered label / hint
	draw_circle(centre, ri - 4, Color(0.06, 0.065, 0.085, 0.96 * e))
	draw_arc(centre, ri - 4, 0, TAU, 40, Color(0.96, 0.67, 0.22, 0.6 * e), 1.5)
	var line1 := title
	var line2 := ""
	if hovered >= 0:
		line1 = String(items[hovered].label)
		line2 = String(items[hovered].get("hint", ""))
		if items[hovered].get("disabled", false) and line2 == "":
			line2 = "unavailable"
	_text(line1, centre + Vector2(0, -2), 13, Color(1, 0.85, 0.5, e))
	if line2 != "":
		_wrap(line2, centre + Vector2(0, 14), 10, Color(0.75, 0.77, 0.82, e), ri * 1.7)

func _text(s: String, pos: Vector2, size: int, col: Color) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(_font, pos - Vector2(w * 0.5, -size * 0.35) + Vector2(1, 1), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, col.a * 0.8))
	draw_string(_font, pos - Vector2(w * 0.5, -size * 0.35), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _wrap(s: String, pos: Vector2, size: int, col: Color, width: float) -> void:
	var words := s.split(" ")
	var line := ""
	var y := pos.y
	for wd in words:
		var cand := (line + " " + wd).strip_edges()
		if _font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width and line != "":
			_text(line, Vector2(pos.x, y), size, col)
			y += size + 2
			line = wd
		else:
			line = cand
	if line != "":
		_text(line, Vector2(pos.x, y), size, col)
