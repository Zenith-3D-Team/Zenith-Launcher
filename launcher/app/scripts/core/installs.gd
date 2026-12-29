extends RefCounted
## The Zenith versions on this computer: those the launcher installed in the library (they have its MARKER), which it may
## remove, and any other, there or in a folder the player pointed at, which it only starts. An install is {dir, exe, version, channel, managed}.

const Paths := preload("res://scripts/core/paths.gd")
const Content := preload("res://scripts/core/content.gd")
const Work := preload("res://scripts/core/work.gd")
const REMOVAL := "res://scripts/core/removal.gd"  # loaded when a version is removed

## The file releases.gd leaves in a version it installed: a folder without it is the player's own.
const MARKER := "installed-by-launcher.txt"

const REMOVING := "A version is being removed. Wait until it is gone."
const FILLING := "NVIDIA's files for DLSS are being put in or taken out. Wait a moment and try again."

signal changed

var app: Object
var _list: Array = []
var _scanned := false
var _turn: WeakRef
static var _files: WeakRef


func setup(a: Object) -> void:
	app = a
	var config: Object = app.get("config")
	config.connect("changed", _on_config)


func _on_config(section: String, key: String) -> void:
	if section == "library" and key == "dir":
		rescan()


## Looks at the folders again (one was added or deleted outside the launcher).
func rescan() -> void:
	var before := str(_list)
	_scanned = false
	list()
	if str(_list) != before:
		changed.emit()


## Newest version first.
func list() -> Array:
	if _scanned:
		return _list
	_scanned = true
	_list = []
	var config: Object = app.get("config")
	var library := str(config.call("library_dir"))
	if DirAccess.dir_exists_absolute(library):
		var off: Variant = config.call("get_value", "library", "off")
		for name in DirAccess.get_directories_at(library):
			var taken_off: bool = off is Array and (off as Array).any(func(d: Variant) -> bool: return same_path(str(d), library.path_join(name)))
			if not name.begins_with(".") and (not taken_off or FileAccess.file_exists(library.path_join(name).path_join(MARKER))):
				_add(library.path_join(name), true)
	var added: Variant = config.call("get_value", "library", "added")
	if added is Array:
		for dir: Variant in added:
			_add(str(dir), false)
	_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return newer(str(a["version"]), str(b["version"])))
	return _list


func _add(dir: String, managed: bool) -> void:
	var found := read(dir, managed and FileAccess.file_exists(dir.path_join(MARKER)))
	if found.is_empty():
		return
	for i: Dictionary in _list:
		if same_path(str(i["dir"]), dir):
			return
	_list.append(found)


## The install in `dir`, or {} when Zenith's program isn't in it.
static func read(dir: String, managed: bool) -> Dictionary:
	var exe := dir.path_join(Paths.program_name())
	if not FileAccess.file_exists(exe):
		return {}
	var version := ""
	var channel := ""
	var file := dir.path_join("BUILD.json")
	if FileAccess.file_exists(file):
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(file)) == OK and json.data is Dictionary:
			version = str((json.data as Dictionary).get("version", ""))
			channel = str((json.data as Dictionary).get("channel", ""))
	if version == "":
		version = version_in(dir.get_file())
	return {"dir": dir, "exe": exe, "version": version if version != "" else "unknown", "channel": channel, "managed": managed}


## "0.3.3" out of "Zenith-0.3.3-windows", or "".
static func version_in(text: String) -> String:
	var m := RegEx.create_from_string("\\d+(\\.\\d+)+").search(text)
	return m.get_string() if m != null else ""


## The version Play starts, or {}.
func current() -> Dictionary:
	var all := list()
	var config: Object = app.get("config")
	var chosen := str(config.call("get_value", "library", "current"))
	for i: Dictionary in all:
		if same_path(str(i["dir"]), chosen):
			return i
	return all[0] if not all.is_empty() else {}


func select(dir: String) -> void:
	_scanned = false
	var config: Object = app.get("config")
	config.call("set_value", "library", "current", _norm(dir))
	changed.emit()


## A folder the player has Zenith in already; the program may be one folder down, as a zip unpacks.
func add_folder(dir: String) -> String:
	dir = _norm(dir)
	var found := read(dir, false)
	if found.is_empty() and DirAccess.dir_exists_absolute(dir):
		for sub in DirAccess.get_directories_at(dir):
			found = read(dir.path_join(sub), false)
			if not found.is_empty():
				break
	if found.is_empty():
		return "There is no %s in that folder. Choose the folder Zenith was unpacked into." % Paths.program_name().get_file()
	for i: Dictionary in list():
		if same_path(str(i["dir"]), str(found["dir"])):
			return "That folder is in the list already."
	var config: Object = app.get("config")
	var kept: Variant = config.call("get_value", "library", "added")
	var added: Array = (kept as Array).duplicate() if kept is Array else []
	added.append(found["dir"])
	config.call("set_value", "library", "added", added)
	config.call("set_value", "library", "off", _without("off", str(found["dir"])))
	_scanned = false
	changed.emit()
	return ""


