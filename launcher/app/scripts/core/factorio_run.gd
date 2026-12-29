extends Node
## Factorio itself asked for something it offers on its command line: which settings a new world has, a picture of one, the mods of a
## save. It runs without a window, one at a time, never beside Zenith, in a folder of its own in the launcher's cache with its own
## config.ini and mods folder. Of the player's Factorio nothing but the program and its data is used, and its mods are links to the
## player's files.
##
## Factorio would ask the mod portal about a mod that is missing. Nothing is sent from here: each run gets an address that isn't
## one as the way to the internet (https_proxy, for that one process).

const Installs := preload("res://scripts/core/installs.gd")
const MapOptions := preload("res://scripts/core/map_options.gd")
const ModList := preload("res://scripts/core/mod_list.gd")
const Paths := preload("res://scripts/core/paths.gd")

const LONGEST := 300.0  # seconds, with many mods on a slow computer
const OPTIONS := "1"  # with another number what is kept is asked for again
const KEPT := 6  # lists of mods whose options are kept
const LOG := "factorio-current.log"
const LOG_END := 256 * 1024
const NO_WAY := "http://"
const STOPPED := "stopped"  # run()'s answer after stop()
## A hard link or junction needs no rights; to a file on another drive only a symbolic link leads, which Windows may not allow.
const LINK := "$list = Get-Content -LiteralPath '%s' -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($l in $list) { $kind = if ($l[2]) { 'Junction' } else { 'HardLink' }; try { New-Item -ItemType $kind -Path $l[1] -Target $l[0] -ErrorAction Stop | Out-Null } catch { try { New-Item -ItemType SymbolicLink -Path $l[1] -Target $l[0] -ErrorAction Stop | Out-Null } catch { } } }"
const COPIES := "copies.json"  # {a mod's file here: what it is a copy of}
const SPARE := 1024 * 1024 * 1024  # bytes that stay free on the drive
const PART := 16 * 1024 * 1024

## Something slow is done before Factorio starts, in words.
signal preparing(words: String)

static var can_link := true  # tests: as with mods on another drive
static var free_room: Callable = func(d: String) -> int:
	var at := DirAccess.open(d)
	return at.get_space_left() if at != null else 0

var app: Object
## Starts a program and gives its number; tests put their own in.
var start: Callable = func(exe: String, line: PackedStringArray) -> int: return OS.create_process(exe, line)
var _pid := -1
var _busy := false
var _turn := 0  # counts up with each stop(): what began before it is over
var _marks := {}  # a save's path, time and size -> its mods


func setup(a: Object) -> void:
	app = a
	(app.get("game") as Object).connect("changed", func() -> void:
		if bool((app.get("game") as Object).call("running")):
			stop())
	_tidy()  # what a launcher that was ended left


func _exit_tree() -> void:
	stop()
	var end := Time.get_ticks_msec() + 2000
	while _pid > 0 and OS.is_process_running(_pid) and Time.get_ticks_msec() < end:
		OS.delay_msec(20)  # it holds the mods open
	_tidy()


func dir() -> String:
	return Paths.cache_dir().path_join("factorio")


## Why Factorio can't be asked now, or "".
func problem() -> String:
	if bool((app.get("game") as Object).call("running")):
		return "Zenith is running. Close it first."
	return str((app.get("factorio") as Object).call("problem"))


func stop() -> void:
	_turn += 1
	if _pid > 0:
		OS.kill(_pid)


func is_busy() -> bool:
	return _busy


## The player's mods folders, Factorio's own first and then that of Zenith's server, which has those it got for a save.
func folders() -> Array:
	var out: Array = []
	for d: String in (app.get("factorio") as Object).call("write_dirs"):
		out.append(d.path_join("mods"))
	return out.filter(func(d: String) -> bool: return DirAccess.dir_exists_absolute(d))


func server_mods() -> String:
	return (load("res://scripts/core/in_place.gd") as GDScript).call("data_dir", app).path_join("mods")


