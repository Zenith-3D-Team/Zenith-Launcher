extends RefCounted
## The mods of one world: what its save has, asked of Factorio, and what the player wants changed, kept for Zenith in
## `world-mods/<mark>.json` in its folder (client/scripts/menu/world_mods.gd says what is in it and does it at the next start). The
## save itself is only read here, and copied into the backups before a change is kept.

const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const ModList := preload("res://scripts/core/mod_list.gd")
const Paths := preload("res://scripts/core/paths.gd")

const FORMAT := 1
const FOLDER := "world-mods"


static func file_of(mark: String) -> String:
	return Paths.zenith_user_dir().path_join(FOLDER).path_join(mark + ".json")


static func _note(mark: String) -> Dictionary:
	var json := JSON.new()
	if mark != "":
		Paths.rescue(file_of(mark))
	if mark == "" or not FileAccess.file_exists(file_of(mark)) or json.parse(FileAccess.get_file_as_string(file_of(mark))) != OK or not json.data is Dictionary:
		return {}
	return json.data if json.data.get("format") is float and int(json.data["format"]) == FORMAT else {}


static func _is_it(save: Variant, path: String) -> bool:
	return save is Dictionary and Installs.same_path(str(save.get("path", "")), path) and save.get("size") is float and int(save["size"]) == FileAccess.get_size(path) \
		and save.get("modified") is float and int(save["modified"]) == FileAccess.get_modified_time(path)


static func _stamp(path: String) -> Dictionary:
	return {"path": path, "size": FileAccess.get_size(path), "modified": FileAccess.get_modified_time(path)}


## What waits for the next start of this very save: {name: on}.
static func waiting(mark: String, path: String) -> Dictionary:
	var change: Variant = _note(mark).get("change")
	if not change is Dictionary or not change.get("mods") is Dictionary or not change.get("saves") is Array \
			or not (change["saves"] as Array).any(func(s: Variant) -> bool: return _is_it(s, path)):
		return {}
	var out := {}
	for name: Variant in change["mods"]:
		if change["mods"][name] is bool:
			out[str(name)] = change["mods"][name]
	return out


## {why; mark; mods: all there are; has: {name: version} of the save; on: {name: true} with what waits; missing: {name: words}}.
## Awaited; `all` is every mod with those of Zenith's server.
static func read(app: Object, path: String) -> Dictionary:
	var run: Object = app.get("factorio_run")
	var stamp := _stamp(path)
	var got: Dictionary = await run.call("mods_of", path)
	if got["why"] != "":
		return {"why": got["why"]}
	var all: Dictionary = await run.call("mods", true)
	var mark := str((load("res://scripts/core/worlds.gd") as GDScript).call("look_into", path)[0])
	var on := {}
	var missing := {}
	for name: String in got["mods"]:
		if name == ModList.BRIDGE:
			continue
		on[name] = true
		var version := str(got["mods"][name])
		if not all.has(name):
			missing[name] = "The world has version %s. It isn't in your mods folder." % version
		elif not all[name]["game"] and not (all[name]["versions"] as Array).has(version):
			missing[name] = "The world has version %s. Your mods folder has only %s." % [version, ", ".join(PackedStringArray(all[name]["versions"]))]
	var now := on.duplicate()
	var wait := waiting(mark, path)
	for name: String in wait:
		if wait[name] and all.has(name):
			now[name] = true
		elif not wait[name]:
			now.erase(name)
	return {"why": "", "mark": mark, "mods": all, "has": on, "on": now, "missing": missing, "stamp": stamp}


## {name: on} of what `want` has other than the save.
static func difference(has: Dictionary, want: Dictionary) -> Dictionary:
	var out := {}
	for name: String in has:
		if not want.has(name) and name != ModList.BASE and name != ModList.BRIDGE:
			out[name] = false
	for name: String in want:
		if not has.has(name) and name != ModList.BASE and name != ModList.BRIDGE:
			out[name] = true
	return out


## Makes a backup of the save, then keeps the change for its next start; awaited. "" or why nothing was changed.
static func save(app: Object, path: String, of: Dictionary, want: Dictionary) -> String:
	if bool((app.get("game") as Object).call("running")):
		return "Zenith is running. Close it first."
	if of["mark"] == "":
		return "This save doesn't say of which world it is, so its mods can't be changed here."
	if not FileAccess.file_exists(path) or _stamp(path) != of["stamp"]:
		return "The save was written since you opened this list. Look at it again."
	var no := str((app.get("saves") as Object).call("_not_now", path))
	if no == "":
		no = InPlace.waits(app, path)
	if no != "":
		return no
	var change := difference(of["has"], want)
	if not change.is_empty():
		no = str(await (app.get("saves") as Object).call("backup", path, true))
		if no != "":
			return no + " Nothing was changed."
		if bool((app.get("game") as Object).call("running")) or _stamp(path) != of["stamp"]:
			return "The save was written meanwhile. Nothing was changed."
	var note := {"format": FORMAT, "id": of["mark"], "own": true}
	if not change.is_empty():
		note["change"] = {"saves": [_stamp(path)], "mods": change}
	return "" if _write(str(of["mark"]), note) else "The list couldn't be written into Zenith's folder. Nothing was changed."


static func _write(mark: String, note: Dictionary) -> bool:
	return Paths.write_file(file_of(mark), JSON.stringify(note, "  ").to_utf8_buffer(), ".new", false, true)


## The save has got a copy to play, or another name: what waits for it holds for that file too.
static func also(path: String, other: String) -> void:
	if not DirAccess.dir_exists_absolute(Paths.zenith_user_dir().path_join(FOLDER)) or Installs.same_path(path, other):
		return
	var mark := str((load("res://scripts/core/worlds.gd") as GDScript).call("look_into", other)[0])
	var note := _note(mark)
	if not note.get("change") is Dictionary or not note["change"].get("saves") is Array:
		return
	var saves: Array = note["change"]["saves"]
	var now := _stamp(other)
	# (After a rename the first is gone; the file is the same, so its size and time are.)
	var same := saves.any(func(s: Variant) -> bool: return s is Dictionary and Installs.same_path(str(s.get("path", "")), path) and int(s.get("size", -1)) == now["size"] \
		and (FileAccess.file_exists(path) or int(s.get("modified", -1)) == now["modified"]))
	if same and not saves.any(func(s: Variant) -> bool: return _is_it(s, other)):
		saves.append(now)
		_write(mark, note)
