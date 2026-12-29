extends RefCounted
## Zenith's worlds that lie among Factorio's (docs/SAVES-IN-PLACE.md of the repository, "Combining the worlds"): Zenith moves them there
## when the player says so, into a folder of their own. Every save in it is Zenith's, and the launcher does with it what it does with one in
## Zenith's old folder. It never moves any itself. Zenith's list of what was moved is read here, so that a note about a save by its old
## path still means it; a save renamed here takes with it what Zenith remembers of it.

const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")

const OPTION := "combine-saves"  # in the pack of a Zenith that can do it
const FOLDER := "Zenith"  # in Factorio's saves folder
const KEPT := "Zenith moved these to Factorio"  # in Zenith's old one: the files from before a copy to another drive. Not worlds
const LIST := "saves-moved.json"
const MARKER := "saves-moving.json"
const BACKUPS := "save-backups/zenith-backups.json"
const SAME_TIME := 2  # seconds that two drives may disagree about a file's time
const HALF := "Zenith was stopped while it moved your worlds. Open Zenith once to finish."
const CHAIN := 4  # moves of one save that are followed


## The folder the worlds are in, whether it is there or not; "" without Factorio's saves folder, or when a file or a link the player made
## has the name (client saves.gd zenith_dir).
static func dir() -> String:
	var theirs := InPlace.factorios_dir()
	if theirs == "" or FileAccess.file_exists(theirs.path_join(FOLDER)):
		return ""
	var in_it := DirAccess.open(theirs)
	return "" if in_it == null or in_it.is_link(theirs.path_join(FOLDER)) else theirs.path_join(FOLDER)


## Whether a folder of that name is Zenith's: it has moved worlds, or was asked to, or the version in use can. Without that it is a
## folder some player made.
static func on(app: Object) -> bool:
	if dir() == "":
		return false
	return FileAccess.file_exists(Paths.zenith_user_dir().path_join(LIST)) or _answer() != "" or _can(app)


static func _can(app: Object) -> bool:
	var installs: Object = app.get("installs")
	var now: Dictionary = installs.call("current") if installs != null else {}
	return not now.is_empty() and InPlace.knows(str(now["dir"]), OPTION)


## What the player answered Zenith: "combined", "myself", or "" for not yet.
static func _answer() -> String:
	var file := Paths.zenith_settings_file()
	var cfg := ConfigFile.new()
	if not FileAccess.file_exists(file) or not Paths.good_cfg(file) or cfg.load(file) != OK:
		return ""
	return str(cfg.get_value("factorio", "saves_combined", ""))


## Whether this save is Zenith's own though it lies among Factorio's.
static func has(app: Object, path: String) -> bool:
	return on(app) and Installs.is_under(path, dir()) and not Installs.same_path(path, dir())


## Whether the Zenith `install` plays this save itself whatever its setting says of Factorio's saves: "Always play a copy" is about those that
## are Factorio's own (client saves.gd). It gets the path with --menu-launch, which leaves the setting as it is.
static func plays(app: Object, path: String, install: Dictionary) -> bool:
	return InPlace.on and path.to_lower().ends_with(".zip") and not InPlace.half_written(path) and InPlace.knows(str(install.get("dir", "")), OPTION) and has(app, path)


## Where a new save goes, a world as well as a copy or a backup brought back: Zenith's folder among Factorio's where Zenith makes its
## worlds there too (client save_files.gd new_world_path), else `old`, its own. Put into the old one, Zenith would ask again.
static func home(app: Object, old: String) -> String:
	var game: Object = app.get("game")
	if dir() == "" or game == null or not bool(game.call("in_place")) or not _can(app):
		return old
	return dir() if _answer() == "combined" or not _any_in(old, 0) else old


## Whether Zenith's question is still to come: there are worlds in its own folder, `old`, and nobody has answered (client combine_window.gd).
static func will_ask(app: Object, old: String) -> bool:
	return dir() != "" and _can(app) and _answer() == "" and _any_in(old, 0)


