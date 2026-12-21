class_name MapView
extends Node2D
## The 2D pixel-art management view. Draws the whole prison procedurally and handles tool input.

signal agent_clicked(agent)
signal tile_clicked(tile: Vector2i)
signal status(text: String)
signal context_requested(agent, tile: Vector2i, screen_pos: Vector2)

const TS := 16
const ZOOM_MIN := 0.7
const ZOOM_MAX := 5.0

var cam := Camera2D.new()
var tool := "select"          # select, clear, build_obj, wall, door, floor, demolish, room, cancel
var tool_arg := {}
var overlay := ""             # "", rooms, gangs, stress
var selected: Agent = null
var hover := Vector2i(-1, -1)
var active := true:
	set(v):
		active = v
		visible = v
		set_process(v)
		set_process_unhandled_input(v)
		cam.enabled = v

var _dragging := false
var _drag_a := Vector2i(-1, -1)
var _panning := false
var _t := 0.0
var _font: Font
var _room_centres := {}
var _centres_version := -1
var _c := {}
var _door_anim := {}          # Vector2i -> 0 (shut) .. 1 (open), eased toward the sim's open flag

func _ready() -> void:
	_font = ThemeDB.fallback_font
	add_child(cam)
	cam.zoom = Vector2(2, 2)
	cam.make_current()
	_init_colors()
	center_on_prison()

func _init_colors() -> void:
	var T := PrisonMap.T
	_c = {
		T.GRASS: Color(0.21, 0.35, 0.18), T.DIRT: Color(0.40, 0.30, 0.20), T.CONCRETE: Color(0.50, 0.50, 0.53),
		T.FLOOR: Color(0.56, 0.56, 0.58), T.CELLFLOOR: Color(0.44, 0.42, 0.42), T.TILEF: Color(0.72, 0.74, 0.77),
		T.WALL: Color(0.26, 0.27, 0.33), T.WALL_DMG: Color(0.27, 0.25, 0.28), T.DOOR: Color(0.56, 0.56, 0.58),
		T.FENCE: Color(0.21, 0.35, 0.18), T.GATE: Color(0.21, 0.35, 0.18), T.PATH: Color(0.58, 0.50, 0.36),
	}

func center_on_prison() -> void:
	if Game.map != null:
		# the left HUD panel covers ~370px, so nudge the camera so the prison sits in the visible area
		cam.position = Vector2(Game.map.L(20, 16)) * TS - Vector2(190.0 / cam.zoom.x, 0.0)

func focus_tile(t: Vector2i) -> void:
	cam.position = (Vector2(t) + Vector2(0.5, 0.5)) * TS

# ------------------------------------------------------------------ input
func _typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit

func _process(delta: float) -> void:
	_t += delta
	if not _typing():
		var d := Vector2.ZERO
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): d.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): d.x += 1
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): d.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): d.y += 1
		if d != Vector2.ZERO:
			cam.position += d.normalized() * 520.0 / cam.zoom.x * delta
	var lim := Vector2(PrisonMap.W, PrisonMap.H) * TS
	cam.position = cam.position.clamp(Vector2(160, 120), lim - Vector2(160, 120))
	hover = _mouse_tile()
	if Game.map != null:
		for p in Game.map.doors:
			var target := 1.0 if bool(Game.map.doors[p].open) else 0.0
			_door_anim[p] = move_toward(float(_door_anim.get(p, target)), target, delta * 2.6)
	queue_redraw()

func _mouse_tile() -> Vector2i:
	var m := get_global_mouse_position()
	return Vector2i(floori(m.x / TS), floori(m.y / TS))

func set_tool(t: String, arg := {}) -> void:
	tool = t
	tool_arg = arg
	_dragging = false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					cam.zoom = (cam.zoom * 1.15).clamp(Vector2(ZOOM_MIN, ZOOM_MIN), Vector2(ZOOM_MAX, ZOOM_MAX))
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					cam.zoom = (cam.zoom / 1.15).clamp(Vector2(ZOOM_MIN, ZOOM_MIN), Vector2(ZOOM_MAX, ZOOM_MAX))
			MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_press(mb.position)
				else:
					_release(mb.position)
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					if tool != "select":
						set_tool("select")
						status.emit("Tool cancelled.")
					else:
						var world := _screen_to_world(mb.position)
						var t := Vector2i(floori(world.x / TS), floori(world.y / TS))
						context_requested.emit(_agent_at(world), t, mb.position)
	elif event is InputEventMouseMotion and _panning:
		cam.position -= (event as InputEventMouseMotion).relative / cam.zoom.x

func _screen_to_world(p: Vector2) -> Vector2:
	return get_canvas_transform().affine_inverse() * p

func _press(screen_pos: Vector2) -> void:
	var world := _screen_to_world(screen_pos)
	hover = Vector2i(floori(world.x / TS), floori(world.y / TS))
	if tool == "select":
		var a := _agent_at(world)
		selected = a
		agent_clicked.emit(a)
		tile_clicked.emit(hover)
		return
	_dragging = true
	_drag_a = hover

func _release(screen_pos: Vector2) -> void:
	if not _dragging:
		return
	var world := _screen_to_world(screen_pos)
	hover = Vector2i(floori(world.x / TS), floori(world.y / TS))
	_dragging = false
	_apply(_drag_a, hover)

func _agent_at(world: Vector2) -> Agent:
	var best: Agent = null
	var bd := 0.85
	var tp := world / TS
	var lists := [Game.prisoners.values(), Game.staff.values(), Game.squatters]
	for lst in lists:
		for a in lst:
			if a.gone or a.kind == "rat":
				continue
			var d: float = a.pos.distance_to(tp + Vector2(0, 0.35))
			if d < bd:
				bd = d
				best = a
	return best

# ------------------------------------------------------------------ tools
func _rect(a: Vector2i, b: Vector2i) -> Rect2i:
	return Rect2i(Vector2i(mini(a.x, b.x), mini(a.y, b.y)), Vector2i(absi(a.x - b.x) + 1, absi(a.y - b.y) + 1))

func tool_tiles(a: Vector2i, b: Vector2i) -> Array:
	var out := []
	var r := _rect(a, b)
	match tool:
		"wall":
			if Input.is_key_pressed(KEY_SHIFT):
				for x in range(r.position.x, r.end.x):
					out.append(Vector2i(x, r.position.y))
					if r.size.y > 1:
						out.append(Vector2i(x, r.end.y - 1))
				for y in range(r.position.y + 1, r.end.y - 1):
					out.append(Vector2i(r.position.x, y))
					if r.size.x > 1:
						out.append(Vector2i(r.end.x - 1, y))
			elif absi(a.x - b.x) >= absi(a.y - b.y):
				for x in range(r.position.x, r.end.x):
					out.append(Vector2i(x, a.y))
			else:
				for y in range(r.position.y, r.end.y):
					out.append(Vector2i(a.x, y))
		"door":
			out.append(b)
		_:
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					out.append(Vector2i(x, y))
	return out

func _apply(a: Vector2i, b: Vector2i) -> void:
	var ok := 0
	var first_err := ""
	if tool == "room":
		var err := Game.designate_room(tool_arg.room, a, b, int(tool_arg.get("sec", 0)))
		status.emit(err if err != "" else "%s designated." % Data.ROOMS[tool_arg.room].name)
		return
	for p in tool_tiles(a, b):
		var err := ""
		match tool:
			"clear":
				err = _clear_at(p)
			"build_obj":
				err = Game.add_job("build_obj", p, tool_arg)
			"wall":
				err = Game.add_job("build_tile", p, {"tile": PrisonMap.T.WALL})
			"door":
				err = Game.add_job("build_tile", p, {"tile": PrisonMap.T.DOOR})
			"floor":
				err = Game.add_job("build_tile", p, {"tile": int(tool_arg.get("tile", PrisonMap.T.FLOOR))})
			"demolish":
				err = Game.add_job("demolish", p)
				if err == "Nothing to demolish.":
					err = ""
			"cancel":
				pass
		if err == "":
			ok += 1
		elif first_err == "":
			first_err = err
	if tool == "cancel":
		var n := Game.cancel_jobs_in_rect(_rect(a, b))
		status.emit("%d jobs cancelled and refunded." % n)
		return
	if ok == 0 and first_err != "" and not (tool == "clear" and first_err == "Nothing to clear there."):
		status.emit(first_err)
	elif tool == "clear" and ok == 0:
		status.emit("Nothing to clear, repair or evict there.")
	elif ok > 0:
		status.emit("%d job%s queued." % [ok, "" if ok == 1 else "s"])

