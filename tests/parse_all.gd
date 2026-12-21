extends SceneTree
## Force-loads every .gd under res://scripts so parse/compile errors surface (import alone misses dynamically loaded scripts).
func _initialize() -> void:
	var bad := 0
	var stack := ["res://scripts"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		for d in DirAccess.get_directories_at(dir):
			stack.append(dir.path_join(d))
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				var s = load(dir.path_join(f))
				if s == null or (s is GDScript and not s.can_instantiate() and not f.begins_with("radial_icons") and not f.begins_with("ui_kit")):
					print("PARSE FAIL: ", dir.path_join(f))
					bad += 1
	print("parse_all: %d failing script(s)" % bad)
	quit(1 if bad > 0 else 0)
