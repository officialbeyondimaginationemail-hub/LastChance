extends SceneTree
func _initialize() -> void:
	for f in ["bunk", "table", "toilet", "shower"]:
		var sc: PackedScene = load("res://assets/models/%s.glb" % f)
		var n: Node3D = sc.instantiate()
		root.add_child(n)
		var total := AABB()
		var first := true
		for m in n.find_children("*", "MeshInstance3D", true, false):
			var bb: AABB = m.global_transform * m.get_aabb()
			print("  %s / %s  pos=%s size=%s" % [f, m.name, bb.position.snapped(Vector3(0.01, 0.01, 0.01)), bb.size.snapped(Vector3(0.01, 0.01, 0.01))])
			total = bb if first else total.merge(bb)
			first = false
		print("%s TOTAL pos=%s size=%s" % [f, total.position.snapped(Vector3(0.01, 0.01, 0.01)), total.size.snapped(Vector3(0.01, 0.01, 0.01))])
	quit()
