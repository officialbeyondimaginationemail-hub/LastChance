extends SceneTree
## Directives (goals with rewards) and land expansion.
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
	seed(4)
	load("res://tests/regime_test.gd").build_open_prison(Game, 9)
	var mp = Game.map
	var ob = Game.objectives
	ob.refill()
	_check(ob.active.size() == 3, "three directives are active: %s" % str(ob.active.map(func(o): return ob.text(o))))
	_check(ob.active.all(func(o): return ob.progress(o) < 1.0), "no directive starts already complete")
	# a build directive completes as soon as it's met and pays out
	ob.active = [ob._new("storage")]
	var m0: float = Game.money
	var inf: Dictionary = mp.rooms_of_type("infirmary")[0]
	inf.type = "storage"
	for t in inf.tiles:
		if not mp.objects.has(t) and not mp.tile_solid(mp.get_t(t)) and mp.get_t(t) != PrisonMap.T.DOOR and not mp.would_split(t):
			mp.place_object(t, "shelf")
			break
	ob.check_now()
	_check(ob.done == 1 and Game.money > m0, "building storage completes the directive and pays (+%s)" % str(int(Game.money - m0)))
	_check(ob.active.size() == 3, "a new directive replaces it")
	# streak directive: three fight-free days
	ob.active = [ob._new("no_fight")]
	var o: Dictionary = ob.active[0]
	for d in 3:
		Game.total_min += 1440.0
		ob.daily()
	_check(ob.done == 2, "three days without a fight completes the streak directive")
	# missed deadline
	ob.active = [ob._new("pop")]
	ob.active[0].target = 999.0
	ob.active[0].due = Game.day - 1
	ob.daily()
	_check(ob.failed == 1, "a missed deadline counts as failed")
	# land: buy the east plot
	Game.money = 20000.0
	var old: Rect2i = mp.owned
	var price: int = mp.plot_price("east")
	var msg: String = Game.buy_land("east")
	_check(mp.owned.size.x == old.size.x + 16 and Game.money == 20000.0 - price, "bought the east plot (%s, %s)" % [msg, UIKit_money(price)])
	var edge_x: int = mp.owned.end.x - 1
	_check(mp.get_t(Vector2i(edge_x, old.position.y + 10)) == PrisonMap.T.FENCE, "the new east edge is fenced")
	_check(mp.get_t(Vector2i(old.end.x - 1, old.position.y + 10)) != PrisonMap.T.FENCE, "the old east fence is gone")
	var inside: Vector2i = Vector2i(old.end.x + 4, old.position.y + 10)
	_check(mp.is_owned(inside) and not mp.astar_staff.is_point_solid(inside), "the new land is owned and walkable")
	Game.save_game()
	Game.load_game()
	_check(Game.map.owned == mp.owned or Game.map.owned.size.x == old.size.x + 16, "land survives save and load")
	print("RESULT: %d failure(s)" % fails)
	quit(0)
func UIKit_money(v: int) -> String:
	return "$%d" % v
