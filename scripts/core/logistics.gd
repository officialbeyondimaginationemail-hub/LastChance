class_name Logistics
extends RefCounted
## Power grid and food supply chain.
## Power: generators make capacity, appliances and room lights draw it; an overload sheds the least important loads.
## Food: a truck drops crates at the gate each morning, workers haul them to Storage or the Kitchen, cooks cook from
## them. Crates left outside spoil at midnight. No stock = cold rations.

const GEN_OUTPUT := 40.0                 # kW per working generator
const FUEL_PER_GEN := 35.0               # $ per working generator per day
const LIGHT_PER_TILE := 0.025            # kW of lighting per indoor room tile
const POWER_DRAW := {"stove": 6.0, "fridge": 2.0, "laundry": 4.0, "tv": 1.2, "camera": 0.5, "cctv_console": 1.5,
	"metal_detector": 1.0, "workbench": 2.5, "medbed": 1.0, "phone": 0.2, "generator": 0.0}
## Shed first → last when demand exceeds supply. Lights go last.
const SHED_ORDER := ["tv", "phone", "metal_detector", "camera", "cctv_console", "laundry", "workbench", "medbed", "fridge", "stove"]
const MEALS_PER_CRATE := 20
const MAX_CRATES := 14
const DELIVERY_HOUR := 7

var supply := 0.0
var demand := 0.0
var lights := 0.0
var shed := {}                  # object type -> true while unpowered
var dark := false               # even the lights are off
var broken := {}                # generator tile (Vector2i) -> true
var crates := {}                # tile -> meals left in that crate
var order_days := 2             # food bought per delivery, in days of meals
var truck_until := -1.0         # game minute the delivery truck leaves (for visuals)
var grid_kw := 0.0               # power bought from the grid (event)
var spoiled_total := 0
var delivered_total := 0

# ------------------------------------------------------------------ power
func update_power(map: PrisonMap) -> void:
	var gens := 0
	for p in map.find_object("generator"):
		if not broken.has(p):
			gens += 1
	supply = gens * GEN_OUTPUT + grid_kw
	var by_type := {}
	var total := 0.0
	for p in map.objects:
		var t: String = map.objects[p].type
		var d: float = float(POWER_DRAW.get(t, 0.0))
		if d > 0.0:
			by_type[t] = float(by_type.get(t, 0.0)) + d
			total += d
	var tiles := 0
	for r in map.rooms.values():
		if r.type not in ["yard", "deliveries"]:
			tiles += r.tiles.size()
	lights = tiles * LIGHT_PER_TILE
	demand = total + lights
	shed.clear()
	var load := demand
	for t in SHED_ORDER:
		if load <= supply:
			break
		if by_type.has(t):
			shed[t] = true
			load -= float(by_type[t])
	dark = load > supply + 0.01

func powered(type: String) -> bool:
	return supply > 0.0 and not shed.has(type)

func draw_by_type(map: PrisonMap) -> Dictionary:
	var out := {}
	for p in map.objects:
		var t: String = map.objects[p].type
		var d: float = float(POWER_DRAW.get(t, 0.0))
		if d > 0.0:
			out[t] = float(out.get(t, 0.0)) + d
	return out

func working_generators(map: PrisonMap) -> int:
	var n := 0
	for p in map.find_object("generator"):
		if not broken.has(p):
			n += 1
	return n

func daily_fuel(map: PrisonMap) -> float:
	return working_generators(map) * FUEL_PER_GEN

func roll_breakdowns(map: PrisonMap, now := 0.0) -> Array:
	## Each running generator has a small daily chance to break. Returns the new broken tiles.
	var out := []
	for p in map.find_object("generator"):
		if not broken.has(p) and randf() < 0.035:
			broken[p] = now
			out.append(p)
	return out

# ------------------------------------------------------------------ food
func _in_rooms(map: PrisonMap, p: Vector2i, types: Array) -> bool:
	var r: Dictionary = map.room_at(p)
	return not r.is_empty() and types.has(r.type)

func meals_stored(map: PrisonMap) -> int:
	var n := 0
	for p in crates:
		if _in_rooms(map, p, ["storage", "kitchen"]):
			n += int(crates[p])
	return n

