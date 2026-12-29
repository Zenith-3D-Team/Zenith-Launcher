extends RefCounted
## Factorio's saves played as they are (docs/SAVES-IN-PLACE.md of the repository): Zenith plays a copy it makes itself, and
## saving there goes back into the save, the first time after a question and with a backup of it (Zenith's own worlds: the backup alone). An older Zenith would write into the save it is given
## without a word, so whatever isn't sure here answers no, and saves.gd bring_in() makes a copy first as ever. The save itself
## is only ever given with OPTION, which an older one doesn't know: it then opens its menu and touches nothing.
##
## Nothing is remembered: each answer is read from the disk when it is asked for, and game.gd asks again as it starts Zenith.
## Only read, all of it: the saves, Zenith's notes about them (save-choices.json) and what it holds in `playing`.

const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Pck := preload("res://scripts/core/pck.gd")

const OPTION := "play-in-place"
## Must be in the version's folder, and isn't enough: an older version unpacked over a newer one leaves it there.
const PART := "mod/factorio-3d-bridge/scripts/save_back.lua"
## In the pack of a Zenith that knows OPTION: {"options": ["play-in-place"]}. The pack holds the program's own scripts, so
## this is always of the version that is started, whatever was left in the folder.
const SIGN := "data/launcher.json"
const HALF := [".tmp.zip", ".bak.zip"]  # what Factorio leaves beside a save while it writes it
const OLD := ".zenith-old"  # a save's name for the moment Zenith puts the new one in its place
const NEW := ".zenith-part"  # and that of the new one until then. Zenith's alone, both: OLD can be all there is of a world
const CAUGHT := "Zenith was stopped while it saved this world. Start Zenith once, and the save is back."
const MOVING := "Zenith is moving your saves together at the moment. Try again when that is done."
const MOVING_FOR := 2 * 3600  # seconds: the mark is written anew at each save
## Last on the line, where Zenith takes it over whatever its settings say by then. OPTION means it too.
const MODE := "--save-mode=in-place"
const NEW_WORLDS := "--new-worlds=factorio"
const NEW_WORLD_FILE := "new-world-file"  # the options of a Zenith that takes a new world's settings and mods from here,
const WORLD_MODS := "world-mods"  # and of one that keeps to the mods chosen for a world (world_mods.gd)

## The way back should it ever be needed: false, and every version gets a copy, as with Zenith 0.3.3. A Zenith that doesn't
## name the option in its pack gets one in any case.
static var on := true

static var _packs := {}  # a pack's path, time and size -> the options it names


## The options that give Zenith the save itself, and those for a new world among Factorio's: made here and nowhere else.
static func play_options(path: String) -> Array:
	return ["--%s=%s" % [OPTION, path]]


static func new_world_options() -> Array:
	return [NEW_WORLDS, MODE]


## Whether the Zenith `install` plays Factorio's saves as they are.
static func applies(app: Object, install: Dictionary) -> bool:
	if not on or install.is_empty() or not able(str(install["dir"])):
		return false
	var config: Object = app.get("config")
	var game: Object = app.get("game")
	if config == null or game == null:
		return false
	for a: String in game.call("split_args", str(config.call("get_value", "game", "extra_args"))):
		if a.begins_with("--settings-file") or (a.begins_with("--save-mode") and a != MODE):
			return false  # other settings than those read here, or a copy
	return _set_so()


## Whether the version in `dir` can do it, by its own files as they are now. Its number says nothing that they don't.
static func able(dir: String) -> bool:
	return FileAccess.file_exists(dir.path_join(PART)) and knows(dir, OPTION)


## Whether the version in `dir` names this option in its pack.
static func knows(dir: String, option: String) -> bool:
	var pack := Pck.find(dir) if dir != "" else ""
	if pack == "":
		return false
	var key := "%s|%d|%d" % [pack, FileAccess.get_modified_time(pack), FileAccess.get_size(pack)]
	if not _packs.has(key):
		var pck := Pck.new()
		var options: Variant = pck.json(SIGN).get("options") if pck.open(pack) else null
		_packs[key] = options if options is Array else []
	return (_packs[key] as Array).has(option)


## Zenith's own setting, "in_place" when there is none. From the file itself: Zenith may have written it a moment ago.
static func _set_so() -> bool:
	var file := Paths.zenith_settings_file()
	if not FileAccess.file_exists(file):
		return not Paths.damaged_cfg(file)
	var cfg := ConfigFile.new()
	return Paths.good_cfg(file) and cfg.load(file) == OK and str(cfg.get_value("factorio", "save_mode", "in_place")) == "in_place"