func _clear_at(p: Vector2i) -> String:
	var did := false
	var err := ""
	if Game.map.objects.has(p) and Data.OBJECTS.get(Game.map.objects[p].type, {}).get("junk", false):
		err = Game.add_job("clear", p)
		did = did or err == ""
	if Game.map.get_t(p) == PrisonMap.T.WALL_DMG:
		err = Game.add_job("repair_wall", p)
		did = did or err == ""
	if Game.map.tunnels.has(p) and not Game.flags.get("tunnel_sealed", false):
		err = Game.add_job("seal", p)
		did = did or err == ""
	var tl := []
	for a in Game.squatters:
		if not a.gone and a.tile() == p:
			tl.append(a)
	for pr in Game.prisoners.values():
		if pr.leftover and not pr.gone and pr.tile() == p:
			tl.append(pr)
	for a in tl:
		var exists := false
		for j in Game.jobs:
			if j.type == "evict" and int(j.data.target) == a.id:
				exists = true
		if not exists:
			Game.add_job("evict", a.tile(), {"target": a.id})
			did = true
	if did:
		return ""
	return err if err != "" else "Nothing to clear there."

# ------------------------------------------------------------------ drawing
func _view_rect() -> Rect2i:
	var vp := get_viewport_rect().size / cam.zoom
	var tl := cam.position - vp / 2.0
	return Rect2i(floori(tl.x / TS) - 1, floori(tl.y / TS) - 1, ceili(vp.x / TS) + 3, ceili(vp.y / TS) + 3)

func _h(x: int, y: int, s := 0) -> float:
	return float(((x * 73856093) ^ (y * 19349663) ^ (s * 83492791)) & 0xffff) / 65535.0

func _draw() -> void:
	if Game.map == null:
		return
	var mp: PrisonMap = Game.map
	var v := _view_rect()
	for y in range(maxi(0, v.position.y), mini(PrisonMap.H, v.end.y)):
		for x in range(maxi(0, v.position.x), mini(PrisonMap.W, v.end.x)):
			_draw_tile(mp, x, y)
	for y in range(maxi(0, v.position.y), mini(PrisonMap.H, v.end.y)):
		for x in range(maxi(0, v.position.x), mini(PrisonMap.W, v.end.x)):
			var p := Vector2i(x, y)
			if mp.objects.has(p):
				var ot: String = mp.objects[p].type
				_draw_object(ot, p)
				if Game.logi.shed.has(ot) or (Game.logi.supply <= 0.0 and Logistics.POWER_DRAW.get(ot, 0.0) > 0.0):
					_draw_unpowered(Vector2(p) * TS)
	if Game.logi.dark and Game.phase == "open":
		for r in mp.rooms.values():
			if r.type in ["yard", "deliveries"]:
				continue
			for t in r.tiles:
				if v.has_point(t):
					draw_rect(Rect2(Vector2(t) * TS, Vector2(TS, TS)), Color(0.02, 0.02, 0.06, 0.45))
	_draw_truck(mp)
	if overlay == "rooms":
		_draw_room_overlay(mp, v)
	elif overlay == "danger":
		_draw_danger(v)
	elif overlay == "security":
		_draw_security(mp, v)
	elif overlay == "power":
		_draw_power(mp, v)
	elif overlay == "needs":
		_draw_needs(mp, v)
	_draw_jobs()
	_draw_agents()
	_draw_secrets(mp)
	_draw_build_guide(mp, v)
	_draw_room_labels(mp, v)
	_draw_tool_preview()
	_draw_owned_border(mp)

func _draw_danger(v: Rect2i) -> void:
	## Recent fights as a heat map (fades over three days).
	draw_rect(Rect2(Vector2(v.position) * TS, Vector2(v.size) * TS), Color(0, 0, 0, 0.35))
	for f in Brain.fight_log:
		var age: float = Game.total_min - float(f.t)
		if age > 4320.0:
			continue
		var k := 1.0 - age / 4320.0
		var c: Vector2 = f.pos * TS
		for i in 4:
			draw_circle(c, TS * (3.2 - i * 0.7), Color(1.0, 0.25 + i * 0.12, 0.1, 0.07 * k + i * 0.03 * k))

func _draw_security(mp: PrisonMap, v: Rect2i) -> void:
	## Green: within sight of a guard. Blue: watched by a monitored camera. Red: rooms with inmates nobody sees.
	draw_rect(Rect2(Vector2(v.position) * TS, Vector2(v.size) * TS), Color(0, 0, 0, 0.35))
	var guards: Array = Game.guards().filter(func(g): return g.available())
	var mon: bool = Brain.monitoring()
	var cams: Array = Brain.camera_tiles()
	var occupied := {}
	for p in Game.prisoners.values():
		if p.alive and not p.gone:
			var r: Dictionary = mp.room_at(p.tile())
			if not r.is_empty():
				occupied[r.id] = true
	for y in range(maxi(0, v.position.y), mini(PrisonMap.H, v.end.y)):
		for x in range(maxi(0, v.position.x), mini(PrisonMap.W, v.end.x)):
			var t := Vector2i(x, y)
			if mp.tile_solid(mp.get_t(t)) or not mp.is_owned(t):
				continue
			var c := Vector2(t) + Vector2(0.5, 0.5)
			var g := false
			for gd in guards:
				if gd.pos.distance_squared_to(c) < 64.0:
					g = true
					break
			var cam := false
			if not g and mon:
				for cp in cams:
					if cp.distance_squared_to(c) < 42.0:
						cam = true
						break
			var col := Color(0, 0, 0, 0)
			if g:
				col = Color(0.3, 0.95, 0.45, 0.22)
			elif cam:
				col = Color(0.35, 0.65, 1.0, 0.22)
			else:
				var r2: Dictionary = mp.room_at(t)
				if not r2.is_empty() and occupied.has(r2.id) and r2.type != "cell":
					col = Color(1.0, 0.25, 0.2, 0.2)
			if col.a > 0.0:
				draw_rect(Rect2(Vector2(t) * TS, Vector2(TS, TS)), col)
	for cp in cams:
		draw_arc(cp * TS, 6.5 * TS, 0, TAU, 40, Color(0.4, 0.7, 1.0, 0.5 if mon else 0.18), 1.0)
	for gd in guards:
		draw_circle(gd.pos * TS, 3.0, Color(0.3, 1.0, 0.5))

func _draw_power(mp: PrisonMap, v: Rect2i) -> void:
	draw_rect(Rect2(Vector2(v.position) * TS, Vector2(v.size) * TS), Color(0, 0, 0, 0.45))
	var lg: Logistics = Game.logi
	for r in mp.rooms.values():
		if r.type in ["yard", "deliveries"]:
			continue
		var lit := not lg.dark and lg.supply > 0.0
		for t in r.tiles:
			if v.has_point(t):
				draw_rect(Rect2(Vector2(t) * TS, Vector2(TS, TS)), Color(1.0, 0.86, 0.35, 0.12) if lit else Color(0.4, 0.1, 0.1, 0.25))
	for p in mp.find_object("generator"):
		var c := (Vector2(p) + Vector2(0.5, -0.4)) * TS
		var ok := not lg.broken.has(p)
		_pill("%s %d kW" % ["GEN" if ok else "BROKEN", int(Logistics.GEN_OUTPUT) if ok else 0], c, 11, Color(1, 0.9, 0.5) if ok else Color(1, 0.5, 0.45), Color(0.05, 0.05, 0.03, 0.9))
	for p in mp.objects:
		var d: float = float(Logistics.POWER_DRAW.get(mp.objects[p].type, 0.0))
		if d > 0.0 and v.has_point(p):
			var off: bool = lg.shed.has(mp.objects[p].type) or lg.supply <= 0.0
			draw_circle((Vector2(p) + Vector2(0.5, 0.5)) * TS, 2.5, Color(1, 0.3, 0.25) if off else Color(1, 0.85, 0.3))

