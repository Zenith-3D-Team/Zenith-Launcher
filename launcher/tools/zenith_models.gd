extends SceneTree
## What Zenith itself makes of every model, for the launcher's check that its model viewer leaves nothing out
## (launcher/tools/check.py, "whole"). Runs Zenith's own scripts, without a window:
##   godot --headless --path client -s <this file> -- --out=<file.json> [--models-dir=<folder of packs>] [--part=<n>/<of>]
##
## Written: "light", the numbers of its Model packs window's light; "arms", the pieces of an inserter whose arm is in
## files of its own; "turrets", how a turret's head is folded; "packs", those in use, first one first; "models", pack -> model -> where in its box something is, as
## that window shows it (model_preview.gd), and of how many pieces it is put together.

const ModelLibrary := preload("res://scripts/world/model_library.gd")
const ModelPreview := preload("res://scripts/ui/factorio/model_preview.gd")
const InserterArms := preload("res://scripts/world/inserter_arms.gd")
const Looks := preload("res://scripts/world/looks.gd")
const Turrets := preload("res://scripts/world/turrets.gd")
const RenderReads := preload("res://scripts/world/render_reads.gd")
const TestEnv := preload("res://tests/test_env.gd")

const CELLS := 16  # of a model's longest side
const AT_ONCE := 12  # models asked for before their turn
const WAIT_FRAMES := 20000


func _initialize() -> void:
	TestEnv.isolate("launcher-models")
	_run.call_deferred()


