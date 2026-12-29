extends SceneTree
## Every model of the packs whole in the model viewer: what the launcher loads against what Zenith's own window shows of
## it, as launcher/tools/zenith_models.gd wrote it down (docs/ARCHITECTURE.md, "Every model whole").
##   -s res://tests/whole_test.gd -- --game=<its file> --built-in=<folder of the built-in packs> [--packs=<folder of packs>]
## launcher/tools/check.py ("whole") gives it these; without them it only tries the parts on a few built-in models.

const Args := preload("res://scripts/core/args.gd")
const Catalog := preload("res://scripts/core/model_catalog.gd")
const Choices := preload("res://scripts/core/model_choices.gd")
const Work := preload("res://scripts/core/model_work.gd")
const Loader := preload("res://scripts/core/model_loader.gd")
const Whole := preload("res://scripts/core/model_whole.gd")
const ModelView := preload("res://scripts/ui/model_view.gd")

const WORST := 20  # told in full
const NEAR := 1.001  # cells
## Models that may differ from the game's: "pack|model" -> why.
const EXCEPTIONS := {}

var checked := 0
var wrong: Array = []  # [how many cells, what it says]


class NoApp extends RefCounted:
	var zenith: Object = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var file := Args.value("--game=")
	if file == "":
		_parts()
		_told()
		return
	var said: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	var game: Dictionary = said["models"]
	var c := Catalog.new()
	c.build(_packs(said["packs"]), "", "")
	var ch := Choices.new(NoApp.new(), c)
	ch._active = said["packs"]
	for id: String in game:
		for name: String in game[id]:
			_compare(c, ch, id, name, game[id][name])
	_told()


func _told() -> void:
	wrong.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for w: Array in wrong.slice(0, WORST if not Args.has("--all") else wrong.size()):
		print("FAIL  " + str(w[1]))
	print("%d passed, %d failed" % [checked - wrong.size(), wrong.size()])
	await process_frame
	quit(1 if not wrong.is_empty() or checked == 0 else 0)


func check(what: String, good: bool, got: Variant = null) -> void:
	checked += 1
	if not good:
		wrong.append([1, "%s: %s" % [what, got]])


## A pack that isn't as it should be, and the moving parts switched off.
func _parts() -> void:
	var from := ProjectSettings.globalize_path("res://").path_join("../../client/assets/models/packs/fue5")
	var dir := Args.value("--scratch=", OS.get_user_data_dir()).path_join("whole_test/pack")
	DirAccess.make_dir_recursive_absolute(dir)
	for f: String in ["underground-belt-input", "transport-belt-end", "pipe", "pipe-ending-up", "pipe-ending-down", "inserter"]:
		DirAccess.copy_absolute(from.path_join(f + ".glb"), dir.path_join(f + ".glb"))
	var c := Catalog.new()
	c.build([{"id": "dir:pack", "kind": "folder", "path": dir, "problem": ""}], "", "")
	var ch := Choices.new(NoApp.new(), c)
	var ask := func(name: String) -> Loader.Loaded: return Work.of(c, ch, "dir:pack", "models", name, name)["load"].call()
	var got: Loader.Loaded = ask.call("underground-belt-input")
	check("a piece that is missing leaves the rest", got.node != null and int(got.node.get_meta("pieces")) == 0, got.problem)
	got = ask.call("pipe")
	check("a pipe's open ends are closed", got.node != null and int(got.node.get_meta("pieces")) == 2 and got.box.size.z > 2.0, got.box)
	var f := FileAccess.open(dir.path_join("pipe-ending-up.glb"), FileAccess.WRITE)
	f.store_string("not a model")
	f.close()
	got = ask.call("pipe")
	check("a damaged piece is left out", got.node != null and got.problem == "" and int(got.node.get_meta("pieces")) == 1, got.problem)
	got = ask.call("inserter")
	check("an arm reaches over its pickup", got.box.position.z < -0.9 and got.box.end.y < 0.8, got.box)
	check("a tier wears its belt's pieces in its colour", _belt_pieces({"transport-belt-start": "", "transport-belt-end": "", "fast-transport-belt-start": ""}, "fast-splitter")
		== ["fast-transport-belt-start", "transport-belt-end", "fast-transport-belt-start", "transport-belt-end"])
	_switched_off()