func _draw_needs(mp: PrisonMap, v: Rect2i) -> void:
	## Rooms shaded by the stress of the inmates in them, labelled with the weakest need.
	draw_rect(Rect2(Vector2(v.position) * TS, Vector2(v.size) * TS), Color(0, 0, 0, 0.3))
	var per := {}
	for p in Game.prisoners.values():
		if not p.alive or p.gone:
			continue
		var r: Dictionary = mp.room_at(p.tile())
		if r.is_empty():
			continue
		if not per.has(r.id):
			per[r.id] = []
		per[r.id].append(p)
	_refresh_centres(mp)
	for rid in per:
		var r: Dictionary = mp.rooms[rid]
		var ps: Array = per[rid]
		var st := 0.0
		var needs := {}
		for p in ps:
			st += p.stress()
			for n in Prisoner.NEEDS:
				needs[n] = float(needs.get(n, 0.0)) + float(p.needs[n])
		st /= ps.size()
		var k := clampf(st / 70.0, 0.0, 1.0)
		var col := Color(0.3, 0.9, 0.45).lerp(Color(1.0, 0.25, 0.2), k)
		for t in r.tiles:
			if v.has_point(t):
				draw_rect(Rect2(Vector2(t) * TS, Vector2(TS, TS)), Color(col, 0.28))
		var worst := ""
		var wv := 999.0
		for n in needs:
			var a: float = needs[n] / ps.size()
			if a < wv:
				wv = a
				worst = n
		if r.type != "cell" or cam.zoom.x >= 2.0:
			_pill("%s %d" % [worst.to_upper(), int(wv)], _room_centres[rid] * TS + Vector2(0, 22.0 / cam.zoom.x), 10, col.lightened(0.3), Color(0.03, 0.03, 0.04, 0.9))

func _draw_unpowered(px: Vector2) -> void:
	var blink := 0.5 + 0.5 * sin(_t * 5.0)
	draw_circle(px + Vector2(13, 3), 3.2, Color(0.15, 0.02, 0.02, 0.85))
	draw_polyline(PackedVector2Array([px + Vector2(14, 0.8), px + Vector2(12.3, 3.2), px + Vector2(13.8, 3.2), px + Vector2(12, 5.4)]), Color(1, 0.35 + 0.4 * blink, 0.2), 1.0)

func _draw_truck(mp: PrisonMap) -> void:
	## The supply truck parked outside the gate while it unloads.
	var lg: Logistics = Game.logi
	if lg.truck_until < Game.total_min:
		return
	var left := lg.truck_until - Game.total_min
	var gate := Vector2(mp.L(6, 31)) * TS
	var drive := clampf((90.0 - left) / 10.0, 0.0, 1.0) * clampf(left / 10.0, 0.0, 1.0)   # rolls in, waits, rolls out
	var pos := gate + Vector2(-8.0, 26.0 + (1.0 - drive) * 60.0)
	draw_rect(Rect2(pos + Vector2(2, 3), Vector2(28, 44)), Color(0, 0, 0, 0.25))
	draw_rect(Rect2(pos, Vector2(30, 32)), Color(0.86, 0.86, 0.82))
	draw_rect(Rect2(pos, Vector2(30, 32)), Color(0.45, 0.45, 0.42), false, 1.0)
	draw_rect(Rect2(pos + Vector2(2, 33), Vector2(26, 12)), Color(0.2, 0.42, 0.62))
	draw_rect(Rect2(pos + Vector2(5, 38), Vector2(20, 5)), Color(0.55, 0.75, 0.9))
	_text("SUPPLIES", pos + Vector2(15, 18), 6, Color(0.25, 0.3, 0.35), true)

func _draw_tile(mp: PrisonMap, x: int, y: int) -> void:
	var T := PrisonMap.T
	var t := mp.get_t(Vector2i(x, y))
	var px := Vector2(x * TS, y * TS)
	var n := _h(x, y)
	var base: Color = _c[t]
	var shade := (n - 0.5) * 0.06
	var col := Color(base.r + shade, base.g + shade, base.b + shade)
	var tile_rect := Rect2(px, Vector2(TS, TS))
	var outside := not mp.owned.has_point(Vector2i(x, y))
	if outside:
		col = col.darkened(0.35)
	draw_rect(tile_rect, col)
	match t:
		T.GRASS:
			if n > 0.55:
				draw_rect(Rect2(px + Vector2(int(n * 40) % 12, int(n * 90) % 12), Vector2(1, 2)), col.lightened(0.18))
			if n < 0.2:
				draw_rect(Rect2(px + Vector2(int(n * 300) % 13, int(n * 500) % 13), Vector2(2, 1)), col.darkened(0.2))
		T.DIRT:
			if n > 0.5:
				draw_rect(Rect2(px + Vector2(int(n * 70) % 12, int(n * 130) % 12), Vector2(2, 2)), col.darkened(0.15))
		T.PATH:
			if n > 0.4:
				draw_rect(Rect2(px + Vector2(int(n * 70) % 12, int(n * 130) % 12), Vector2(2, 1)), col.lightened(0.12))
		T.TILEF:
			if (x + y) % 2 == 0:
				draw_rect(tile_rect, Color(1, 1, 1, 0.07))
			draw_rect(Rect2(px, Vector2(TS, 1)), Color(0, 0, 0, 0.06))
			draw_rect(Rect2(px, Vector2(1, TS)), Color(0, 0, 0, 0.06))
		T.CONCRETE, T.FLOOR, T.CELLFLOOR:
			if n > 0.7:
				draw_rect(Rect2(px + Vector2(int(n * 90) % 13, int(n * 190) % 13), Vector2(2, 1)), col.darkened(0.12))
		T.WALL, T.WALL_DMG:
			var up := mp.get_t(Vector2i(x, y - 1))
			var dn := mp.get_t(Vector2i(x, y + 1))
			if up != T.WALL and up != T.WALL_DMG:
				draw_rect(Rect2(px, Vector2(TS, 2)), col.lightened(0.35))
			if dn != T.WALL and dn != T.WALL_DMG:
				draw_rect(Rect2(px + Vector2(0, TS - 4), Vector2(TS, 4)), col.darkened(0.35))
				draw_rect(Rect2(px + Vector2(0, TS - 4), Vector2(TS, 1)), col.lightened(0.15))
			draw_rect(Rect2(px + Vector2(0, 2), Vector2(1, TS - 4)), col.lightened(0.08))
			if t == T.WALL_DMG:
				var crack := Color(0.07, 0.06, 0.08)
				draw_line(px + Vector2(3, 1), px + Vector2(7, 6), crack, 1.0)
				draw_line(px + Vector2(7, 6), px + Vector2(5, 10), crack, 1.0)
				draw_line(px + Vector2(7, 6), px + Vector2(12, 8), crack, 1.0)
				draw_rect(Rect2(px + Vector2(10, 11), Vector2(3, 2)), Color(0.4, 0.38, 0.4))
				draw_rect(Rect2(px + Vector2(2, 12), Vector2(2, 2)), Color(0.4, 0.38, 0.4))
		T.DOOR:
			_draw_door(mp, Vector2i(x, y), px)
		T.FENCE:
			var wire := Color(0.62, 0.65, 0.7, 0.9)
			for i in range(0, TS, 4):
				draw_line(px + Vector2(i, 0), px + Vector2(i + 4, TS), Color(wire, 0.55), 1.0)
				draw_line(px + Vector2(i + 4, 0), px + Vector2(i, TS), Color(wire, 0.55), 1.0)
			draw_rect(Rect2(px + Vector2(7, 0), Vector2(2, TS)), Color(0.35, 0.37, 0.42))
			draw_rect(Rect2(px + Vector2(0, 0), Vector2(TS, 2)), wire)
		T.GATE:
			draw_rect(Rect2(px + Vector2(0, 5), Vector2(TS, 7)), Color(0.28, 0.3, 0.36))
			for i in range(1, TS, 3):
				draw_rect(Rect2(px + Vector2(i, 6), Vector2(1, 5)), Color(0.7, 0.72, 0.78))
			draw_rect(Rect2(px + Vector2(0, 4), Vector2(2, 9)), Color(0.9, 0.7, 0.2))
			draw_rect(Rect2(px + Vector2(TS - 2, 4), Vector2(2, 9)), Color(0.9, 0.7, 0.2))
	# room tint + grime on indoor floors
	if t in PrisonMap.INDOOR:
		var rid := mp.room_of[mp.idx(Vector2i(x, y))]
		if rid != 0 and mp.rooms.has(rid):
			var rc: Color = Data.ROOMS[mp.rooms[rid].type].color
			draw_rect(tile_rect, Color(rc, 0.08))
		var d: float = mp.dirt[mp.idx(Vector2i(x, y))]
		if d > 0.25:
			draw_rect(tile_rect, Color(0.12, 0.08, 0.04, minf(0.5, d * 0.4)))
			if _h(x, y, 3) < d * 0.5:
				draw_rect(Rect2(px + Vector2(int(n * 55) % 12, int(n * 99) % 12), Vector2(3, 2)), Color(0.1, 0.07, 0.03, 0.6))

