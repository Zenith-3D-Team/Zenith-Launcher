extends RefCounted
## What the installed packs hold: their models, item models, icons, ground tiles and decoratives by the names Zenith
## gives them (client/scripts/world/model_packs.gd _index, _index_icons, _index_tiles, _index_decoratives, aliases).
## The model viewer builds it on a worker, once per set of packs; nothing here touches the scene.
##
## A pack here: {id, names of what it has -> its files under `root` in `models`, `items`, `icons`, `tiles` (name ->
## [files]), `tile_maps` (name -> [files]), `decor` (name -> [files]), `info` (what the viewer needs of its pack.json),
## `pictures` (own_pictures()), `problem`}. read() gives a file's bytes wherever the pack keeps it.

const Pck := preload("res://scripts/core/pck.gd")
const Names := preload("res://scripts/core/model_names.gd")
const Content := preload("res://scripts/core/content.gd")
const Pictures := preload("res://scripts/core/factorio_pictures.gd")
const Picture := preload("res://scripts/core/picture.gd")

const FACTORIO := "builtin:factorio"
const FACTORIO_PICTURE := "factorio:core/graphics/factorio-icon.png"  # model_packs.gd FACTORIO_LOGO
const BUILTIN_DIR := "assets/models/packs/"
const MODEL_EXTS := ["glb", "gltf"]
const PICTURE_EXTS := ["png", "webp", "jpg", "jpeg"]
const DECOR_EXTS := ["glb", "gltf", "png", "webp", "jpg", "jpeg"]
const MAX_DEPTH := 12
const OWN_DEPTH := 4  # folders under tiles/ and decoratives/
const MAX_PICTURE := Picture.MAX_SIDE
const MAX_FILE := 256 * 1024 * 1024  # a model file larger than this isn't opened
const TILE_MAPS := [["-normal", "normal"], ["_normal", "normal"], ["-height", "height"], ["_height", "height"], ["-bump", "height"],
	["_bump", "height"], ["-roughness", "roughness"], ["_roughness", "roughness"]]
const ICON_KINDS := ["item", "entity", "fluid", "recipe", "technology", "virtual-signal"]

var packs := {}  # id -> what it holds
var names := Names.new()
var icons := {}  # Zenith's list of Factorio's icons: kind -> name -> layers
var decor := {}  # ... and of its decoratives: name -> {pics}
var factorio: Pictures  # reads names and pictures from the install
var tiles := {}  # the ground tiles Factorio has a picture of (factorio_pictures.gd): name -> how to cut it
var pictures := {}  # entities the Factorio pack draws as pictures
var problem := ""  # why Zenith's own packs couldn't be read, "" when they were
var _pck := Pck.new()
var _names_on := {}  # pack id|tab -> its names
var _by_family := {}  # pack id -> family -> its model names, sorted


## `all`: core/packs.gd's list; `dir`: the version's folder; `data`: Factorio's data folder, "" without one, when its
## pack has nothing to show. On a worker.
func build(all: Array, dir: String, data: String) -> void:
	factorio = Pictures.new(data)
	tiles = factorio.tile_list()
	var file := Pck.find(dir)
	if file == "":
		problem = "Zenith.pck isn't in this version's folder"
	elif not _pck.open(file):
		problem = "Zenith.pck can't be read: %s" % _pck.problem
	icons = _pck.json("data/icons.json")
	decor = _pck.json("data/decoratives.json")
	for kind: String in icons:
		if kind == "recipe" or kind == "technology" or not icons[kind] is Dictionary:
			continue
		for name: String in icons[kind]:
			var at := name.rfind("-")
			if at > 0 and name.substr(at + 1).is_valid_int():
				names.numbered[name] = true
	if data == "":
		icons = {}
		decor = {}
	var stand := _pck.json("data/sprite_projection.json")
	var entities: Dictionary = stand["entities"] if stand.get("entities") is Dictionary else stand
	for name: String in (entities if data != "" else {}):
		if entities[name] is Dictionary and str(entities[name].get("mode", "")) != "rotation":
			pictures[name] = ""
	for p: Dictionary in all:
		packs[str(p["id"])] = _index_pack(p)
	for id: String in packs:
		if id == FACTORIO:
			continue  # it has pictures, no models
		for name: String in packs[id]["models"]:
			names.names[name] = true
	for id: String in packs:
		var by := {}
		for name: String in packs[id]["models"]:
			var fam := names.family(name)
			if not by.has(fam):
				by[fam] = []
			(by[fam] as Array).append(name)
		for fam: String in by:
			(by[fam] as Array).sort()
		_by_family[id] = by
	for id: String in packs:  # here rather than when a tab is opened: Factorio has 1600 icons
		for tab: String in ["models", "items", "icons", "tiles", "decor"]:
			_names_on[id + "|" + tab] = _list_names(id, tab)