func _belt_pieces(have: Dictionary, name: String) -> Array:
	return Whole.pieces(have, name, name).map(func(p: Dictionary) -> String: return p["model"])


## Two things that move by a clip each, a third that turns by its name, a lamp.
func _switched_off() -> void:
	var model := Node3D.new()
	var player := AnimationPlayer.new()
	var library := AnimationLibrary.new()
	for i in 2:
		var part := Node3D.new()
		part.name = "part%d" % i
		part.position = Vector3(9, 9, 9)  # it stands right only in its clip
		model.add_child(part)
		var clip := Animation.new()
		clip.length = 1.0 + i
		var t := clip.add_track(Animation.TYPE_POSITION_3D)
		clip.track_set_path(t, NodePath("part%d" % i))
		clip.position_track_insert_key(t, 0.0, Vector3(i, 0, 0))
		clip.position_track_insert_key(t, clip.length, Vector3(i, 5, 0))
		library.add_animation("clip%d" % i, clip)
	player.add_animation_library("", library)
	model.add_child(player)
	for name in ["anim_spin_fan", "anim_lit_red"]:
		var n := Node3D.new()
		n.name = name
		model.add_child(n)
	Whole.rest(model)
	var where := func() -> Array: return [model.get_child(0).position, model.get_child(1).position, model.get_node("anim_spin_fan").basis]
	var still: Array = where.call()
	check("at rest it stands as its clips start", still[0] == Vector3.ZERO and still[1] == Vector3.RIGHT, still)
	check("a lamp is out", not model.get_node("anim_lit_red").visible)
	var view: ModelView = ModelView.new()
	root.add_child(view)
	view._turntable = Node3D.new()
	view.add_child(view._turntable)
	view._turntable.add_child(model)
	view._find_moving(model)
	view._clock = 0.4
	view._player.advance(0.4)
	check("both clips play", model.get_child(0).position.y > 1.0 and model.get_child(1).position.y > 0.5, where.call())
	model.get_node("anim_spin_fan").rotate_y(1.0)
	view.set_moving(false)
	check("switched off, it stands as before", where.call() == still, where.call())
	view.free()


func _packs(ids: Array) -> Array:
	var out: Array = []
	for id: String in ids:
		var name := id.get_slice(":", 1)
		var under := Args.value("--built-in=") if id.begins_with("builtin:") else Args.value("--packs=")
		out.append({"id": id, "kind": "zip" if id.begins_with("zip:") else "loose" if id == "loose" else "folder", "path": under.path_join(name), "problem": ""})
	return out


func _compare(c: Catalog, ch: Choices, id: String, name: String, game: Dictionary) -> void:
	checked += 1
	var says := ""
	var got: Loader.Loaded = null
	if not (c.pack(id).get("models", {}) as Dictionary).has(name):
		says = "the launcher doesn't list it"
	else:
		got = Work.of(c, ch, id, "models", c.names.family(name), name)["load"].call()
		if got.node == null:
			says = got.problem
	if says != "":
		wrong.append([1 << 20, "%s %s: %s" % [id, name, says]])
		return
	var points := PackedVector3Array()
	_corners(got.node, Transform3D.IDENTITY, points)
	var told := _difference(points, got.box, game)
	var pieces := int(got.node.get_meta("pieces", 0))
	if told.is_empty() and pieces != int(game["pieces"]):
		told = [1, "put together from %d pieces, the game's from %d" % [pieces, int(game["pieces"])]]
	if (told.is_empty()) == EXCEPTIONS.has(id + "|" + name):
		var why := "it is among the exceptions and no longer needs to be" if told.is_empty() else str(told[1])
		wrong.append([told[0] if not told.is_empty() else 0, "%s %s: %s" % [id, name, why]])