func _draw_door(mp: PrisonMap, p: Vector2i, px: Vector2) -> void:
	var d: Dictionary = mp.doors.get(p, {"kind": "normal", "locked": false, "mode": "auto"})
	var o: float = _door_anim.get(p, 0.0)
	o = o * o * (3.0 - 2.0 * o)   # ease in/out
	var horiz := mp.tile_solid(mp.get_t(p + Vector2i.LEFT)) and mp.tile_solid(mp.get_t(p + Vector2i.RIGHT))
	var frame := Color(0.17, 0.18, 0.22)
	var bars: bool = d.kind == "cell" or d.kind == "solitary"
	# door frame stubs at both jambs
	if horiz:
		draw_rect(Rect2(px + Vector2(0, 5), Vector2(2, 6)), frame)
		draw_rect(Rect2(px + Vector2(TS - 2, 5), Vector2(2, 6)), frame)
	else:
		draw_rect(Rect2(px + Vector2(5, 0), Vector2(6, 2)), frame)
		draw_rect(Rect2(px + Vector2(5, TS - 2), Vector2(6, 2)), frame)
	if bars:
		# barred cell door slides into the wall
		var steel := Color(0.48, 0.5, 0.56)
		var span := (TS - 4) * (1.0 - o)
		if span > 0.5:
			if horiz:
				var r := Rect2(px + Vector2(2 + (TS - 4) * o, 6), Vector2(span, 4))
				draw_rect(r, Color(0.1, 0.1, 0.12, 0.55))
				var bx := r.position.x + 1.0
				while bx < r.end.x - 0.5:
					draw_rect(Rect2(Vector2(bx, r.position.y), Vector2(1, 4)), steel)
					bx += 2.5
				draw_rect(Rect2(r.position, Vector2(span, 1)), steel.lightened(0.2))
			else:
				var r2 := Rect2(px + Vector2(6, 2 + (TS - 4) * o), Vector2(4, span))
				draw_rect(r2, Color(0.1, 0.1, 0.12, 0.55))
				var by := r2.position.y + 1.0
				while by < r2.end.y - 0.5:
					draw_rect(Rect2(Vector2(r2.position.x, by), Vector2(4, 1)), steel)
					by += 2.5
				draw_rect(Rect2(r2.position, Vector2(1, span)), steel.lightened(0.2))
	else:
		# steel door swings on a hinge
		var leaf := Color(0.34, 0.45, 0.62) if d.kind != "staff" else Color(0.55, 0.42, 0.22)
		var a := o * PI * 0.5
		var hinge: Vector2
		var tip: Vector2
		if horiz:
			hinge = px + Vector2(2, 8)
			tip = hinge + Vector2(cos(a), -sin(a)) * (TS - 4)
		else:
			hinge = px + Vector2(8, 2)
			tip = hinge + Vector2(sin(a), cos(a)) * (TS - 4)
		draw_line(hinge, tip, leaf.darkened(0.35), 4.0)
		draw_line(hinge, tip, leaf, 2.0)
		draw_circle(hinge, 1.2, frame)
		if o < 0.2:
			draw_rect(Rect2(hinge.lerp(tip, 0.75) - Vector2(1, 1), Vector2(2, 2)), Color(0.9, 0.8, 0.3))
	if bool(d.locked) and cam.zoom.x >= 1.1:
		var lc := Color(0.95, 0.25, 0.2) if d.mode == "locked" else Color(1.0, 0.62, 0.15)
		var c := px + Vector2(TS - 5, 3)
		draw_arc(c + Vector2(0, -0.5), 1.6, PI, TAU, 6, lc, 1.0)
		draw_rect(Rect2(c + Vector2(-2, 0), Vector2(4, 3)), lc)

var land_preview := Rect2i()

func _draw_owned_border(mp: PrisonMap) -> void:
	var o := mp.owned
	draw_rect(Rect2(Vector2(o.position) * TS, Vector2(o.size) * TS), Color(1, 0.8, 0.3, 0.25), false, 1.0)
	if land_preview.size.x > 0:
		var pr := Rect2(Vector2(land_preview.position) * TS, Vector2(land_preview.size) * TS)
		draw_rect(pr, Color(0.3, 0.9, 0.5, 0.16 + 0.08 * sin(_t * 4.0)))
		draw_rect(pr, Color(0.4, 1.0, 0.6, 0.9), false, 2.0)
		_pill("FOR SALE  %s" % UIKit.money(land_preview.size.x * land_preview.size.y * PrisonMap.PLOT_PRICE), pr.get_center(), 14, Color(0.8, 1, 0.85), Color(0.02, 0.08, 0.04, 0.9))

func _refresh_centres(mp: PrisonMap) -> void:
	if _centres_version != mp.version:
		_centres_version = mp.version
		_room_centres.clear()
		for rid in mp.rooms:
			var r: Dictionary = mp.rooms[rid]
			var cc := Vector2.ZERO
			for tt in r.tiles:
				cc += Vector2(tt) + Vector2(0.5, 0.5)
			_room_centres[rid] = cc / maxf(1.0, r.tiles.size())