func _index_pack(p: Dictionary) -> Dictionary:
	var id := str(p["id"])
	var kind := str(p.get("store", p["kind"]))  # an add-on's pack is a folder, or one in its zip
	var under := str(p.get("under", ""))
	var out := {"id": id, "kind": kind, "path": str(p["path"]), "root": "", "under": under, "problem": str(p["problem"]), "info": {},
		"models": {}, "items": {}, "icons": {}, "tiles": {}, "tile_maps": {}, "decor": {}, "pictures": PackedStringArray()}
	if id == FACTORIO:
		out["pictures"] = PackedStringArray([FACTORIO_PICTURE])
		out["models"] = pictures.duplicate()
		return out
	var files := PackedStringArray()
	match kind:
		"builtin":
			out["root"] = BUILTIN_DIR + id.trim_prefix("builtin:") + "/"
			for f in _pck.under(str(out["root"])):
				var plain := f.trim_suffix(".import").trim_suffix(".remap")  # a picture is there as Godot imported it
				if plain == f or not _pck.has(str(out["root"]) + plain):
					files.append(plain)
			if files.is_empty() and problem == "":
				out["problem"] = "this version of Zenith doesn't have it"
		"zip":
			if str(out["problem"]) == "":
				var sizes := zip_sizes(str(p["path"]))
				if under != "":
					var inside := {}
					for f: String in sizes:
						if f.begins_with(under):
							inside[f.trim_prefix(under)] = sizes[f]
					sizes = inside
				out["sizes"] = sizes
				files = PackedStringArray((out["sizes"] as Dictionary).keys())
				if files.is_empty():
					out["problem"] = "the zip can't be read"
		_:
			files = files_in(p)
	var loose := kind == "loose"
	var info_at := "pack.json" if files.has("pack.json") else ""
	if info_at == "" and kind in ["zip", "folder"]:
		info_at = _first_info(files)
	if info_at != "":
		out["info"] = _info(Content.parse(read(out, info_at, Content.MAX_MANIFEST).get_string_from_utf8()))
	out["pictures"] = own_pictures(files, str((out["info"] as Dictionary).get("icon_image", "")))
	_index_models(files, out, loose)
	var deep := 0 if loose or kind == "builtin" else 1
	_index_icons(files, out, deep)
	_index_tiles(files, out, deep)
	_index_decor(files, out, deep)
	var aliases: Dictionary = (out["info"] as Dictionary).get("aliases", {})
	if not aliases.is_empty():
		for key: String in ["models", "items", "icons", "tiles", "tile_maps", "decor"]:
			out[key] = aliased(out[key], aliases)
	return out


## What can be the picture of the whole pack, the first that opens: what its pack.json says (a file of its own, or
## "factorio:" and one in Factorio's data folder), its pack.png, its icon.png. Of its own files only names out of its list.
static func own_pictures(files: PackedStringArray, said: String) -> PackedStringArray:
	var out := PackedStringArray()
	said = said.replace("\\", "/")
	if said.begins_with("factorio:"):
		var path := said.trim_prefix("factorio:").trim_prefix("data/")
		if path.get_extension().to_lower() == "png" and _plain(path.split("/")):
			out.append("factorio:" + path)
	for name: String in [said, "pack.png", "icon.png"]:
		if not name.get_extension().to_lower() in PICTURE_EXTS or not _plain(name.split("/")):
			continue
		if files.has(name):
			out.append(name)
			continue
		for f in files:  # a zip often has everything in one folder
			if f.ends_with("/" + name) and f.count("/") == name.count("/") + 1:
				out.append(f)
				break
	return out


## What a pack's contents depend on: another one is another pack. On a worker: a folder's files are all looked at.
## `pck`: Zenith.pck, for Zenith's own packs.
static func stamp(p: Dictionary, pck: String) -> String:
	var path := str(p["path"])
	if str(p["kind"]) == "builtin":
		return "%s|%s" % [p["id"], _file_stamp(pck)]
	if str(p.get("store", p["kind"])) == "zip":
		return "%s|%s|%s" % [p["id"], p.get("under", ""), _file_stamp(path)]
	var out := PackedStringArray([str(p["id"]), path])
	for f in files_in(p):
		out.append(f + "|" + _file_stamp(path.path_join(f)))
	return "\n".join(out)


