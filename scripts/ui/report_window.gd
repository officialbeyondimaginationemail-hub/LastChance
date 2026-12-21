class_name ReportWindow
extends PanelContainer
## Morning report + history graphs: what happened, what's wrong, what's coming, and the trends.

signal closed

var _left: VBoxContainer
var _charts: GridContainer
var _title: Label

func _ready() -> void:
	custom_minimum_size = Vector2(1180, 680)
	add_theme_stylebox_override("panel", UIKit.box(UIKit.BG2, UIKit.LINE, 10, 1, 16, 18))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	add_child(root)
	var head := HBoxContainer.new()
	root.add_child(head)
	head.add_child(UIKit.icon("reports", UIKit.AMBER, 24))
	_title = UIKit.head("DAILY REPORT", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_child(UIKit.button("Close", func(): hide(); closed.emit()))
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)
	var lsc := ScrollContainer.new()
	lsc.custom_minimum_size.x = 400
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(lsc)
	_left = VBoxContainer.new()
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.add_theme_constant_override("separation", 8)
	lsc.add_child(_left)
	_charts = GridContainer.new()
	_charts.columns = 2
	_charts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_charts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_charts.add_theme_constant_override("h_separation", 10)
	_charts.add_theme_constant_override("v_separation", 10)
	body.add_child(_charts)
	visibility_changed.connect(func(): if visible: refresh())

func refresh() -> void:
	UIKit.clear(_left)
	UIKit.clear(_charts)
	var rep: Dictionary = Game.report
	_title.text = "DAILY REPORT  —  DAY %d" % int(rep.get("day", Game.day))
	if rep.is_empty():
		_left.add_child(UIKit.wrap_label("The first report arrives the morning after the prison opens.", 13, UIKit.DIM))
	else:
		var snap: Dictionary = rep.snap
		var kp := GridContainer.new()
		kp.columns = 3
		kp.add_theme_constant_override("h_separation", 8)
		kp.add_theme_constant_override("v_separation", 8)
		_left.add_child(kp)
		var prev_rating := float(Game.history[Game.history.size() - 2].rating) if Game.history.size() >= 2 else float(snap.rating)
		_kpi(kp, "Rating", "%d" % int(snap.rating), "%+.1f" % (float(snap.rating) - prev_rating), UIKit.GREEN if float(snap.rating) >= prev_rating else UIKit.RED)
		_kpi(kp, "Net money", UIKit.money(float(snap.net)), UIKit.money(float(snap.money)) + " total", UIKit.GREEN if float(snap.net) >= 0 else UIKit.RED)
		_kpi(kp, "Inmates", str(int(snap.pop)), "stress %d" % int(snap.stress), UIKit.TEXT)
		_kpi(kp, "Fights", str(int(snap.fights)), "%d deaths" % int(snap.deaths), UIKit.RED if int(snap.fights) > 3 else UIKit.TEXT)
		_kpi(kp, "Escapes", str(int(snap.escapes)), "", UIKit.RED if int(snap.escapes) > 0 else UIKit.TEXT)
		_kpi(kp, "Programs", str(int(snap.passed)), "%d reoffended" % int(snap.reoffended), UIKit.GREEN)
		_section("TOP PROBLEMS")
		var probs: Array = Game.problems().slice(0, 6)
		if probs.is_empty():
			_left.add_child(UIKit.label("Nothing urgent. Keep it that way.", 12, UIKit.GREEN))
		for pr in probs:
			var c := UIKit.card(8)
			var v := VBoxContainer.new()
			c.add_child(v)
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 6)
			v.add_child(h)
			h.add_child(UIKit.icon("alert", UIKit.sev_color(int(pr.sev)), 16))
			var t := UIKit.label(String(pr.text), 13, UIKit.TEXT)
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(t)
			v.add_child(UIKit.wrap_label(String(pr.fix), 11, UIKit.DIM))
			_left.add_child(c)
		_section("RATING CHANGES")
		var parts: Array = rep.get("rating_parts", [])
		if parts.is_empty():
			_left.add_child(UIKit.label("No change.", 12, UIKit.DIM))
		for e in parts:
			var d: float = e[1]
			_left.add_child(UIKit.label("%+.1f   %s" % [d, e[0]], 12, UIKit.GREEN if d >= 0 else UIKit.RED))
		_section("MONEY YESTERDAY")
		var m: Dictionary = rep.get("money", {})
		for k in [["gov", "Government pay"], ["labor", "Labor & commissary"], ["wages", "Wages"], ["food", "Food"], ["hiring", "Hiring"], ["built", "Construction"], ["other", "Other"]]:
			var val := float(m.get(k[0], 0.0))
			if absf(val) >= 0.5:
				_left.add_child(_row(k[1], UIKit.money(val), UIKit.GREEN if val >= 0 else UIKit.RED))
		_left.add_child(_row("Utilities & fuel", UIKit.money(-float(m.get("utilities", 0.0))), UIKit.RED))
		_section("COMING UP")
		var up: Array = Game.events.upcoming()
		if up.is_empty():
			_left.add_child(UIKit.label("Nothing scheduled.", 12, UIKit.DIM))
		for e in up:
			_left.add_child(_row("Day %d" % int(e.day), String(e.text), UIKit.AMBER))
	_build_charts()