func _pill(text: String, at: Vector2, px: float, col: Color, bg: Color, centred := true) -> void:
	## Text drawn at a fixed on-screen size (crisp at any zoom). `at` is in world space; `px` in screen pixels.
	var z := cam.zoom.x
	var fs := int(px)
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var h := fs * 1.3
	draw_set_transform(at, 0.0, Vector2(1.0 / z, 1.0 / z))
	var x0 := -w * 0.5 if centred else 0.0
	draw_rect(Rect2(Vector2(x0 - 5, -h * 0.5), Vector2(w + 10, h)), bg)
	draw_string(_font, Vector2(x0, fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_room_labels(mp: PrisonMap, v: Rect2i) -> void:
	## Every room is named on the map, with what it still needs (or READY). Cells only when zoomed in enough to fit.
	_refresh_centres(mp)
	var z := cam.zoom.x
	var line := 17.0 / z
	for rid in mp.rooms:
		var r: Dictionary = mp.rooms[rid]
		if r.type == "corridor":
			continue
		var is_cell: bool = r.type == "cell"
		if is_cell and z < 2.0:
			continue
		var c: Vector2 = _room_centres[rid] * TS
		if not v.has_point(Vector2i(c / TS)):
			continue
		var rc: Color = Data.ROOMS[r.type].color
		var bg := Color(rc.darkened(0.6), 0.85)
		var missing := mp.room_missing(r)
		if is_cell:
			var tag: String = Data.SECURITY_NAMES[r.security].substr(0, 3).to_upper()
			_pill("CELL " + tag, c - Vector2(0, line * 0.5), 11, Color(1, 1, 1), bg)
			var y := line * 0.5
			for n in missing:
				_pill("+ " + String(Data.OBJECTS[n].name), c + Vector2(0, y), 10, Color(1, 0.78, 0.35), Color(0.12, 0.06, 0.02, 0.85))
				y += line * 0.95
			continue
		_pill(Data.ROOMS[r.type].name.to_upper(), c - Vector2(0, line * 0.55), 13, Color(1, 1, 1), bg)
		if not missing.is_empty():
			var need := "needs " + ", ".join(missing.map(func(n): return Data.OBJECTS[n].name))
			_pill(need, c + Vector2(0, line * 0.55), 11, Color(1, 0.78, 0.35), Color(0.12, 0.06, 0.02, 0.85))
		elif not Data.ROOMS[r.type].need.is_empty():
			_pill("ready", c + Vector2(0, line * 0.55), 11, Color(0.5, 0.95, 0.6), Color(0.03, 0.1, 0.05, 0.85))

func _draw_build_guide(mp: PrisonMap, v: Rect2i) -> void:
	## While placing an object: rooms that want it glow green (brighter where it is still missing).
	if tool != "build_obj":
		return
	var obj: String = tool_arg.get("obj", "")
	var targets: Array = Data.OBJECT_ROOMS.get(obj, [])
	if Game.phase != "open":
		targets = targets.filter(func(rt): return Data.ROOMS[rt].need.has(obj))
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	for rid in mp.rooms:
		var r: Dictionary = mp.rooms[rid]
		if not targets.has(r.type):
			continue
		var needs_it: bool = mp.room_missing(r).has(obj)
		var a := (0.22 + 0.18 * pulse) if needs_it else 0.1
		for tt in r.tiles:
			if v.has_point(tt):
				draw_rect(Rect2(Vector2(tt) * TS, Vector2(TS, TS)), Color(0.3, 1.0, 0.45, a))
		_refresh_centres(mp)

func _draw_room_overlay(mp: PrisonMap, v: Rect2i) -> void:
	if _centres_version != mp.version:
		_centres_version = mp.version
		_room_centres.clear()
		for rid in mp.rooms:
			var r: Dictionary = mp.rooms[rid]
			var cc := Vector2.ZERO
			for tt in r.tiles:
				cc += Vector2(tt) + Vector2(0.5, 0.5)
			_room_centres[rid] = cc / maxf(1.0, r.tiles.size())
	for rid in mp.rooms:
		var r: Dictionary = mp.rooms[rid]
		var rc: Color = Data.ROOMS[r.type].color
		var ok := mp.room_functional(r)
		for tt in r.tiles:
			if v.has_point(tt):
				draw_rect(Rect2(Vector2(tt) * TS, Vector2(TS, TS)), Color(rc, 0.32))
		if not ok:
			for tt in r.tiles:
				if v.has_point(tt) and (tt.x + tt.y) % 2 == 0:
					draw_rect(Rect2(Vector2(tt) * TS + Vector2(6, 6), Vector2(4, 4)), Color(1, 0.6, 0.3, 0.5))

func _draw_secrets(mp: PrisonMap) -> void:
	if Game.phase != "restoration":
		return
	for p in mp.tunnels:
		var tt: float = 0.5 + 0.5 * sin(_t * 4.0)
		draw_rect(Rect2(Vector2(p) * TS + Vector2(2, 2), Vector2(TS - 4, TS - 4)), Color(0.9, 0.2, 0.2, 0.15 + 0.25 * tt), false, 1.0)

# ------------------------------------------------------------------ objects (pixel icons)
func _draw_object(type: String, p: Vector2i) -> void:
	var px := Vector2(p) * TS
	var def: Dictionary = Data.OBJECTS.get(type, {})
	var junk: bool = def.get("junk", false)
	match type:
		"bed", "bed_rusty":
			var rusty := type == "bed_rusty"
			var frame := Color(0.35, 0.3, 0.28) if rusty else Color(0.3, 0.32, 0.4)
			draw_rect(Rect2(px + Vector2(1, 2), Vector2(14, 12)), frame)
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(12, 10)), Color(0.45, 0.28, 0.2) if rusty else Color(0.25, 0.4, 0.62))
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(4, 10)), Color(0.8, 0.78, 0.7) if not rusty else Color(0.5, 0.45, 0.38))
		"toilet", "toilet_broken":
			var br := type == "toilet_broken"
			draw_rect(Rect2(px + Vector2(4, 3), Vector2(8, 10)), Color(0.85, 0.87, 0.9) if not br else Color(0.55, 0.55, 0.55))
			draw_rect(Rect2(px + Vector2(5, 6), Vector2(6, 6)), Color(0.55, 0.7, 0.85) if not br else Color(0.2, 0.2, 0.2))
			if br:
				draw_line(px + Vector2(4, 4), px + Vector2(11, 12), Color(0.1, 0.1, 0.1), 1.0)
		"table":
			draw_rect(Rect2(px + Vector2(1, 3), Vector2(14, 10)), Color(0.4, 0.27, 0.15))
			draw_rect(Rect2(px + Vector2(1, 3), Vector2(14, 7)), Color(0.58, 0.4, 0.22))
			draw_rect(Rect2(px + Vector2(5, 5), Vector2(3, 2)), Color(0.85, 0.85, 0.8))
		"stove", "stove_broken":
			var dead := type == "stove_broken"
			draw_rect(Rect2(px + Vector2(1, 2), Vector2(14, 12)), Color(0.22, 0.22, 0.26) if not dead else Color(0.3, 0.2, 0.15))
			for q in [Vector2(4, 5), Vector2(11, 5), Vector2(4, 10), Vector2(11, 10)]:
				draw_circle(px + q, 2.0, Color(0.1, 0.1, 0.1))
				if not dead:
					draw_circle(px + q, 1.0, Color(0.9, 0.35, 0.15))
		"fridge":
			draw_rect(Rect2(px + Vector2(3, 1), Vector2(10, 14)), Color(0.82, 0.86, 0.9))
			draw_rect(Rect2(px + Vector2(3, 7), Vector2(10, 1)), Color(0.45, 0.5, 0.55))
			draw_rect(Rect2(px + Vector2(11, 3), Vector2(1, 3)), Color(0.3, 0.3, 0.35))
		"shower", "shower_broken":
			var sb := type == "shower_broken"
			draw_rect(Rect2(px + Vector2(7, 1), Vector2(2, 6)), Color(0.6, 0.62, 0.68) if not sb else Color(0.45, 0.28, 0.15))
			draw_rect(Rect2(px + Vector2(4, 1), Vector2(8, 2)), Color(0.7, 0.72, 0.78) if not sb else Color(0.5, 0.3, 0.15))
			if not sb:
				for q in [Vector2(5, 6), Vector2(8, 8), Vector2(11, 6), Vector2(7, 11), Vector2(10, 12)]:
					draw_rect(Rect2(px + q, Vector2(1, 2)), Color(0.45, 0.75, 1.0, 0.8))
		"desk":
			draw_rect(Rect2(px + Vector2(1, 4), Vector2(14, 9)), Color(0.45, 0.32, 0.22))
			draw_rect(Rect2(px + Vector2(1, 4), Vector2(14, 6)), Color(0.6, 0.44, 0.3))
			draw_rect(Rect2(px + Vector2(9, 2), Vector2(5, 4)), Color(0.12, 0.14, 0.18))
			draw_rect(Rect2(px + Vector2(10, 3), Vector2(3, 2)), Color(0.3, 0.7, 0.9))
		"workbench":
			draw_rect(Rect2(px + Vector2(0, 4), Vector2(16, 9)), Color(0.5, 0.36, 0.2))
			draw_rect(Rect2(px + Vector2(3, 6), Vector2(4, 2)), Color(0.7, 0.7, 0.75))
			draw_rect(Rect2(px + Vector2(10, 6), Vector2(3, 3)), Color(0.8, 0.3, 0.2))
		"laundry":
			draw_rect(Rect2(px + Vector2(2, 2), Vector2(12, 12)), Color(0.8, 0.83, 0.86))
			draw_circle(px + Vector2(8, 9), 4.0, Color(0.25, 0.35, 0.5))
			draw_circle(px + Vector2(8, 9), 2.5, Color(0.55, 0.75, 0.95))
		"weights":
			draw_rect(Rect2(px + Vector2(2, 7), Vector2(12, 2)), Color(0.55, 0.55, 0.6))
			draw_rect(Rect2(px + Vector2(1, 4), Vector2(3, 8)), Color(0.15, 0.15, 0.18))
			draw_rect(Rect2(px + Vector2(12, 4), Vector2(3, 8)), Color(0.15, 0.15, 0.18))
		"tv":
			draw_rect(Rect2(px + Vector2(1, 3), Vector2(14, 9)), Color(0.1, 0.1, 0.12))
			draw_rect(Rect2(px + Vector2(2, 4), Vector2(12, 7)), Color(0.25, 0.5, 0.8).lerp(Color(0.6, 0.8, 1.0), 0.5 + 0.5 * sin(_t * 3.0 + p.x)))
		"camera", "camera_broken":
			var cb := type == "camera_broken"
			draw_rect(Rect2(px + Vector2(4, 5), Vector2(8, 5)), Color(0.2, 0.2, 0.25))
			draw_rect(Rect2(px + Vector2(10, 6), Vector2(3, 3)), Color(0.1, 0.1, 0.12))
			draw_rect(Rect2(px + Vector2(5, 6), Vector2(2, 2)), Color(0.9, 0.15, 0.15) if (not cb and int(_t * 2.0) % 2 == 0) else Color(0.25, 0.1, 0.1))
		"phone":
			draw_rect(Rect2(px + Vector2(3, 3), Vector2(10, 10)), Color(0.4, 0.42, 0.48))
			draw_rect(Rect2(px + Vector2(4, 4), Vector2(8, 3)), Color(0.12, 0.12, 0.15))
			draw_rect(Rect2(px + Vector2(6, 9), Vector2(4, 2)), Color(0.8, 0.8, 0.8))
		"medbed":
			draw_rect(Rect2(px + Vector2(1, 2), Vector2(14, 12)), Color(0.82, 0.86, 0.9))
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(4, 10)), Color(1, 1, 1))
			draw_rect(Rect2(px + Vector2(10, 6), Vector2(4, 1)), Color(0.9, 0.2, 0.25))
			draw_rect(Rect2(px + Vector2(11.5, 4.5), Vector2(1, 4)), Color(0.9, 0.2, 0.25))
		"generator", "generator_broken":
			var gb := type == "generator_broken"
			draw_rect(Rect2(px + Vector2(0, 1), Vector2(16, 14)), Color(0.2, 0.4, 0.25) if not gb else Color(0.35, 0.22, 0.12))
			draw_rect(Rect2(px + Vector2(0, 11), Vector2(16, 4)), Color(0.9, 0.75, 0.2) if not gb else Color(0.5, 0.35, 0.1))
			draw_rect(Rect2(px + Vector2(3, 3), Vector2(10, 5)), Color(0.1, 0.12, 0.1))
			if not gb:
				draw_rect(Rect2(px + Vector2(4, 4), Vector2(int(4.0 + 4.0 * (0.5 + 0.5 * sin(_t * 8.0))), 3)), Color(0.4, 1.0, 0.5))
		"shelf":
			draw_rect(Rect2(px + Vector2(1, 1), Vector2(14, 5)), Color(0.45, 0.47, 0.52))
			draw_rect(Rect2(px + Vector2(1, 1), Vector2(1, 14)), Color(0.35, 0.37, 0.42))
			draw_rect(Rect2(px + Vector2(14, 1), Vector2(1, 14)), Color(0.35, 0.37, 0.42))
			for i in 3:
				draw_rect(Rect2(px + Vector2(2 + i * 4, 2), Vector2(3, 3)), Color(0.66, 0.5, 0.3))
		"crate":
			var meals := int(Game.logi.crates.get(p, 0))
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(12, 11)), Color(0.55, 0.4, 0.22))
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(12, 11)), Color(0.3, 0.2, 0.1), false, 1.0)
			draw_line(px + Vector2(2, 8), px + Vector2(14, 8), Color(0.3, 0.2, 0.1), 1.0)
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(12.0 * clampf(meals / 20.0, 0.0, 1.0), 2)), Color(0.5, 0.9, 0.4))
		"school_desk":
			draw_rect(Rect2(px + Vector2(3, 3), Vector2(10, 5)), Color(0.62, 0.48, 0.3))
			draw_rect(Rect2(px + Vector2(5, 9), Vector2(6, 4)), Color(0.3, 0.35, 0.45))
		"chalkboard":
			draw_rect(Rect2(px + Vector2(0, 2), Vector2(16, 7)), Color(0.4, 0.3, 0.2))
			draw_rect(Rect2(px + Vector2(1, 3), Vector2(14, 5)), Color(0.14, 0.3, 0.2))
			draw_line(px + Vector2(3, 5), px + Vector2(8, 5), Color(0.9, 0.9, 0.85, 0.7), 1.0)
		"cctv_console":
			draw_rect(Rect2(px + Vector2(0, 5), Vector2(16, 8)), Color(0.3, 0.3, 0.34))
			var on := Game.logi.powered("cctv_console")
			for i in 3:
				draw_rect(Rect2(px + Vector2(1 + i * 5, 1), Vector2(4, 4)), Color(0.3, 0.6, 0.9).lerp(Color(0.6, 0.85, 1.0), 0.5 + 0.5 * sin(_t * 2.0 + i)) if on else Color(0.08, 0.08, 0.1))
		"metal_detector":
			draw_rect(Rect2(px + Vector2(2, 1), Vector2(2, 14)), Color(0.75, 0.76, 0.8))
			draw_rect(Rect2(px + Vector2(12, 1), Vector2(2, 14)), Color(0.75, 0.76, 0.8))
			draw_rect(Rect2(px + Vector2(2, 1), Vector2(12, 2)), Color(0.6, 0.62, 0.68))
			draw_rect(Rect2(px + Vector2(7, 1.5), Vector2(2, 1)), Color(0.3, 1.0, 0.4) if Game.logi.powered("metal_detector") else Color(0.3, 0.2, 0.2))
		"bench":
			draw_rect(Rect2(px + Vector2(1, 6), Vector2(14, 4)), Color(0.45, 0.47, 0.5))
			draw_rect(Rect2(px + Vector2(2, 10), Vector2(1, 3)), Color(0.3, 0.3, 0.32))
			draw_rect(Rect2(px + Vector2(13, 10), Vector2(1, 3)), Color(0.3, 0.3, 0.32))
		"pool_table":
			draw_rect(Rect2(px + Vector2(0, 2), Vector2(16, 12)), Color(0.35, 0.2, 0.1))
			draw_rect(Rect2(px + Vector2(1.5, 3.5), Vector2(13, 9)), Color(0.12, 0.45, 0.25))
			draw_circle(px + Vector2(5, 7), 1.0, Color(1, 1, 1))
			draw_circle(px + Vector2(10, 9), 1.0, Color(0.9, 0.2, 0.2))
		"bookshelf":
			draw_rect(Rect2(px + Vector2(1, 1), Vector2(14, 14)), Color(0.38, 0.25, 0.14))
			var cols := [Color(0.8, 0.3, 0.3), Color(0.3, 0.5, 0.8), Color(0.8, 0.7, 0.3), Color(0.4, 0.7, 0.4)]
			for i in 6:
				draw_rect(Rect2(px + Vector2(2 + i * 2, 2), Vector2(1, 5)), cols[i % 4])
				draw_rect(Rect2(px + Vector2(2 + i * 2, 9), Vector2(1, 5)), cols[(i + 2) % 4])
		"crt":
			draw_rect(Rect2(px + Vector2(2, 3), Vector2(12, 10)), Color(0.5, 0.48, 0.4))
			draw_rect(Rect2(px + Vector2(4, 4), Vector2(8, 6)), Color(0.08, 0.15, 0.1))
			draw_line(px + Vector2(5, 6), px + Vector2(10, 8), Color(0.2, 0.5, 0.3), 1.0)
		"server":
			draw_rect(Rect2(px + Vector2(2, 1), Vector2(12, 14)), Color(0.18, 0.2, 0.25))
			for i in 4:
				draw_rect(Rect2(px + Vector2(3, 2 + i * 3), Vector2(10, 2)), Color(0.28, 0.3, 0.36))
				draw_rect(Rect2(px + Vector2(4, 2.5 + i * 3), Vector2(1, 1)), Color(0.9, 0.2, 0.2) if i % 2 == 0 else Color(0.3, 0.4, 0.3))
		"debris":
			draw_rect(Rect2(px + Vector2(2, 8), Vector2(6, 5)), Color(0.42, 0.4, 0.38))
			draw_rect(Rect2(px + Vector2(7, 5), Vector2(6, 8)), Color(0.5, 0.47, 0.43))
			draw_rect(Rect2(px + Vector2(5, 3), Vector2(4, 4)), Color(0.33, 0.3, 0.3))
			draw_line(px + Vector2(1, 14), px + Vector2(14, 4), Color(0.3, 0.2, 0.12), 1.0)
		"rat_nest":
			draw_circle(px + Vector2(8, 9), 5.0, Color(0.4, 0.3, 0.2))
			draw_circle(px + Vector2(6, 8), 2.0, Color(0.3, 0.22, 0.15))
			draw_rect(Rect2(px + Vector2(9, 7), Vector2(1, 1)), Color(0.9, 0.2, 0.2))
			draw_rect(Rect2(px + Vector2(11, 8), Vector2(1, 1)), Color(0.9, 0.2, 0.2))
		_:
			draw_rect(Rect2(px + Vector2(3, 3), Vector2(10, 10)), Color(0.6, 0.3, 0.6))
	if junk and Game.phase == "restoration":
		var a := 0.35 + 0.2 * sin(_t * 3.0 + p.x * 0.7)
		draw_rect(Rect2(px, Vector2(TS, TS)), Color(1, 0.2, 0.2, a), false, 1.0)