## Every mod there is (mod_list.gd read()); awaited. `server`: those of Zenith's server too.
func mods(server := false) -> Dictionary:
	var factorio: Object = app.get("factorio")
	return await Installs.on_worker(ModList.read.bind(folders() + ([server_mods()] if server else []), str(factorio.call("data_dir")), str(factorio.call("version"))))


## Runs Factorio with `args` and only the mods that are `on`; awaited. {why: "" when it did it, STOPPED or what is wrong; log}.
## The one before it has to end first: whoever wants another answer calls stop().
func run(args: Array, on: Dictionary, all: Dictionary) -> Dictionary:
	var turn := _turn
	while _busy:
		await get_tree().process_frame
	if turn != _turn:
		return {"why": STOPPED, "log": ""}
	_busy = true
	var out := await _run(args, on, all, turn)
	_pid = -1
	_busy = false
	return out


func _run(args: Array, on: Dictionary, all: Dictionary, turn: int) -> Dictionary:
	var no := problem()
	if no != "":
		return {"why": no, "log": ""}
	var factorio: Object = app.get("factorio")
	var ready: Dictionary = await Installs.on_worker(arrange.bind(dir(), str(factorio.call("data_dir")), folders(), on, all))
	if turn == _turn and ready["why"] == "" and not (ready["copy"] as Array).is_empty():
		ready["why"] = await _copy_mods(ready["copy"], turn)
	if turn != _turn:
		return {"why": STOPPED, "log": ""}
	if ready["why"] != "":
		return {"why": ready["why"], "log": ""}
	var line := PackedStringArray(["--config", _native(dir().path_join("config.ini")), "--mod-directory", _native(dir().path_join("mods"))])
	for a: Variant in args:
		line.append(str(a))
	var way := OS.get_environment("https_proxy")
	var had := OS.has_environment("https_proxy")
	OS.set_environment("https_proxy", NO_WAY)
	_pid = int(start.call(str(factorio.call("exe")), line))
	if had:
		OS.set_environment("https_proxy", way)
	else:
		OS.unset_environment("https_proxy")
	if _pid <= 0:
		return {"why": "Factorio couldn't be started.", "log": ""}
	var from := Time.get_ticks_msec()
	while OS.is_process_running(_pid):
		await get_tree().process_frame
		if Time.get_ticks_msec() - from > LONGEST * 1000.0:
			OS.kill(_pid)
			return {"why": "Factorio took too long and was stopped.", "log": _log()}
	if turn != _turn:
		return {"why": STOPPED, "log": ""}
	var log := _log()
	return {"why": "" if OS.get_process_exit_code(_pid) == 0 else said(log), "log": log}


func _log() -> String:
	var f := FileAccess.open(dir().path_join(LOG), FileAccess.READ)
	if f == null:
		return ""
	f.seek(maxi(0, f.get_length() - LOG_END))
	return f.get_buffer(LOG_END).get_string_from_utf8().replace("\r", "")


## What Factorio says is wrong, by its log: the last error with the lines under it.
static func said(log: String) -> String:
	var found := RegEx.create_from_string("(?m)^ *\\d+\\.\\d+ Error [^\\n:]+:\\d+: (.*(?:\\n(?! *\\d+\\.\\d+ |-{5}).*)*)").search_all(log)
	if found.is_empty():
		return "Factorio didn't do it, and its log doesn't say why."
	return "Factorio says: " + ModList.plain(found[-1].get_string(1).strip_edges()).left(600)


static func _native(path: String) -> String:
	return path.replace("/", "\\") if OS.get_name() == "Windows" else path


# --- its folder --------------------------------------------------------------------------------------------------------

