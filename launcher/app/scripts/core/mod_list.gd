extends RefCounted
## The mods Factorio can load and what each needs, by the info.json in each file, and which of them can be on together. Only read:
## the player's mods folders, the game's own mods in its data folder, and the player's mod-list.json. Factorio itself has the last
## word (core/factorio_run.gd); this is what the switches and the sentences beside them go by.
##
## `mods`: {name: {name, version, title, author, fits, game, file, folder, needs: [...], stamp, versions: all there are}}, the highest version of each, as
## Factorio takes it. `needs`: [{name, kind, op, version}], kind "need", "may" (optional) or "clash".
## `on`: {name: true} for those that are switched on.

const GameMods := preload("res://scripts/core/game_mods.gd")

const BASE := "base"
const BRIDGE := "factorio-3d-bridge"
const GAME := ["elevated-rails", "quality", "recycler", "space-age"]  # Factorio: Space Age, all of it
const LARGEST := 1024 * 1024  # bytes of an info.json

static var _read := {}  # a file's path, time and size -> what its info.json says


## For a worker: every mod in these folders and the game's own. `game`: Factorio's version.
static func read(folders: Array, data: String, game: String) -> Dictionary:
	var out := {}
	for name: String in [BASE] + GAME:
		var info := _info(FileAccess.get_file_as_string(data.path_join(name).path_join("info.json"))) if FileAccess.file_exists(data.path_join(name).path_join("info.json")) else {}
		if not info.is_empty():
			out[name] = info.merged({"game": true, "fits": true, "file": "", "folder": false, "stamp": info["version"], "versions": [info["version"]]}, true)
	for dir: String in folders:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for file in DirAccess.get_files_at(dir).slice(0, GameMods.MOST):
			if file.to_lower().ends_with(".zip") and GameMods.name_of(file.left(-4)) != file.left(-4):
				_add(out, dir.path_join(file), false, game)
		for folder in DirAccess.get_directories_at(dir).slice(0, GameMods.MOST):
			if FileAccess.file_exists(dir.path_join(folder).path_join("info.json")):
				_add(out, dir.path_join(folder), true, game)
	return out


static func _add(out: Dictionary, path: String, folder: bool, game: String) -> void:
	var name := GameMods.name_of(path.get_file() if folder else path.get_file().left(-4))
	if name == BRIDGE or name == BASE or GAME.has(name):
		return
	var of := path.path_join("info.json") if folder else path
	var stamp := "%d|%d" % [FileAccess.get_modified_time(of), FileAccess.get_size(of)]
	var key := path + "|" + stamp
	if not _read.has(key):
		_read[key] = _info(FileAccess.get_file_as_string(of)) if folder else _of_zip(path)
	var info: Dictionary = _read[key]
	# One that can't be read is Factorio's to judge: it is named after its file and nothing is known of it.
	if info.is_empty() and not folder:
		info = {"name": name, "version": path.get_file().left(-4).substr(name.length() + 1), "title": name, "author": "", "for": "", "needs": []}
	if info.is_empty() or info["name"] != name:
		return
	var versions: Array = out[name]["versions"] if out.has(name) else []
	if not versions.has(info["version"]):
		versions.append(info["version"])
	if out.has(name) and not newer(info["version"], out[name]["version"]):
		return
	out[name] = info.merged({"game": false, "fits": info["for"] == "" or info["for"] == ".".join(game.split(".").slice(0, 2)), "file": path, "folder": folder, "stamp": stamp, "versions": versions}, true)


static func _of_zip(path: String) -> Dictionary:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return {}
	var base := path.get_file().left(-4)
	for inside in [base, GameMods.name_of(base), ""]:
		if inside != "" and zip.file_exists(inside.path_join("info.json")):
			return _info(zip.read_file(inside.path_join("info.json")).get_string_from_utf8())
	for file in zip.get_files():
		if file.count("/") == 1 and file.ends_with("/info.json"):
			return _info(zip.read_file(file).get_string_from_utf8())
	return {}


static func _info(text: String) -> Dictionary:
	var json := JSON.new()
	if text.length() > LARGEST or json.parse(text) != OK or not json.data is Dictionary or str(json.data.get("name", "")) == "":
		return {}
	var d: Dictionary = json.data
	var needs: Array = []
	for one: Variant in d["dependencies"] if d.get("dependencies") is Array else []:
		var need := parse(str(one))
		if not need.is_empty():
			needs.append(need)
	return {"name": str(d["name"]), "version": str(d.get("version", "0")), "title": plain(str(d.get("title", d["name"]))), "author": plain(str(d.get("author", ""))),
		"for": str(d.get("factorio_version", "")), "needs": needs}


## Without Factorio's marks for colours and pictures: [color=red]...[/color], [item=iron-plate].
static func plain(text: String) -> String:
	return RegEx.create_from_string("\\[/?[a-z-]+(=[^\\]]*)?\\]").sub(text, "", true).strip_edges().left(200)


## "? some-mod >= 1.2.3" as Factorio's documentation of info.json has it: ! a clash, ? and (?) optional, ~ needed whatever the
## order they load in, + recommended.
static func parse(text: String) -> Dictionary:
	var m := RegEx.create_from_string("^\\s*(!|\\(\\?\\)|\\?|~|\\+)?\\s*(.+?)\\s*(?:(<=|>=|<|>|=)\\s*(\\d+(?:\\.\\d+)*))?\\s*$").search(text)
	if m == null:
		return {}
	return {"name": m.get_string(2), "kind": {"!": "clash", "?": "may", "(?)": "may", "+": "may"}.get(m.get_string(1), "need"), "op": m.get_string(3), "version": m.get_string(4)}


static func newer(a: String, b: String) -> bool:
	return _order(a, b) > 0