static func _file_stamp(path: String) -> String:
	return "%s|%d|%d" % [path, FileAccess.get_modified_time(path), FileAccess.get_size(path)] if FileAccess.file_exists(path) else path


## The files of a pack that is a folder, or lies loose in the models folder.
static func files_in(p: Dictionary) -> PackedStringArray:
	return _walk(str(p["path"]), "", OWN_DEPTH + 1 if str(p["kind"]) == "loose" else MAX_DEPTH)


static func _walk(root: String, under: String, depth: int) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(root.path_join(under)):
		out.append(under + f)
	if depth > 0:
		for sub in DirAccess.get_directories_at(root.path_join(under)):
			if not sub.begins_with(".") and sub != "__MACOSX":
				out.append_array(_walk(root, under + sub + "/", depth - 1))
	return out


static func _first_info(files: PackedStringArray) -> String:
	var found: Array = []
	for f in files:
		if f.get_slice_count("/") == 2 and f.get_file() == "pack.json":
			found.append(f)
	found.sort()
	return str(found[0]) if not found.is_empty() else ""


## What the viewer uses of a pack.json (_parse_info).
static func _info(data: Dictionary) -> Dictionary:
	var out := {}
	for key: String in ["credit", "look", "icon", "icon_image"]:
		if data.get(key) is String:
			out[key] = str(data[key]).strip_edges()
	if data.get("shading") is String:
		out["shading"] = str(data["shading"]).strip_edges().to_lower()
	for key: String in ["shading_models", "aliases", "tiles", "decoratives"]:
		if not data.get(key) is Dictionary:
			continue
		var map := {}
		for k: Variant in data[key]:
			var name := str(k).strip_edges().to_lower()
			var v: Variant = data[key][k]
			if key == "shading_models":
				v = str(v).strip_edges().to_lower()
				if v != "pbr" and v != "factorio":
					continue
			elif key == "aliases":
				if not v is String or str(v).strip_edges() == "":
					continue
				v = str(v).strip_edges().to_lower()
			elif not v is Dictionary:
				continue
			if name != "":
				map[name] = v
		out[key] = map
	return out


## Whether an entry is one Zenith would unpack: no climbing out, nothing hidden.
static func _plain(parts: PackedStringArray) -> bool:
	for i in parts.size():
		if parts[i] == ".." or parts[i].contains(":") or (i < parts.size() - 1 and (parts[i].begins_with(".") or parts[i] == "__MACOSX")):
			return false
	return parts[0] != ""


## Models by name: the one nearest the top first, then .glb over .gltf, then by path. Those in a folder called items
## are item models; decoratives/ (at the top or one down) has its own.
static func _index_models(files: PackedStringArray, out: Dictionary, loose: bool) -> void:
	var found := {}
	var items := {}
	for f in files:
		var rank := MODEL_EXTS.find(f.get_extension().to_lower())
		if rank < 0:
			continue
		var parts := f.split("/")
		var deep := parts.size() - 1
		if deep > MAX_DEPTH or not _plain(parts):
			continue
		var to := found
		for i in deep:
			var folder := parts[i].to_lower()
			if folder == "items":
				to = items
				break
			if folder == "decoratives" and i <= 1:
				to = {}
				break
		if loose and ((is_same(to, found) and deep > 0) or (is_same(to, items) and parts[0].to_lower() != "items")):
			continue
		_take(to, f.get_file().get_basename().to_lower(), [deep, rank, f])
	out["models"] = _ranked(found)
	out["items"] = _ranked(items)


static func _take(to: Dictionary, name: String, here: Array) -> void:
	if not to.has(name) or _nearer(here, to[name]):
		to[name] = here


static func _nearer(a: Array, b: Array) -> bool:
	if int(a[0]) != int(b[0]):
		return int(a[0]) < int(b[0])
	if int(a[1]) != int(b[1]):
		return int(a[1]) < int(b[1])
	return str(a[2]).naturalnocasecmp_to(str(b[2])) < 0


static func _ranked(found: Dictionary) -> Dictionary:
	var out := {}
	for name: String in found:
		out[name] = str(found[name][2])
	return out


