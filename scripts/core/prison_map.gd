class_name PrisonMap
extends RefCounted
## Tile grid, rooms, objects and pathfinding for the prison.

const W := 96
const H := 72
enum T { GRASS, DIRT, CONCRETE, FLOOR, CELLFLOOR, TILEF, WALL, WALL_DMG, DOOR, FENCE, GATE, PATH }
const OUTDOOR := [T.GRASS, T.DIRT, T.PATH]
const INDOOR := [T.CONCRETE, T.FLOOR, T.CELLFLOOR, T.TILEF]

var tiles := PackedByteArray()
var room_of := PackedInt32Array()
var dirt := PackedFloat32Array()
var objects := {}          # Vector2i -> {"type": String}
var rooms := {}            # int -> {"id","type","tiles":Array[Vector2i],"security","occupant"}
var next_room_id := 1
var owned := Rect2i(30, 20, 40, 32)
var origin := Vector2i(30, 20)
var secrets := {}          # Vector2i -> secret id (revealed when object there is cleared)
var tunnels := {}          # Vector2i -> progress 0..100 (in cells)
var cells_locked := false
var version := 0           # bumps when visuals must refresh
var doors := {}            # Vector2i -> {kind: cell|solitary|staff|outer|normal, mode: auto|locked|open, locked: bool, open: bool}
var door_version := 0      # bumps when a door locks/unlocks
var astar_staff := AStarGrid2D.new()
var astar_pris := AStarGrid2D.new()

func _init() -> void:
	tiles.resize(W * H)
	room_of.resize(W * H)
	dirt.resize(W * H)
	tiles.fill(T.GRASS)
	room_of.fill(0)
	dirt.fill(0.0)

