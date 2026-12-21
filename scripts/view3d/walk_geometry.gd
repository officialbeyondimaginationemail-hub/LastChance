extends RefCounted
## Builds the static 3D prison from a PrisonMap into a handful of merged ArrayMeshes
## (floor, walls+doors+objects, roof, fence, fixtures) using vertex colours.
## Tile (x, y) -> world (x * S, 0, y * S).  Everything here is procedural.

const MeshAcc = preload("res://scripts/view3d/mesh_acc.gd")

const S := 1.5
const WALL_H := 3.0
const FENCE_H := 3.5
const MARGIN := 3

const T_GRASS: int = PrisonMap.T.GRASS
const T_DIRT: int = PrisonMap.T.DIRT
const T_CONCRETE: int = PrisonMap.T.CONCRETE
const T_FLOOR: int = PrisonMap.T.FLOOR
const T_CELLFLOOR: int = PrisonMap.T.CELLFLOOR
const T_TILEF: int = PrisonMap.T.TILEF
const T_WALL: int = PrisonMap.T.WALL
const T_WALL_DMG: int = PrisonMap.T.WALL_DMG
const T_DOOR: int = PrisonMap.T.DOOR
const T_FENCE: int = PrisonMap.T.FENCE
const T_GATE: int = PrisonMap.T.GATE
const T_PATH: int = PrisonMap.T.PATH

# palette
const STEEL := Color(0.58, 0.60, 0.64)
const DSTEEL := Color(0.24, 0.26, 0.30)
const BLACK := Color(0.08, 0.08, 0.09)
const WHITE := Color(0.88, 0.89, 0.90)
const RUST := Color(0.42, 0.22, 0.11)
const DRUST := Color(0.27, 0.17, 0.10)
const WOOD := Color(0.42, 0.28, 0.16)
const DWOOD := Color(0.30, 0.20, 0.12)

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]   # N E S W

# wall styles per room type: [lower, upper, split height]
const WALL_STYLES := {
	"corridor": [Color(0.30, 0.45, 0.42), Color(0.80, 0.78, 0.70), 1.25],
	"cell": [Color(0.46, 0.52, 0.48), Color(0.74, 0.74, 0.70), 1.0],
	"solitary": [Color(0.38, 0.38, 0.40), Color(0.55, 0.55, 0.57), 1.0],
	"canteen": [Color(0.62, 0.48, 0.32), Color(0.84, 0.80, 0.70), 1.1],
	"kitchen": [Color(0.86, 0.88, 0.90), Color(0.80, 0.82, 0.82), 1.7],
	"shower": [Color(0.62, 0.78, 0.84), Color(0.82, 0.86, 0.88), 1.8],
	"infirmary": [Color(0.88, 0.90, 0.92), Color(0.78, 0.86, 0.84), 1.5],
	"office": [Color(0.40, 0.28, 0.19), Color(0.76, 0.73, 0.66), 1.0],
	"reception": [Color(0.36, 0.40, 0.52), Color(0.78, 0.76, 0.70), 1.1],
	"workshop": [Color(0.50, 0.42, 0.34), Color(0.70, 0.67, 0.60), 1.2],
	"laundry": [Color(0.66, 0.78, 0.80), Color(0.82, 0.84, 0.84), 1.4],
	"common": [Color(0.56, 0.42, 0.50), Color(0.80, 0.76, 0.72), 1.1],
	"visitation": [Color(0.66, 0.54, 0.40), Color(0.82, 0.78, 0.70), 1.1],
}
const WALL_DEFAULT := [Color(0.50, 0.50, 0.50), Color(0.68, 0.66, 0.62), 1.2]
const WALL_OUTSIDE := [Color(0.58, 0.56, 0.52), Color(0.60, 0.58, 0.54), 3.0]

var map: PrisonMap
var rect: Rect2i
var fixtures: Array = []        # {"pos": Vector3, "col": Color, "tile": Vector2i, "along_x": bool}
var signs: Array = []           # {"pos": Vector3, "yaw": float, "text": String}
var prop_list: Array = []       # objects with a Blender model: {"file": String, "pos": Vector3, "yaw": float, "type": String}
var door_list: Array = []       # {"tile": Vector2i, "pos": Vector3, "yaw": float, "bars": bool, "fence": bool, "hinge_left": bool}
var lamps: Array = []           # outdoor lamp posts {"pos": Vector3, "col": Color, "outdoor": true}
var stats := {}

var _bt := PackedFloat32Array()    # per-tile baked brightness
var _lt := PackedFloat32Array()    # per-tile raw fixture light 0..1
var _roof := PackedByteArray()     # 1 where a ceiling exists
var _cc := PackedColorArray()      # cached outdoor corner colours
var _cc_done := PackedByteArray()

# ------------------------------------------------------------------ hashing / noise
static func hash2(x: int, y: int, s := 0) -> float:
	var h: int = x * 374761393 + y * 668265263 + s * 1274126177
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0

static func vnoise(fx: float, fy: float, s := 0) -> float:
	var x0 := floori(fx)
	var y0 := floori(fy)
	var tx := fx - x0
	var ty := fy - y0
	tx = tx * tx * (3.0 - 2.0 * tx)
	ty = ty * ty * (3.0 - 2.0 * ty)
	var a := hash2(x0, y0, s)
	var b := hash2(x0 + 1, y0, s)
	var c := hash2(x0, y0 + 1, s)
	var d := hash2(x0 + 1, y0 + 1, s)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)

# ------------------------------------------------------------------ queries
func _is_wall(t: int) -> bool:
	return t == T_WALL or t == T_WALL_DMG

func _wall_at(p: Vector2i) -> bool:
	return map.inb(p) and _is_wall(map.get_t(p))

func _solidish(p: Vector2i) -> bool:
	if not map.inb(p):
		return true
	var t := map.get_t(p)
	return t == T_WALL or t == T_WALL_DMG or t == T_FENCE

func _room_type(p: Vector2i) -> String:
	var r := map.room_at(p)
	return r.type if not r.is_empty() else ""

func _is_roofed(p: Vector2i) -> bool:
	if not map.inb(p):
		return false
	var t := map.get_t(p)
	if t == T_DOOR:
		return true
	if t == T_CONCRETE or t == T_FLOOR or t == T_CELLFLOOR or t == T_TILEF:
		return _room_type(p) != "yard"
	return false

static func wall_dir(m: PrisonMap, p: Vector2i) -> Vector2i:
	## Direction (tile space) of the nearest wall touching tile p, or ZERO.
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var q: Vector2i = p + d
		if m.inb(q):
			var t := m.get_t(q)
			if t == PrisonMap.T.WALL or t == PrisonMap.T.WALL_DMG:
				return d
	return Vector2i.ZERO

static func object_yaw(m: PrisonMap, p: Vector2i) -> float:
	var wd := wall_dir(m, p)
	if wd == Vector2i.ZERO:
		return 0.0
	return atan2(-wd.x, -wd.y)

## Where a sleeper's Humanoid root goes so he lies on the bunk at tile p.
## The Blender bunk is free-standing and only 0.71 m deep: push it back against the wall it faces away from.
static func bunk_offset(m: PrisonMap, p: Vector2i) -> Vector3:
	if wall_dir(m, p) == Vector2i.ZERO:
		return Vector3.ZERO
	return Basis(Vector3.UP, object_yaw(m, p)) * Vector3(0, 0, -0.39)

static func bed_pose(m: PrisonMap, p: Vector2i) -> Dictionary:
	var yaw := object_yaw(m, p)
	var c := Vector3((p.x + 0.5) * S, 0.0, (p.y + 0.5) * S)
	var off := Basis(Vector3.UP, yaw) * Vector3(0.0, 0.45, 0.28)
	return {"pos": c + off, "yaw": yaw}