## Takes a folder of the player's off the list; the folder stays as it is. One in the library would be found there again, so
## that is written down.
func forget(dir: String) -> void:
	var config: Object = app.get("config")
	config.call("set_value", "library", "added", _without("added", dir))
	if same_path(dir.get_base_dir(), str(config.call("library_dir"))):
		config.call("set_value", "library", "off", _without("off", dir) + [_norm(dir)])
	_scanned = false
	changed.emit()


## The folders kept under library/`key` but this one.
func _without(key: String, dir: String) -> Array:
	var kept: Variant = (app.get("config") as Object).call("get_value", "library", key)
	return (kept as Array).filter(func(d: Variant) -> bool: return not same_path(str(d), dir)) if kept is Array else []


## Moves a version the launcher installed to the recycle bin; awaited. Worlds in its folder are first copied to Zenith's worlds
## folder with `copy_worlds`, else it stays. It also stays when any copy isn't whole.
func remove(dir: String, copy_worlds := false) -> String:
	if removing():
		return REMOVING
	var turn := RefCounted.new()
	_turn = weakref(turn)  # gone with this function, however it ends
	changed.emit()
	var why := await _remove(dir, copy_worlds)
	turn = null
	changed.emit()
	return why


## A version is being removed: no Zenith is started meanwhile, it could be the one that goes.
func removing() -> bool:
	return _turn != null and _turn.get_ref() != null


## What closing the launcher now would cut short, as a sentence for the player, or "".
func under_way() -> String:
	if files_held():
		return "NVIDIA's files for DLSS are still being put in or taken out. If you close now, some of them may be missing."
	return "A version is still being removed. If you close now, a part of it may stay." if removing() else ""


## Files in a version are changed (dlss.gd) for as long as what this returns is kept: nothing starts, installs or removes one.
static func hold_files() -> RefCounted:
	var hold := RefCounted.new()
	_files = weakref(hold)  # gone with whoever asked, however that ends
	return hold


static func files_held() -> bool:
	return _files != null and _files.get_ref() != null


func _remove(dir: String, copy_worlds: bool) -> String:
	var found := {}
	for i: Dictionary in list():
		if same_path(str(i["dir"]), dir):
			found = i
	if found.is_empty() or not bool(found["managed"]):
		return "The launcher only removes versions it installed. Delete this folder yourself if you no longer want it."
	var why := _in_the_way()
	if why != "":
		return why
	var removal := load(REMOVAL) as GDScript
	var sees: Dictionary = await removal.call("look", app, dir)
	if str(sees["problem"]) != "":
		return str(sees["problem"])
	var worlds: Array = sees["worlds"]
	if not worlds.is_empty():
		if not copy_worlds:
			return "There are worlds in this version's folder, %s among them. Nothing was removed." % str(worlds[0]["title"])
		why = str(await removal.call("take_in", app, worlds, str(sees["to"]), dir))
		if why != "":
			return why
		var again: Dictionary = await removal.call("look", app, dir)
		if str(again["problem"]) != "":
			return str(again["problem"])
		if again["worlds"] != worlds or again["to"] != sees["to"]:
			return "The worlds in this version's folder have changed meanwhile, so nothing was removed. Try again."
	why = _in_the_way()  # copying takes a while
	if why != "":
		return why
	if bool(sees["reset"]) and not bool((app.get("zenith") as Object).call("reset_value", "factorio", "saves")):
		return "Zenith's saves folder is in this version's folder, and the launcher couldn't change that setting. Nothing was removed. Choose another folder in Zenith's Settings and try again."
	why = str(await on_worker(_trash.bind(dir)))
	_scanned = false
	return why if why == "" or worlds.is_empty() else "Your worlds were copied, but the version is still there. " + why


## Why no version can be removed now, or "".
func _in_the_way() -> String:
	if files_held():
		return FILLING
	var game: Object = app.get("game")
	if game != null and (bool(game.call("running")) or bool(game.get("preparing"))):
		return "Close Zenith first, then remove the version."
	if game != null and bool(game.call("moving")):
		return "Zenith is moving your saves together at the moment. Remove the version when that is done."
	var releases: Object = app.get("releases")
	if releases != null and bool(releases.call("installing")):
		return "Wait until the install is done, then remove the version."
	return ""


static func _trash(dir: String) -> String:
	if has_link(dir):
		return "This folder has a link to another folder in it, and removing it could delete what the link points to. Remove it yourself in the file manager."
	if Content.trash(dir) != "" or DirAccess.dir_exists_absolute(dir):
		return "The folder couldn't be removed. Close the programs that use it and try again."
	return ""


## The Zenith that ran last on this computer when it isn't in the list, so a player who has it already needn't download
## it again: its folder, or "".
func found_elsewhere() -> String:
	var file := Paths.zenith_user_dir().path_join("launch.json")
	if not FileAccess.file_exists(file):
		return ""
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK or not json.data is Dictionary:
		return ""
	var dir := _norm(str((json.data as Dictionary).get("exe", "")).get_base_dir())
	if dir == "" or read(dir, false).is_empty():
		return ""
	for i: Dictionary in list():
		if same_path(str(i["dir"]), dir):
			return ""
	return dir


