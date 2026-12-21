class_name LineChart
extends Control
## A small, clean line chart: one or more series over days, with gridlines, min/max labels and a hover readout.

var title := ""
var series: Array = []        # [{"name", "color", "values": Array[float]}]
var days: Array = []          # x labels (day numbers)
var fmt := "%.0f"
var y_min_zero := true
var _hover := -1

func _ready() -> void:
	custom_minimum_size = Vector2(300, 150)
	mouse_filter = Control.MOUSE_FILTER_PASS

func set_data(t: String, d: Array, s: Array, f := "%.0f") -> void:
	title = t
	days = d
	series = s
	fmt = f
	queue_redraw()

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and days.size() > 1:
		var r := _plot_rect()
		var i := roundi((e.position.x - r.position.x) / r.size.x * (days.size() - 1))
		_hover = clampi(i, 0, days.size() - 1) if r.grow(6).has_point(e.position) else -1
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = -1
		queue_redraw()

func _plot_rect() -> Rect2:
	return Rect2(Vector2(44, 26), size - Vector2(56, 46))

func _draw() -> void:
	var f := UIKit.head_font()
	var bf := UIKit.body_font()
	draw_style_box(UIKit.box(UIKit.BG2, UIKit.LINE, 8, 1), Rect2(Vector2.ZERO, size))
	draw_string(f, Vector2(12, 18), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UIKit.AMBER)
	var r := _plot_rect()
	if days.size() < 2 or series.is_empty():
		draw_string(bf, r.position + Vector2(0, r.size.y * 0.5), "Not enough days yet. Check back tomorrow.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UIKit.DIM)
		return
	var lo := INF
	var hi := -INF
	for s in series:
		for v in s.values:
			lo = minf(lo, float(v))
			hi = maxf(hi, float(v))
	if y_min_zero:
		lo = minf(lo, 0.0)
	if hi - lo < 1e-3:
		hi = lo + 1.0
	var pad := (hi - lo) * 0.08
	hi += pad
	if not y_min_zero:
		lo -= pad
	for g in 5:
		var y := r.position.y + r.size.y * g / 4.0
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(1, 1, 1, 0.05), 1.0)
		var val := hi - (hi - lo) * g / 4.0
		draw_string(bf, Vector2(4, y + 4), fmt % val, HORIZONTAL_ALIGNMENT_RIGHT, 36, 10, UIKit.DIM)
	var n := days.size()
	for s in series:
		var pts := PackedVector2Array()
		var vals: Array = s.values
		for i in vals.size():
			pts.append(Vector2(r.position.x + r.size.x * i / float(n - 1), r.end.y - (float(vals[i]) - lo) / (hi - lo) * r.size.y))
		if pts.size() >= 2:
			var fill := pts.duplicate()
			fill.append(Vector2(pts[pts.size() - 1].x, r.end.y))
			fill.append(Vector2(pts[0].x, r.end.y))
			if series.size() == 1:
				draw_colored_polygon(fill, Color(s.color, 0.12))
			draw_polyline(pts, s.color, 2.0, true)
	draw_string(bf, Vector2(r.position.x, size.y - 6), "day %d" % int(days[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UIKit.DIM)
	draw_string(bf, Vector2(r.end.x - 40, size.y - 6), "day %d" % int(days[n - 1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UIKit.DIM)
	var lx := size.x - 12.0
	for k in range(series.size() - 1, -1, -1):
		var s2: Dictionary = series[k]
		var w := bf.get_string_size(s2.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		lx -= w
		draw_string(bf, Vector2(lx, 18), s2.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, s2.color)
		lx -= 14.0
	if _hover >= 0:
		var x := r.position.x + r.size.x * _hover / float(n - 1)
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(1, 1, 1, 0.3), 1.0)
		var txt := "day %d" % int(days[_hover])
		for s3 in series:
			txt += "   %s %s" % [s3.name, fmt % float(s3.values[_hover])]
		var tw := bf.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12
		var bx := clampf(x - tw * 0.5, 2.0, size.x - tw - 2.0)
		draw_style_box(UIKit.box(Color(0.02, 0.03, 0.04, 0.95), UIKit.LINE, 4, 1), Rect2(bx, r.position.y - 2, tw, 18))
		draw_string(bf, Vector2(bx + 6, r.position.y + 11), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UIKit.TEXT)