## Whether that Zenith plays this very file. Only in the folder it knows itself: its promise to keep an untouched copy before
## the first write is for that one, and a Factorio unpacked from a zip or from Flatpak may have its saves elsewhere.
static func plays(app: Object, path: String, install: Dictionary) -> bool:
	return path.to_lower().ends_with(".zip") and not half_written(path) and Installs.is_under(path, factorios_dir()) and applies(app, install)


static func half_written(path: String) -> bool:
	return HALF.any(func(end: String) -> bool: return path.to_lower().ends_with(end))


## Factorio's saves folder as Zenith finds it (client/scripts/menu/paths.gd factorio_saves_dir), or "".
static func factorios_dir() -> String:
	var appdata := OS.get_environment("APPDATA").replace("\\", "/")
	var home := OS.get_environment("HOME").replace("\\", "/")
	var places: Array[String] = []
	if appdata != "":
		places.append(appdata.path_join("Factorio/saves"))
	if home != "":
		places.append(home.path_join(".factorio/saves"))
		places.append(home.path_join("Library/Application Support/factorio/saves"))
	for dir in places:
		if DirAccess.dir_exists_absolute(dir):
			return dir
	return ""


## Whether Zenith made this world: it keeps no copy from before its first write to one of its own.
static func made_in_zenith(path: String) -> bool:
	var worlds: Variant = _json(Paths.zenith_user_dir().path_join("save-choices.json")).get("worlds")
	return worlds is Dictionary and (worlds as Dictionary).values().any(func(w: Variant) -> bool:
		return w is Dictionary and Installs.same_path(str(w.get("path", "")), path) and w.get("made") is bool and bool(w["made"]))


## What stands under "Play a copy" for one of Factorio's saves. A world made in Zenith lies there too, and with an older version it
## would become two without a word.
static func copy_words(app: Object, path: String) -> String:
	if not made_in_zenith(path) and not bool((load("res://scripts/core/moved.gd") as GDScript).call("has", app, path)):
		return "Factorio's own save stays as it is: Zenith plays a copy in its own folder."
	var now: Dictionary = (app.get("installs") as Object).call("current")
	var way := " To go on with the world itself, choose Zenith 0.3.4 or newer under Versions."
	if not now.is_empty() and able(str(now["dir"])):
		way = " To go on with the world itself, press Load game in Zenith." if not on and _set_so() else ""
	return "This world was made in Zenith, and this plays a copy of it. From then on the two go on separately: what you do in one isn't in the other." + way


static func is_part(path: String) -> bool:
	return path.to_lower().ends_with(OLD) or path.to_lower().ends_with(NEW)


## Why a save that isn't there isn't.
static func gone_words(path: String) -> String:
	return CAUGHT if FileAccess.file_exists(path + OLD) else "This save isn't there any more."


## Whether Zenith is moving the player's saves to another folder now (saves-moving.json). The mark of one that crashed, or an old
## one, counts for nothing. `runs`: whether a Zenith has this process number.
static func moving(runs: Callable) -> bool:
	var mark := _json(Paths.zenith_user_dir().path_join("saves-moving.json"))
	if not mark.get("pid") is float or not mark.get("at") is float or absf(Time.get_unix_time_from_system() - float(mark["at"])) > MOVING_FOR:
		return false
	return int(mark["pid"]) > 0 and bool(runs.call(int(mark["pid"])))


## Whether a new world would take a save's name in `dir`: also that of one Zenith was stopped in the middle of writing, which
## gets its name back the next time.
static func taken(dir: String, name: String) -> bool:
	var path := dir.path_join(name + ".zip")
	return dir != "" and (Paths.is_there(path) or FileAccess.file_exists(path + OLD))


## The save Zenith played last as it notes it, and when it wrote that down (unix): {path, at}, or {}.
static func last_in_zenith() -> Dictionary:
	var file := Paths.zenith_user_dir().path_join("save-choices.json")
	var last: Variant = _json(file).get("last")
	if not last is String or str(last) == "":
		return {}
	var at: Variant = _json(file).get("last_at")  # (of a Zenith that writes it; other things are written into that file too)
	return {"path": str(last), "at": int(at) if at is float and at > 0.0 else int(FileAccess.get_modified_time(file))}