## Copies mods that can't be linked, because they are on another drive; "" or what is wrong. stop() ends it. They stay until tidy().
func _copy_mods(copy: Array, turn: int) -> String:
	var size := 0
	for c: Array in copy:
		size += FileAccess.get_size(c[0])
	var free: int = free_room.call(dir())
	if size + SPARE > free:
		return "Your mods are on another drive and have to be copied for a moment. They take %s, and the drive with the launcher's cache folder has only %s free. Make room there, or go on without mods." % [_room(size), _room(free)]
	preparing.emit("Copying your mods from another drive for a moment: %s" % _room(size))
	var why: String = await Installs.on_worker(func() -> String:
		var made := _copies(dir())
		for c: Array in copy:
			var part: String = c[1] + ".part"
			made[(c[1] as String).replace("\\", "/").get_file()] = _stamp(c[0])
			if not Paths.write_file(dir().path_join(COPIES), JSON.stringify(made).to_utf8_buffer()):
				return "The launcher couldn't write in its own folder %s. Is the disk full?" % dir()
			var from := FileAccess.open(c[0], FileAccess.READ)
			var to := FileAccess.open(part, FileAccess.WRITE)
			var ok := from != null and to != null
			while ok and turn == _turn and from.get_position() < from.get_length():
				ok = to.store_buffer(from.get_buffer(PART))
			if to != null:
				to.close()
			ok = ok and turn == _turn and FileAccess.get_size(part) == FileAccess.get_size(c[0]) and DirAccess.rename_absolute(part, c[1]) == OK
			if not ok:
				DirAccess.remove_absolute(part)
				return "" if turn != _turn else "%s couldn't be copied into %s." % [c[0], dir()]
		return "")
	preparing.emit("")
	return why


## Takes away the mods that were copied; links stay, they take no room.
func tidy() -> void:
	while _busy:
		await get_tree().process_frame
	_tidy()


static func _room(bytes: int) -> String:
	return "%.1f GB" % (bytes / 1e9) if bytes >= 1000000000 else "%d MB" % ceili(bytes / 1e6)


func _tidy() -> void:
	var made := _copies(dir())
	if made.is_empty():
		return
	for file: String in made:
		if file == file.get_file():
			DirAccess.remove_absolute(dir().path_join("mods").path_join(file))
			DirAccess.remove_absolute(dir().path_join("mods").path_join(file + ".part"))
	DirAccess.remove_absolute(dir().path_join(COPIES))


static func _copies(to: String) -> Dictionary:
	var json := JSON.new()
	var file := to.path_join(COPIES)
	return json.data if FileAccess.file_exists(file) and json.parse(FileAccess.get_file_as_string(file)) == OK and json.data is Dictionary else {}


static func _stamp(path: String) -> String:
	return "%s|%d|%d" % [path.replace("\\", "/"), FileAccess.get_size(path), FileAccess.get_modified_time(path)]