static func _any_in(path: String, depth: int) -> bool:
	if not DirAccess.dir_exists_absolute(path):
		return false
	for file in DirAccess.get_files_at(path):
		var small := file.to_lower()
		if small.ends_with(".zip") and not small.begins_with("_autosave") and not InPlace.half_written(file):
			return true
	for sub in DirAccess.get_directories_at(path):
		if depth < 3 and not sub.begins_with(".") and sub != KEPT and _any_in(path.path_join(sub), depth + 1):
			return true
	return false


# --- what was moved --------------------------------------------------------------------------------------------------

static func moves() -> Array:
	var all: Variant = read_moves()
	return all if all is Array else []


## Zenith's list, [] without one, null when it is there and can't be read now: then nobody knows what an old path means.
static func read_moves() -> Variant:
	var file: Variant = _read(LIST)
	if file == null:
		return null
	return (file.get("moves", []) as Array).filter(func(m: Variant) -> bool: return m is Dictionary and m.get("from") is String and m.get("to") is String)


## Where the save is that was at `path` at the time `at` (unix): a note means the save that was there when it was written, and what lies there now can
## be another one. So of the moves from there the first after that time counts. Times can be wrong, or not be there: when nothing lies at `path`, and
## nothing is known to have come there since, the note means the save that was moved from there last. `all`: moves(); `since`: when another came, or 0.
static func now_at(path: String, at: int, all: Array, since := 0) -> String:
	var today := Time.get_unix_time_from_system()
	at = maxi(at, since)
	for i in CHAIN:
		var to := ""
		var first := 0
		if i == 0 and since == 0 and not FileAccess.file_exists(path):
			for m: Dictionary in all:
				if str(m.get("state", "")) == "done" and Installs.same_path(str(m["from"]), path):
					to = str(m["to"])
		for m: Dictionary in all:
			var when := int(m["at"]) if m.get("at") is float and m["at"] <= today + 1.0 else 0  # (one from later than now says nothing)
			if str(m.get("state", "")) == "done" and when > at and (first == 0 or when < first) and Installs.same_path(str(m["from"]), path):
				to = str(m["to"])
				first = when
			elif str(m.get("state", "")) == "back" and Installs.same_path(str(m["to"]), path) and not FileAccess.file_exists(path) and FileAccess.file_exists(str(m["from"])):
				to = str(m["from"])  # the player put it back by hand, as Zenith saw
				first = maxi(at, when)
				break
		if to == "":
			return path
		path = to
		at = first
	return path


## The file from before a save was copied to another drive, which Zenith kept in its old folder, or "".
static func original(path: String) -> String:
	for m: Dictionary in moves():
		if str(m.get("state", "")) == "done" and Installs.same_path(str(m["to"]), path) and m.get("kept") is String and FileAccess.file_exists(str(m["kept"])):
			return str(m["kept"])
	return ""


## Whether Zenith was stopped while it moved this save, or isn't done with those of its folders: until it is started again, which puts it right before
## its menu, nobody else touches them.
static func unfinished(app: Object, path: String) -> bool:
	for m: Dictionary in moves():
		if str(m.get("state", "")) == "moving" and (Installs.same_path(str(m["from"]), path) or Installs.same_path(str(m["to"]), path)):
			return true
	return FileAccess.file_exists(Paths.zenith_user_dir().path_join(MARKER)) \
		and (has(app, path) or Installs.is_under(path, str((app.get("saves") as Object).call("zenith_dir"))))


## The copy of each save that Zenith was stopped in the middle of moving, when the save itself is there too: they are one. Only when they are
## alike: another world can lie in the old place by now, and rather both are shown than one is hidden.
static func second_ones() -> Dictionary:
	var out := {}
	for m: Dictionary in moves():
		var from := str(m["from"])
		var to := str(m["to"])
		if str(m.get("state", "")) == "moving" and FileAccess.file_exists(from) and FileAccess.file_exists(to) and FileAccess.get_size(from) == FileAccess.get_size(to) \
				and absi(FileAccess.get_modified_time(from) - FileAccess.get_modified_time(to)) <= SAME_TIME:
			out[to.replace("\\", "/")] = true
	return out


# --- a save gets another name ------------------------------------------------------------------------------------------

