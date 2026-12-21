class_name Agent
extends RefCounted
## Base for anything that walks around: prisoners, staff, squatters, rats, visitors.

var id := 0
var kind := "prisoner"     # prisoner, staff, squatter, rat, rep
var name := ""
var pos := Vector2.ZERO     # tile space, tile centre = x + 0.5
var path: Array = []
var speed := 0.75           # tiles per game minute
var state := "idle"
var state_time := 0.0       # game minutes in current state
var health := 100.0
var alive := true
var gone := false           # left the map (released, escaped, fired, evicted)
var facing := Vector2.DOWN
var moving := false
var anim := 0.0
var look := {}              # skin, hair, hair_style, build, height
var bubble := ""            # short floating text
var bubble_time := 0.0

func tile() -> Vector2i:
	return Vector2i(floori(pos.x), floori(pos.y))

func place(t: Vector2i) -> void:
	pos = Vector2(t) + Vector2(0.5, 0.5)
	path.clear()

func go_to(map: PrisonMap, t: Vector2i, staff := false) -> bool:
	if t.x < 0:
		return false
	if t == tile():
		path.clear()
		return true
	var p := map.find_path(tile(), t, staff)
	if p.size() < 2:
		return false
	p.remove_at(0)
	path = p
	return true

func has_path() -> bool:
	return not path.is_empty()

func step(dt_min: float) -> void:
	moving = false
	if path.is_empty():
		return
	var budget := speed * dt_min
	while budget > 0.0 and not path.is_empty():
		var nxt: Vector2i = path[0]
		var goal := Vector2(nxt) + Vector2(0.5, 0.5)
		var d := goal - pos
		var dist := d.length()
		if dist <= budget:
			pos = goal
			budget -= dist
			path.remove_at(0)
		else:
			pos += d / dist * budget
			facing = d / dist
			budget = 0.0
		moving = true
	anim += dt_min * 6.0

func say(text: String, time := 6.0) -> void:
	bubble = text
	bubble_time = time

func base_dict() -> Dictionary:
	return {"id": id, "kind": kind, "name": name, "pos": [pos.x, pos.y], "state": state, "health": health,
		"alive": alive, "gone": gone, "look": _look_to_dict()}

func base_from(d: Dictionary) -> void:
	id = int(d.id)
	kind = d.kind
	name = d.name
	pos = Vector2(d.pos[0], d.pos[1])
	state = d.state
	health = float(d.health)
	alive = d.alive
	gone = d.gone
	look = {}
	for k in d.look:
		var v = d.look[k]
		if v is String and v.begins_with("#"):
			look[k] = Color.html(v)
		else:
			look[k] = v

func _look_to_dict() -> Dictionary:
	var out := {}
	for k in look:
		var v = look[k]
		out[k] = "#" + v.to_html() if v is Color else v
	return out

static func random_look() -> Dictionary:
	var skins := [Color("f1d0b5"), Color("e0b48f"), Color("c68e63"), Color("a26a42"), Color("7a4a2a"), Color("5a3520")]
	var hairs := [Color("1a1410"), Color("3b2414"), Color("6b4423"), Color("a77b4a"), Color("d9b36c"), Color("8a8a8a"), Color("b0451f")]
	return {"skin": skins[randi() % skins.size()], "hair": hairs[randi() % hairs.size()], "hair_style": randi() % 4,
		"build": randf_range(0.85, 1.25), "height": randf_range(0.92, 1.08), "beard": randf() < 0.3}
