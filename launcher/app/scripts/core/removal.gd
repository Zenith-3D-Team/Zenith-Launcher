extends RefCounted
## What goes with a version when its folder does, loaded when one is to be removed. Zenith keeps worlds, settings and add-ons
## in its user folder since 0.1.3. Before that worlds were in server/saves beside the program, and a setting or a start
## option can still point into a version's folder. So nobody is told that their worlds are safe before all of it was looked through.

const Content := preload("res://scripts/core/content.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Releases := preload("res://scripts/core/releases.gd")
const Saves := preload("res://scripts/core/saves.gd")
const Moved := preload("res://scripts/core/moved.gd")

const OLD_PLACES := ["server/saves", "server/data/saves"]  # of versions before 0.1.3
const OUT := ".."  # below(): somewhere else
const UNSURE := "../?"  # below(): Windows doesn't say where a folder really is
const CLOSED := "The launcher can't look into %s, so it can't tell whether a world of yours is in there. Nothing was removed."
const DAMAGED := "The launcher can't read %s. It may be damaged, and it may be a world of yours, so nothing was removed. Move it to another folder, then remove the version."
const CAUGHT := "Zenith was stopped while it saved a world, and all there is of it is %s, so nothing was removed. Start Zenith once, then remove the version."
const INTO := "%s leads into this version's folder, and what is in there would go with it, so nothing was removed. Make it a folder of its own first."
const LINK := "This folder has a link to another folder in it, and removing it could delete what the link points to. Remove it yourself in the file manager."
const OPTION := "The start option %s keeps %s in this version's folder, in %s. Take it out under Settings, Launcher, then remove the version."

enum {NO, YES, UNKNOWN}  # is_save()

static var copier := Saves._copy  # tests put one here that fails


## Awaited. {problem: why this version can't be removed, or "",
##   worlds: those in its folder, [{path, name, title, under: the folder they are in below the worlds' own, size, modified}],
##   to: the worlds folder that stays, count: the worlds in it, -1 when that isn't known,
##   reset: Zenith's saves setting points into this version, addons: the names of the player's add-ons in it}
static func look(app: Object, dir: String) -> Dictionary:
	var zenith: Object = app.get("zenith")
	var saves: Object = app.get("saves")
	var game: Object = app.get("game")
	var option := func(name: String) -> String: return str(game.call("extra_value", name)) if game != null else ""
	if not bool(zenith.get("locked")):
		zenith.call("reload")  # Zenith may have written it since
	var usual := Paths.zenith_user_dir().path_join("saves")
	var set_to := _from(dir, str(zenith.call("get_value", "factorio", "saves", "")))
	var data := _from(dir, str(zenith.call("get_value", "factorio", "server_data", "")))
	var stops: Array = [
		[Paths.zenith_user_dir(), "Zenith's own folder, with your worlds and settings, is in this version's folder, in %s, so the launcher doesn't remove it." % Paths.zenith_user_dir()],
		[OS.get_executable_path(), "The launcher itself is in this version's folder. Move it to a folder of its own first, then remove the version."],
		[data, "Zenith's settings keep the files of its server in this version's folder, in %s. Choose another server data folder in Zenith's Settings, then remove the version." % data]]
	for o: Array in [["--saves-dir=", "worlds"], ["--server-data=", "the files of Zenith's server"], ["--settings-file=", "Zenith's settings"]]:
		var said := _from(dir, str(option.call(str(o[0]))))
		stops.append([said, OPTION % [str(o[0]).trim_suffix("="), o[1], said]])
	var factorio: Object = app.get("factorio")
	for own: String in factorio.call("write_dirs") if factorio != null else []:
		stops.append([own, "Factorio keeps its own files in this version's folder, in %s, so the launcher doesn't remove it." % own])
	for i: Dictionary in (app.get("installs") as Object).call("list"):
		if not Installs.same_path(str(i["dir"]), dir):
			stops.append([i["dir"], "Zenith %s in your list is in this version's folder too, in %s. Remove that one or take it off the list first." % [i["version"], i["dir"]]])
	var places: Array = OLD_PLACES.map(func(p: String) -> String: return dir.path_join(p))
	if set_to != "":
		places.append(set_to)
	return await Installs.on_worker(_look.bind(dir, stops, places, [str(saves.call("setting_dir")), str(saves.call("zenith_dir")), usual],
		str(option.call("--saves-dir=")) == ""))


## A folder as the Zenith in `dir` reads it, "" when none is named.
static func _from(dir: String, said: String) -> String:
	said = said.strip_edges().replace("\\", "/")
	if said != "":
		said = Installs.plain(said)
	return "" if said == "" else (dir.path_join(said) if said.is_relative_path() else said).simplify_path()


## `folders`: the worlds folder that is set, the one the launcher uses, the usual one. `all_known`: no start option names another.
static func _look(dir: String, stops: Array, places: Array, folders: Array, all_known: bool) -> Dictionary:
	var out := {"problem": "", "worlds": [], "to": folders[1], "count": -1, "reset": false, "addons": _addons(dir)}
	if Installs.has_link(dir):
		out["problem"] = LINK
		return out
	if Installs.real_path(dir) == "" or below(str(folders[0]), dir) == UNSURE:
		out["problem"] = CLOSED % (dir if Installs.real_path(dir) == "" else str(folders[0]))
		return out
	# What Zenith keeps in its own folder may be a link to where an old version had it.
	var own := Paths.zenith_user_dir()
	if DirAccess.dir_exists_absolute(own):
		var kept := listing(own)
		if kept.is_empty():
			out["problem"] = CLOSED % own
			return out
		for name: String in kept[0] + kept[1]:
			stops.append([own.path_join(name), INTO % own.path_join(name)])
	for s: Array in stops:
		var path := str(s[0])
		if path != "" and (DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path)) and below(path, dir) != OUT:
			out["problem"] = CLOSED % path if below(path, dir) == UNSURE else s[1]
			return out
	if below(str(folders[0]), dir) != OUT:
		out["reset"] = true
		out["to"] = folders[2]
	if below(str(out["to"]), dir) != OUT:
		out["problem"] = (CLOSED if below(str(out["to"]), dir) == UNSURE else INTO) % str(out["to"])
		return out
	var roots: Array = []
	for p: String in places:
		var under := below(p, dir)
		if under == UNSURE:
			out["problem"] = CLOSED % p
			return out
		if under != OUT:
			roots.append(dir.path_join(under).simplify_path())
	var closed := _find(dir, "", roots, out["worlds"])
	if closed != "":
		out["problem"] = closed
		return out
	# (Once Zenith has played worlds as they are, some are among Factorio's: how many there are isn't known, only that they stay.)
	if all_known and _settings_read() and InPlace.last_in_zenith().is_empty() and Moved.moves().is_empty() and (Moved.dir() == "" or not DirAccess.dir_exists_absolute(Moved.dir())):
		out["count"] = _count(str(out["to"]), str(folders[2]))
	return out