## Makes the folder ready for these mods; for a worker. {why: "" or what is wrong; copy: [[from, to]] that can't be linked}.
## Nothing in it is ever deleted with what is under it: a mod's folder is a link there.
static func arrange(to: String, data: String, folders: Array, on: Dictionary, all: Dictionary) -> Dictionary:
	const FULL := "The launcher couldn't write in its own folder %s. Is the disk full?"
	for d in ["mods", "saves"]:
		DirAccess.make_dir_recursive_absolute(to.path_join(d))
	var ini := "[path]\nread-data=%s\nwrite-data=%s\n[general]\nlocale=en\n[other]\ncheck-updates=false\nenable-crash-log-uploading=false\n" % [_native(data), _native(to)]
	if not Paths.write_file(to.path_join("config.ini"), ini.to_utf8_buffer()):
		return {"why": FULL % to}
	var here := to.path_join("mods")
	var wanted := {}
	var list: Array = []
	for name: String in all:
		list.append({"name": name, "enabled": on.has(name)})
		if on.has(name) and str(all[name]["file"]) != "":
			wanted[str(all[name]["file"]).get_file()] = all[name]
	var copies := _copies(to)
	for file in DirAccess.get_files_at(here):
		if file.ends_with(".json") or file.ends_with(".dat"):
			continue
		var from := str(wanted[file]["file"]) if wanted.has(file) else ""
		if from != "" and copies.has(file):
			if copies[file] == _stamp(from):
				continue
			from = ""
		if from == "" or FileAccess.get_size(from) != FileAccess.get_size(here.path_join(file)) or FileAccess.get_modified_time(from) != FileAccess.get_modified_time(here.path_join(file)):
			DirAccess.remove_absolute(here.path_join(file))
	for folder in DirAccess.get_directories_at(here):
		DirAccess.remove_absolute(here.path_join(folder))  # the link; a folder with something in it stays
	var links: Array = []
	var copy: Array = []
	for file: String in wanted:
		if not FileAccess.file_exists(here.path_join(file)):
			links.append([_native(str(wanted[file]["file"])), _native(here.path_join(file)), wanted[file]["folder"]])
	_link(to, links)
	for l: Array in links:
		if not (DirAccess.dir_exists_absolute(l[1]) if l[2] else FileAccess.file_exists(l[1])):
			if l[2]:
				return {"why": "The launcher couldn't use %s: it can't be linked into %s." % [l[0], here]}
			copy.append([l[0], l[1]])
	if not Paths.write_file(here.path_join("mod-list.json"), JSON.stringify({"mods": list}, " ").to_utf8_buffer()):
		return {"why": FULL % to}
	var startup := folders.filter(func(d: String) -> bool: return FileAccess.file_exists(d.path_join("mod-settings.dat")))
	if startup.is_empty():
		DirAccess.remove_absolute(here.path_join("mod-settings.dat"))
	elif not Paths.write_file(here.path_join("mod-settings.dat"), FileAccess.get_file_as_bytes(str(startup[0]).path_join("mod-settings.dat"))):
		return {"why": FULL % to}
	return {"why": "", "copy": copy}


## Hard links and junctions need no rights on Windows, and Godot can make neither.
static func _link(to: String, links: Array) -> void:
	if links.is_empty() or not can_link:
		return
	if OS.get_name() != "Windows":
		var at := DirAccess.open(to)
		for l: Array in links:
			at.create_link(l[0], l[1])
		return
	var file := to.path_join("links.json")
	Paths.write_file(file, JSON.stringify(links).to_utf8_buffer())
	OS.execute(OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe"), ["-NoProfile", "-NonInteractive", "-Command", LINK % _native(file).replace("'", "''")], [], true)
	DirAccess.remove_absolute(file)


# --- a save's mods -----------------------------------------------------------------------------------------------------

## The mods the save `path` was last saved with, asked of Factorio (--sync-mods) with an empty mods folder: {why, mods: {name:
## version}}. Awaited. The save is only read.
func mods_of(path: String) -> Dictionary:
	var key := "%s|%d|%d" % [path, FileAccess.get_modified_time(path), FileAccess.get_size(path)]
	if _marks.has(key):
		return {"why": "", "mods": _marks[key]}
	var game := {}
	for name: String in [ModList.BASE] + ModList.GAME:
		if FileAccess.file_exists(str((app.get("factorio") as Object).call("data_dir")).path_join(name).path_join("info.json")):
			game[name] = {"file": ""}
	var ran := await run(["--sync-mods", _native(path)], {ModList.BASE: true}, game)
	if ran["why"] != "":
		return {"why": ran["why"], "mods": {}}
	var found := from_list(FileAccess.get_file_as_string(dir().path_join("mods/mod-list.json")))
	if not found.has(ModList.BASE):
		return {"why": "Factorio didn't say which mods this save has.", "mods": {}}
	_marks[key] = found
	return {"why": "", "mods": found}


## Of the list --sync-mods writes: each of the save's mods has its version there, also one that is missing (which is off then).
static func from_list(text: String) -> Dictionary:
	var out := {}
	var json := JSON.new()
	if json.parse(text) == OK and json.data is Dictionary and json.data.get("mods") is Array:
		for m: Variant in json.data["mods"]:
			if m is Dictionary and m.get("version") is String:
				out[str(m.get("name", ""))] = str(m["version"])
	return out


# --- a new world -------------------------------------------------------------------------------------------------------

## What a new world can be set to with these mods (map_options.gd read()), or {why}. Awaited; kept in the cache folder until
## Factorio, a mod or the mods' startup settings change.
func options(on: Dictionary, all: Dictionary) -> Dictionary:
	var factorio: Object = app.get("factorio")
	var no := problem()
	if no != "":
		return {"why": no}
	var exe := str(factorio.call("exe"))
	var startup := ""
	for d: String in folders():
		if startup == "" and FileAccess.file_exists(d.path_join("mod-settings.dat")):
			startup = FileAccess.get_md5(d.path_join("mod-settings.dat"))
	var key := "|".join([OPTIONS, factorio.call("version"), exe, FileAccess.get_modified_time(exe), startup, ModList.stamp(on, all)]).sha256_text().left(16)
	var kept := dir().path_join("options-%s.json" % key)
	if FileAccess.file_exists(kept):
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(kept)) == OK and json.data is Dictionary and json.data.get("controls") is Array:
			return json.data
	var out := dir().path_join("script-output")
	var got := {}
	for what: String in ["--dump-data", "--dump-prototype-locale"]:
		var ran := await run([what], on, all)
		if ran["why"] != "":
			got = {"why": ran["why"]}
			break
	if got.is_empty():
		got = await Installs.on_worker(MapOptions.read.bind(out, str(factorio.call("data_dir"))))
	DirAccess.remove_absolute(out.path_join("data-raw-dump.json"))  # 30 MB and more
	if got["why"] == "":
		_thin_options()
		MapOptions.write(kept, got)
	return got