# ------------------------------------------------------------------ jobs
func _draw_jobs() -> void:
	for j in Game.jobs:
		var px := Vector2(j.pos) * TS
		var col := Color(0.3, 0.7, 1.0)
		if j.unsafe:
			col = Color(1.0, 0.3, 0.3)
		elif j.worker != -1:
			col = Color(1.0, 0.85, 0.2)
		match j.type:
			"evict":
				continue
			"build_tile", "build_obj":
				draw_rect(Rect2(px, Vector2(TS, TS)), Color(col, 0.28))
				draw_rect(Rect2(px, Vector2(TS, TS)), Color(col, 0.9), false, 1.0)
				for i in range(0, TS, 4):
					draw_line(px + Vector2(i, 0), px + Vector2(0, i), Color(col, 0.6), 1.0)
			_:
				draw_rect(Rect2(px, Vector2(TS, TS)), Color(col, 0.9), false, 1.0)
				_text("$" if j.type in ["repair_gen", "repair_wall", "seal"] else "x", px + Vector2(8, 11), 8, col, true)
	for s in Game.staff.values():
		if s.role == "worker" and not s.task.is_empty() and s.work_left > 0.0 and s.activity == "work":
			var tp: Vector2 = Vector2(s.task.pos) * TS if s.task.type != "evict" else s.pos * TS
			var tot := Game.job_time(s.task)
			var prog := 1.0 - clampf(s.work_left / maxf(1.0, tot), 0.0, 1.0)
			draw_rect(Rect2(tp + Vector2(1, TS - 3), Vector2((TS - 2) * prog, 2)), Color(0.5, 1.0, 0.5))