## False when Zenith's settings are there and can't be read: they may name another worlds folder.
static func _settings_read() -> bool:
	return not Paths.damaged_cfg(Paths.zenith_settings_file())


## The worlds in the folder `to`, -1 when that can't be known: it isn't there though it should be, a part of it can't be read,
## or Zenith hasn't yet brought the player's files over from the folder it had before it had its name.
static func _count(to: String, usual: String) -> int:
	if not DirAccess.dir_exists_absolute(to):
		var old := Paths.zenith_user_dir().get_base_dir().path_join("Factorio 3D")
		return 0 if Installs.same_path(to, usual) and not DirAccess.dir_exists_absolute(old) else -1
	return _count_in(to, 0)


static func _count_in(path: String, depth: int) -> int:
	var there := listing(path)
	if there.is_empty():
		return -1
	var sum := (there[0] as Array).filter(func(f: String) -> bool: return f.to_lower().ends_with(".zip")).size()
	for sub: String in there[1] if depth < Saves.DEEPEST else []:
		var more := _count_in(path.path_join(sub), depth + 1) if not sub.begins_with(".") and sub != Moved.KEPT else 0
		if more < 0:
			return -1
		sum += more
	return sum


## [the files, the folders] in `path`, hidden ones too, or [] when it can't be read. Asking for the files alone doesn't tell:
## of a folder the player may not read Windows and Godot say that it is empty.
static func listing(path: String) -> Array:
	var dir := DirAccess.open(path)
	if dir == null:
		return []
	dir.include_hidden = true
	if dir.list_dir_begin() != OK:
		return []
	var out: Array = [[], []]
	var name := dir.get_next()
	while name != "":
		(out[1] if dir.current_is_dir() else out[0]).append(name)
		name = dir.get_next()
	dir.list_dir_end()
	return out