## The files of a pack's own folder ("icons"...), at the top or (`deep` 1) in the first folder that has one: each as
## [its path parts under that folder, the file].
static func _own(files: PackedStringArray, folder: String, deep: int) -> Array:
	var best := ""
	var found := false
	for f in files:
		var parts := f.split("/")
		for i in mini(deep + 1, parts.size() - 1):
			if parts[i].to_lower() != folder:
				continue
			if i == 1 and (parts[0].begins_with(".") or parts[0] == "__MACOSX"):
				continue
			var root := "/".join(parts.slice(0, i + 1)) + "/"
			if not found or root.count("/") < best.count("/") or (root.count("/") == best.count("/") and root < best):
				best = root
				found = true
			break
	var out: Array = []
	if found:
		for f in files:
			if f.begins_with(best):
				var parts := f.trim_prefix(best).split("/")
				if _plain(parts):
					out.append([parts, f])
	return out


static func _index_icons(files: PackedStringArray, out: Dictionary, deep: int) -> void:
	var icons_in := {}
	for e: Array in _own(files, "icons", deep):
		var parts: PackedStringArray = e[0]
		if parts.size() > 2 or parts[-1].get_extension().to_lower() != "png":
			continue
		var name := parts[-1].get_basename().to_lower()
		if parts.size() == 2:
			var kind := parts[0].to_lower()
			name = ("virtual-signal" if kind == "signal" else kind) + "/" + name
		icons_in[name] = e[1]
	out["icons"] = icons_in


## tiles/<name>.png, or numbered pictures in a folder of the tile's name; -normal, -height, -roughness are its maps.
static func _index_tiles(files: PackedStringArray, out: Dictionary, deep: int) -> void:
	var kinds := {"": [{}, {}], "normal": [{}, {}], "height": [{}, {}], "roughness": [{}, {}]}  # [single files, groups]
	for e: Array in _own(files, "tiles", deep):
		var parts: PackedStringArray = e[0]
		var d := parts.size() - 1
		var rank := PICTURE_EXTS.find(parts[-1].get_extension().to_lower())
		if rank < 0 or d > OWN_DEPTH:
			continue
		var stem := parts[-1].get_basename().to_lower()
		var folder := parts[d - 1].to_lower() if d > 0 else ""
		var kind := ""
		if folder != "" and stem in ["normal", "height", "bump", "roughness"]:
			_take(kinds["height" if stem == "bump" else stem][0], folder, [d, rank, e[1]])
			continue
		for pair: Array in TILE_MAPS:
			if stem.ends_with(str(pair[0])) and stem.length() > str(pair[0]).length():
				stem = stem.trim_suffix(str(pair[0]))
				kind = str(pair[1])
				break
		if folder != "" and Names.is_digits(stem):
			_take_group(kinds[kind][1], folder, d, str(e[1]).get_base_dir(), stem, rank, str(e[1]))
		else:
			_take(kinds[kind][0], stem, [d, rank, e[1]])
	var maps := {}
	for kind: String in kinds:
		var got := {}
		for name: String in kinds[kind][0]:
			got[name] = [str(kinds[kind][0][name][2])]
		for name: String in kinds[kind][1]:
			var group: Array = kinds[kind][1][name]
			var single: Dictionary = kinds[kind][0]
			if not single.has(name) or int(group[0]) <= int(single[name][0]):
				var keys: Array = (group[2] as Dictionary).keys()
				keys.sort_custom(_number_before)
				got[name] = keys.map(func(k: String) -> String: return str(group[2][k][1]))
		if kind == "":
			out["tiles"] = got
		else:
			for name: String in got:
				if not maps.has(name):
					maps[name] = got[name]
	out["tile_maps"] = maps


static func _take_group(groups: Dictionary, name: String, d: int, dir: String, key: String, rank: int, file: String) -> void:
	var g: Array = groups.get(name, [])
	if g.is_empty() or d < int(g[0]) or (d == int(g[0]) and dir.naturalnocasecmp_to(str(g[1])) < 0):
		g = [d, dir, {}]
		groups[name] = g
	if str(g[1]) == dir and (not (g[2] as Dictionary).has(key) or rank < int(g[2][key][0])):
		g[2][key] = [rank, file]


static func _number_before(a: String, b: String) -> bool:
	if int(a) != int(b):
		return int(a) < int(b)
	return a.length() < b.length() if a.length() != b.length() else a < b