# ------------------------------------------------------------------ agents
func _draw_agents() -> void:
	var list := []
	for a in Game.squatters:
		if not a.gone:
			list.append(a)
	for p in Game.prisoners.values():
		if not p.gone:
			list.append(p)
	for s in Game.staff.values():
		if not s.gone:
			list.append(s)
	list.sort_custom(func(a, b): return a.pos.y < b.pos.y)
	for a in list:
		_draw_agent(a)
	if Game.warden.get("alive", false):
		_draw_person(Game.warden.pos, Game.warden.look, "warden", Vector2.DOWN, 0.0, false)
		_text(Game.warden.name, Game.warden.pos * TS + Vector2(0, -17), 6, Color(1, 0.85, 0.3), true)
	if selected != null and not selected.gone:
		var c: Vector2 = selected.pos * TS
		draw_arc(c + Vector2(0, 1), 8.5, 0.0, TAU, 20, Color(1, 0.9, 0.3), 1.5)
		if selected.has_path():
			var pts := PackedVector2Array([c])
			for q in selected.path:
				pts.append((Vector2(q) + Vector2(0.5, 0.5)) * TS)
			if pts.size() > 1:
				draw_polyline(pts, Color(1, 0.9, 0.3, 0.5), 1.0)

func _draw_agent(a: Agent) -> void:
	if a.kind == "rat":
		var pp: Vector2 = a.pos * TS
		draw_rect(Rect2(pp + Vector2(-3, -1), Vector2(6, 3)), Color(0.28, 0.24, 0.22))
		draw_rect(Rect2(pp + Vector2(2, -2), Vector2(2, 2)), Color(0.38, 0.32, 0.3))
		draw_line(pp + Vector2(-3, 0), pp + Vector2(-6, 1 + sin(_t * 12.0)), Color(0.6, 0.45, 0.45), 1.0)
		return
	var role := a.kind
	var sec := -1
	var dead := not a.alive
	if a is Prisoner:
		role = "prisoner"
		sec = a.security
	elif a is Staff:
		role = a.role
	_draw_person(a.pos, a.look, role, a.facing, a.anim if a.moving else 0.0, dead, sec, a)
	if a is Staff and a.carry == "crate":
		var cp: Vector2 = a.pos * TS + Vector2(-4, -11)
		draw_rect(Rect2(cp, Vector2(8, 6)), Color(0.55, 0.4, 0.22))
		draw_rect(Rect2(cp, Vector2(8, 6)), Color(0.3, 0.2, 0.1), false, 1.0)
	var top: Vector2 = a.pos * TS + Vector2(0, -14)
	if a.bubble != "":
		var w := minf(160.0, 4.0 + a.bubble.length() * 3.4)
		draw_rect(Rect2(top + Vector2(-w / 2, -12), Vector2(w, 10)), Color(1, 1, 1, 0.92))
		draw_rect(Rect2(top + Vector2(-1, -2), Vector2(2, 3)), Color(1, 1, 1, 0.92))
		_text(a.bubble, top + Vector2(0, -4), 6, Color(0.05, 0.05, 0.08), true)
	elif a is Prisoner:
		var icon := ""
		var ic := Color.WHITE
		match a.activity:
			"fight": icon = "!"; ic = Color(1, 0.25, 0.2)
			"riot": icon = "!!"; ic = Color(1, 0.5, 0.1)
			"escape": icon = "RUN"; ic = Color(1, 0.3, 0.3)
			"sleep": icon = "z"; ic = Color(0.7, 0.8, 1.0)
			"restrained": icon = "x"; ic = Color(0.9, 0.9, 0.3)
			"cower": icon = "!?"; ic = Color(0.8, 0.85, 1.0)
			"solitary", "locked_pen": icon = "="; ic = Color(0.8, 0.8, 0.8)
		if a.activity == "protest":
			icon = "✊"
			ic = Color(1, 0.75, 0.2)
		if icon != "" and a.alive:
			_text(icon, top + Vector2(0, -3), 8, ic, true)
		elif a.alive and cam.zoom.x >= 1.3:
			_draw_mood(a, top + Vector2(0, -2))
		if overlay == "gangs" and a.gang != "":
			draw_circle(top + Vector2(0, -2), 3.0, Data.GANGS[a.gang].color)
			draw_arc(top + Vector2(0, -2), 3.0, 0, TAU, 10, Color.BLACK, 1.0)
			if a.leader:
				_text("*", top + Vector2(0, -7), 8, Color(1, 0.9, 0.3), true)
		elif overlay == "stress" and a.alive:
			var s: float = a.stress() / 100.0
			draw_arc(a.pos * TS + Vector2(0, 1), 7.0, 0, TAU, 14, Color(0.2 + s * 1.2, 1.0 - s * 0.9, 0.2, 0.9), 2.0)
	elif a is Staff and a.hostage:
		_text("HELP", top + Vector2(0, -3), 7, Color(1, 0.3, 0.3), true)

func _draw_mood(p, c: Vector2) -> void:
	## A small face above every inmate: green calm, yellow tense, orange angry, red furious (shaking), blue scared, grey hopeless.
	var e: Dictionary = p.emo
	var col := Color(0.35, 0.85, 0.45)
	var mouth := 1.0
	var shake := 0.0
	if e.fear > 70.0:
		col = Color(0.45, 0.6, 1.0)
		mouth = -0.4
	elif e.anger > 70.0:
		col = Color(1.0, 0.2, 0.15)
		mouth = -1.0
		shake = sin(_t * 30.0 + p.id) * 0.8
	elif e.anger > 50.0:
		col = Color(1.0, 0.5, 0.15)
		mouth = -0.7
	elif e.anger > 32.0 or p.stress() > 50.0:
		col = Color(1.0, 0.85, 0.25)
		mouth = 0.0
	elif e.depression > 65.0:
		col = Color(0.6, 0.62, 0.66)
		mouth = -0.5
	var cc := c + Vector2(shake, 0)
	draw_circle(cc, 3.2, Color(0, 0, 0, 0.55))
	draw_circle(cc, 2.7, col)
	draw_rect(Rect2(cc + Vector2(-1.3, -1.0), Vector2(0.8, 0.8)), Color(0.1, 0.08, 0.06))
	draw_rect(Rect2(cc + Vector2(0.5, -1.0), Vector2(0.8, 0.8)), Color(0.1, 0.08, 0.06))
	if absf(mouth) < 0.1:
		draw_line(cc + Vector2(-1.2, 1.1), cc + Vector2(1.2, 1.1), Color(0.1, 0.08, 0.06), 0.6)
	else:
		draw_arc(cc + Vector2(0, 1.6 - mouth * 1.4), 1.2, PI * 0.15 if mouth > 0 else PI * 1.15, PI * 0.85 if mouth > 0 else PI * 1.85, 6, Color(0.1, 0.08, 0.06), 0.6)