## Every world under `path`: any zip in a worlds folder (`root`, and those in `roots`), and wherever else one is that Factorio
## saved. "", or what the player is told when a folder or a zip can't be read.
static func _find(path: String, root: String, roots: Array, out: Array) -> String:
	var there := listing(path)
	if there.is_empty():
		return CLOSED % path
	for r: String in roots:
		if Installs.same_path(r, path):
			root = path
	for file: String in there[0]:
		var full := path.path_join(file)
		if file.to_lower().ends_with(".zip" + InPlace.OLD) and not FileAccess.file_exists(full.left(-InPlace.OLD.length())):
			return CAUGHT % full
		if not file.to_lower().ends_with(".zip"):
			continue
		var save := YES if root != "" else is_save(full)
		if save == UNKNOWN:
			return DAMAGED % full
		if save == YES:
			var name := file.get_basename()
			out.append({"path": full, "name": name, "title": Saves._title({"name": name, "path": full}, {}),
				"under": path.trim_prefix(root).trim_prefix("/") if root != "" else "",
				"size": FileAccess.get_size(full), "modified": FileAccess.get_modified_time(full)})
	for sub: String in there[1]:
		var closed := _find(path.path_join(sub), root, roots, out)
		if closed != "":
			return closed
	return ""


## Whether a zip has a Factorio map in it: level.dat, level.dat0 or level-init.dat. YES, NO, or UNKNOWN when it can't be read.
static func is_save(path: String) -> int:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return UNKNOWN
	var names := zip.get_files()
	zip.close()
	if names.is_empty():
		return UNKNOWN
	for file in names:
		if file.get_file().begins_with("level.dat") or file.get_file() == "level-init.dat":
			return YES
	return NO


## The player's own add-ons in a version's folder: not those it came with.
static func _addons(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var folder := dir.path_join("addons")
	if not DirAccess.dir_exists_absolute(folder):
		return out
	var bundled := Releases._bundled(dir)
	for file in DirAccess.get_files_at(folder):
		if file.to_lower().ends_with(".zip") and not bundled.any(func(id: Variant) -> bool: return file.begins_with(str(id) + "_")):
			out.append(file.get_basename())
	for sub in DirAccess.get_directories_at(folder):
		if not bundled.has(sub):
			out.append(sub)
	return out


## Copies look()'s worlds to the worlds folder `to`, each in the folder it was in and under a new name where another world has
## its own, and nowhere in the version's folder `from`; awaited, and counted in saves.under_way(). "" when every copy is the same as its world, else why not.
static func take_in(app: Object, worlds: Array, to: String, from: String) -> String:
	var saves: Object = app.get("saves")
	var origins: Dictionary = saves.call("_origins")
	var why := ""
	for w: Dictionary in worlds:
		var name := str(w["name"])
		if Saves.is_autosave_name(name):  # under that name Zenith would write over it
			name = Saves.clean_name(Saves._title(w, origins))
		var made: Array = await saves.call("_work", _take.bind(str(w["path"]), to.path_join(str(w["under"])), from, Saves.usable(name) if name != "" else "Autosave", copier))
		if made.is_empty():
			why = "%s couldn't be copied to %s, so nothing was removed. Check that this folder can be reached and the disk has room, and try again." % [str(w["title"]), to]
			break
		if str(made[0]) == "":
			why = INTO % to.path_join(str(w["under"]))
			break
		if bool(made[1]):
			saves.call("_note_copy", str(made[0]))
	saves.emit_signal("changed")
	return why


## [the copy, whether it was made now], or [] when there is no whole one, or ["", false] when it would be in the `version`
## that goes, where the world would be taken for its own copy. A copy from an earlier try is used again.
static func _take(from: String, dir: String, version: String, name: String, copy: Callable) -> Array:
	if below(dir, version) != OUT:
		return ["", false]
	var to := dir.path_join(name + ".zip")
	var n := 2
	while FileAccess.file_exists(to) or DirAccess.dir_exists_absolute(to):
		if below(to, version) != OUT:  # a link to a file
			return ["", false]
		if Saves._is_same(from, to):
			return [to, false]
		to = dir.path_join("%s (%d).zip" % [name, n])
		n += 1
	if not bool(copy.call(from, to)):
		return []
	if not Saves._is_same(from, to):
		Content.trash(to)  # (not deleted: another program can have written there since)
		return []
	return [to, true]


## Where `path` is below `dir` ("" for `dir` itself), OUT, or UNSURE. Links on the way to either are followed, so a folder is
## known by any of its names; versions/0.3.3-old isn't in versions/0.3.3.
static func below(path: String, dir: String) -> String:
	var real := [Installs.real_path(path), Installs.real_path(dir)]
	if real.has(""):
		return UNSURE
	for pair: Array in [[Installs.plain(path), Installs.plain(dir)], real]:
		if Installs.is_under(str(pair[0]), str(pair[1])):
			return str(pair[0]).substr(str(pair[1]).length()).trim_prefix("/")
	return OUT