# ------------------------------------------------------------------ light baking
func _compute_lights() -> void:
	var n := PrisonMap.W * PrisonMap.H
	_lt = PackedFloat32Array()
	_lt.resize(n)
	_bt = PackedFloat32Array()
	_bt.resize(n)
	_roof = PackedByteArray()
	_roof.resize(n)
	var grid := PackedByteArray()
	grid.resize(n)
	fixtures.clear()
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var p := Vector2i(x, y)
			if _is_roofed(p):
				_roof[map.idx(p)] = 1
	# greedy fixture placement, spacing 3 tiles
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var p := Vector2i(x, y)
			if _roof[map.idx(p)] == 0 or map.get_t(p) == T_DOOR:
				continue
			var ok := true
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var q := Vector2i(x + dx, y + dy)
					if map.inb(q) and grid[map.idx(q)] == 1:
						ok = false
			if not ok:
				continue
			grid[map.idx(p)] = 1
			var rt := _room_type(p)
			var tint := Color(0.92, 0.96, 1.0)
			if Data.ROOMS.has(rt):
				tint = tint.lerp(Data.ROOMS[rt].color, 0.22)
			fixtures.append({"pos": Vector3((x + 0.5) * S, WALL_H - 0.08, (y + 0.5) * S), "col": tint, "tile": p,
				"along_x": (x + y) % 2 == 0})
	# splat light with line-of-sight so walls stop it
	var R := 4.6
	for f in fixtures:
		var ft: Vector2i = f.tile
		for dy in range(-5, 6):
			for dx in range(-5, 6):
				var q := ft + Vector2i(dx, dy)
				if not map.inb(q) or _roof[map.idx(q)] == 0:
					continue
				var d := Vector2(dx, dy).length()
				if d > R:
					continue
				if not _los(ft, q):
					continue
				var v := pow(1.0 - d / R, 1.3)
				_lt[map.idx(q)] = minf(1.0, _lt[map.idx(q)] + v * 0.9)
	# per-tile brightness
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := map.idx(Vector2i(x, y))
			if _roof[i] == 1:
				_bt[i] = lerpf(0.36, 1.0, clampf(_lt[i], 0.0, 1.0))
			else:
				_bt[i] = 1.0
	# wall tiles inherit the average of open neighbours
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var p := Vector2i(x, y)
			if _solidish(p):
				var sum := 0.0
				var cnt := 0
				for d in DIRS:
					var q: Vector2i = p + d
					if map.inb(q) and not _solidish(q):
						sum += _bt[map.idx(q)]
						cnt += 1
				_bt[map.idx(p)] = sum / cnt if cnt > 0 else 1.0

func _los(a: Vector2i, b: Vector2i) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y)) * 2
	if steps <= 2:
		return true
	for i in range(1, steps):
		var t := float(i) / steps
		var q := Vector2i(floori(lerpf(a.x + 0.5, b.x + 0.5, t)), floori(lerpf(a.y + 0.5, b.y + 0.5, t)))
		if q != a and q != b and _wall_at(q):
			return false
	return true

func _bt_at(x: int, y: int) -> float:
	if x < 0 or y < 0 or x >= PrisonMap.W or y >= PrisonMap.H:
		return 1.0
	return _bt[y * PrisonMap.W + x]

## Baked brightness at a world position (bilinear over tile centres).
func bright(wx: float, wz: float) -> float:
	var gx := wx / S - 0.5
	var gy := wz / S - 0.5
	var x0 := floori(gx)
	var y0 := floori(gy)
	var fx := gx - x0
	var fy := gy - y0
	var a := lerpf(_bt_at(x0, y0), _bt_at(x0 + 1, y0), fx)
	var b := lerpf(_bt_at(x0, y0 + 1), _bt_at(x0 + 1, y0 + 1), fx)
	return lerpf(a, b, fy)

func _lit(c: Color, wx: float, wz: float, k := 1.0) -> Color:
	var b := bright(wx, wz) * k
	return Color(c.r * b, c.g * b, c.b * b, 1.0)

# ------------------------------------------------------------------ main entry
func build(m: PrisonMap) -> Dictionary:
	map = m
	var r := m.owned.grow(MARGIN)
	rect = r.intersection(Rect2i(0, 0, PrisonMap.W, PrisonMap.H))
	signs.clear()
	door_list.clear()
	prop_list.clear()
	lamps.clear()
	_compute_lights()
	var out := {}
	out.floor = build_floor()
	var walls := MeshAcc.new()
	var roof := MeshAcc.new()
	var fence := MeshAcc.new()
	var fix := MeshAcc.new()
	fix.uv_scale = 0.0
	var lamp := MeshAcc.new()
	lamp.uv_scale = 0.0
	_build_walls_and_doors(walls, roof, fence)
	_build_roof(roof)
	_build_objects(walls)
	_build_fixtures(fix, roof)
	_build_lamps(walls, lamp)
	out.walls = walls.commit()
	out.roof = roof.commit()
	out.fence = fence.commit()
	out.fixtures = fix.commit()
	out.lamps = lamp.commit()
	out.fixture_list = fixtures
	out.lamp_list = lamps
	out.signs = signs
	out.doors = door_list
	out.props = prop_list
	stats = {"walls_v": walls.vert_count(), "roof_v": roof.vert_count(), "fence_v": fence.vert_count()}
	return out

# ------------------------------------------------------------------ floor
func _floor_base(p: Vector2i, t: int) -> Color:
	var h := hash2(p.x, p.y, 3)
	var c: Color
	match t:
		T_GRASS, T_FENCE: c = Color(0.27, 0.40, 0.18)
		T_DIRT: c = Color(0.42, 0.31, 0.21)
		T_CONCRETE: c = Color(0.50, 0.50, 0.49)
		T_FLOOR: c = Color(0.74, 0.73, 0.68)
		T_CELLFLOOR: c = Color(0.44, 0.40, 0.36)
		T_TILEF: c = Color(0.72, 0.76, 0.78)
		T_PATH: c = Color(0.60, 0.50, 0.35)
		T_GATE: c = Color(0.48, 0.40, 0.30)
		T_DOOR: c = Color(0.46, 0.46, 0.45)
		_: c = Color(0.40, 0.40, 0.40)
	var indoor := t == T_CONCRETE or t == T_FLOOR or t == T_CELLFLOOR or t == T_TILEF or t == T_DOOR
	var rt := _room_type(p)
	if rt != "" and Data.ROOMS.has(rt):
		var tint: Color = Data.ROOMS[rt].color
		c = c.lerp(tint, 0.14 if indoor else 0.04)
	if indoor:
		var k := 1.0 + (h - 0.5) * 0.10
		if t == T_FLOOR or t == T_TILEF:
			k *= 0.95 if (p.x + p.y) % 2 == 0 else 1.0
		c = Color(c.r * k, c.g * k, c.b * k, 1.0)
	if map.inb(p):
		var d := map.dirt[map.idx(p)]
		if d > 0.0 and (indoor or t == T_DIRT):
			c = c.lerp(Color(0.17, 0.14, 0.10), clampf(d, 0.0, 1.0) * 0.55)
	return c

func _outdoor_type(t: int) -> bool:
	return t == T_GRASS or t == T_DIRT or t == T_PATH or t == T_FENCE or t == T_GATE

## Smooth colour at a tile corner (integer lattice) for outdoor ground: average neighbouring base colours + noise.
func _corner_col(cx: int, cy: int) -> Color:
	var ci := cy * (PrisonMap.W + 1) + cx
	if _cc_done.size() > ci and _cc_done[ci] == 1:
		return _cc[ci]
	var res := _corner_col_calc(cx, cy)
	if _cc_done.size() > ci:
		_cc_done[ci] = 1
		_cc[ci] = res
	return res

func _corner_col_calc(cx: int, cy: int) -> Color:
	var sum := Color(0, 0, 0, 0)
	var cnt := 0
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			var q := Vector2i(cx + dx, cy + dy)
			var t := map.get_t(q) if map.inb(q) else T_GRASS
			if _outdoor_type(t):
				var b := _floor_base(q, t)
				sum += b
				cnt += 1
	var c := Color(0.27, 0.40, 0.18) if cnt == 0 else sum / float(cnt)
	var n := 0.55 * hash2(cx, cy, 11) + 0.45 * vnoise(cx / 3.0, cy / 3.0, 5)
	var k := 0.86 + n * 0.28
	return Color(c.r * k, c.g * k * (0.97 + 0.06 * hash2(cx, cy, 2)), c.b * k, 1.0)