# ------------------------------------------------------------ basics
func inb(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < W and p.y < H

func idx(p: Vector2i) -> int:
	return p.y * W + p.x

func get_t(p: Vector2i) -> int:
	return tiles[idx(p)] if inb(p) else T.WALL

func set_t(p: Vector2i, t: int) -> void:
	if inb(p):
		tiles[idx(p)] = t
		version += 1

func L(x: int, y: int) -> Vector2i:
	return origin + Vector2i(x, y)

func is_owned(p: Vector2i) -> bool:
	return owned.has_point(p)

# ------------------------------------------------------------ land
const PLOT_PRICE := 15        # $ per tile

func plot_rect(dir: String) -> Rect2i:
	## The next plot you can buy on one side (keeps the property a rectangle).
	match dir:
		"east":
			var w := mini(16, W - 3 - owned.end.x)
			return Rect2i(owned.end.x, owned.position.y, w, owned.size.y)
		"west":
			var w2 := mini(14, owned.position.x - 3)
			return Rect2i(owned.position.x - w2, owned.position.y, w2, owned.size.y)
		"north":
			var h := mini(10, owned.position.y - 3)
			return Rect2i(owned.position.x, owned.position.y - h, owned.size.x, h)
	return Rect2i()

func plot_price(dir: String) -> int:
	var r := plot_rect(dir)
	return r.size.x * r.size.y * PLOT_PRICE

func expand(dir: String) -> bool:
	var r := plot_rect(dir)
	if r.size.x < 3 or r.size.y < 3:
		return false
	owned = owned.merge(r)
	for y in range(owned.position.y, owned.end.y):
		for x in range(owned.position.x, owned.end.x):
			var p := Vector2i(x, y)
			var edge := x == owned.position.x or x == owned.end.x - 1 or y == owned.position.y or y == owned.end.y - 1
			var t := get_t(p)
			if edge:
				if t != T.GATE and t != T.PATH:
					set_t(p, T.FENCE)
			elif t == T.FENCE:
				set_t(p, T.GRASS)
	rebuild_nav()
	return true

func tile_solid(t: int) -> bool:
	return t == T.WALL or t == T.WALL_DMG or t == T.FENCE

func obj_blocks(p: Vector2i) -> bool:
	if not objects.has(p):
		return false
	return Data.OBJECTS.get(objects[p].type, {}).get("block", false)

func _passable(p: Vector2i, extra: Dictionary) -> bool:
	return inb(p) and not tile_solid(get_t(p)) and not obj_blocks(p) and not extra.has(p)

func would_split(p: Vector2i, extra := {}) -> bool:
	## True if blocking tile p would cut its free neighbours off from each other (a sealed pocket or walkway).
	var blocked := extra.duplicate()
	blocked[p] = true
	var nbrs := []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _passable(p + d, blocked):
			nbrs.append(p + d)
	if nbrs.size() < 2:
		return false
	var want := {}
	for i in range(1, nbrs.size()):
		want[nbrs[i]] = true
	var seen := {nbrs[0]: true}
	var queue: Array = [nbrs[0]]
	var head := 0
	while head < queue.size() and head < 4000:
		var c: Vector2i = queue[head]
		head += 1
		want.erase(c)
		if want.is_empty():
			return false
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not seen.has(n) and _passable(n, blocked):
				seen[n] = true
				queue.append(n)
	return head < 4000     # ran out of tiles before reaching every neighbour: it really splits

func room_at(p: Vector2i) -> Dictionary:
	if not inb(p):
		return {}
	var rid := room_of[idx(p)]
	return rooms.get(rid, {})

func rooms_of_type(t: String) -> Array:
	var out := []
	for r in rooms.values():
		if r.type == t:
			out.append(r)
	return out

# ------------------------------------------------------------ rooms
func add_room(type: String, cells: Array, security := 0) -> Dictionary:
	var r := {"id": next_room_id, "type": type, "tiles": [], "security": security, "occupant": -1}
	next_room_id += 1
	for p in cells:
		if not inb(p):
			continue
		var old := room_of[idx(p)]
		if old != 0 and rooms.has(old):
			rooms[old].tiles.erase(p)
		room_of[idx(p)] = r.id
		r.tiles.append(p)
	rooms[r.id] = r
	_cleanup_rooms()
	version += 1
	return r

func add_room_rect(type: String, a: Vector2i, b: Vector2i, security := 0) -> Dictionary:
	var cells := []
	for y in range(min(a.y, b.y), max(a.y, b.y) + 1):
		for x in range(min(a.x, b.x), max(a.x, b.x) + 1):
			cells.append(Vector2i(x, y))
	return add_room(type, cells, security)

func clear_room_tiles(cells: Array) -> void:
	for p in cells:
		if not inb(p):
			continue
		var old := room_of[idx(p)]
		if old != 0 and rooms.has(old):
			rooms[old].tiles.erase(p)
		room_of[idx(p)] = 0
	_cleanup_rooms()
	version += 1

func _cleanup_rooms() -> void:
	for id in rooms.keys():
		if rooms[id].tiles.is_empty():
			rooms.erase(id)

func room_objects(r: Dictionary) -> Array:
	var out := []
	for p in r.tiles:
		if objects.has(p):
			out.append(objects[p].type)
	return out

func room_functional(r: Dictionary) -> bool:
	var objs := room_objects(r)
	for need in Data.ROOMS[r.type].need:
		if not objs.has(need):
			return false
	return true

func room_missing(r: Dictionary) -> Array:
	var objs := room_objects(r)
	var out := []
	for need in Data.ROOMS[r.type].need:
		if not objs.has(need):
			out.append(need)
	return out

func walkable_tiles_in_room(r: Dictionary, staff := false) -> Array:
	var out := []
	for p in r.tiles:
		if staff:
			if not astar_staff.is_point_solid(p): out.append(p)
		else:
			if not astar_pris.is_point_solid(p): out.append(p)
	return out

func random_tile_in_room(r: Dictionary, staff := false) -> Vector2i:
	var w := walkable_tiles_in_room(r, staff)
	if w.is_empty():
		return Vector2i(-1, -1)
	return w[randi() % w.size()]

func find_object(type: String, r: Dictionary = {}) -> Array:
	var out := []
	if r.is_empty():
		for p in objects:
			if objects[p].type == type:
				out.append(p)
	else:
		for p in r.tiles:
			if objects.has(p) and objects[p].type == type:
				out.append(p)
	return out

# ------------------------------------------------------------ objects
func place_object(p: Vector2i, type: String) -> void:
	objects[p] = {"type": type}
	version += 1

func remove_object(p: Vector2i) -> void:
	objects.erase(p)
	version += 1

# ------------------------------------------------------------ navigation
func rebuild_nav() -> void:
	for a in [astar_staff, astar_pris]:
		a.region = Rect2i(0, 0, W, H)
		a.cell_size = Vector2(1, 1)
		a.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		a.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		a.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		a.update()
	refresh_doors()
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			var t := get_t(p)
			var solid := tile_solid(t) or obj_blocks(p)
			astar_staff.set_point_solid(p, solid)
			astar_pris.set_point_solid(p, solid or not _pris_ok(p, t) or door_locked(p))
	version += 1

# ------------------------------------------------------------ doors
func refresh_doors() -> void:
	## Keep one door record per DOOR tile (kind recomputed; mode and lock state survive rebuilds).
	var seen := {}
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			if tiles[idx(p)] != T.DOOR:
				continue
			seen[p] = true
			if not doors.has(p):
				doors[p] = {"kind": "normal", "mode": "auto", "locked": false, "open": false}
			doors[p].kind = _door_kind(p)
	for p in doors.keys():
		if not seen.has(p):
			doors.erase(p)

func _door_kind(p: Vector2i) -> String:
	var kind := "normal"
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var q: Vector2i = p + d
		var qt := get_t(q)
		if tile_solid(qt):
			continue
		var qr := room_at(q)
		if not qr.is_empty():
			if qr.type == "cell":
				return "cell"
			if qr.type == "solitary":
				return "solitary"
			if Data.ROOMS[qr.type].get("staff_only", false):
				kind = "staff"
		elif qt in OUTDOOR and kind == "normal":
			kind = "outer"
	return kind

func door_locked(p: Vector2i) -> bool:
	return doors.has(p) and bool(doors[p].locked)

func door_room(p: Vector2i) -> Dictionary:
	## The cell / solitary room a door belongs to (empty if none).
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var r := room_at(p + d)
		if not r.is_empty() and (r.type == "cell" or r.type == "solitary"):
			return r
	return {}

func set_door_locked(p: Vector2i, locked: bool) -> void:
	if not doors.has(p) or bool(doors[p].locked) == locked:
		return
	doors[p].locked = locked
	astar_pris.set_point_solid(p, locked or tile_solid(get_t(p)) or not _pris_ok(p, get_t(p)))
	door_version += 1

func _pris_ok(p: Vector2i, t: int) -> bool:
	var r := room_at(p)
	if t == T.GATE:
		return false
	if t == T.DOOR:
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var q: Vector2i = p + d
			var qt := get_t(q)
			if tile_solid(qt):
				continue
			var qr := room_at(q)
			if not qr.is_empty() and Data.ROOMS[qr.type].get("staff_only", false):
				return false
			if qr.is_empty() and qt in OUTDOOR:
				return false
		return true
	if not r.is_empty():
		return not Data.ROOMS[r.type].get("staff_only", false)
	return t in INDOOR

func find_path(from: Vector2i, to: Vector2i, staff := false) -> Array:
	var a: AStarGrid2D = astar_staff if staff else astar_pris
	if not inb(from) or not inb(to):
		return []
	if a.is_point_solid(to):
		return []
	var was_solid := a.is_point_solid(from)
	if was_solid:
		a.set_point_solid(from, false)
	var path := a.get_id_path(from, to)
	if was_solid:
		a.set_point_solid(from, true)
	return Array(path)

func nearest_walkable(p: Vector2i, staff := false) -> Vector2i:
	var a: AStarGrid2D = astar_staff if staff else astar_pris
	for r in range(0, 8):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if inb(q) and not a.is_point_solid(q):
					return q
	return p

# ------------------------------------------------------------ generation
func generate_old_prison() -> void:
	tiles.fill(T.GRASS)
	room_of.fill(0)
	objects.clear()
	rooms.clear()
	# --- outer fence around owned land
	for x in range(0, 40):
		set_t(L(x, 0), T.FENCE)
		set_t(L(x, 31), T.FENCE)
	for y in range(0, 32):
		set_t(L(0, y), T.FENCE)
		set_t(L(39, y), T.FENCE)
	set_t(L(6, 31), T.GATE)
	for y in range(25, 31):
		set_t(L(6, y), T.PATH)
	# --- building shell
	for y in range(3, 25):
		for x in range(2, 30):
			var edge := x == 2 or x == 29 or y == 3 or y == 24
			set_t(L(x, y), T.WALL if edge else T.FLOOR)
	# --- cell block: 9 cells (3 min, 3 med, 3 max)
	for x in range(2, 30):
		set_t(L(x, 6), T.WALL)
	for i in 10:
		for y in range(3, 7):
			set_t(L(2 + 3 * i, y), T.WALL)
	for i in 9:
		var cx := 3 + 3 * i
		for y in range(4, 6):
			for x in range(cx, cx + 2):
				set_t(L(x, y), T.CELLFLOOR)
		set_t(L(cx, 6), T.DOOR)
		add_room_rect("cell", L(cx, 4), L(cx + 1, 5), int(i / 3.0))
	# --- corridors
	for x in range(2, 30):
		set_t(L(x, 9), T.WALL)
		set_t(L(x, 16), T.WALL)
		set_t(L(x, 19), T.WALL)
	for y in range(9, 17):
		set_t(L(13, y), T.WALL)
		set_t(L(20, y), T.WALL)
	for y in range(19, 25):
		set_t(L(10, y), T.WALL)
		set_t(L(11, y), T.FLOOR)   # service passage to the south lot
		set_t(L(12, y), T.WALL)
		set_t(L(20, y), T.WALL)
	for p in [Vector2i(7, 9), Vector2i(24, 9), Vector2i(13, 12), Vector2i(7, 16), Vector2i(16, 16), Vector2i(24, 16),
			Vector2i(6, 19), Vector2i(15, 19), Vector2i(24, 19), Vector2i(6, 24), Vector2i(29, 7), Vector2i(11, 19), Vector2i(11, 24)]:
		set_t(L(p.x, p.y), T.DOOR)
	var corridor := []
	for x in range(3, 29):
		for y in [7, 8, 17, 18]:
			corridor.append(L(x, y))
	corridor.append(L(30, 7))
	set_t(L(30, 7), T.CONCRETE)
	set_t(L(30, 6), T.WALL)
	set_t(L(30, 8), T.WALL)
	add_room("corridor", corridor)
	for y in range(10, 16):
		for x in range(14, 20): set_t(L(x, y), T.TILEF)
		for x in range(21, 29): set_t(L(x, y), T.TILEF)
	for y in range(20, 24):
		for x in range(13, 20): set_t(L(x, y), T.TILEF)
	add_room_rect("canteen", L(3, 10), L(12, 15))
	add_room_rect("kitchen", L(14, 10), L(19, 15))
	add_room_rect("shower", L(21, 10), L(28, 15))
	add_room_rect("reception", L(3, 20), L(9, 23))
	add_room_rect("corridor", L(11, 20), L(11, 23))
	add_room_rect("infirmary", L(13, 20), L(19, 23))
	add_room_rect("office", L(21, 20), L(28, 23))
	# --- yard
	for y in range(3, 17):
		set_t(L(31, y), T.FENCE)
	for x in range(31, 39):
		set_t(L(x, 3), T.FENCE)
		set_t(L(x, 16), T.FENCE)
	for y in range(4, 16):
		for x in range(32, 39):
			set_t(L(x, y), T.DIRT)
	set_t(L(31, 7), T.DOOR)
	add_room_rect("yard", L(32, 4), L(38, 15))
	# --- damaged walls
	for p in [Vector2i(2, 12), Vector2i(29, 14), Vector2i(17, 24), Vector2i(13, 14), Vector2i(9, 9), Vector2i(2, 21), Vector2i(25, 3), Vector2i(20, 22)]:
		set_t(L(p.x, p.y), T.WALL_DMG)
	# --- junk
	for i in 9:
		var cx := 3 + 3 * i
		place_object(L(cx, 4), "bed_rusty")
		place_object(L(cx + 1, 4), "toilet_broken")
	for p in [Vector2i(15, 10), Vector2i(17, 10)]:
		place_object(L(p.x, p.y), "stove_broken")
	for x in [22, 24, 26, 28]:
		place_object(L(x, 10), "shower_broken")
	for p in [Vector2i(22, 21), Vector2i(24, 21), Vector2i(4, 21)]:
		place_object(L(p.x, p.y), "crt")
	for p in [Vector2i(27, 20), Vector2i(28, 20), Vector2i(8, 22)]:
		place_object(L(p.x, p.y), "server")
	place_object(L(28, 23), "generator_broken")
	for p in [Vector2i(5, 11), Vector2i(10, 14), Vector2i(8, 12), Vector2i(16, 22), Vector2i(14, 21), Vector2i(10, 7),
			Vector2i(18, 8), Vector2i(25, 7), Vector2i(19, 18), Vector2i(26, 13), Vector2i(35, 9), Vector2i(4, 17)]:
		place_object(L(p.x, p.y), "debris")
	for p in [Vector2i(14, 17), Vector2i(18, 23), Vector2i(36, 13)]:
		place_object(L(p.x, p.y), "rat_nest")
	for p in [Vector2i(5, 8), Vector2i(15, 7), Vector2i(26, 8), Vector2i(9, 18)]:
		place_object(L(p.x, p.y), "camera_broken")
	secrets[L(16, 22)] = "files_1998"
	secrets[L(27, 4)] = "old_tunnel"
	secrets[L(28, 20)] = "ledger_files"
	for i in dirt.size():
		dirt[i] = 0.0
	for y in range(3, 25):
		for x in range(2, 30):
			dirt[idx(L(x, y))] = randf_range(0.3, 0.9)
	rebuild_nav()

func count_junk() -> int:
	var n := 0
	for p in objects:
		if Data.OBJECTS.get(objects[p].type, {}).get("junk", false):
			n += 1
	return n

func count_damaged_walls() -> int:
	var n := 0
	for t in tiles:
		if t == T.WALL_DMG:
			n += 1
	return n

func cells_by_security(sec: int) -> Array:
	var out := []
	for r in rooms_of_type("cell"):
		if r.security == sec:
			out.append(r)
	return out

func free_cell(sec: int) -> Dictionary:
	for r in cells_by_security(sec):
		if r.occupant == -1 and room_functional(r) and _cell_enclosed(r) and not _has_open_tunnel(r):
			return r
	return {}

func count_free_cells() -> int:
	var n := 0
	for r in rooms_of_type("cell"):
		if r.occupant == -1 and room_functional(r) and _cell_enclosed(r) and not _has_open_tunnel(r):
			n += 1
	return n

func _has_open_tunnel(r: Dictionary) -> bool:
	for p in r.tiles:
		if tunnels.has(p):
			return true
	return false

func _cell_enclosed(r: Dictionary) -> bool:
	for p in r.tiles:
		if not get_t(p) in INDOOR:
			return false
	return true

func outside_point_near(p: Vector2i) -> Vector2i:
	## Nearest walkable point outside the owned fence, used by escapees.
	var best := Vector2i(owned.position.x - 3, p.y)
	var opts := [Vector2i(owned.position.x - 3, p.y), Vector2i(owned.end.x + 2, p.y), Vector2i(p.x, owned.position.y - 3), Vector2i(p.x, owned.end.y + 2)]
	var bd := 1e9
	for o in opts:
		o.x = clampi(o.x, 0, W - 1)
		o.y = clampi(o.y, 0, H - 1)
		var d := Vector2(o).distance_to(Vector2(p))
		if d < bd:
			bd = d
			best = o
	return best

# ------------------------------------------------------------ save / load
func to_dict() -> Dictionary:
	var objs := {}
	for p in objects:
		objs["%d,%d" % [p.x, p.y]] = objects[p].type
	var rs := []
	for r in rooms.values():
		var ts := []
		for p in r.tiles:
			ts.append([p.x, p.y])
		rs.append({"id": r.id, "type": r.type, "security": r.security, "occupant": r.occupant, "tiles": ts})
	var sec := {}
	for p in secrets:
		sec["%d,%d" % [p.x, p.y]] = secrets[p]
	var tun := {}
	for p in tunnels:
		tun["%d,%d" % [p.x, p.y]] = tunnels[p]
	var drs := {}
	for p in doors:
		drs["%d,%d" % [p.x, p.y]] = {"mode": doors[p].mode, "locked": doors[p].locked}
	return {"doors": drs, "tiles": Marshalls.raw_to_base64(tiles), "objects": objs, "rooms": rs, "next_room_id": next_room_id,
		"owned": [owned.position.x, owned.position.y, owned.size.x, owned.size.y], "secrets": sec, "tunnels": tun,
		"dirt": Marshalls.raw_to_base64(dirt.to_byte_array())}

static func _key(s: String) -> Vector2i:
	var a := s.split(",")
	return Vector2i(int(a[0]), int(a[1]))

func from_dict(d: Dictionary) -> void:
	tiles = Marshalls.base64_to_raw(d.tiles)
	dirt = Marshalls.base64_to_raw(d.dirt).to_float32_array()
	objects.clear()
	for k in d.objects:
		objects[_key(k)] = {"type": d.objects[k]}
	rooms.clear()
	room_of.fill(0)
	for r in d.rooms:
		var ts := []
		for a in r.tiles:
			var p := Vector2i(int(a[0]), int(a[1]))
			ts.append(p)
			room_of[idx(p)] = int(r.id)
		rooms[int(r.id)] = {"id": int(r.id), "type": r.type, "security": int(r.security), "occupant": int(r.occupant), "tiles": ts}
	next_room_id = int(d.next_room_id)
	owned = Rect2i(int(d.owned[0]), int(d.owned[1]), int(d.owned[2]), int(d.owned[3]))
	secrets.clear()
	for k in d.secrets:
		secrets[_key(k)] = d.secrets[k]
	tunnels.clear()
	for k in d.tunnels:
		tunnels[_key(k)] = float(d.tunnels[k])
	doors.clear()
	rebuild_nav()
	for k in d.get("doors", {}):
		var p := _key(k)
		if doors.has(p):
			doors[p].mode = String(d.doors[k].mode)
			set_door_locked(p, bool(d.doors[k].locked))
