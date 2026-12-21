extends SceneTree
## Food supply chain and power grid.
var Game: Node
var Brain: Node
var fails := 0
func _initialize() -> void:
	_run()
func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
func _run() -> void:
	Game = root.get_node("Game")
	Brain = root.get_node("Brain")
	root.get_node("Dialogue").force_off = true
	seed(5)
	var RT = load("res://tests/regime_test.gd")
	RT.build_open_prison(Game, 9)
	var mp = Game.map
	var L = Game.logi
	Game.refresh_power(true)
	print("power: supply %.1f demand %.1f (lights %.1f)" % [L.supply, L.demand, L.lights])
	_check(L.supply >= 40.0 and L.demand < L.supply and L.shed.is_empty(), "one generator runs the starter prison")
	# delivery at 07:00 the morning after
	_check(L.meals_stored(mp) == 0 and not Game.meal_hot(), "no stock, no hot meal")
	Game.total_min = 1440.0 + 6.95 * 60.0
	var m0: float = Game.money
	for i in 12:
		Game._step(0.5)
	var outside: int = L.meals_outside(mp) + L.meals_stored(mp)
	_check(outside >= 9 * 3 * 2 - 20 and Game.money < m0, "the 07:00 truck delivers ~2 days of food and charges for it (%d meals, $%d)" % [outside, int(m0 - Game.money)])
	_check(Game.jobs.filter(func(j): return j.type == "haul").size() > 0, "haul jobs are queued for the crates")
	# cooks carry the crates into the kitchen between meals (no workers hired)
	for i in 600:
		Game._step(0.5)
		if L.meals_outside(mp) == 0 and Game.jobs.filter(func(j): return j.type == "haul").is_empty():
			break
	print("after hauling: stored %d outside %d  hauls left %d" % [L.meals_stored(mp), L.meals_outside(mp), Game.jobs.filter(func(j): return j.type == "haul").size()])
	_check(L.meals_stored(mp) > 0 and L.meals_outside(mp) == 0, "cooks hauled every crate indoors")
	_check(Game.meal_hot(), "with stock, a cook and power, meals are hot")
	# lunch eats stock
	var before: int = L.meals_stored(mp)
	Game.total_min = 1440.0 + 11.6 * 60.0
	for i in 240:
		Game._step(0.5)
	_check(L.meals_stored(mp) < before, "lunch uses food stock (%d -> %d)" % [before, L.meals_stored(mp)])
	# overload: ten washing machines in the yard sheds laundry but keeps the stove on
	var yard: Dictionary = mp.rooms_of_type("yard")[0]
	var placed := 0
	for t in yard.tiles:
		if placed >= 12:
			break
		if not mp.objects.has(t):
			mp.place_object(t, "laundry")
			placed += 1
	Game.refresh_power(true)
	print("overload: supply %.1f demand %.1f shed %s" % [L.supply, L.demand, str(L.shed.keys())])
	_check(not L.powered("laundry") and L.powered("stove"), "overload sheds laundry before the stove")
	for t in yard.tiles:
		if mp.objects.has(t) and mp.objects[t].type == "laundry":
			mp.remove_object(t)
	# breakdown -> blackout -> worker repair
	var gen: Vector2i = mp.find_object("generator")[0]
	L.broken[gen] = Game.total_min
	Game.refresh_power(true)
	_check(L.dark and not Game.meal_hot(), "a broken generator means blackout and cold food")
	Game.add_job("fix_power", gen)
	Game.hire("worker")
	for i in 400:
		Game._step(0.5)
		if not L.broken.has(gen):
			break
	_check(not L.broken.has(gen) and not L.dark, "a worker repairs the generator")
	# crates left outside spoil at midnight
	var tiles: Array = L.drop_tiles(mp, 2)
	for t in tiles:
		L.crates[t] = 20
		mp.place_object(t, "crate")
	var lost: int = L.spoil_outside(mp)
	_check(lost == 40, "crates left outside spoil (%d meals)" % lost)
	# save / load
	var stored: int = L.meals_stored(mp)
	Game.save_game()
	Game.load_game()
	_check(Game.logi.meals_stored(Game.map) == stored, "food stock survives save and load (%d)" % stored)
	print("RESULT: %d failure(s)" % fails)
	quit(0)