## The notes of Zenith's that name a save by its path, each with what must be in it.
const NOTES := {"save-choices.json": ["worlds", TYPE_DICTIONARY], LIST: ["moves", TYPE_ARRAY], BACKUPS: ["made", TYPE_DICTIONARY]}


## One of them: {} without it, null when it is there and can't be read, or isn't what Zenith writes. Never taken for an empty one: Zenith puts a
## damaged one right from its own copy, and what is in that would still have the old name.
static func _read(file: String) -> Variant:
	var path := Paths.zenith_user_dir().path_join(file)
	if not FileAccess.file_exists(path):
		return null if FileAccess.file_exists(path + InPlace.OLD) or FileAccess.file_exists(path + Paths.SPARE) else {}
	var f := FileAccess.open(path, FileAccess.READ)
	var json := JSON.new()
	if f == null or json.parse(f.get_as_text()) != OK or not json.data is Dictionary:
		return null
	var data: Dictionary = json.data
	return data if typeof(data.get(NOTES[file][0], type_convert(null, NOTES[file][1]))) == NOTES[file][1] else null


## Whether all of them can be read.
static func readable() -> bool:
	return NOTES.keys().all(func(file: String) -> bool: return _read(file) != null)


## A launcher that was stopped while it wrote one of them: the file comes back from the copy that stood by (Paths.replace_file).
static func mend() -> void:
	for file: String in NOTES:
		var path := Paths.zenith_user_dir().path_join(file)
		if FileAccess.file_exists(path + Paths.SPARE) and FileAccess.file_exists(path):
			DirAccess.remove_absolute(path + Paths.SPARE)  # the file was written since: it is the newer one
		elif not FileAccess.file_exists(path + InPlace.OLD):  # (Zenith was stopped in the middle, and puts that right itself)
			Paths.rescue(path)


## What Zenith remembers of a save by its path goes with it: whether it asks before it saves, its backups, that it was played last, and
## where it was before. Only while Zenith is closed. False when that couldn't be read or written; then all of it is as it was. Done twice it does no harm.
static func follow(from: String, to: String) -> bool:
	if not readable():
		return false
	var data := {}
	for file: String in NOTES:
		data[file] = _read(file)
	var changed: Array[String] = []
	var choices: Dictionary = data["save-choices.json"]
	if choices.get("last") is String and not choices.has("last_at") and choices["last"] != "":
		choices["last_at"] = InPlace.last_in_zenith().get("at", 0)  # (writing it gives the file another time)
	if choices.get("last") is String and Installs.same_path(str(choices["last"]), from):
		choices["last"] = to
		changed.append("save-choices.json")
	var worlds: Dictionary = choices.get("worlds", {})
	for key: String in worlds.keys():
		var w: Variant = worlds[key]
		if w is Dictionary and Installs.same_path(str(w.get("path", "")), from):
			worlds.erase(key)
			w["path"] = to
			w["name"] = to.get_file().get_basename()
			worlds[Paths.place(to) + "|" + str(w.get("mark", key.get_slice("|", key.get_slice_count("|") - 1)))] = w
			changed.append("save-choices.json")
	for m: Variant in (data[LIST] as Dictionary).get("moves", []):
		if m is Dictionary and str(m.get("state", "")) == "done" and Installs.same_path(str(m.get("to", "")), from):
			m["to"] = to
			changed.append(LIST)
	for b: Variant in ((data[BACKUPS] as Dictionary).get("made", {}) as Dictionary).values():
		if b is Dictionary and str(b.get("world", "")).contains("|") and Installs.same_path(str(b["world"]).get_slice("|", 0), from):
			b["world"] = Paths.place(to) + "|" + str(b["world"]).get_slice("|", 1)
			changed.append(BACKUPS)
	var before := {}
	for file: String in NOTES:
		if not changed.has(file):
			continue
		var path := Paths.zenith_user_dir().path_join(file)
		var was := FileAccess.get_file_as_bytes(path)
		if not _write(path, data[file]):
			for done: String in before:
				Paths.write_file(done, before[done], ".new", false, true)
			return false
		before[path] = was
	return true


static func _write(file: String, data: Dictionary) -> bool:
	return Paths.write_file(file, JSON.stringify(data, "  ").to_utf8_buffer(), ".new", false, true)