func build_floor() -> ArrayMesh:
	var csz := (PrisonMap.W + 1) * (PrisonMap.H + 1)
	_cc = PackedColorArray()
	_cc.resize(csz)
	_cc_done = PackedByteArray()
	_cc_done.resize(csz)
	var acc := MeshAcc.new()
	acc.uv_scale = 0.5
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var p := Vector2i(x, y)
			var t := map.get_t(p)
			var x0 := x * S
			var z0 := y * S
			var x1 := x0 + S
			var z1 := z0 + S
			if _outdoor_type(t):
				var ca := _corner_col(x, y)
				var cb := _corner_col(x + 1, y)
				var cc := _corner_col(x + 1, y + 1)
				var cd := _corner_col(x, y + 1)
				acc.quad(Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1), ca, cb, cc, cd, Vector3.UP)
				continue
			if _is_wall(t):
				# floor under walls only matters at the very edge (never seen) – keep a cheap dark quad
				continue
			var base := _floor_base(p, t)
			var inset := 0.045
			var grout := MeshAcc.sh(base, 0.72)
			var ax := x0 + inset
			var az := z0 + inset
			var bx := x1 - inset
			var bz := z1 - inset
			# baked brightness per vertex
			var k00 := bright(x0, z0)
			var k10 := bright(x1, z0)
			var k11 := bright(x1, z1)
			var k01 := bright(x0, z1)
			var kc := bright((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			var g00 := MeshAcc.sh(grout, k00)
			var g10 := MeshAcc.sh(grout, k10)
			var g11 := MeshAcc.sh(grout, k11)
			var g01 := MeshAcc.sh(grout, k01)
			var c00 := MeshAcc.sh(base, lerpf(k00, kc, 0.35))
			var c10 := MeshAcc.sh(base, lerpf(k10, kc, 0.35))
			var c11 := MeshAcc.sh(base, lerpf(k11, kc, 0.35))
			var c01 := MeshAcc.sh(base, lerpf(k01, kc, 0.35))
			var o00 := Vector3(x0, 0, z0)
			var o10 := Vector3(x1, 0, z0)
			var o11 := Vector3(x1, 0, z1)
			var o01 := Vector3(x0, 0, z1)
			var i00 := Vector3(ax, 0, az)
			var i10 := Vector3(bx, 0, az)
			var i11 := Vector3(bx, 0, bz)
			var i01 := Vector3(ax, 0, bz)
			var up := Vector3.UP
			acc.quad(o00, o10, i10, i00, g00, g10, c10, c00, up)   # north strip
			acc.quad(i10, o10, o11, i11, c10, g10, g11, c11, up)   # east strip
			acc.quad(i01, i11, o11, o01, c01, c11, g11, g01, up)   # south strip
			acc.quad(o00, i00, i01, o01, g00, c00, c01, g01, up)   # west strip
			acc.quad(i00, i10, i11, i01, c00, c10, c11, c01, up)   # centre
	return acc.commit()

# ------------------------------------------------------------------ walls, doors, fences
func _wall_style(open_p: Vector2i) -> Array:
	var rt := _room_type(open_p)
	if rt == "yard" or rt == "":
		var t := map.get_t(open_p) if map.inb(open_p) else T_GRASS
		if _outdoor_type(t):
			return WALL_OUTSIDE
		return WALL_DEFAULT
	return WALL_STYLES.get(rt, WALL_DEFAULT)

func _build_walls_and_doors(acc: MeshAcc, roof: MeshAcc, fence: MeshAcc) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var p := Vector2i(x, y)
			var t := map.get_t(p)
			if _is_wall(t):
				for d in DIRS:
					var q: Vector2i = p + d
					if not _wall_at(q):
						_wall_face(acc, p, d, t == T_WALL_DMG)
				# roof cap (shadow caster; also closes the building when seen from above)
				var x0 := x * S
				var z0 := y * S
				var rc := Color(0.30, 0.30, 0.32)
				roof.quad(Vector3(x0, WALL_H, z0), Vector3(x0 + S, WALL_H, z0), Vector3(x0 + S, WALL_H, z0 + S), Vector3(x0, WALL_H, z0 + S), rc, rc, rc, rc, Vector3.UP)
			elif t == T_DOOR:
				_door(acc, p)
			elif t == T_FENCE:
				_fence_tile(acc, fence, p)
			elif t == T_GATE:
				_gate(acc, fence, p)

func _wall_face(acc: MeshAcc, p: Vector2i, d: Vector2i, damaged: bool) -> void:
	# d = direction from the wall tile towards the open tile
	var q: Vector2i = p + d
	var st: Array = _wall_style(q)
	var lower: Color = st[0]
	var upper: Color = st[1]
	var split: float = st[2]
	var rt := _room_type(q)
	if Data.ROOMS.has(rt):
		var tint: Color = Data.ROOMS[rt].color
		lower = lower.lerp(tint, 0.07)
		upper = upper.lerp(tint, 0.05)
	var j := 1.0 + (hash2(p.x, p.y, 20 + d.x * 3 + d.y) - 0.5) * 0.12
	lower = MeshAcc.sh(lower, j)
	upper = MeshAcc.sh(upper, j)
	if damaged:
		lower = MeshAcc.sh(lower, 0.72)
		upper = MeshAcc.sh(upper, 0.66)
	var x0 := p.x * S
	var z0 := p.y * S
	# endpoints of the face line (a -> b) and outward normal
	var a: Vector3
	var b: Vector3
	var n: Vector3
	if d == Vector2i(0, -1):
		a = Vector3(x0, 0, z0); b = Vector3(x0 + S, 0, z0); n = Vector3(0, 0, -1)
	elif d == Vector2i(1, 0):
		a = Vector3(x0 + S, 0, z0); b = Vector3(x0 + S, 0, z0 + S); n = Vector3(1, 0, 0)
	elif d == Vector2i(0, 1):
		a = Vector3(x0 + S, 0, z0 + S); b = Vector3(x0, 0, z0 + S); n = Vector3(0, 0, 1)
	else:
		a = Vector3(x0, 0, z0 + S); b = Vector3(x0, 0, z0); n = Vector3(-1, 0, 0)
	# brightness sampled slightly into the open side
	var ba := bright(a.x + n.x * 0.35, a.z + n.z * 0.35)
	var bb := bright(b.x + n.x * 0.35, b.z + n.z * 0.35)
	var rows: Array = []
	if split >= WALL_H:
		rows = [[0.0, 0.22, MeshAcc.sh(lower, 0.62)], [0.22, 2.85, lower], [2.85, WALL_H, MeshAcc.sh(lower, 0.8)]]
	else:
		var trim := MeshAcc.sh(lower, 0.65).lerp(Color(0.12, 0.12, 0.13), 0.35)
		rows = [[0.0, 0.2, MeshAcc.sh(lower, 0.6)], [0.2, split, lower], [split, split + 0.07, trim],
			[split + 0.07, 2.88, upper], [2.88, WALL_H, MeshAcc.sh(upper, 0.82)]]
	for r in rows:
		var y0: float = r[0]
		var y1: float = r[1]
		var col: Color = r[2]
		var k0 := lerpf(0.82, 1.0, y0 / WALL_H)
		var k1 := lerpf(0.82, 1.0, y1 / WALL_H)
		var va0 := MeshAcc.sh(col, ba * k0)
		var vb0 := MeshAcc.sh(col, bb * k0)
		var va1 := MeshAcc.sh(col, ba * k1)
		var vb1 := MeshAcc.sh(col, bb * k1)
		acc.quad(Vector3(a.x, y1, a.z), Vector3(b.x, y1, b.z), Vector3(b.x, y0, b.z), Vector3(a.x, y0, a.z), va1, vb1, vb0, va0, n)
	if damaged:
		_wall_damage(acc, p, a, b, n)

func _wall_damage(acc: MeshAcc, p: Vector2i, a: Vector3, b: Vector3, n: Vector3) -> void:
	var dir := (b - a) / S
	var o := n * 0.012
	var dark := Color(0.07, 0.065, 0.06)
	var hs := hash2(p.x, p.y, 40)
	# crack: zig-zag polyline
	var pt := a + dir * (0.25 + hs * 0.5) * S + Vector3(0, 2.7, 0) + o
	for i in 6:
		var step := dir * (hash2(p.x, p.y, 50 + i) - 0.5) * 0.4 + Vector3(0, -0.4 - hash2(p.x, p.y, 60 + i) * 0.15, 0)
		var nxt := pt + step
		acc.beam(pt, nxt, 0.03, dark)
		pt = nxt
	# missing chunk: dark patch
	var cx := a + dir * (0.35 + hash2(p.x, p.y, 70) * 0.3) * S + Vector3(0, 1.0 + hash2(p.x, p.y, 71) * 0.7, 0) + o * 1.5
	var w := dir * 0.32
	var hgt := Vector3(0, 0.38, 0)
	var hole := Color(0.14, 0.12, 0.10)
	acc.quad(cx - w + hgt, cx + w + hgt * 0.7, cx + w * 0.8 - hgt, cx - w * 0.9 - hgt * 0.8, hole, hole, hole, hole, n)
	var rub := Color(0.42, 0.40, 0.37)
	for i in 5:
		var rp := a + dir * (0.1 + hash2(p.x, p.y, 80 + i) * 0.8) * S + n * (0.15 + hash2(p.x, p.y, 90 + i) * 0.3)
		var sz := 0.08 + hash2(p.x, p.y, 100 + i) * 0.14
		acc.set_xf(Vector3(rp.x, sz * 0.5, rp.z), hash2(p.x, p.y, 110 + i) * TAU, hash2(p.x, p.y, 120 + i) * 0.6, hash2(p.x, p.y, 130 + i) * 0.6)
		acc.box(Vector3.ZERO, Vector3(sz * 1.4, sz, sz), MeshAcc.sh(rub, 0.8 + hash2(p.x, p.y, 140 + i) * 0.4))
	acc.clear_xf()

# ------------------------------------------------------------------ doors / gates
func _door(acc: MeshAcc, p: Vector2i) -> void:
	var c := Vector3((p.x + 0.5) * S, 0.0, (p.y + 0.5) * S)
	var l := _solidish(p + Vector2i(-1, 0))
	var r := _solidish(p + Vector2i(1, 0))
	var u := _solidish(p + Vector2i(0, -1))
	var d := _solidish(p + Vector2i(0, 1))
	var span_x := true
	if (u and d) and not (l and r):
		span_x = false
	# local frame: X along the wall (door width), Z along the passage
	var yaw := 0.0 if span_x else PI * 0.5
	# neighbours on the two sides of the passage
	var side_a := p + (Vector2i(0, -1) if span_x else Vector2i(-1, 0))
	var side_b := p + (Vector2i(0, 1) if span_x else Vector2i(1, 0))
	var fence_line := (map.get_t(p + Vector2i(-1, 0)) == T_FENCE and map.get_t(p + Vector2i(1, 0)) == T_FENCE) \
		or (map.get_t(p + Vector2i(0, -1)) == T_FENCE and map.get_t(p + Vector2i(0, 1)) == T_FENCE)
	var cellish := false
	for q in [side_a, side_b]:
		var rt := _room_type(q)
		if rt == "cell" or rt == "solitary":
			cellish = true
	var frame := Color(0.20, 0.22, 0.27)
	var bright_k := bright(c.x, c.z)
	frame = MeshAcc.sh(frame, bright_k)
	acc.set_xf(c, yaw)
	var hh := FENCE_H if fence_line else WALL_H
	# lintel (mask: no side faces against the neighbouring walls, no top)
	acc.box(Vector3(0, (2.35 + hh) * 0.5, 0), Vector3(S, hh - 2.35, S), MeshAcc.sh(Color(0.46, 0.46, 0.48), bright_k), 0b110010)
	# steel frame jambs at both openings
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			acc.box(Vector3(sx * 0.70, 1.2, sz * 0.72), Vector3(0.12, 2.4, 0.08), frame)
		acc.box(Vector3(0, 2.38, sz * 0.72), Vector3(1.5, 0.1, 0.08), frame)
	if fence_line:
		# tall posts to full fence height
		for sx in [-1.0, 1.0]:
			acc.box(Vector3(sx * 0.70, 1.75, 0), Vector3(0.14, 3.5, 0.14), DSTEEL)
	# the moving leaf is a separate animated node owned by the walker (see door_list)
	var left := hash2(p.x, p.y, 5) < 0.5
	door_list.append({"tile": p, "pos": c, "yaw": yaw, "bars": cellish or fence_line, "fence": fence_line,
		"hinge_left": left, "bright": bright_k})
	acc.clear_xf()
	# a room sign above the opening on the "room" side
	var best_text := ""
	var best_side := Vector2i.ZERO
	for pair in [[side_a, side_b], [side_b, side_a]]:
		var inner: Vector2i = pair[0]
		var outer: Vector2i = pair[1]
		var rt := _room_type(inner)
		var ot := _room_type(outer)
		if rt != "" and rt != "corridor" and ot != rt and Data.ROOMS.has(rt) and best_text == "":
			best_text = String(Data.ROOMS[rt].name).to_upper()
			if rt == "cell":
				best_text = "CELL %d" % _cell_number(inner)
			best_side = outer - p
	if best_text != "":
		var nrm := Vector3(best_side.x, 0, best_side.y)
		signs.append({"pos": c + nrm * (S * 0.5 + 0.02) + Vector3(0, 2.68, 0), "yaw": atan2(nrm.x, nrm.z), "text": best_text})

func _cell_number(p: Vector2i) -> int:
	var r := map.room_at(p)
	if r.is_empty():
		return 0
	var cells := map.rooms_of_type("cell")
	cells.sort_custom(func(a, b): return int(a.id) < int(b.id))
	for i in cells.size():
		if int(cells[i].id) == int(r.id):
			return i + 1
	return 0

## Vertical bar leaf; local Z extent = width, centred at pos. Used for cell doors, fence doors and gates.
func _bar_leaf(acc: MeshAcc, pos: Vector3, width: float, height: float, col: Color, along_z: bool) -> void:
	var n := int(width / 0.13)
	for i in n + 1:
		var o := -width * 0.5 + width * float(i) / n
		if along_z:
			acc.box(Vector3(pos.x, height * 0.5, pos.z + o), Vector3(0.04, height, 0.04), col)
		else:
			acc.box(Vector3(pos.x + o, height * 0.5, pos.z), Vector3(0.04, height, 0.04), col)
	for yy in [0.12, height * 0.5, height - 0.08]:
		if along_z:
			acc.box(Vector3(pos.x, yy, pos.z), Vector3(0.06, 0.07, width + 0.04), col)
		else:
			acc.box(Vector3(pos.x, yy, pos.z), Vector3(width + 0.04, 0.07, 0.06), col)

func _gate(acc: MeshAcc, fence: MeshAcc, p: Vector2i) -> void:
	var c := Vector3((p.x + 0.5) * S, 0.0, (p.y + 0.5) * S)
	var along_x := map.get_t(p + Vector2i(-1, 0)) == T_FENCE or map.get_t(p + Vector2i(1, 0)) == T_FENCE
	var yaw := 0.0 if along_x else PI * 0.5
	acc.set_xf(c, yaw)
	var steel := Color(0.22, 0.24, 0.27)
	for sx in [-1.0, 1.0]:
		acc.box(Vector3(sx * 0.72, 1.8, 0), Vector3(0.16, 3.6, 0.16), steel)
	acc.box(Vector3(0, 3.4, 0), Vector3(1.5, 0.18, 0.16), steel)
	# closed double leaf
	_bar_leaf(acc, Vector3(0, 0, 0), 1.3, 2.7, Color(0.15, 0.15, 0.17), false)
	acc.box(Vector3(0, 2.95, 0), Vector3(1.3, 0.06, 0.05), Color(0.15, 0.15, 0.17))
	# hazard stripe at the base of the leaf
	acc.box(Vector3(0, 0.34, 0.035), Vector3(1.3, 0.14, 0.012), Color(0.85, 0.65, 0.08))
	# padlock
	acc.box(Vector3(0, 1.1, 0.05), Vector3(0.1, 0.12, 0.05), Color(0.75, 0.6, 0.15))
	acc.clear_xf()
	_fence_tile(acc, fence, p, true)

const FENCE_CONN := [T_FENCE, T_GATE, T_DOOR, T_WALL, T_WALL_DMG]

func _fence_tile(acc: MeshAcc, fence: MeshAcc, p: Vector2i, skip_post := false) -> void:
	var cx := (p.x + 0.5) * S
	var cz := (p.y + 0.5) * S
	var post := Color(0.30, 0.32, 0.35)
	if not skip_post:
		acc.box(Vector3(cx, FENCE_H * 0.5 + 0.05, cz), Vector3(0.12, FENCE_H + 0.1, 0.12), post)
	var wire := Color(0.12, 0.12, 0.13)
	for i in 4:
		var q: Vector2i = p + DIRS[i]
		var conn := map.inb(q) and FENCE_CONN.has(map.get_t(q))
		if not conn:
			continue
		var dx: float = DIRS[i].x
		var dz: float = DIRS[i].y
		var ex := cx + dx * S * 0.5
		var ez := cz + dz * S * 0.5
		# chain-link panel (double sided material): centre -> edge
		var y0 := 0.12
		var y1 := FENCE_H - 0.12
		var along := absf(dx) > 0.5
		var u0 := (cx if along else cz) * 4.0
		var u1 := (ex if along else ez) * 4.0
		var pa := Vector3(cx, y1, cz)
		var pb := Vector3(ex, y1, ez)
		var pc := Vector3(ex, y0, ez)
		var pd := Vector3(cx, y0, cz)
		fence.quad_uv(pa, pb, pc, pd, Color(0.62, 0.64, 0.66), Vector2(u0, y1 * 4.0), Vector2(u1, y1 * 4.0), Vector2(u1, y0 * 4.0), Vector2(u0, y0 * 4.0))
		# rails + barbed wire
		var mid := Vector3((cx + ex) * 0.5, 0, (cz + ez) * 0.5)
		var ln := S * 0.5
		var sx := absf(dx) * ln + (1.0 - absf(dx)) * 0.05
		var sz := absf(dz) * ln + (1.0 - absf(dz)) * 0.05
		acc.box(Vector3(mid.x, FENCE_H - 0.05, mid.z), Vector3(sx, 0.06, sz), post)
		acc.box(Vector3(mid.x, 0.1, mid.z), Vector3(sx, 0.05, sz), post)
		for wy in [FENCE_H + 0.12, FENCE_H + 0.24]:
			acc.box(Vector3(mid.x, wy, mid.z), Vector3(maxf(sx * 0.98, 0.02), 0.02, maxf(sz * 0.98, 0.02)), wire)

# ------------------------------------------------------------------ roof & fixtures
func _build_roof(roof: MeshAcc) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := map.idx(Vector2i(x, y))
			if _roof[i] == 0:
				continue
			var x0 := x * S
			var z0 := y * S
			var x1 := x0 + S
			var z1 := z0 + S
			var base := Color(0.58, 0.58, 0.57)
			var down := Vector3.DOWN
			var ca := MeshAcc.sh(base, bright(x0, z0) * 1.05)
			var cb := MeshAcc.sh(base, bright(x1, z0) * 1.05)
			var cc := MeshAcc.sh(base, bright(x1, z1) * 1.05)
			var cd := MeshAcc.sh(base, bright(x0, z1) * 1.05)
			roof.quad(Vector3(x0, WALL_H, z0), Vector3(x1, WALL_H, z0), Vector3(x1, WALL_H, z1), Vector3(x0, WALL_H, z1), ca, cb, cc, cd, down)

func _build_fixtures(fix: MeshAcc, roof: MeshAcc) -> void:
	for f in fixtures:
		var pos: Vector3 = f.pos
		var col: Color = f.col
		var ax: bool = f.along_x
		var size := Vector3(0.9, 0.03, 0.2) if ax else Vector3(0.2, 0.03, 0.9)
		# housing (part of the roof mesh, dark) + glowing tube underneath
		roof.box(Vector3(pos.x, WALL_H - 0.03, pos.z), size + Vector3(0.1, 0.03, 0.1), Color(0.2, 0.2, 0.22), 0b111110)
		fix.box(Vector3(pos.x, WALL_H - 0.075, pos.z), size, col, 0b000010)

## Lamp posts on the perimeter fence (lit at night, pooled with the indoor fixtures by the walker).
func _build_lamps(acc: MeshAcc, lamp: MeshAcc) -> void:
	var o := map.owned
	var centre := Vector2(o.position.x + o.size.x * 0.5, o.position.y + o.size.y * 0.5)
	for y in range(o.position.y, o.end.y):
		for x in range(o.position.x, o.end.x):
			var p := Vector2i(x, y)
			if map.get_t(p) != T_FENCE or (x * 3 + y * 5) % 7 != 0:
				continue
			var along_x := map.get_t(p + Vector2i(-1, 0)) == T_FENCE and map.get_t(p + Vector2i(1, 0)) == T_FENCE
			var along_y := map.get_t(p + Vector2i(0, -1)) == T_FENCE and map.get_t(p + Vector2i(0, 1)) == T_FENCE
			if not (along_x or along_y):
				continue
			var inward := Vector3.ZERO
			if along_x:
				inward = Vector3(0, 0, 1.0 if centre.y > y + 0.5 else -1.0)
			else:
				inward = Vector3(1.0 if centre.x > x + 0.5 else -1.0, 0, 0)
			var c := Vector3((x + 0.5) * S, 0.0, (y + 0.5) * S)
			var steel := Color(0.22, 0.24, 0.27)
			acc.box(c + Vector3(0, 2.7, 0), Vector3(0.16, 5.4, 0.16), steel)
			acc.beam(c + Vector3(0, 5.25, 0), c + inward * 1.0 + Vector3(0, 5.38, 0), 0.08, steel)
			var hp := c + inward * 1.0 + Vector3(0, 5.3, 0)
			acc.box(hp, Vector3(0.6, 0.1, 0.34) if along_x else Vector3(0.34, 0.1, 0.6), Color(0.12, 0.12, 0.13))
			lamp.box(hp + Vector3(0, -0.07, 0), Vector3(0.52, 0.04, 0.26) if along_x else Vector3(0.26, 0.04, 0.52), Color(1.0, 0.94, 0.78), 0b000010)
			lamps.append({"pos": hp + Vector3(0, -0.4, 0), "col": Color(1.0, 0.9, 0.7), "outdoor": true})

# ------------------------------------------------------------------ objects
func _build_objects(acc: MeshAcc) -> void:
	acc.uv_scale = 0.8
	for p in map.objects:
		if not rect.has_point(p):
			continue
		_obj(acc, p, String(map.objects[p].type))
	acc.uv_scale = 0.4

const MODEL_FILE := {"bed": "bunk", "bed_rusty": "bunk_rusty"}

func _obj(a: MeshAcc, p: Vector2i, type: String) -> void:
	var c := Vector3((p.x + 0.5) * S, 0.0, (p.y + 0.5) * S)
	var hs := hash2(p.x, p.y, 7)
	var yaw := object_yaw(map, p)
	if wall_dir(map, p) == Vector2i.ZERO and type in ["debris", "rat_nest", "bed_rusty", "crt", "server", "generator_broken", "stove_broken", "toilet_broken"]:
		yaw = hs * TAU
	if type == "school_desk":
		# students face the room's chalkboard (desk front = +Z)
		var r: Dictionary = map.room_at(p)
		if not r.is_empty():
			for q in map.find_object("chalkboard", r):
				var d := Vector2(q - p)
				yaw = atan2(d.x, d.y)
				break
	var file := "res://assets/models/%s.glb" % MODEL_FILE.get(type, type)
	if ResourceLoader.exists(file):
		var pos := c
		if type == "bed" or type == "bed_rusty":
			pos += bunk_offset(map, p)
		prop_list.append({"file": file, "pos": pos, "yaw": yaw, "type": type})
		return
	a.set_xf(c, yaw)
	# objects are lit by the baked brightness of their tile
	var k := bright(c.x, c.z)
	a.ao = 0.7
	match type:
		"bed": _bunk(a, false, hs, k)
		"bed_rusty": _bunk(a, true, hs, k)
		"toilet": _toilet(a, false, hs, k)
		"toilet_broken": _toilet(a, true, hs, k)
		"table": _table(a, hs, k)
		"stove": _stove(a, false, hs, k)
		"stove_broken": _stove(a, true, hs, k)
		"fridge": _fridge(a, k)
		"shower": _shower(a, false, hs, k)
		"shower_broken": _shower(a, true, hs, k)
		"desk": _desk(a, hs, k)
		"workbench": _workbench(a, hs, k)
		"laundry": _laundry(a, k)
		"weights": _weights(a, k)
		"tv": _tv(a, k)
		"camera": _camera(a, false, hs, k)
		"camera_broken": _camera(a, true, hs, k)
		"phone": _phone(a, k)
		"medbed": _medbed(a, k)
		"generator": _generator(a, false, k)
		"generator_broken": _generator(a, true, k)
		"bookshelf": _bookshelf(a, hs, k)
		"crt": _crt(a, hs, k)
		"server": _server(a, hs, k)
		"debris": _debris(a, p, k)
		"rat_nest": _rat_nest(a, p, k)
		_:
			a.box(Vector3(0, 0.3, 0), Vector3(0.6, 0.6, 0.6), Color(0.8, 0.2, 0.8) * k)
	a.clear_xf()

func _bunk(a: MeshAcc, rusty: bool, hs: float, k: float) -> void:
	var frame := MeshAcc.sh(DRUST if rusty else DSTEEL, k)
	var mat := MeshAcc.sh(Color(0.28, 0.33, 0.44) if not rusty else Color(0.34, 0.30, 0.26), k)
	var pillow := MeshAcc.sh(Color(0.86, 0.85, 0.80) if not rusty else Color(0.55, 0.52, 0.45), k)
	var blanket := MeshAcc.sh(Color(0.40, 0.42, 0.34) if not rusty else Color(0.25, 0.22, 0.19), k)
	var z0 := -0.75
	var z1 := 1.15
	var zc := 0.2
	var ln := z1 - z0
	for sx in [-1.0, 1.0]:
		for zz in [z0 + 0.04, z1 - 0.04]:
			a.box(Vector3(sx * 0.45, 0.85, zz), Vector3(0.05, 1.7, 0.05), frame)
	# lower bunk
	a.box(Vector3(0, 0.35, zc), Vector3(0.92, 0.05, ln), frame)
	a.box(Vector3(0, 0.40, zc), Vector3(0.84, 0.10, ln - 0.1), mat)
	a.box(Vector3(0, 0.51, z0 + 0.3), Vector3(0.5, 0.1, 0.32), pillow)
	a.box(Vector3(0, 0.46, zc + 0.35), Vector3(0.86, 0.04, 0.9), blanket)
	# upper bunk
	if rusty:
		a.sub_xf(Vector3(0, 1.22, zc), 0.07, 0.0)
	a.box(Vector3(0, 0.0, 0) if rusty else Vector3(0, 1.20, zc), Vector3(0.92, 0.05, ln), frame)
	a.box(Vector3(0, 0.05, 0) if rusty else Vector3(0, 1.25, zc), Vector3(0.84, 0.10, ln - 0.1), mat)
	if rusty:
		a.end_sub()
	else:
		a.box(Vector3(0, 1.36, z0 + 0.3), Vector3(0.5, 0.1, 0.32), pillow)
		a.box(Vector3(0, 1.31, zc + 0.35), Vector3(0.86, 0.04, 0.9), blanket)
	# guard rail + ladder at the foot
	a.box(Vector3(-0.45, 1.45, zc), Vector3(0.03, 0.04, ln - 0.2), frame)
	for yy in [0.45, 0.8, 1.15]:
		a.box(Vector3(0.45, yy, z1 + 0.02), Vector3(0.05, 0.03, 0.05), frame)
		a.box(Vector3(0.0, yy, z1 + 0.04), Vector3(0.9, 0.03, 0.03), frame)
	if rusty:
		# stains and a broken slat
		a.box(Vector3(0.1, 0.46, zc), Vector3(0.3, 0.012, 0.4), Color(0.18, 0.12, 0.08) * k)

func _toilet(a: MeshAcc, broken: bool, hs: float, k: float) -> void:
	var porc := MeshAcc.sh(Color(0.88, 0.88, 0.84) if not broken else Color(0.62, 0.58, 0.50), k)
	var dark := MeshAcc.sh(Color(0.12, 0.12, 0.13), k)
	if broken:
		a.sub_xf(Vector3(0, 0, -0.25), 0.0, 0.22 if hs < 0.5 else -0.22)
		a.prism(Vector3(0, 0.22, 0), 0.19, 0.36, 1, porc, 8)
		a.prism(Vector3(0, 0.40, 0), 0.2, 0.04, 1, MeshAcc.sh(porc, 0.7), 8)
		a.end_sub()
		a.box(Vector3(0.0, 0.5, -0.62), Vector3(0.4, 0.28, 0.16), porc)
		a.box(Vector3(0.0, 0.7, -0.62), Vector3(0.22, 0.12, 0.14), MeshAcc.sh(porc, 0.8))
		for i in 5:
			var sx := (hash2(i, 3, 4) - 0.5) * 0.9
			var sz := (hash2(i, 5, 4) - 0.5) * 0.7
			a.box(Vector3(sx, 0.025, sz + 0.1), Vector3(0.1, 0.05, 0.08), MeshAcc.sh(porc, 0.75))
		a.box(Vector3(0.05, 0.012, 0.25), Vector3(0.7, 0.01, 0.55), Color(0.10, 0.12, 0.14) * k)
	else:
		a.prism(Vector3(0, 0.12, -0.3), 0.16, 0.24, 1, porc, 8)
		a.prism(Vector3(0, 0.30, -0.28), 0.21, 0.28, 1, porc, 10)
		a.prism(Vector3(0, 0.45, -0.28), 0.215, 0.04, 1, MeshAcc.sh(porc, 0.85), 10)
		a.prism(Vector3(0, 0.46, -0.28), 0.14, 0.02, 1, MeshAcc.sh(Color(0.25, 0.4, 0.5), k), 8)
		a.box(Vector3(0, 0.58, -0.62), Vector3(0.44, 0.42, 0.18), porc)
		a.box(Vector3(0.12, 0.8, -0.62), Vector3(0.06, 0.04, 0.06), dark)

func _table(a: MeshAcc, hs: float, k: float) -> void:
	var top := MeshAcc.sh(Color(0.60, 0.56, 0.46), k)
	var leg := MeshAcc.sh(DSTEEL, k)
	a.box(Vector3(0, 0.78, 0), Vector3(1.4, 0.06, 0.78), top)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			a.box(Vector3(sx * 0.62, 0.38, sz * 0.32), Vector3(0.06, 0.76, 0.06), leg)
	for sz in [-1.0, 1.0]:
		a.box(Vector3(0, 0.46, sz * 0.58), Vector3(1.3, 0.05, 0.24), MeshAcc.sh(Color(0.36, 0.30, 0.24), k))
		for sx in [-1.0, 1.0]:
			a.box(Vector3(sx * 0.55, 0.22, sz * 0.58), Vector3(0.05, 0.44, 0.05), leg)
	# trays
	for i in 2:
		if hash2(i, int(hs * 100.0), 9) < 0.7:
			var tx := -0.35 + 0.7 * i
			var tz := 0.0
			a.box(Vector3(tx, 0.815, tz), Vector3(0.34, 0.02, 0.24), MeshAcc.sh(Color(0.45, 0.47, 0.5), k))
			var fc := Color(0.75, 0.6, 0.3) if hash2(i, int(hs * 100.0), 10) < 0.5 else Color(0.5, 0.65, 0.3)
			a.box(Vector3(tx - 0.07, 0.835, tz), Vector3(0.12, 0.03, 0.12), MeshAcc.sh(fc, k))
			a.box(Vector3(tx + 0.09, 0.83, tz), Vector3(0.1, 0.02, 0.14), MeshAcc.sh(Color(0.75, 0.72, 0.65), k))

func _stove(a: MeshAcc, broken: bool, hs: float, k: float) -> void:
	var body := MeshAcc.sh(Color(0.72, 0.73, 0.76) if not broken else RUST, k)
	var topc := MeshAcc.sh(BLACK, k)
	a.box(Vector3(0, 0.45, -0.05), Vector3(1.05, 0.9, 0.7), body)
	a.box(Vector3(0, 0.92, -0.05), Vector3(1.05, 0.04, 0.72), topc)
	a.box(Vector3(0, 1.1, -0.38), Vector3(1.05, 0.32, 0.06), body)
	# burners
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			if broken and hash2(int(sx), int(sz), int(hs * 50.0)) < 0.5:
				continue
			a.prism(Vector3(sx * 0.25, 0.96, -0.05 + sz * 0.16), 0.11, 0.025, 1, MeshAcc.sh(Color(0.2, 0.2, 0.22), k), 8)
	# oven door and knobs
	if broken:
		a.sub_xf(Vector3(0, 0.1, 0.3), -1.0, 0.0)
		a.box(Vector3(0, 0.25, 0.02), Vector3(0.8, 0.5, 0.04), MeshAcc.sh(RUST, k * 0.8))
		a.end_sub()
		a.box(Vector3(0, 0.38, 0.0), Vector3(0.8, 0.4, 0.3), BLACK)
	else:
		a.box(Vector3(0, 0.38, 0.31), Vector3(0.8, 0.5, 0.03), MeshAcc.sh(Color(0.35, 0.36, 0.4), k))
		a.box(Vector3(0, 0.62, 0.34), Vector3(0.6, 0.03, 0.03), MeshAcc.sh(STEEL, k))
		a.box(Vector3(0, 0.82, 0.31), Vector3(0.9, 0.08, 0.03), MeshAcc.sh(Color(0.2, 0.2, 0.22), k))
		for i in 4:
			a.box(Vector3(-0.33 + i * 0.22, 0.82, 0.335), Vector3(0.06, 0.06, 0.03), MeshAcc.sh(Color(0.85, 0.2, 0.15), k))

func _fridge(a: MeshAcc, k: float) -> void:
	var body := MeshAcc.sh(Color(0.84, 0.86, 0.88), k)
	a.box(Vector3(0, 0.92, -0.1), Vector3(0.82, 1.84, 0.7), body)
	a.box(Vector3(0, 0.62, 0.255), Vector3(0.8, 0.01, 0.02), MeshAcc.sh(Color(0.3, 0.3, 0.32), k))
	a.box(Vector3(-0.3, 1.2, 0.27), Vector3(0.04, 0.4, 0.04), MeshAcc.sh(STEEL, k))
	a.box(Vector3(-0.3, 0.35, 0.27), Vector3(0.04, 0.22, 0.04), MeshAcc.sh(STEEL, k))
	a.box(Vector3(0, 0.03, 0.0), Vector3(0.8, 0.06, 0.6), MeshAcc.sh(DSTEEL, k))

func _shower(a: MeshAcc, broken: bool, hs: float, k: float) -> void:
	var pipe := MeshAcc.sh(STEEL if not broken else RUST, k)
	a.box(Vector3(0, 0.012, 0.0), Vector3(1.3, 0.024, 1.3), MeshAcc.sh(Color(0.46, 0.58, 0.64) if not broken else Color(0.34, 0.36, 0.34), k))
	a.prism(Vector3(0, 0.03, 0.2), 0.11, 0.02, 1, MeshAcc.sh(BLACK, k), 8)
	if broken:
		a.prism(Vector3(0.1, 1.0, -0.66), 0.03, 2.0, 1, pipe, 6)
		a.sub_xf(Vector3(0.1, 2.0, -0.66), 0.0, 0.9)
		a.prism(Vector3(0, 0.0, 0.0), 0.025, 0.4, 1, pipe, 6)
		a.prism(Vector3(0, 0.2, 0.0), 0.1, 0.05, 1, MeshAcc.sh(DRUST, k), 8)
		a.end_sub()
		a.box(Vector3(0.0, 0.015, 0.4), Vector3(0.6, 0.01, 0.5), Color(0.12, 0.16, 0.16))
	else:
		a.prism(Vector3(0, 1.1, -0.66), 0.03, 2.2, 1, pipe, 6)
		a.prism(Vector3(0, 2.15, -0.5), 0.03, 0.32, 2, pipe, 6)
		a.sub_xf(Vector3(0, 2.12, -0.36), 0.5, 0.0)
		a.prism(Vector3(0, 0, 0), 0.12, 0.05, 1, MeshAcc.sh(Color(0.75, 0.77, 0.8), k), 10)
		a.end_sub()
		a.box(Vector3(0.2, 1.1, -0.68), Vector3(0.08, 0.08, 0.05), MeshAcc.sh(Color(0.2, 0.4, 0.75), k))

func _desk(a: MeshAcc, hs: float, k: float) -> void:
	var wood := MeshAcc.sh(DWOOD, k)
	a.box(Vector3(0, 0.74, 0), Vector3(1.4, 0.05, 0.72), MeshAcc.sh(Color(0.40, 0.27, 0.16), k))
	a.box(Vector3(-0.63, 0.36, 0), Vector3(0.12, 0.72, 0.68), wood)
	a.box(Vector3(0.5, 0.36, 0), Vector3(0.36, 0.72, 0.68), wood)
	for i in 3:
		a.box(Vector3(0.5, 0.2 + i * 0.22, 0.345), Vector3(0.3, 0.17, 0.02), MeshAcc.sh(Color(0.36, 0.24, 0.14), k))
		a.box(Vector3(0.5, 0.2 + i * 0.22, 0.36), Vector3(0.08, 0.02, 0.02), MeshAcc.sh(STEEL, k))
	a.box(Vector3(-0.1, 0.4, -0.3), Vector3(1.0, 0.6, 0.04), wood)
	# monitor + keyboard + papers
	a.box(Vector3(-0.1, 1.0, -0.12), Vector3(0.5, 0.3, 0.04), MeshAcc.sh(BLACK, k))
	a.box(Vector3(-0.1, 1.0, -0.095), Vector3(0.44, 0.24, 0.01), Color(0.28, 0.55, 0.45) * k)
	a.box(Vector3(-0.1, 0.83, -0.12), Vector3(0.1, 0.1, 0.06), MeshAcc.sh(BLACK, k))
	a.box(Vector3(-0.1, 0.775, 0.12), Vector3(0.42, 0.02, 0.14), MeshAcc.sh(Color(0.2, 0.2, 0.22), k))
	a.box(Vector3(0.5, 0.775, 0.0), Vector3(0.22, 0.012, 0.3), MeshAcc.sh(Color(0.85, 0.84, 0.78), k))
	a.box(Vector3(-0.58, 0.9, -0.2), Vector3(0.05, 0.25, 0.05), MeshAcc.sh(DSTEEL, k))
	a.box(Vector3(-0.56, 1.03, -0.12), Vector3(0.14, 0.05, 0.1), MeshAcc.sh(Color(0.8, 0.65, 0.2), k))

func _workbench(a: MeshAcc, hs: float, k: float) -> void:
	var steel := MeshAcc.sh(DSTEEL, k)
	a.box(Vector3(0, 0.88, 0), Vector3(1.4, 0.1, 0.72), MeshAcc.sh(Color(0.48, 0.34, 0.2), k))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			a.box(Vector3(sx * 0.64, 0.42, sz * 0.3), Vector3(0.07, 0.84, 0.07), steel)
	a.box(Vector3(0, 0.3, 0), Vector3(1.3, 0.04, 0.6), steel)
	a.box(Vector3(0, 1.55, -0.7), Vector3(1.3, 0.9, 0.03), MeshAcc.sh(Color(0.52, 0.42, 0.3), k))
	for i in 6:
		var tc := Color(0.7, 0.2, 0.15) if i % 3 == 0 else (STEEL if i % 3 == 1 else Color(0.85, 0.7, 0.15))
		a.box(Vector3(-0.5 + i * 0.2, 1.55 + (hash2(i, 1, 2) - 0.5) * 0.4, -0.67), Vector3(0.06, 0.28, 0.03), MeshAcc.sh(tc, k))
	a.box(Vector3(0.5, 1.0, 0.15), Vector3(0.14, 0.12, 0.2), MeshAcc.sh(Color(0.2, 0.3, 0.55), k))
	a.box(Vector3(-0.3, 0.97, 0.05), Vector3(0.3, 0.05, 0.12), MeshAcc.sh(STEEL, k))

func _laundry(a: MeshAcc, k: float) -> void:
	var body := MeshAcc.sh(Color(0.88, 0.89, 0.9), k)
	a.box(Vector3(0, 0.46, -0.1), Vector3(0.82, 0.92, 0.72), body)
	a.prism(Vector3(0, 0.45, 0.27), 0.27, 0.05, 2, MeshAcc.sh(Color(0.35, 0.37, 0.42), k), 12)
	a.prism(Vector3(0, 0.45, 0.30), 0.21, 0.04, 2, MeshAcc.sh(Color(0.25, 0.45, 0.6), k), 12)
	a.box(Vector3(0, 0.84, 0.27), Vector3(0.78, 0.12, 0.04), MeshAcc.sh(Color(0.25, 0.27, 0.3), k))
	a.box(Vector3(-0.25, 0.84, 0.3), Vector3(0.12, 0.05, 0.02), MeshAcc.sh(Color(0.25, 0.7, 0.35), k))
	a.box(Vector3(0.2, 0.84, 0.3), Vector3(0.1, 0.05, 0.02), MeshAcc.sh(Color(0.85, 0.3, 0.2), k))

func _weights(a: MeshAcc, k: float) -> void:
	var pad := MeshAcc.sh(Color(0.12, 0.12, 0.14), k)
	var steel := MeshAcc.sh(DSTEEL, k)
	a.box(Vector3(0, 0.42, 0.1), Vector3(0.34, 0.1, 1.0), pad)
	for sz in [-0.3, 0.5]:
		a.box(Vector3(0, 0.2, sz), Vector3(0.4, 0.4, 0.05), steel)
	for sx in [-0.4, 0.4]:
		a.box(Vector3(sx, 0.55, -0.35), Vector3(0.05, 1.0, 0.05), steel)
	a.prism(Vector3(0, 0.95, -0.35), 0.025, 1.6, 0, MeshAcc.sh(STEEL, k), 6)
	for sx in [-0.62, -0.7, 0.62, 0.7]:
		a.prism(Vector3(sx, 0.95, -0.35), 0.2 if absf(sx) < 0.65 else 0.16, 0.05, 0, MeshAcc.sh(Color(0.14, 0.14, 0.16), k), 10)

func _tv(a: MeshAcc, k: float) -> void:
	var wood := MeshAcc.sh(Color(0.30, 0.21, 0.14), k)
	a.box(Vector3(0, 0.3, -0.1), Vector3(1.1, 0.6, 0.5), wood)
	a.box(Vector3(0, 0.9, -0.1), Vector3(0.92, 0.56, 0.08), MeshAcc.sh(BLACK, k))
	a.box(Vector3(0, 0.9, -0.055), Vector3(0.84, 0.48, 0.01), Color(0.35, 0.6, 0.85) * (0.85 + 0.15 * k))
	a.box(Vector3(0, 0.62, -0.1), Vector3(0.25, 0.06, 0.15), MeshAcc.sh(BLACK, k))

func _camera(a: MeshAcc, broken: bool, hs: float, k: float) -> void:
	# mounted on the wall behind (local -Z), high up
	var body := MeshAcc.sh(Color(0.78, 0.78, 0.8) if not broken else Color(0.35, 0.33, 0.30), k)
	a.box(Vector3(0, 2.62, -0.7), Vector3(0.08, 0.2, 0.1), MeshAcc.sh(DSTEEL, k))
	if broken:
		a.sub_xf(Vector3(0, 2.55, -0.55), 0.6, 0.35)
	else:
		a.sub_xf(Vector3(0, 2.55, -0.55), 0.3, 0.0)
	a.box(Vector3(0, 0, 0.12), Vector3(0.16, 0.14, 0.34), body)
	a.prism(Vector3(0, 0, 0.32), 0.06, 0.06, 2, MeshAcc.sh(BLACK, k), 8)
	a.box(Vector3(0.05, 0.05, 0.3), Vector3(0.025, 0.025, 0.02), Color(1.0, 0.1, 0.1) if not broken else Color(0.2, 0.05, 0.05))
	a.end_sub()
	if broken:
		a.box(Vector3(0.0, 2.2, -0.7), Vector3(0.02, 0.5, 0.02), BLACK)

func _phone(a: MeshAcc, k: float) -> void:
	var steel := MeshAcc.sh(DSTEEL, k)
	a.box(Vector3(0, 0.7, -0.2), Vector3(0.12, 1.4, 0.12), steel)
	a.box(Vector3(0, 1.28, 0.0), Vector3(0.4, 0.55, 0.22), MeshAcc.sh(Color(0.2, 0.3, 0.5), k))
	a.box(Vector3(0, 1.62, 0.0), Vector3(0.44, 0.06, 0.26), MeshAcc.sh(Color(0.14, 0.14, 0.16), k))
	a.box(Vector3(0, 1.4, 0.115), Vector3(0.24, 0.14, 0.01), Color(0.25, 0.55, 0.3) * k)
	a.box(Vector3(0, 1.2, 0.12), Vector3(0.2, 0.14, 0.01), MeshAcc.sh(Color(0.7, 0.7, 0.72), k))
	a.box(Vector3(-0.23, 1.28, 0.05), Vector3(0.05, 0.3, 0.07), MeshAcc.sh(BLACK, k))

func _medbed(a: MeshAcc, k: float) -> void:
	var frame := MeshAcc.sh(STEEL, k)
	for sx in [-1.0, 1.0]:
		for sz in [-0.7, 1.0]:
			a.box(Vector3(sx * 0.4, 0.3, sz), Vector3(0.05, 0.6, 0.05), frame)
	a.box(Vector3(0, 0.62, 0.15), Vector3(0.86, 0.05, 1.9), frame)
	a.box(Vector3(0, 0.7, 0.15), Vector3(0.8, 0.12, 1.84), MeshAcc.sh(Color(0.9, 0.93, 0.95), k))
	a.box(Vector3(0, 0.8, -0.5), Vector3(0.5, 0.1, 0.34), MeshAcc.sh(WHITE, k))
	a.box(Vector3(0, 0.78, 0.45), Vector3(0.82, 0.05, 0.9), MeshAcc.sh(Color(0.4, 0.62, 0.7), k))
	a.box(Vector3(0.48, 1.0, 0.5), Vector3(0.03, 0.04, 0.9), frame)
	a.box(Vector3(0.55, 0.9, -0.6), Vector3(0.04, 1.8, 0.04), frame)
	a.box(Vector3(0.55, 1.75, -0.55), Vector3(0.14, 0.2, 0.06), MeshAcc.sh(Color(0.7, 0.85, 0.9), k))

func _generator(a: MeshAcc, broken: bool, k: float) -> void:
	var body := MeshAcc.sh(Color(0.20, 0.46, 0.26) if not broken else Color(0.30, 0.32, 0.20), k)
	var dark := MeshAcc.sh(Color(0.10, 0.10, 0.11), k)
	a.box(Vector3(0, 0.12, 0), Vector3(1.3, 0.24, 1.1), dark)
	a.box(Vector3(0, 0.7, -0.02), Vector3(1.2, 0.95, 1.0), body)
	a.box(Vector3(0, 1.22, -0.02), Vector3(1.22, 0.1, 1.02), MeshAcc.sh(body, 0.8))
	a.box(Vector3(-0.2, 0.7, 0.51), Vector3(0.6, 0.6, 0.03), dark)
	for i in 6:
		a.box(Vector3(-0.2, 0.5 + i * 0.09, 0.53), Vector3(0.56, 0.03, 0.02), MeshAcc.sh(Color(0.3, 0.3, 0.32), k))
	a.box(Vector3(0.42, 0.85, 0.51), Vector3(0.3, 0.32, 0.03), MeshAcc.sh(Color(0.2, 0.2, 0.22), k))
	var lc := Color(0.2, 0.9, 0.3) if not broken else Color(0.8, 0.1, 0.1)
	a.box(Vector3(0.36, 0.9, 0.53), Vector3(0.06, 0.06, 0.02), lc)
	a.box(Vector3(0.48, 0.9, 0.53), Vector3(0.06, 0.06, 0.02), Color(0.9, 0.7, 0.1) if not broken else Color(0.15, 0.1, 0.05))
	a.box(Vector3(0, 0.55, 0.52), Vector3(1.0, 0.1, 0.01), Color(0.9, 0.7, 0.05) * k)
	if broken:
		a.sub_xf(Vector3(0.35, 1.27, -0.3), 0.0, 0.3)
		a.prism(Vector3(0, 0.35, 0), 0.07, 0.7, 1, MeshAcc.sh(DRUST, k), 8)
		a.end_sub()
		a.box(Vector3(-0.2, 0.7, 0.0), Vector3(0.5, 0.5, 0.52), Color(0.06, 0.05, 0.04))
	else:
		a.prism(Vector3(0.35, 1.7, -0.3), 0.07, 0.8, 1, MeshAcc.sh(DSTEEL, k), 8)
		a.prism(Vector3(0.35, 2.12, -0.3), 0.09, 0.05, 1, MeshAcc.sh(BLACK, k), 8)

func _bookshelf(a: MeshAcc, hs: float, k: float) -> void:
	var wood := MeshAcc.sh(DWOOD, k)
	a.box(Vector3(0, 0.95, -0.55), Vector3(1.3, 1.9, 0.04), wood)
	for sx in [-1.0, 1.0]:
		a.box(Vector3(sx * 0.63, 0.95, -0.37), Vector3(0.05, 1.9, 0.4), wood)
	for i in 6:
		a.box(Vector3(0, 0.05 + i * 0.37, -0.37), Vector3(1.3, 0.04, 0.4), wood)
	for row in 5:
		var x := -0.55
		var idx := 0
		while x < 0.5:
			var w := 0.05 + hash2(row, idx, int(hs * 90.0)) * 0.09
			var h := 0.22 + hash2(idx, row, 5) * 0.13
			var bc := Color.from_hsv(hash2(row * 7 + idx, 3, 8), 0.4 + hash2(idx, row, 6) * 0.3, 0.45 + hash2(idx, row, 9) * 0.3)
			a.box(Vector3(x + w * 0.5, 0.07 + row * 0.37 + h * 0.5, -0.36), Vector3(w, h, 0.26), MeshAcc.sh(bc, k))
			x += w + 0.005
			idx += 1
			if hash2(row, idx, 12) < 0.08:
				x += 0.15

func _crt(a: MeshAcc, hs: float, k: float) -> void:
	var beige := MeshAcc.sh(Color(0.62, 0.58, 0.46), k)
	a.box(Vector3(0, 0.38, 0), Vector3(0.9, 0.76, 0.6), MeshAcc.sh(Color(0.35, 0.33, 0.30), k))
	a.box(Vector3(0, 1.0, -0.05), Vector3(0.58, 0.5, 0.5), beige)
	a.box(Vector3(0, 1.0, 0.0), Vector3(0.5, 0.42, 0.52), MeshAcc.sh(beige, 0.9))
	a.box(Vector3(0, 1.0, 0.255), Vector3(0.42, 0.34, 0.015), Color(0.05, 0.1, 0.07))
	a.box(Vector3(0, 0.79, 0.12), Vector3(0.5, 0.03, 0.16), MeshAcc.sh(Color(0.58, 0.54, 0.42), k))
	a.box(Vector3(0.3, 1.0, -0.1), Vector3(0.05, 0.4, 0.3), MeshAcc.sh(beige, 0.7))

func _server(a: MeshAcc, hs: float, k: float) -> void:
	var body := MeshAcc.sh(Color(0.16, 0.17, 0.19), k)
	a.box(Vector3(0, 0.95, -0.1), Vector3(0.72, 1.9, 0.8), body)
	for i in 8:
		var y := 0.2 + i * 0.22
		a.box(Vector3(0, y, 0.31), Vector3(0.62, 0.16, 0.02), MeshAcc.sh(Color(0.26, 0.27, 0.3), k))
		for j in 4:
			var lc := Color(0.1, 0.7, 0.25) if hash2(i, j, int(hs * 60.0)) < 0.5 else Color(0.8, 0.5, 0.1)
			if hash2(i, j, 33) < 0.3:
				lc = Color(0.15, 0.15, 0.15)
			a.box(Vector3(-0.2 + j * 0.06, y, 0.325), Vector3(0.025, 0.025, 0.01), lc)
	a.box(Vector3(0, 1.93, -0.1), Vector3(0.74, 0.04, 0.82), MeshAcc.sh(DSTEEL, k))

func _debris(a: MeshAcc, p: Vector2i, k: float) -> void:
	var cols: Array = [Color(0.45, 0.44, 0.42), Color(0.36, 0.30, 0.24), Color(0.40, 0.22, 0.12), Color(0.22, 0.22, 0.24), Color(0.52, 0.5, 0.46)]
	for i in 9:
		var r := hash2(p.x, p.y, 200 + i)
		var r2 := hash2(p.x, p.y, 300 + i)
		var r3 := hash2(p.x, p.y, 400 + i)
		var sz := 0.18 + r * 0.38
		var off := Vector3((r2 - 0.5) * 1.0, 0.0, (r3 - 0.5) * 1.0)
		var h := sz * (0.5 + hash2(p.x, p.y, 500 + i) * 0.6)
		var stack := 0.0 if i < 5 else (0.15 + 0.1 * hash2(p.x, p.y, 600 + i))
		a.sub_xf(off + Vector3(0, h * 0.5 + stack, 0), (r - 0.5) * 0.5, (r2 - 0.5) * 0.5, r3 * TAU)
		a.box(Vector3.ZERO, Vector3(sz, h, sz * (0.6 + r3 * 0.6)), MeshAcc.sh(cols[i % cols.size()], k * (0.8 + r * 0.4)))
		a.end_sub()

func _rat_nest(a: MeshAcc, p: Vector2i, k: float) -> void:
	for i in 10:
		var r := hash2(p.x, p.y, 700 + i)
		var r2 := hash2(p.x, p.y, 800 + i)
		var rr := 0.4 * sqrt(r)
		var ang := r2 * TAU
		var sz := 0.08 + hash2(p.x, p.y, 900 + i) * 0.12
		var col := Color(0.30, 0.22, 0.14) if i % 3 != 0 else Color(0.72, 0.70, 0.60)
		a.sub_xf(Vector3(cos(ang) * rr, sz * 0.4 + (0.1 if rr < 0.15 else 0.0), sin(ang) * rr), r * 0.4, r2 * 0.4, ang)
		a.box(Vector3.ZERO, Vector3(sz * 1.6, sz * 0.5, sz), MeshAcc.sh(col, k))
		a.end_sub()
	a.box(Vector3(0.1, 0.06, 0.0), Vector3(0.05, 0.05, 0.05), Color(0.9, 0.2, 0.2))