## What may not be in its save: Zenith's copy while `pending` says so, and those it put aside. [{name, path: the
## save it is of, "" when nobody knows, at: when it was written (unix), offer: false once the player went on from the save instead}]. Zenith goes on with it, or asks, whenever it is
## given that save, so nothing depends on this.
static func held(app: Object) -> Array:
	var out: Array = []
	var playing := data_dir(app).path_join("playing")
	var now := _json(playing.path_join("world.json"))
	if now.get("pending") is bool and bool(now["pending"]) and (not now.get("working") is String or FileAccess.file_exists(str(now["working"]))):
		out.append(_of(now, str(now.get("working", playing.path_join("world.json")))))
	var kept := playing.path_join("kept")
	for file in DirAccess.get_files_at(kept) if DirAccess.dir_exists_absolute(kept) else PackedStringArray():
		if file.to_lower().ends_with(".zip"):
			out.append(_of(_json(kept.path_join(file.get_basename() + ".json")), kept.path_join(file)))
	return out


## What stands beside the button that plays the save `path`, or "".
static func held_line(app: Object, path: String, button: String) -> String:
	if not held(app).any(func(h: Dictionary) -> bool: return Installs.same_path(str(h["path"]), path)):
		return ""
	return "Zenith may have newer progress of this world than this save. If it has, %s goes on with that, or Zenith asks." % button


## Why the save `path` must keep its name until Zenith has been started with it, or "": there is progress of it that Zenith would
## still offer (client save_files.gd progress_of), and Zenith knows whose it is by the save's place alone. After a crash that can
## also be an autosave that lies where Zenith left it.
static func waits(app: Object, path: String) -> String:
	const FIRST := "Zenith may have newer progress of this world than this save. Start Zenith once with this world first."
	var saved := 0  # when Zenith last wrote into this save
	var worlds: Variant = _json(Paths.zenith_user_dir().path_join("save-choices.json")).get("worlds")
	for w: Variant in (worlds as Dictionary).values() if worlds is Dictionary else []:
		if w is Dictionary and Installs.same_path(str(w.get("path", "")), path) and w.get("at") is float:
			saved = maxi(saved, int(w["at"]))
	for h: Dictionary in held(app):
		if bool(h["offer"]) and int(h["at"]) > saved and Installs.same_path(str(h["path"]), path) and _same_world(path, str(h["file"])):
			return FIRST
	var playing := data_dir(app).path_join("playing")
	var last := _json(playing.path_join("world.json"))
	var over: bool = (last.get("ended") is bool and last["ended"]) or (last.get("discarded") is bool and last["discarded"])
	if over or not last.get("began") is float or not Installs.same_path(str(last.get("path", "")), path):
		return ""
	for file in DirAccess.get_files_at(playing):
		if file.to_lower().begins_with("_autosave") and file.to_lower().ends_with(".zip") \
				and FileAccess.get_modified_time(playing.path_join(file)) > maxi(saved, int(last["began"]) - 2):
			return FIRST
	return ""


## False when both say of which world they are, and it isn't the same one: the save has the name of one that is gone.
static func _same_world(a: String, b: String) -> bool:
	var worlds := load("res://scripts/core/worlds.gd") as GDScript  # (not there at the start)
	var marks := [a, b].map(func(f: String) -> String: return str((worlds.call("look_into", f) as Array)[0]))
	return marks[0] == marks[1] or marks.has("")


static func _of(note: Dictionary, file: String) -> Dictionary:
	return {"name": str(note.get("name", file.get_file().get_basename())), "path": str(note.get("path", "")), "at": int(FileAccess.get_modified_time(file)),
		"file": file, "offer": not note.get("offer") is bool or bool(note["offer"])}


## The folder of Zenith's server, as it reads its option and its setting.
static func data_dir(app: Object) -> String:
	var game: Object = app.get("game")
	var said := str(game.call("extra_value", "--server-data=")) if game != null else ""
	if said == "":
		said = str((app.get("zenith") as Object).call("get_value", "factorio", "server_data", ""))
	return str((app.get("saves") as Object).call("zenith_path", said, "server-data"))


static func _json(file: String) -> Dictionary:
	if not FileAccess.file_exists(file):
		return {}
	var json := JSON.new()
	return json.data if json.parse(FileAccess.get_file_as_string(file)) == OK and json.data is Dictionary else {}