## decoratives/<name>.png or .glb, "<name>-<n>" and numbered files in its folder being its variants; models first.
static func _index_decor(files: PackedStringArray, out: Dictionary, deep: int) -> void:
	var groups := {}
	for e: Array in _own(files, "decoratives", deep):
		var parts: PackedStringArray = e[0]
		var d := parts.size() - 1
		var rank := DECOR_EXTS.find(parts[-1].get_extension().to_lower())
		if rank < 0 or d > OWN_DEPTH:
			continue
		var name := parts[-1].get_basename().to_lower()
		var number := ""
		var at := name.rfind("-")
		if d > 0 and Names.is_digits(name):
			number = name
			name = parts[d - 1].to_lower()
		elif at > 0 and Names.is_digits(name.substr(at + 1)):
			number = name.substr(at + 1)
			name = name.substr(0, at)
		if not groups.has(name):
			groups[name] = [{}, {}]
		_take(groups[name][0 if rank < 2 else 1], number, [d, rank, e[1]])
	var decor_in := {}
	for name: String in groups:
		var list: Array = []
		for sort: Dictionary in groups[name]:
			var keys := sort.keys()
			keys.sort_custom(func(a: String, b: String) -> bool: return a < b if a == "" or b == "" else _number_before(a, b))
			for k: String in keys:
				list.append(str(sort[k][2]))
		decor_in[name] = list
	for name: String in (out["info"] as Dictionary).get("decoratives", {}):  # one it only hides
		if not name.contains("*") and not decor_in.has(name) and out["info"]["decoratives"][name].get("hide") is bool \
				and bool(out["info"]["decoratives"][name]["hide"]):
			decor_in[name] = []
	out["decor"] = decor_in


## Names under the pack.json's aliases; one the pack also has under its own file keeps that file.
static func aliased(map: Dictionary, aliases: Dictionary) -> Dictionary:
	var out := {}
	for name: String in map:
		var to := alias_name(name, aliases)
		if to != name and map.has(to):
			to = name
		if not out.has(to):
			out[to] = map[name]
	return out


static func alias_name(name: String, aliases: Dictionary) -> String:
	var slash := name.rfind("/")
	var bare := name.substr(slash + 1)
	var best := ""
	for from: String in aliases:
		if (bare == from or bare.begins_with(from + "-")) and from.length() > best.length():
			best = from
	return name if best == "" else name.substr(0, slash + 1) + str(aliases[best]) + bare.substr(best.length())


# --- what is in a pack ------------------------------------------------------------------------------------------------

func pack(id: String) -> Dictionary:
	return packs.get(id, {})


## Family -> its model names in a pack.
func families(id: String) -> Dictionary:
	return _by_family.get(id, {})


## A pack's names on a tab ("models", "items", "icons", "tiles", "decor"), sorted.
func names_on(id: String, tab: String) -> Array:
	return _names_on.get(id + "|" + tab, [])


func _list_names(id: String, tab: String) -> Array:
	var p := pack(id)
	if p.is_empty():
		return []
	var out: Array = []
	match tab:
		"models":
			out = families(id).keys()
		"items":
			if id == FACTORIO:
				out = (icons.get("item", {}) as Dictionary).keys()
			else:
				return names.grouped(p["items"])
		"icons":
			if id != FACTORIO:
				return names.grouped(p["icons"])
			for kind: String in ICON_KINDS:
				var keys: Array = (icons.get(kind, {}) as Dictionary).keys()
				keys.sort()
				out.append_array(keys if kind == "item" else keys.map(func(n: String) -> String: return kind + "/" + n))
			return out
		"tiles":
			if id == FACTORIO:
				out = tiles.keys()
			var seen := (p["tiles"] as Dictionary).duplicate()
			seen.merge(p["tile_maps"])
			out.append_array(seen.keys())
		"decor":
			out = decor.keys() if id == FACTORIO else (p["decor"] as Dictionary).keys()
	out.sort()
	return out


func has_tile(name: String) -> bool:
	return tiles.has(name)


## Factorio's icon for a key ("iron-plate", "fluid/water"), as the pictures it is made of; [] when it has none.
func icon_layers(key: String) -> Array:
	var kind := key.get_base_dir()
	for k: String in ([kind] if kind != "" else ["item", "entity", "fluid", "technology", "recipe", "virtual-signal"]):
		var have: Variant = icons.get(k)
		if have is Dictionary and (have as Dictionary).get(key.get_file()) is Array:
			return have[key.get_file()]
	return []