## Nothing, or [how many cells, what is wrong].
func _difference(points: PackedVector3Array, said: AABB, game: Dictionary) -> Array:
	var from := _vector(game["from"])
	var to := _vector(game["to"])
	var cell := float(game["cell"])
	var mine := {}
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
		mine[Vector3i(((p - from) / cell).floor())] = true
	var theirs := {}
	for n: float in game["cells"]:
		theirs[Vector3i(int(n) % 32, int(n) / 32 % 32, int(n) / 1024)] = true
	var missing := _alone(theirs, mine)
	var extra := _alone(mine, theirs)
	var out := PackedStringArray()
	if not missing.is_empty():
		out.append("%d of %d places are empty%s" % [missing.size(), theirs.size(), _where(missing, from, cell)])
	if not extra.is_empty():
		out.append("%d places too many%s" % [extra.size(), _where(extra, from, cell)])
	if points.is_empty() or not _close(lo, from, cell) or not _close(hi, to, cell):
		out.append("it reaches from %.2v to %.2v, the game's from %.2v to %.2v" % [lo, hi, from, to])
	elif not _close(said.position, lo, cell) or not _close(said.end, hi, cell):
		out.append("its box is said to be %.2v to %.2v, it is %.2v to %.2v" % [said.position, said.end, lo, hi])
	return [] if out.is_empty() else [missing.size() + extra.size(), ", ".join(out)]


## Those of `some` with none of `others` in the same cell or one beside it.
func _alone(some: Dictionary, others: Dictionary) -> Array:
	return some.keys().filter(func(at: Vector3i) -> bool:
		for x in [0, -1, 1]:
			for y in [0, -1, 1]:
				for z in [0, -1, 1]:
					if others.has(at + Vector3i(x, y, z)):
						return false
		return true)


func _where(cells: Array, from: Vector3, cell: float) -> String:
	var box := AABB(Vector3(cells[0]), Vector3.ONE)
	for at: Vector3i in cells:
		box = box.merge(AABB(Vector3(at), Vector3.ONE))
	return " (%.2v to %.2v)" % [from + box.position * cell, from + box.end * cell]


func _close(a: Vector3, b: Vector3, cell: float) -> bool:
	var d := (a - b).abs()
	return maxf(d.x, maxf(d.y, d.z)) <= cell * NEAR


func _vector(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])


## The corners of what can be seen of it, bones and all.
func _corners(node: Node, at: Transform3D, into: PackedVector3Array) -> void:
	if node is Node3D:
		if not (node as Node3D).visible:
			return
		at = at * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		var bones := _bones(mi)
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			into.append_array(at * (_posed(corners, arrays, bones) if not bones.is_empty() and arrays[Mesh.ARRAY_BONES] != null else corners))
	for c in node.get_children():
		_corners(c, at, into)


## Where each bone of its skin takes a corner.
func _bones(mi: MeshInstance3D) -> Array:
	var skeleton := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if skeleton == null or mi.skin == null:
		return []
	return range(mi.skin.get_bind_count()).map(func(i: int) -> Transform3D:  # not model_whole.gd's: this checks that too
		var bone := mi.skin.get_bind_bone(i)
		if mi.skin.get_bind_name(i) != "":
			bone = skeleton.find_bone(mi.skin.get_bind_name(i))
		return skeleton.get_bone_global_pose(bone) * mi.skin.get_bind_pose(i))


func _posed(corners: PackedVector3Array, arrays: Array, bones: Array) -> PackedVector3Array:
	var which: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := which.size() / corners.size()
	var out := corners.duplicate()
	for v in corners.size():
		var sum := Vector3.ZERO
		var total := 0.0
		for k in range(v * per, v * per + per):
			if weights[k] > 0.0 and which[k] < bones.size():
				sum += (bones[which[k]] as Transform3D) * corners[v] * weights[k]
				total += weights[k]
		if total > 0.0:
			out[v] = sum / total
	return out
