extends SceneTree
## Loads every script of the launcher (launcher/tools/check.py): one that doesn't parse is a failure even when no test
## uses it. `-s res://tests/parse_scripts.gd`


func _initialize() -> void:
	var bad := 0
	var all := _scripts("res://scripts")
	all.append_array(_scripts("res://tests"))
	for path in all:
		var s: Resource = load(path)
		if s == null or not (s as GDScript).can_instantiate():
			bad += 1
			print("FAIL  ", path)
	print("%d passed, %d failed" % [all.size() - bad, bad])
	quit(1 if bad > 0 else 0)


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