func _value(name: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(name):
			return a.substr(name.length())
	return ""


func _run() -> void:
	var packs = ModelLibrary.ModelPacks
	var dir := _value("--models-dir=")
	packs.configure(dir if dir != "" else OS.get_user_data_dir().path_join("no-packs"), [], [])
	packs.wait()
	while not packs.is_ready():
		await process_frame
	ModelLibrary.choices_changed([])
	var part := _value("--part=")
	var nth := int(part.get_slice("/", 0)) if part != "" else 0
	var of := maxi(int(part.get_slice("/", 1)), 1) if part != "" else 1
	var wanted: Array = []
	for p: Dictionary in packs.packs:
		var names: Array = (p["models"] as Dictionary).keys()
		names.sort()
		for n: String in names:
			if ModelLibrary.file_of(n) == n:
				wanted.append([str(p["id"]), n])
	var mine: Array = range(wanted.size()).filter(func(i: int) -> bool: return i % of == nth).map(func(i: int) -> Array: return wanted[i])
	var out := {"light": _light(), "arms": {}, "turrets": _turrets(), "packs": packs.active().map(func(p: Dictionary) -> String: return str(p["id"])), "models": {}}
	var preview: ModelPreview = ModelPreview.new()
	preview.size = Vector2(64, 64)
	preview.turning = false
	root.add_child(preview)
	for i in mine.size():
		for k in range(i, mini(i + AT_ONCE, mine.size())):
			ModelLibrary.ready("%s@%s" % [mine[k][1], mine[k][0]])
		var id: String = mine[i][0]
		var name: String = mine[i][1]
		preview.show_model("%s@%s" % [name, id])
		for wait in WAIT_FRAMES:
			if preview.settled():
				break
			await process_frame
		await process_frame  # one that was ready at once gets its pose (a turret's head) with the next frame
		if not out["models"].has(id):
			out["models"][id] = {}
		if preview.shown_mesh != null:
			if name.ends_with("-wet"):
				var base := name.trim_suffix("-wet")
				await _put_base(preview, base + "@" + id if packs.find_in(id, base) != "" else base)
			out["models"][id][name] = _seen(preview)
			out["models"][id][name]["pieces"] = _pieces(preview, "%s@%s" % [name, id])
			var arm := _arm(preview, name, id)
			if not arm.is_empty():
				out["arms"][name] = arm
	var f := FileAccess.open(_value("--out="), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", true, true))
	f.close()
	print("zenith_models: %d of %d models" % [mine.size(), wanted.size()])
	preview.queue_free()
	await process_frame
	quit(0)


func _numbers(v: Variant) -> Array:
	if v is Color:
		return [v.r, v.g, v.b]
	if v is Transform3D:
		return _numbers(v.basis.x) + _numbers(v.basis.y) + _numbers(v.basis.z) + _numbers(v.origin)
	return [v.x, v.y, v.z]


func _light() -> Dictionary:
	var rig := Looks.noon_rig()
	var sun: Color = (rig["sun_color"] as Color).srgb_to_linear() * float(rig["sun_energy"])
	return {"sun": _numbers(sun), "to_sun": _numbers(rig["to_sun"]), "sky": _numbers(rig["env_sky"]), "ground": _numbers(rig["env_ground"]),
		"exposure": rig["exposure"], "tonemap": rig["tonemap"], "fill": rig["fill_light"], "sun_specular": rig["sun_specular"]}


## How far each turret folds its head while nothing is near: parts of the head's size, and radians.
func _turrets() -> Dictionary:
	var out := {}
	for name: String in Turrets.TURRETS:
		var t: Dictionary = Turrets.TURRETS[name]
		if not bool(t.get("vehicle", false)) and float(t["prep"]) > 0.0:
			out[name] = t["pose"]
	return out


## The machine under a "-wet" part, which the window adds itself (model_packs_window.gd _composite_wet_preview; the covers
## it puts on the open pipe ends are cut out of another model and are left out here).
func _put_base(preview: ModelPreview, base: String) -> void:
	for wait in WAIT_FRAMES:
		if ModelLibrary.ready(base):
			break
		ModelLibrary.poll()
		await process_frame
	if ModelLibrary.mesh_for(base) == null:
		return
	preview._holder.add_child(preview.part_node(ModelLibrary.mesh_for(base), Transform3D.IDENTITY, null))
	for part: ModelLibrary.AnimPart in ModelLibrary.parts_for(base):
		if part.mesh != null and not part.lit:
			preview._holder.add_child(preview.part_node(part.mesh, Transform3D.IDENTITY, part))


## How many models of the pack it is put together from besides its own: one hidden in a cell with something else in it
## would not be missed.
func _pieces(preview: ModelPreview, name: String) -> int:
	var belts: Array = ModelLibrary.lone_belt_pieces(name)
	var out: int = belts.filter(func(p: Array) -> bool: return p.size() == 2).size() + (ModelLibrary.lone_pipe_pieces(name) as Array).size()
	return out if not ModelLibrary.rig_for(name).is_empty() else out + preview._holder.get_children().filter(func(c: Node) -> bool: return c.has_meta("arm_piece")).size()


## The pieces of a Wube-style arm: [[model, its place], ...] and the paint of each.
func _arm(preview: ModelPreview, name: String, id: String) -> Array:
	if not InserterArms.ARM_TINTS.has(name) or not ModelLibrary.rig_for("%s@%s" % [name, id]).is_empty():
		return []
	var family := str(InserterArms.ARM_FAMILIES.get(name, "basic"))
	var out: Array = []
	for c in preview._holder.get_children():
		if c.has_meta("arm_piece"):
			var piece := "inserter-arm-%s-%s" % [family, "upper" if out.is_empty() else "hand-open"]
			out.append([piece, _numbers((c as Node3D).transform), (InserterArms.ARM_TINTS[name][mini(out.size(), 1)] as Color).to_html(false)])
	return out


## Its box and which cells of it hold a corner.
func _seen(preview: ModelPreview) -> Dictionary:
	var points := PackedVector3Array()
	for c in preview._holder.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
			var mesh: Mesh = (c as MeshInstance3D).mesh
			for s in mesh.get_surface_count():
				points.append_array((c as Node3D).transform * _drawn(RenderReads.arrays(mesh, s)))
		elif c.has_meta("anim_part"):
			points.append_array((c as Node3D).transform * _baked(c.get_meta("anim_part")))
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	var cell := maxf(maxf(hi.x - lo.x, hi.y - lo.y), maxf(hi.z - lo.z, 0.001)) / CELLS
	var cells := {}
	for p in points:
		var at := ((p - lo) / cell).floor()
		cells[int(at.x) + int(at.y) * 32 + int(at.z) * 1024] = true
	var list := cells.keys()
	list.sort()
	return {"from": _numbers(lo), "to": _numbers(hi), "cell": cell, "cells": list}


## The corners its triangles use: a model cut in two (a turret's body and its moving part) keeps the other half's.
func _drawn(arrays: Array) -> PackedVector3Array:
	var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null or (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		return corners
	var used := PackedByteArray()
	used.resize(corners.size())
	var out := PackedVector3Array()
	for i in arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
		if used[i] == 0:
			used[i] = 1
			out.append(corners[i])
	return out


## A part its file's bones move, as it stands when its clip starts (model_preview.gd baked_rest_box).
func _baked(part: ModelLibrary.AnimPart) -> PackedVector3Array:
	var out := PackedVector3Array()
	var image: Image = part.bake.get("image")
	for s in part.mesh.get_surface_count():
		var arrays := RenderReads.arrays(part.mesh, s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var skin: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM3] if arrays[Mesh.ARRAY_CUSTOM3] != null else PackedFloat32Array()
		var bones := {}
		var used := {}
		if arrays[Mesh.ARRAY_INDEX] != null:
			for i in arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
				used[i] = true
		for v in used if not used.is_empty() else range(verts.size()):
			var at := Vector3.ZERO
			var total := 0.0
			for k in 4:
				if image == null or v * 4 + k >= skin.size():
					break
				var code := skin[v * 4 + k]
				var w := fposmod(code, 1.0) / 0.999
				if w <= 0.0:
					continue
				var j := int(floor(code))
				if not bones.has(j):
					var r0 := image.get_pixel(j * 3, 0)
					var r1 := image.get_pixel(j * 3 + 1, 0)
					var r2 := image.get_pixel(j * 3 + 2, 0)
					bones[j] = Transform3D(Vector3(r0.r, r1.r, r2.r), Vector3(r0.g, r1.g, r2.g), Vector3(r0.b, r1.b, r2.b), Vector3(r0.a, r1.a, r2.a))
				at += (bones[j] as Transform3D) * verts[v] * w
				total += w
			out.append(verts[v] if total <= 0.0 else at / total)
	return out
