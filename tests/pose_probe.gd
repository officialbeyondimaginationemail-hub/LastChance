extends SceneTree
func _initialize() -> void:
	_run()
func _run() -> void:
	var sc: PackedScene = load("res://assets/models/character.glb")
	var n: Node3D = sc.instantiate()
	root.add_child(n)
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
	var sk: Skeleton3D = n.find_children("*", "Skeleton3D", true, false)[0]
	for a in ["Idle", "Sleep", "Dead", "Sit", "Cower", "Restrained", "AimPistol"]:
		ap.play(a)
		ap.seek(0.3, true)
		await process_frame
		await process_frame
		var out := []
		for b in ["Hips", "Head", "Foot.L", "Hand.R", "WeaponSocket"]:
			var i := sk.find_bone(b)
			var gp: Vector3 = (sk.global_transform * sk.get_bone_global_pose(i)).origin
			out.append("%s=%s" % [b, gp.snapped(Vector3(0.01, 0.01, 0.01))])
		print(a, ": ", "  ".join(out))
	quit()
