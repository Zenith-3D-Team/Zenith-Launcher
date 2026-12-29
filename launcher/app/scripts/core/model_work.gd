extends RefCounted
## One version of a model, decoration or item as the model viewer shows it: whether it is a model or only a picture, and
## the work that loads it on a worker. The work keeps no hold of the page that asked.

const Catalog := preload("res://scripts/core/model_catalog.gd")
const Choices := preload("res://scripts/core/model_choices.gd")
const Names := preload("res://scripts/core/model_names.gd")
const Loader := preload("res://scripts/core/model_loader.gd")
const Whole := preload("res://scripts/core/model_whole.gd")
const Look := preload("res://scripts/ui/model_look.gd")

## Drawn from both sides: Zenith closes the openings these have and draws one side of each face.
const BOTH_SIDES := ["belt", "splitter", "loader", "pipe"]


## {"id": the same for the same view of it, "flat": there is only a picture, "load": Callable -> Loader.Loaded}.
static func of(c: Catalog, ch: Choices, pack: String, tab: String, key: String, variant: String) -> Dictionary:
	var flat := not tab in ["models", "items"] or pack == Catalog.FACTORIO
	var files := c.files_of(pack, "decor", key) if tab == "decor" else []
	if not files.is_empty() and str(files[0]).get_extension().to_lower() in Catalog.MODEL_EXTS:
		flat = false
	var pbr := not flat and ch.model_pbr(pack, variant if variant != "" else key, tab == "items")
	var out := {"id": "%s|%s|%s|%s|%s" % [tab, key, pack, variant, pbr], "flat": flat, "load": Callable()}
	if flat:
		return out
	var p := c.pack(pack)
	var tint := Color.WHITE
	var file := str(files[0]) if not files.is_empty() else ""
	var under := ""
	var under_pack := p
	var pieces: Array = []
	if tab == "items":
		file = str((p["items"] as Dictionary).get(variant, ""))
	elif tab == "models":
		var have: Dictionary = p["models"]
		file = str(have.get(variant, ""))
		if variant.ends_with("-wet"):  # only the fluid's part: the machine it goes on comes with it
			var machine := variant.trim_suffix("-wet")
			if not have.has(machine):
				under_pack = c.pack(ch.in_use("models", machine))
			under = str((under_pack.get("models", {}) as Dictionary).get(machine, "")) if str(under_pack.get("id", "")) != Catalog.FACTORIO else ""
		if not c.families(pack).has(key):
			var tier: Array = Names.tier_base(key)
			if not tier.is_empty():
				tint = tier[1]
		for one: Dictionary in Whole.pieces(have, variant, key):
			one["file"] = str(have[one["model"]])
			one["pbr"] = ch.model_pbr(pack, str(one["model"]))
			if one["tint"] == null:  # the model's own
				one["tint"] = tint
			pieces.append(one)
	out["load"] = load_whole.bind(c, p, file, under, pbr, tint, variant if tab == "models" else "", pieces, under_pack)
	return out


## `under`: the machine the model goes on, a file of `under_pack` (`p` when that is empty). `name`: the model's, "" for an
## item or decoration. `pieces`: model_whole.gd's, with the file and shading of each.
static func load_whole(c: Catalog, p: Dictionary, file: String, under: String, pbr: bool, tint: Color, name := "", pieces: Array = [],
		under_pack := {}) -> Loader.Loaded:
	var out := Loader.load_model(c.read(p, file), file, pbr, tint, _near(c, p, file))
	if out.node == null:
		return out
	if Whole.reach(out.node as Node3D, name, out.arrays):
		Loader.measure(out)
		for player: AnimationPlayer in Whole.players(out.node):  # its clip starts from an arm held straight up
			player.free()
	elif Whole.fold(out.node, name, str(p["id"])):
		Loader.measure(out)
	_add_pieces(out, c, p, pieces)
	if BOTH_SIDES.any(func(w: String) -> bool: return name.contains(w)):
		_both_sides(out.node)
	out.arrays = {}
	if under == "":
		return out
	var base := load_whole(c, under_pack if not under_pack.is_empty() else p, under, "", pbr, tint, name.trim_suffix("-wet"))
	if base.node == null:
		return out
	_join(base, out, out.take(), Transform3D.IDENTITY)
	base.node.set_meta("pieces", 0)
	return base


## A piece that is missing or damaged leaves the model without it.
static func _add_pieces(out: Loader.Loaded, c: Catalog, p: Dictionary, pieces: Array) -> void:
	var sides := Whole.open_sides(out.box)
	var got := {}  # file -> [what was loaded, its node]
	var count := 0
	for one: Dictionary in pieces:
		if int(one["side"]) != 0 and sides & int(one["side"]) == 0:
			continue
		var file := str(one["file"])
		var node: Node = null
		if got.has(file):
			if got[file][1] != null:
				node = (got[file][1] as Node).duplicate()
		else:
			var loaded := Loader.load_model(c.read(p, file), file, bool(one["pbr"]), one["tint"], _near(c, p, file))
			node = loaded.take()
			got[file] = [loaded, node]
		if node == null:
			continue
		Whole.hide_doubled(out.node, node, one["at"])
		_join(out, got[file][0], node, one["at"])
		count += 1
	out.node.set_meta("pieces", count)


## Puts `node`, of `part`, on `whole`.
static func _join(whole: Loader.Loaded, part: Loader.Loaded, node: Node, at: Transform3D) -> void:
	var holder := Node3D.new()
	# In the model's own space, whose root may be turned (an inserter's).
	holder.transform = (whole.node as Node3D).transform.affine_inverse() * at
	holder.add_child(node)
	whole.node.add_child(holder)
	whole.box = whole.box.merge(at * part.box)
	whole.bytes += part.bytes
	for picture: Array in part.pictures:  # pieces often come with the same picture: sent to the graphics card once
		var same := whole.pictures.filter(func(w: Array) -> bool: return w[0] == picture[0])
		if same.is_empty():
			whole.pictures.append(picture)
		elif same[0] != picture:
			(same[0][1] as Array).append_array(picture[1])
	part.pictures = []
	part.bytes = 0


static func _both_sides(node: Node) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh := (node as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i) is ShaderMaterial:
				Look.both_sides(mesh.surface_get_material(i))
	for c in node.get_children():
		_both_sides(c)


## Reads what a model file names, from the same pack and nowhere else.
static func _near(c: Catalog, p: Dictionary, file: String) -> Callable:
	return func(name: String) -> PackedByteArray: return c.read(p, file.get_base_dir().path_join(name))