## Every pack's model names of a family, sorted.
func family_names(fam: String) -> Array:
	var out := {}
	for id: String in _by_family:
		if id == FACTORIO:
			continue
		for name: String in (_by_family[id] as Dictionary).get(fam, []):
			out[name] = true
	var keys := out.keys()
	keys.sort()
	return keys


## The model drawn for a family: its own name if a pack has it, else its first variant's.
func main_model(fam: String) -> String:
	var all := family_names(fam)
	return fam if all.has(fam) or all.is_empty() else str(all[0])


## The files of what a pack shows for a key of a tab, its variants in order.
func files_of(id: String, tab: String, key: String) -> Array:
	var p := pack(id)
	if p.is_empty() or id == FACTORIO:
		return []
	if tab == "tiles":
		var own: Array = (p["tiles"] as Dictionary).get(key, [])
		return own if not own.is_empty() else (p["tile_maps"] as Dictionary).get(key, [])
	if tab == "decor":
		return (p["decor"] as Dictionary).get(key, [])
	var map: Dictionary = p[tab]
	return names.variants_in(map, key).map(func(n: String) -> String: return str(map[n]))


## A file's bytes; none when it can't be read or has more than `most`.
func read(p: Dictionary, file: String, most := MAX_FILE) -> PackedByteArray:
	match str(p["kind"]):
		"builtin":
			return _pck.read(str(p["root"]) + file, most)
		"zip":
			var size := int((p.get("sizes", {}) as Dictionary).get(file, -1))
			if size < 0 or size > most:
				return PackedByteArray()
			var z := ZIPReader.new()
			if z.open(str(p["path"])) != OK:
				return PackedByteArray()
			var bytes := z.read_file(str(p["under"]) + file)
			z.close()
			return bytes
	var path := str(p["path"]).path_join(file)
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_buffer(f.get_length()) if f != null and f.get_length() <= most else PackedByteArray()


## A picture of a pack's, or null. Zenith's own are there as Godot imported them.
func picture(p: Dictionary, file: String) -> Image:
	var bytes := read(p, file)
	if bytes.is_empty() and str(p["kind"]) == "builtin":
		var said := ConfigFile.new()
		if said.parse(_pck.read(str(p["root"]) + file + ".import").get_string_from_utf8()) == OK:
			return imported_picture(_pck.read(str(said.get_value("remap", "path", "")).trim_prefix("res://")))
		return null
	return picture_from(bytes)


static func picture_from(bytes: PackedByteArray) -> Image:
	return Picture.from(bytes)


static func _size_said(bytes: PackedByteArray) -> Vector2i:
	return Picture.size_said(bytes)


## Godot's own texture file (.ctex) with a PNG or WebP in it; the graphics card's formats aren't shown.
static func imported_picture(bytes: PackedByteArray) -> Image:
	if bytes.size() < 64 or bytes.slice(0, 4).get_string_from_ascii() != "GST2" or not bytes.decode_u32(36) in [1, 2]:
		return null
	var size := bytes.decode_u32(52)
	return picture_from(bytes.slice(56, 56 + size)) if size <= bytes.size() - 56 else null


## A zip's files and their unpacked sizes, from its list at the end: ZIPReader doesn't say sizes, and unpacks whatever
## one claims to be. Empty for a damaged one.
static func zip_sizes(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 22:
		return {}
	var length := f.get_length()
	var tail := mini(length, 65557)
	f.seek(length - tail)
	var end := f.get_buffer(tail)
	var at := tail - 22
	while at >= 0 and end.decode_u32(at) != 0x06054b50:
		at -= 1
	if at < 0:
		return {}
	var count := end.decode_u16(at + 10)
	var size := end.decode_u32(at + 12)
	var start := end.decode_u32(at + 16)
	if start + size > length or size > 64 * 1024 * 1024:
		return {}
	f.seek(start)
	var list := f.get_buffer(size)
	var out := {}
	var here := 0
	for i in count:
		if here + 46 > size or list.decode_u32(here) != 0x02014b50:
			return {}
		var chars := list.decode_u16(here + 28)
		var next := here + 46 + chars + list.decode_u16(here + 30) + list.decode_u16(here + 32)
		if next > size:
			return {}
		var name := list.slice(here + 46, here + 46 + chars).get_string_from_utf8()
		if not name.ends_with("/"):
			out[name] = maxi(int(out.get(name, 0)), list.decode_u32(here + 24))  # the same name twice: nobody says which is read
		here = next
	return out