func meals_outside(map: PrisonMap) -> int:
	var n := 0
	for p in crates:
		if not _in_rooms(map, p, ["storage", "kitchen"]):
			n += int(crates[p])
	return n

func take_meal(map: PrisonMap) -> bool:
	## Cook one meal from stock: kitchen crates first, then storage.
	var best := Vector2i(-1, -1)
	for p in crates:
		if int(crates[p]) <= 0:
			continue
		if _in_rooms(map, p, ["kitchen"]):
			best = p
			break
		if best.x < 0 and _in_rooms(map, p, ["storage"]):
			best = p
	if best.x < 0:
		return false
	crates[best] = int(crates[best]) - 1
	if int(crates[best]) <= 0:
		crates.erase(best)
		if map.objects.has(best) and map.objects[best].type == "crate":
			map.remove_object(best)
	return true

func haul_destination(map: PrisonMap, reserved: Dictionary) -> Vector2i:
	## A free floor tile in Storage (preferred) or the Kitchen.
	for rt in ["storage", "kitchen"]:
		for r in map.rooms_of_type(rt):
			for t in r.tiles:
				if reserved.has(t) or map.objects.has(t) or map.tile_solid(map.get_t(t)) or map.get_t(t) == PrisonMap.T.DOOR:
					continue
				return t
	return Vector2i(-1, -1)

func drop_tiles(map: PrisonMap, n: int) -> Array:
	## Where the truck unloads: the Deliveries zone, else just inside the gate.
	var out := []
	for r in map.rooms_of_type("deliveries"):
		for t in r.tiles:
			if out.size() >= n:
				return out
			if not map.objects.has(t) and not map.tile_solid(map.get_t(t)):
				out.append(t)
	var c := map.L(6, 28)
	for rad in range(0, 6):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if out.size() >= n:
					return out
				var t: Vector2i = c + Vector2i(dx, dy)
				if not out.has(t) and map.inb(t) and map.is_owned(t) and not map.objects.has(t) and not map.tile_solid(map.get_t(t)) \
						and map.get_t(t) != PrisonMap.T.GATE and map.get_t(t) != PrisonMap.T.DOOR:
					out.append(t)
	return out

func crates_needed(pop: int, map: PrisonMap) -> int:
	var need := pop * 3 * order_days - meals_stored(map) - meals_outside(map)
	return clampi(ceili(float(need) / MEALS_PER_CRATE), 0, MAX_CRATES)

func move_crate(from: Vector2i, to: Vector2i, map: PrisonMap) -> void:
	var meals := int(crates.get(from, 0))
	crates.erase(from)
	if map.objects.has(from) and map.objects[from].type == "crate":
		map.remove_object(from)
	if meals > 0:
		crates[to] = meals
		map.place_object(to, "crate")

func spoil_outside(map: PrisonMap) -> int:
	var lost := 0
	for p in crates.keys():
		if not _in_rooms(map, p, ["storage", "kitchen"]):
			lost += int(crates[p])
			crates.erase(p)
			if map.objects.has(p) and map.objects[p].type == "crate":
				map.remove_object(p)
	spoiled_total += lost
	return lost

# ------------------------------------------------------------------ save
func to_dict() -> Dictionary:
	var cr := {}
	for p in crates:
		cr["%d,%d" % [p.x, p.y]] = crates[p]
	var br := []
	for p in broken:
		br.append([p.x, p.y, float(broken[p]) if typeof(broken[p]) == TYPE_FLOAT else 0.0])
	return {"crates": cr, "broken": br, "order_days": order_days, "spoiled": spoiled_total, "delivered": delivered_total, "grid": grid_kw}

func from_dict(d: Dictionary) -> void:
	crates.clear()
	for k in d.get("crates", {}):
		var xy := String(k).split(",")
		crates[Vector2i(int(xy[0]), int(xy[1]))] = int(d.crates[k])
	broken.clear()
	for a in d.get("broken", []):
		broken[Vector2i(int(a[0]), int(a[1]))] = float(a[2]) if a.size() > 2 else 0.0
	order_days = int(d.get("order_days", 2))
	spoiled_total = int(d.get("spoiled", 0))
	delivered_total = int(d.get("delivered", 0))
	grid_kw = float(d.get("grid", 0.0))