# --- shared helpers ------------------------------------------------------------------------------------------------

## True when version `a` is newer than `b`. "0.4.0-rc1" comes before "0.4.0"; one that isn't a version is oldest.
static func newer(a: String, b: String) -> bool:
	var x := _parts(a)
	var y := _parts(b)
	for i in 4:
		if int(x[i]) != int(y[i]):
			return int(x[i]) > int(y[i])
	if (str(x[4]) == "") != (str(y[4]) == ""):
		return str(x[4]) == ""
	return str(x[4]).naturalnocasecmp_to(str(y[4])) > 0


static func _parts(version: String) -> Array:
	var m := RegEx.create_from_string("^v?(\\d+)(?:\\.(\\d+))?(?:\\.(\\d+))?(?:\\.(\\d+))?(.*)$").search(version.strip_edges())
	if m == null:
		return [-1, 0, 0, 0, ""]
	return [int(m.get_string(1)), int(m.get_string(2)), int(m.get_string(3)), int(m.get_string(4)), m.get_string(5)]


static func _norm(path: String) -> String:
	return path.strip_edges().replace("\\", "/").simplify_path().trim_suffix("/")


static func same_path(a: String, b: String) -> bool:
	a = _norm(a)
	b = _norm(b)
	return a == b or (OS.get_name() == "Windows" and a.to_lower() == b.to_lower())


## True when `path` is `dir` or somewhere under it.
static func is_under(path: String, dir: String) -> bool:
	path = _norm(path)
	dir = _norm(dir)
	if OS.get_name() == "Windows":
		path = path.to_lower()
		dir = dir.to_lower()
	return dir != "" and (path == dir or path.begins_with(dir + "/"))


## Why nothing of the player's may be put in `path`, or "": whoever removes the launcher, or gets a new one by hand, deletes its folder.
static func in_launcher(path: String) -> String:
	var own := OS.get_executable_path().get_base_dir()
	if is_under(path, own) or is_under(real_path(path), real_path(own)):
		return "That is the launcher's own folder. Whoever deletes the launcher deletes all that is in it. Choose another one."
	return ""


## A path without the \\?\ that Windows lets it begin with.
static func plain(path: String) -> String:
	path = _norm(path)
	for long: Array in [["//?/UNC/", "//"], ["/?/UNC/", "//"], ["//?/", ""], ["/?/", ""]]:
		if OS.get_name() == "Windows" and path.to_upper().begins_with(str(long[0])):
			return str(long[1]) + path.substr(str(long[0]).length())
	return path


## What DirAccess.read_link() says on Windows, for any file or folder and also on a subst drive: its last name, "" when Windows
## didn't tell. Godot then gives the path back as it asked for it, with \\?\ before it, which it takes off a true answer.
static func link_said(said: String) -> String:
	if said.begins_with("\\\\?\\"):
		return ""
	return "//" + said.substr(4) if said.begins_with("UNC\\") else said  # a folder on another computer


## `path` with every link in it followed. What isn't there yet keeps its name; "" when Windows doesn't say where a folder
## really is: on some virtual drives, and for a link that may not be read.
static func real_path(path: String) -> String:
	path = plain(path)
	if OS.get_name() == "Windows":
		var there := path
		while not DirAccess.dir_exists_absolute(there) and not FileAccess.file_exists(there):
			if there.get_base_dir() == there or there == "":
				return path  # not even the drive is there
			there = there.get_base_dir()
		# A folder of the disk's and not res://: in the packed launcher that is the pack, which knows no links.
		var dir := DirAccess.open(OS.get_executable_path().get_base_dir())
		var real := link_said(dir.read_link(there)) if dir != null else ""
		if real == "" and there.get_base_dir() != there:  # no right to it: when it is no link, the folder it is in says it as well
			var up := DirAccess.open(there.get_base_dir())
			var folder := real_path(there.get_base_dir()) if up != null and not up.is_link(there) else ""
			real = folder.path_join(there.get_file()) if folder != "" else ""
		return plain(real.path_join(path.substr(there.length()).trim_prefix("/"))) if real != "" else ""
	for i in 40:  # a link can lead to a link
		var before := path
		var parts := path.split("/", false)
		var at := ""
		for n in parts.size():
			var parent := DirAccess.open(at if at != "" else "/")
			at += "/" + parts[n]
			if parent != null and parent.is_link(at):
				var to := parent.read_link(at)
				if to.is_relative_path():
					to = at.get_base_dir().path_join(to)
				path = _norm(to.path_join("/".join(parts.slice(n + 1))))
				break
		if path == before:
			break
	return path


## True when `path` is a link or a junction, or a folder with one anywhere in it.
static func has_link(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	if parent != null and parent.is_link(path):
		return true
	var dir := DirAccess.open(path)
	if dir == null:
		return false
	dir.include_hidden = true
	for f in dir.get_files():
		if dir.is_link(path.path_join(f)):
			return true
	for sub in dir.get_directories():
		if has_link(path.path_join(sub)):
			return true
	return false


## Runs `work` on another thread and waits for its answer without holding the window up.
static func on_worker(work: Callable) -> Variant:
	return await Work.done(work)