func _section(t: String) -> void:
	_left.add_child(UIKit.sep(4))
	_left.add_child(UIKit.head(t, 13))

func _row(k: String, v: String, col: Color) -> HBoxContainer:
	var h := HBoxContainer.new()
	var kl := UIKit.label(k, 12, UIKit.DIM)
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(kl)
	h.add_child(UIKit.label(v, 12, col))
	return h

func _kpi(parent: Node, k: String, v: String, sub: String, col: Color) -> void:
	var c := UIKit.card(8)
	c.custom_minimum_size = Vector2(118, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	c.add_child(vb)
	vb.add_child(UIKit.label(k.to_upper(), 10, UIKit.DIM))
	var big := UIKit.head(v, 20, col)
	vb.add_child(big)
	vb.add_child(UIKit.label(sub, 10, UIKit.DIM))
	parent.add_child(c)

func _build_charts() -> void:
	var h: Array = Game.history
	var days := h.map(func(s): return int(s.day))
	var mk := func(title: String, series: Array, f := "%.0f", zero := true) -> void:
		var ch := LineChart.new()
		ch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ch.y_min_zero = zero
		_charts.add_child(ch)
		ch.set_data(title, days, series, f)
	mk.call("Government rating", [{"name": "rating", "color": UIKit.GREEN, "values": h.map(func(s): return float(s.rating))}])
	mk.call("Money", [{"name": "cash", "color": UIKit.AMBER, "values": h.map(func(s): return float(s.money))}], "$%.0f", false)
	mk.call("Population & fights", [{"name": "inmates", "color": UIKit.BLUE, "values": h.map(func(s): return float(s.pop))},
		{"name": "fights", "color": UIKit.RED, "values": h.map(func(s): return float(s.fights))}])
	mk.call("Stress", [{"name": "avg stress", "color": UIKit.RED, "values": h.map(func(s): return float(s.stress))}])
	mk.call("Needs (avg)", [{"name": "hunger", "color": UIKit.GREEN, "values": h.map(func(s): return float(s.needs.hunger))},
		{"name": "sleep", "color": UIKit.BLUE, "values": h.map(func(s): return float(s.needs.sleep))},
		{"name": "hygiene", "color": UIKit.CYAN, "values": h.map(func(s): return float(s.needs.hygiene))},
		{"name": "fun", "color": UIKit.AMBER, "values": h.map(func(s): return float(s.needs.fun))}])
	mk.call("Rehabilitation", [{"name": "passed", "color": UIKit.GREEN, "values": h.map(func(s): return float(s.passed))},
		{"name": "reoffended", "color": UIKit.RED, "values": h.map(func(s): return float(s.reoffended))}])
