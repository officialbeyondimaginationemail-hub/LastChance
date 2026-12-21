extends SceneTree
func _initialize() -> void:
	var sc: PackedScene = load("res://assets/models/character.glb")
	var n: Node3D = sc.instantiate()
	root.add_child(n)
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
	print("anims: ", ap.get_animation_list() if ap else "NONE")
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var mats := []
		for i in m.mesh.get_surface_count():
			var mt = m.mesh.surface_get_material(i)
			mats.append(mt.resource_name if mt else "null")
		print("mesh ", m.name, " tris~", m.mesh.get_faces().size() / 3, " mats ", mats)
	var sk = n.find_child("*", true, false)
	for s in n.find_children("*", "Skeleton3D", true, false):
		var bones := []
		for b in s.get_bone_count():
			bones.append(s.get_bone_name(b))
		print("skeleton ", s.name, " bones: ", bones)
	for s in n.find_children("WeaponSocket*", "", true, false):
		print("socket: ", s.get_path(), " ", s.get_class())
	var aabb := AABB()
	for m in n.find_children("*", "MeshInstance3D", true, false):
		aabb = aabb.merge(m.get_aabb())
	print("aabb: ", aabb)
	quit()