func _draw_person(pos: Vector2, look: Dictionary, role: String, facing: Vector2, anim: float, dead: bool, sec := -1, a: Agent = null) -> void:
	var c: Vector2 = pos * TS
	var build: float = look.get("build", 1.0)
	var skin: Color = look.get("skin", Color(0.8, 0.6, 0.5))
	var hair: Color = look.get("hair", Color(0.2, 0.15, 0.1))
	var style: int = look.get("hair_style", 0)
	var body := Color(0.9, 0.5, 0.15)
	var legs := Color(0.8, 0.42, 0.12)
	var hat := false
	match role:
		"prisoner":
			var secs := [Color(0.95, 0.7, 0.3), Color(0.92, 0.5, 0.14), Color(0.85, 0.25, 0.15)]
			body = secs[clampi(sec, 0, 2)] if sec >= 0 else Color(0.7, 0.7, 0.7)
			legs = body.darkened(0.15)
			if a is Prisoner and a.leftover:
				body = Color(0.55, 0.5, 0.45)
				legs = Color(0.35, 0.33, 0.3)
		"guard":
			body = Color(0.14, 0.2, 0.42)
			legs = Color(0.1, 0.13, 0.25)
			hat = true
		"cook":
			body = Color(0.95, 0.95, 0.95)
			legs = Color(0.3, 0.3, 0.35)
		"janitor":
			body = Color(0.25, 0.55, 0.6)
			legs = Color(0.2, 0.3, 0.4)
		"doctor":
			body = Color(0.9, 0.95, 1.0)
			legs = Color(0.25, 0.4, 0.55)
		"teacher":
			body = Color(0.55, 0.35, 0.3)
			legs = Color(0.3, 0.3, 0.33)
		"chaplain":
			body = Color(0.08, 0.08, 0.1)
			legs = Color(0.08, 0.08, 0.1)
		"psychologist":
			body = Color(0.32, 0.34, 0.4)
			legs = Color(0.2, 0.21, 0.25)
		"foreman":
			body = Color(0.95, 0.55, 0.1)
			legs = Color(0.22, 0.26, 0.34)
		"worker":
			body = Color(0.95, 0.8, 0.15)
			legs = Color(0.3, 0.32, 0.4)
		"squatter":
			body = Color(0.45, 0.38, 0.32)
			legs = Color(0.3, 0.28, 0.25)
		"warden":
			body = Color(0.12, 0.12, 0.16)
			legs = Color(0.08, 0.08, 0.1)
	var bw := 7.0 * build
	if dead:
		draw_rect(Rect2(c + Vector2(-6, -2), Vector2(12, 5)), body.darkened(0.4))
		draw_rect(Rect2(c + Vector2(5, -2), Vector2(4, 4)), skin.darkened(0.3))
		_text("x", c + Vector2(0, -8), 8, Color(1, 0.3, 0.3), true)
		return
	var step := sin(anim) * 2.0
	# shadow
	draw_rect(Rect2(c + Vector2(-4.5, 3), Vector2(9, 2)), Color(0, 0, 0, 0.3))
	# legs
	draw_rect(Rect2(c + Vector2(-bw / 2.0 + 0.5, 0.0 + step * 0.0), Vector2(2.6, 4.0 + maxf(0.0, step))), legs)
	draw_rect(Rect2(c + Vector2(bw / 2.0 - 3.1, 0.0), Vector2(2.6, 4.0 + maxf(0.0, -step))), legs)
	# body
	draw_rect(Rect2(c + Vector2(-bw / 2.0, -6.0), Vector2(bw, 7.0)), body)
	draw_rect(Rect2(c + Vector2(-bw / 2.0, -6.0), Vector2(bw, 1.5)), body.lightened(0.2))
	if role == "doctor":
		draw_rect(Rect2(c + Vector2(-0.5, -4.5), Vector2(1, 3)), Color(0.9, 0.2, 0.25))
		draw_rect(Rect2(c + Vector2(-1.5, -3.5), Vector2(3, 1)), Color(0.9, 0.2, 0.25))
	elif role == "warden":
		draw_rect(Rect2(c + Vector2(-0.5, -6.0), Vector2(1, 5)), Color(0.9, 0.75, 0.2))
	elif role == "worker":
		draw_rect(Rect2(c + Vector2(-bw / 2.0, -3.0), Vector2(bw, 1)), Color(0.9, 0.9, 0.9, 0.8))
	# arms
	draw_rect(Rect2(c + Vector2(-bw / 2.0 - 1.5, -5.5 + step * 0.4), Vector2(1.6, 4.5)), body.darkened(0.1))
	draw_rect(Rect2(c + Vector2(bw / 2.0 - 0.1, -5.5 - step * 0.4), Vector2(1.6, 4.5)), body.darkened(0.1))
	# head
	draw_rect(Rect2(c + Vector2(-3, -11), Vector2(6, 5.5)), skin)
	var look_dx := clampf(facing.x, -1.0, 1.0)
	if facing.y >= -0.3:
		draw_rect(Rect2(c + Vector2(-2 + look_dx * 0.8, -9), Vector2(1, 1)), Color(0.08, 0.06, 0.06))
		draw_rect(Rect2(c + Vector2(1 + look_dx * 0.8, -9), Vector2(1, 1)), Color(0.08, 0.06, 0.06))
	if look.get("beard", false):
		draw_rect(Rect2(c + Vector2(-2.5, -7.5), Vector2(5, 2)), hair.darkened(0.1))
	if hat:
		draw_rect(Rect2(c + Vector2(-3.5, -12.5), Vector2(7, 2.5)), Color(0.08, 0.12, 0.3))
		draw_rect(Rect2(c + Vector2(-3.5 + look_dx * 2, -10.5), Vector2(7, 1)), Color(0.05, 0.07, 0.18))
	else:
		match style:
			0: draw_rect(Rect2(c + Vector2(-3, -11.5), Vector2(6, 1.5)), hair)
			1: draw_rect(Rect2(c + Vector2(-3.5, -12), Vector2(7, 3)), hair)
			2:
				draw_rect(Rect2(c + Vector2(-3.5, -12), Vector2(7, 2.5)), hair)
				draw_rect(Rect2(c + Vector2(-3.5, -10), Vector2(1.5, 4.5)), hair)
				draw_rect(Rect2(c + Vector2(2, -10), Vector2(1.5, 4.5)), hair)
			3: draw_circle(c + Vector2(0, -10.5), 4.2, hair)

func _text(s: String, pos: Vector2, size: int, col: Color, centered := false) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := pos - Vector2(w / 2.0 if centered else 0.0, 0.0)
	draw_string(_font, at + Vector2(0.6, 0.6), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.8))
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

# ------------------------------------------------------------------ tool preview
func _draw_tool_preview() -> void:
	if tool == "select" or hover.x < 0:
		return
	var tiles: Array
	if _dragging:
		tiles = tool_tiles(_drag_a, hover)
	else:
		tiles = [hover]
	var col := Color(0.4, 0.8, 1.0)
	match tool:
		"clear": col = Color(1.0, 0.45, 0.3)
		"demolish", "cancel": col = Color(1.0, 0.3, 0.3)
		"room": col = Data.ROOMS[tool_arg.room].color
		"build_obj": col = Color(0.4, 1.0, 0.5)
	if tool == "room" and _dragging:
		var r := _rect(_drag_a, hover)
		draw_rect(Rect2(Vector2(r.position) * TS, Vector2(r.size) * TS), Color(col, 0.35))
		draw_rect(Rect2(Vector2(r.position) * TS, Vector2(r.size) * TS), Color(col, 1.0), false, 1.5)
		return
	if tool == "build_obj":
		var obj0: String = tool_arg.get("obj", "bed")
		if _dragging:
			for p in tiles:
				var okp := Game.check_build(p, obj0) == ""
				var c2 := Color(0.35, 1.0, 0.5) if okp else Color(1.0, 0.35, 0.3)
				draw_rect(Rect2(Vector2(p) * TS, Vector2(TS, TS)), Color(c2, 0.28))
				draw_rect(Rect2(Vector2(p) * TS, Vector2(TS, TS)), Color(c2, 0.95), false, 1.0)
	else:
		for p in tiles:
			var px := Vector2(p) * TS
			draw_rect(Rect2(px, Vector2(TS, TS)), Color(col, 0.28))
			draw_rect(Rect2(px, Vector2(TS, TS)), Color(col, 0.95), false, 1.0)
	if tool == "build_obj" and not _dragging:
		var obj: String = tool_arg.get("obj", "bed")
		_draw_object_ghost(obj, hover)

func _draw_object_ghost(obj: String, p: Vector2i) -> void:
	var px := Vector2(p) * TS
	var why := Game.check_build(p, obj)
	var ok := why == ""
	var col := Color(0.35, 1.0, 0.5) if ok else Color(1.0, 0.35, 0.3)
	draw_rect(Rect2(px, Vector2(TS, TS)), Color(col, 0.3))
	_draw_object(obj, p)
	draw_rect(Rect2(px, Vector2(TS, TS)), col, false, 1.5)
	var line := "%s  $%d" % [Data.OBJECTS[obj].name, int(Data.OBJECTS[obj].cost)] if ok else why
	_pill(line, px + Vector2(TS + 10.0 / cam.zoom.x, TS * 0.5), 13, col.lightened(0.35), Color(0.03, 0.03, 0.05, 0.92), false)