func _thin_options() -> void:
	var files := Array(DirAccess.get_files_at(dir())).filter(func(f: String) -> bool: return f.begins_with("options-"))
	files.sort_custom(func(a: String, b: String) -> bool: return FileAccess.get_modified_time(dir().path_join(a)) > FileAccess.get_modified_time(dir().path_join(b)))
	for f: String in files.slice(KEPT - 1):
		DirAccess.remove_absolute(dir().path_join(f))


## Factorio's own picture of the new world: {why, image}. Awaited. One pixel is one tile, so `size` is how much of it is seen.
## `exchange` stands for all the settings. The picture is in the cache folder only until it has been read.
func preview(settings: Dictionary, exchange: String, seed_text: String, planet: String, size: int, on: Dictionary, all: Dictionary) -> Dictionary:
	var file := dir().path_join("preview.png")
	var args: Array = ["--generate-map-preview", _native(file), "--map-preview-size", str(size), "--threads", str(maxi(1, OS.get_processor_count() / 2))]
	if planet != "":
		args.append_array(["--map-preview-planet", planet])
	if exchange != "":
		args.append_array(["--exchange-string", exchange])
	else:
		if not MapOptions.write(dir().path_join("map-gen-settings.json"), settings["gen"]) or not MapOptions.write(dir().path_join("map-settings.json"), settings["map"]):
			return {"why": "The launcher couldn't write in its own folder %s. Is the disk full?" % dir(), "image": null}
		args.append_array(["--map-gen-settings", _native(dir().path_join("map-gen-settings.json")), "--map-settings", _native(dir().path_join("map-settings.json"))])
	if seed_text != "":
		args.append_array(["--map-gen-seed", seed_text])
	var ran := await run(args, on, all)
	var image: Image = null
	if ran["why"] == "":
		image = await Installs.on_worker(func() -> Image: return Image.load_from_file(file) if FileAccess.file_exists(file) else null)
	DirAccess.remove_absolute(file)
	if ran["why"] == "" and (image == null or image.is_empty()):
		return {"why": "Factorio made no picture.", "image": null}
	return {"why": ran["why"], "image": image}