static func _order(a: String, b: String) -> int:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var by := (int(x[i]) if i < x.size() else 0) - (int(y[i]) if i < y.size() else 0)
		if by != 0:
			return signi(by)
	return 0


static func _version_fits(need: Dictionary, version: String) -> bool:
	var by := _order(version, str(need["version"]))
	match str(need["op"]):
		">=":
			return by >= 0
		"<=":
			return by <= 0
		">":
			return by > 0
		"<":
			return by < 0
		"=":
			return by == 0
	return true


## The mods that are on in the player's Factorio: its mod-list.json, where one that isn't listed is on.
static func theirs(folders: Array, mods: Dictionary) -> Dictionary:
	var said := {}
	for dir: String in folders:
		var file := dir.path_join("mod-list.json")
		if not FileAccess.file_exists(file):
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(file)) == OK and json.data is Dictionary and json.data.get("mods") is Array:
			for m: Variant in json.data["mods"]:
				if m is Dictionary:
					said[str(m.get("name", ""))] = m.get("enabled") is bool and bool(m["enabled"])
			break
	var on := {}
	for name: String in mods:
		if name == BASE or bool(said.get(name, true)):
			on[name] = true
	return on


## Only Factorio itself, with Space Age where it is installed.
static func none(mods: Dictionary) -> Dictionary:
	var on := {}
	for name: String in mods:
		if mods[name]["game"]:
			on[name] = true
	return on


## Why a mod that is on can't run with the others, in words; "" when it can.
static func trouble(name: String, on: Dictionary, mods: Dictionary) -> String:
	if not mods.has(name):
		return "isn't in your mods folder"
	var mod: Dictionary = mods[name]
	if not mod["fits"]:
		return "is for Factorio %s" % mod["for"]
	for need: Dictionary in mod["needs"]:
		var other := str(need["name"])
		if other == BRIDGE or (other == BASE and not mods.has(BASE)):
			continue
		var there := on.has(other) and mods.has(other)
		match str(need["kind"]):
			"need":
				if not there:
					return "needs %s, which %s" % [title(other, mods), "is off" if mods.has(other) else "isn't in your mods folder"]
				if not _version_fits(need, mods[other]["version"]):
					return "needs %s %s %s, and yours is %s" % [title(other, mods), need["op"], need["version"], mods[other]["version"]]
			"may":
				if there and not _version_fits(need, mods[other]["version"]):
					return "can't run with %s %s: it wants %s %s" % [title(other, mods), mods[other]["version"], need["op"], need["version"]]
			"clash":
				if there and _version_fits(need, mods[other]["version"]):
					return "can't run together with %s" % title(other, mods)
	return ""


## {name: why} of all that can't run.
static func troubles(on: Dictionary, mods: Dictionary) -> Dictionary:
	var out := {}
	for name: String in on:
		var why := trouble(name, on, mods)
		if why != "":
			out[name] = why
	return out


## Those that can run together, and why the others were left out: [on, {name: why}]. What needs one that goes, goes too.
static func fitting(on: Dictionary, mods: Dictionary) -> Array:
	var left := on.duplicate()
	var out := {}
	while true:
		var bad := troubles(left, mods)
		# Of two that clash the one that says so goes, not both at once.
		var clashing := bad.keys().filter(func(n: String) -> bool: return str(bad[n]).begins_with("can't run"))
		var first := bad.keys().filter(func(n: String) -> bool: return not clashing.has(n))
		var go: Array = first if not first.is_empty() else clashing.slice(0, 1)
		if go.is_empty():
			return [left, out]
		for name: String in go:
			out[name] = bad[name]
			left.erase(name)
	return [left, out]


## Switches one on with all it needs: [on, the others that came with it].
static func with(name: String, on: Dictionary, mods: Dictionary) -> Array:
	var now := on.duplicate()
	var more: Array = []
	var ask: Array = [name]
	while not ask.is_empty():
		var next: String = ask.pop_back()
		if now.has(next) and next != name:
			continue
		now[next] = true
		if next != name:
			more.append(next)
		for need: Dictionary in mods[next]["needs"] if mods.has(next) else []:
			if need["kind"] == "need" and mods.has(need["name"]) and not now.has(need["name"]):
				ask.append(need["name"])
	return [now, more]


## Switches one off with all that needs it: [on, the others that went with it].
static func without(name: String, on: Dictionary, mods: Dictionary) -> Array:
	var now := on.duplicate()
	now.erase(name)
	var more: Array = []
	var again := true
	while again:
		again = false
		for other: String in now.keys():
			if mods.has(other) and (mods[other]["needs"] as Array).any(func(n: Dictionary) -> bool: return n["kind"] == "need" and n["name"] != BASE and on.has(n["name"]) and not now.has(n["name"])):
				now.erase(other)
				more.append(other)
				again = true
	return [now, more]


static func title(name: String, mods: Dictionary) -> String:
	return str(mods[name]["title"]) if mods.has(name) else name


## "A, B and 3 more"
static func names(some: Array, mods: Dictionary, most := 6) -> String:
	var said := PackedStringArray()
	for n: String in some.slice(0, most):
		said.append(title(n, mods))
	if some.size() > most:
		return ", ".join(said) + " and %d more" % (some.size() - most)
	return " and ".join([", ".join(said.slice(0, -1)), said[-1]]) if said.size() > 1 else "".join(said)


## What Factorio's answers depend on: the mods that are on, as they are now.
static func stamp(on: Dictionary, mods: Dictionary) -> String:
	var parts := PackedStringArray()
	for name: String in on:
		parts.append("%s %s %s" % [name, mods[name]["version"] if mods.has(name) else "", mods[name]["stamp"] if mods.has(name) else ""])
	parts.sort()
	return "\n".join(parts)
