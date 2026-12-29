extends Node
## The launcher replaces itself with a newer one, in its own folder and under its own name (docs/ARCHITECTURE.md, "The launcher
## updates itself", says what is on the disk after each step). Loaded when there is a newer one, or an update left something.
##
##   <the launcher's folder>/Zenith-Launcher-update/      STAGE, there only while it works and for a minute after
##       update.json                                      NOTE: {from, to, program, names, added}
##       Zenith-Launcher-0.3.1/                           the new files, as the zip has them
##       old-version/                                     OLD: the files that were replaced, the program among them
##       started.txt                                      HERE: the new launcher has opened its window; its version
##
## The new program is tried out of the way before anything is replaced. Then the old files are moved away and the new ones to
## their place, the program last. The launcher that did it stays until the new one has said that it is there (HERE), and puts
## everything back when it doesn't. A launcher that finds the folder at its start goes on with what is left to do: look_after().
##
## What an older launcher counts on in every later one: the zip's name and its one folder, LIST, STAGE and HERE, and the option
## --update-check=<file>. Never change them.

const Installs := preload("res://scripts/core/installs.gd")
const Net := preload("res://scripts/core/net.gd")
const OneWindow := preload("res://scripts/core/one_window.gd")
const Paths := preload("res://scripts/core/paths.gd")
const PlayerProgram := preload("res://scripts/core/player_program.gd")
const Releases := preload("res://scripts/core/releases.gd")

const STAGE := Paths.UPDATE
const OLD := "old-version"
const NOTE := "update.json"
const HERE := "started.txt"
const LIST := "Zenith-Launcher-files.txt"  # package_launcher.py: "<sha256>  <name>" of every other file of the package
const TOP := "Zenith-Launcher-"  # and the version: the folder in the zip
const PROGRAMS := {"windows": "Zenith-Launcher.exe", "linux": "Zenith-Launcher.x86_64"}
const CHECKED := "zenith-launcher "  # and the version: what --update-check writes
const TEXTS := ["txt", "md"]  # of these the player's own may stay in the way: the launcher works without them
const NAME := "^[A-Za-z0-9][A-Za-z0-9._-]{0,80}[A-Za-z0-9]$"
const MOST := 1024 * 1024 * 1024  # bytes a launcher unpacks to: far over what it does

const NO_ROOM := "The launcher's folder can't be written to. Check that the disk isn't full. Nothing was changed."
const PUT_BACK := "The new launcher didn't open, so the old one was put back. You still have %s."
const LOST := "The new launcher didn't open, and the old one couldn't be put back in its place. It is here: %s. Close the launcher and start that one: it puts itself back."
const LEFT := "Not everything is back yet: %s, in the folder %s. Another program has it open, or a file of that name is in the way. The launcher tries again at its next start, and until then it can't be updated."
const IN_USE := "The files of the last update are still in use. Try again in a minute."

signal changed

var app: Object
## "", "Downloading", "Checking", "ready" (the new one is there and works; a restart puts it in place), "Restarting".
var step := ""
var version := ""  # of the new one
var job: Net.Job
## Why the last update didn't work, or "".
var error := ""

## Tests put their own in. The program is started with its arguments as a list, never through a shell.
var run: Callable = func(exe: String, line: PackedStringArray) -> int: return OS.create_process(exe, line)
var alive: Callable = func(pid: int) -> bool: return OS.is_process_running(pid)
var stop: Callable = func(pid: int) -> void: OS.kill(pid)
var between := Callable()  # called after each step with its name
var try_ms := 120000  # a slow disk and a virus scanner that reads 100 MB first
var start_ms := 120000
var hold_ms := 8000  # for whoever has a file open just now
var keep_ms := 60000  # how long the old files stay after the new launcher has opened: by then the new ones are on the disk
var program := OS.get_executable_path()  # (Linux: it changes when the file is moved)
var packed := OS.has_feature("template")
var _tidying := false  # look_after() puts files back or takes them away just now
var _left: Array = []  # files of this launcher that couldn't be put back: STAGE has them, so it isn't cleared


func setup(a: Object) -> void:
	app = a
	process_mode = Node.PROCESS_MODE_ALWAYS  # main.gd holds everything else while the program's file is changed
	if app.has_method("_look_for_launcher"):
		changed.connect(Callable(app, "_look_for_launcher"))


## Why this launcher can't replace itself with `newer` (releases.launcher()), or "": then only its page is opened.
func problem(newer: Dictionary) -> String:
	if not packed or not PROGRAMS.has(Paths.platform()) or is_old(program):
		return "This launcher can't update itself."
	if (newer.get("asset", {}) as Dictionary).is_empty():
		return "This download has nothing to check it with."
	if not Installs.newer(str(newer["version"]), Net.version()):  # never back to an older one
		return "It isn't newer than this one."
	return ""


func under_way() -> String:
	return "The launcher is still being updated. The update stops, and nothing has been changed yet." if step in ["Downloading", "Checking"] else ""


func home() -> String:
	return program.get_base_dir()


## The folder this launcher works in: beside it.
func stage() -> String:
	return home().path_join(STAGE)


func _step(to: String) -> void:
	step = to
	changed.emit()


func _between(what: String) -> void:
	if between.is_valid():
		between.call(what)


# --- getting it ----------------------------------------------------------------------------------------------------

## Awaited; "" when the new launcher is unpacked, checked and tried, or the player stopped it. Nothing has been replaced then.
func get_ready(newer: Dictionary) -> String:
	if step != "":
		return ""
	error = problem(newer)
	if error == "" and _tidying:
		_step("Downloading")
		while _tidying:  # look_after() is at the same folder
			await get_tree().process_frame
	if error != "":
		return error
	version = str(newer["version"])
	_step("Downloading")
	error = await _fetch(newer["asset"])
	job = null
	if error != "" or step == "":
		if _left.is_empty():
			await Installs.on_worker(clear.bind(stage()))
		_step("")
		return error
	_step("ready")
	return ""


func _fetch(asset: Dictionary) -> String:
	var zip := Paths.cache_dir().path_join("downloads").path_join(str(asset["name"]).get_file())
	var why := str(await Installs.on_worker(_prepare.bind(zip, int(asset["size"]))))
	if why != "":
		return why
	_between("prepared")
	var there := func() -> bool: return FileAccess.file_exists(zip) and FileAccess.get_size(zip) == int(asset["size"]) and FileAccess.get_sha256(zip) == str(asset["sha256"]).to_lower()
	if not bool(await Installs.on_worker(there)):
		job = (app.get("net") as Object).call("download", str(asset["url"]), zip, int(asset["size"]), str(asset["sha256"]), "Zenith Launcher " + version)
		changed.emit()
		if job.active():
			await job.finished
		if job.state == "cancelled":
			step = ""
			return ""
		if job.state != "done":
			return "The new launcher wasn't downloaded: %s. Nothing was changed." % job.error
	_between("downloaded")
	_step("Checking")
	why = str(await Installs.on_worker(_unpack.bind(zip)))
	if why == "":
		_between("unpacked")
		why = await _try()
	return why


## The folder can be worked in, and has room.
func _prepare(zip: String, size: int) -> String:
	var can_not := folder_problem()
	if can_not != "":
		return can_not
	if not DirAccess.dir_exists_absolute(stage()):
		DirAccess.make_dir_absolute(stage())
	if _undone_in_part():
		if FileAccess.file_exists(_old_program()):
			return LOST % _old_program()
		_left = _undo_files()
		if not _left.is_empty():
			return _left_words()
	clear(stage(), false)
	# Before the note says another version: by that one these would be this launcher's own, to be put back.
	if not _saved(stage(), read_note(stage())).is_empty() or not _no_here():
		return IN_USE
	if not DirAccess.dir_exists_absolute(stage()) or not _write_note():
		return "The launcher can't write into its own folder, %s, so it can't replace itself there. Get the new one from its page instead." % home()
	DirAccess.make_dir_recursive_absolute(zip.get_base_dir())
	delete_zips(zip.get_file())
	for need: Array in [[zip.get_base_dir(), size], [home(), size * 4]]:
		var free := Releases._free(need[0])
		if free > 0 and free < int(need[1]):
			return "There isn't enough room on the disk of %s: %s is needed." % [need[0], String.humanize_size(need[1])]
	return ""


func _left_words() -> String:
	return LEFT % [", ".join(_left), home()]


## An update that was put back, but not all of it.
func _undone_in_part() -> bool:
	return Installs.newer(str(read_note(stage())["to"]), Net.version())


## HERE of an earlier update would say that this one's launcher has opened.
func _no_here() -> bool:
	for name: String in [HERE + ".new", HERE]:
		if FileAccess.file_exists(stage().path_join(name)):
			DirAccess.remove_absolute(stage().path_join(name))
	return not FileAccess.file_exists(stage().path_join(HERE))


func _write_note(names: Array = [], added: Array = []) -> bool:
	var note := {"from": Net.version(), "to": version, "program": program.get_file(), "names": names, "added": added}
	return Paths.write_file(stage().path_join(NOTE), JSON.stringify(note).to_utf8_buffer())


## Links and junctions are never followed: what they lead to isn't the launcher's.
func folder_problem() -> String:
	for path: String in [home(), program, stage()]:
		if (DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path)) and not is_itself(path):
			return "The launcher's folder is reached through a link (%s), so the launcher doesn't replace itself there. Get the new one from its page instead." % path
	return ""


static func is_itself(path: String) -> bool:
	return Installs.same_path(Installs.real_path(path), path)


## The launcher zips that were downloaded, but the one named.
static func delete_zips(but := "") -> void:
	var folder := DirAccess.open(Paths.cache_dir().path_join("downloads"))
	if folder == null:
		return
	var ours := RegEx.create_from_string("^(Zenith-Launcher-\\d[\\d.]*-[a-z0-9-]+\\.zip)(\\.part(\\.txt)?)?$")
	for f in folder.get_files():
		var m := ours.search(f)
		if m != null and m.get_string(1) != but and not folder.is_link(f):
			folder.remove(f)


func _new_dir() -> String:
	return stage().path_join(TOP + version)


func _unpack(zip: String) -> String:
	const BAD := "The download isn't the launcher as it should be (%s), so it was deleted. Nothing was changed."
	var reader := ZIPReader.new()
	if reader.open(zip) != OK:
		DirAccess.remove_absolute(zip)
		return BAD % "it can't be read"
	var names := reader.get_files()
	reader.close()
	var good := RegEx.create_from_string(NAME)
	var sizes: Dictionary = (load("res://scripts/core/model_catalog.gd") as GDScript).call("zip_sizes", zip)
	var all := 0
	var files: Array = []
	for name in names:
		var file := name.trim_prefix(TOP + version + "/")
		if file == name or file != "" and good.search(file) == null:
			DirAccess.remove_absolute(zip)
			return BAD % ("the name " + name.left(80))
		all += int(sizes.get(name, 0))
		if file != "":
			files.append(file)
	if all > MOST:
		DirAccess.remove_absolute(zip)
		return BAD % "it is too large"
	if not _write_note(files):  # what clear() may take away, before it is there
		return NO_ROOM
	var why := Releases.unpack_here(zip, stage())
	return why if why != "" else check_new()


## The unpacked files are those of the package's own list, each with its SHA-256: a disk or another program may have changed them.
func check_new() -> String:
	const NOT_WHOLE := "The new launcher didn't arrive whole (%s). A virus scanner can be the reason. Nothing was changed."
	var dir := _new_dir()
	if not DirAccess.dir_exists_absolute(dir) or not is_itself(dir) or Installs.has_link(dir):
		return NOT_WHOLE % "its folder"
	var list := read_list(dir)
	if not list.has(PROGRAMS[Paths.platform()]):
		return NOT_WHOLE % LIST
	for name: String in list:
		if FileAccess.get_sha256(dir.path_join(name)) != str(list[name]):
			return NOT_WHOLE % name
	for name in DirAccess.get_files_at(dir):
		if name != LIST and not list.has(name):
			return NOT_WHOLE % name
	return ""


## {name: SHA-256} of the package in a folder; {} without a list that can be read.
static func read_list(dir: String) -> Dictionary:
	var out := {}
	var file := dir.path_join(LIST)
	if not FileAccess.file_exists(file):
		return out
	var good := RegEx.create_from_string(NAME)
	for line in FileAccess.get_file_as_string(file).replace("\r", "").split("\n", false):
		var name := line.substr(66)
		if not Releases.is_sum(line.left(64)) or line.substr(64, 2) != "  " or good.search(name) == null:
			return {}
		out[name] = line.left(64)
	return out


## Starts the new program where it was unpacked, without a window and with folders of its own, only to say its version.
func _try() -> String:
	const NO := "The new launcher was downloaded, but it didn't start when it was tried. A virus scanner can be the reason. Nothing was changed."
	var own := Paths.cache_dir().path_join("update-try")
	var said := own.path_join("said.txt")
	var empty := func() -> void:
		Releases._delete_tree(own)
		DirAccess.make_dir_recursive_absolute(own)
	await Installs.on_worker(empty)
	var line := PackedStringArray(["--headless", "--audio-driver", "Dummy", "--log-file", own.path_join("godot.log"), "--", "--offline", "--update-check=" + said,
		"--config=" + own.path_join("launcher.cfg"), "--cache-dir=" + own.path_join("cache"), "--zenith-user-dir=" + own.path_join("zenith"), "--library-dir=" + own.path_join("versions")])
	var pid := await _start(_new_dir().path_join(PROGRAMS[Paths.platform()]), line)
	if pid <= 0:
		return NO
	for round in ceili(try_ms / 100.0):  # rounds, not the clock: the computer can sleep meanwhile
		if not bool(alive.call(pid)):
			break
		await get_tree().create_timer(0.1).timeout
	if bool(alive.call(pid)):
		stop.call(pid)
		return NO
	var good := FileAccess.file_exists(said) and FileAccess.get_file_as_string(said).strip_edges() == CHECKED + version
	await Installs.on_worker(Releases._delete_tree.bind(own))
	_between("tried")
	return "" if good else NO


## A scanner can hold a program that has just been written.
func _start(exe: String, line: PackedStringArray) -> int:
	var until := Time.get_ticks_msec() + hold_ms
	while true:
		var pid := int(run.call(exe, line))
		if pid > 0 or Time.get_ticks_msec() > until:
			return pid
		await get_tree().create_timer(1.0).timeout
	return -1


# --- putting it in place -------------------------------------------------------------------------------------------

## Awaited; true when the new launcher is there and this one has to go. Else `error` says why, and this one goes on as before.
## From here until it returns nothing may be loaded out of res://: that is the program's own file, which is the new one's then.
## `args`: what the new one is started with. `let_go` is called just before it is, `take_back` when this one stays after all.
func swap(args: PackedStringArray, let_go := Callable(), take_back := Callable()) -> bool:
	if step != "ready":
		return false
	_step("Restarting")
	error = str(await Installs.on_worker(check_new))
	var plan := {"out": [], "in": [], "problem": ""}
	if error == "":
		plan = await Installs.on_worker(_plan)
		error = folder_problem() if str(plan["problem"]) == "" else str(plan["problem"])
	if error == "":
		error = await _put_in_place(plan)
	if error != "":
		error = await _go_back(error + " The launcher is as it was.")
		return await _stay()
	if let_go.is_valid():
		let_go.call()
	var pid := await _start(program, args)
	_between("started")
	if pid > 0 and await _hear(pid):
		return true
	error = await _go_back(PUT_BACK % Net.version())
	if take_back.is_valid():
		take_back.call()
	return await _stay()


func _stay() -> bool:
	if FileAccess.file_exists(program) and _left.is_empty():  # else what is in there is all there is
		await Installs.on_worker(clear.bind(stage()))
	_step("")
	return false


func _old_program() -> String:
	return stage().path_join(OLD).path_join(program.get_file())


## Which files go and which come, but for the program itself. Of what is in the launcher's folder only what its own package
## brought is touched: known by LIST and unchanged since, or by a name nobody else has. Where the program was taken out of its
## folder there is no list, and nothing is put beside it.
func _plan() -> Dictionary:
	var out := {"out": [], "in": [], "problem": ""}
	var old := read_list(home())
	var fresh := read_list(_new_dir())
	var whole := FileAccess.file_exists(home().path_join(LIST))
	fresh[LIST] = ""
	fresh.erase(PROGRAMS[Paths.platform()])
	old.erase(PROGRAMS[Paths.platform()])
	for name: String in fresh:
		var path := home().path_join(name)
		if DirAccess.dir_exists_absolute(path) or name == program.get_file():
			out["problem"] = "%s is in the way. Move or rename it and try again. Nothing was changed." % path
			return out
		if not FileAccess.file_exists(path):
			if whole:
				out["in"].append(name)
		elif _is_ours(name, old):
			out["out"].append(name)
			out["in"].append(name)
		elif not name.get_extension().to_lower() in TEXTS:
			out["problem"] = "%s isn't the launcher's own, and the new launcher has a file of that name. Move or rename it and try again. Nothing was changed." % path
			return out
	for name: String in old:
		if not fresh.has(name) and FileAccess.file_exists(home().path_join(name)) and _is_ours(name, old):
			out["out"].append(name)
	return out


func _is_ours(name: String, old: Dictionary) -> bool:
	var path := home().path_join(name)
	return is_itself(path) and (name in [LIST, PlayerProgram.PROGRAM] or FileAccess.get_sha256(path) == str(old.get(name, "")))


func _put_in_place(plan: Dictionary) -> String:
	const HELD := "%s can't be replaced: another program has it open, or the folder doesn't allow it. A virus scanner can be the reason."
	var old := stage().path_join(OLD)
	var added: Array = (plan["in"] as Array).filter(func(n: String) -> bool: return not (plan["out"] as Array).has(n))
	if not _no_here():
		return IN_USE
	if not _write_note(plan["out"] + plan["in"] + read_list(_new_dir()).keys(), added) or DirAccess.make_dir_recursive_absolute(old) != OK:
		return NO_ROOM
	_between("noted")
	for name: String in plan["out"]:
		if not await _shift(home().path_join(name), old.path_join(name)):
			return HELD % name
		_between("old file away")
	for name: String in plan["in"]:
		if not await _shift(_new_dir().path_join(name), home().path_join(name)):
			return HELD % name
	_between("files there")
	if not await _shift(program, _old_program()):
		return HELD % program.get_file()
	_between("program away")
	if not await _shift(_new_dir().path_join(PROGRAMS[Paths.platform()]), program):
		return HELD % program.get_file()
	_between("program there")
	return ""


## Moves a file to where nothing is, and goes on trying while somebody has it open.
func _shift(from: String, to: String) -> bool:
	var until := Time.get_ticks_msec() + hold_ms
	while not move(from, to):
		if Time.get_ticks_msec() > until:
			return false
		await get_tree().create_timer(0.1).timeout
	return true


## Never over another file: Godot would delete that one first.
static func move(from: String, to: String) -> bool:
	if not FileAccess.file_exists(from) or FileAccess.file_exists(to) or DirAccess.dir_exists_absolute(to):
		return false
	return DirAccess.rename_absolute(from, to) == OK


## Whether the new launcher opens: it writes HERE. One that is gone without that may have handed over to another new one, which
## the player started meanwhile.
func _hear(pid: int) -> bool:
	for round in ceili(start_ms / 100.0):  # rounds, not the clock: the computer can sleep meanwhile
		var gone := not bool(alive.call(pid))
		if _is_here():
			return true
		if gone and not OneWindow.call_other(OneWindow.port_of(Paths.config_file()), OneWindow.mark_of(Paths.config_file())):
			return false
		await get_tree().create_timer(0.1).timeout
	if _is_here():  # just now: it is never ended while the player has it before them
		return true
	if bool(alive.call(pid)):
		stop.call(pid)
		var until := Time.get_ticks_msec() + hold_ms
		while bool(alive.call(pid)) and Time.get_ticks_msec() < until:
			await get_tree().create_timer(0.1).timeout
	return false


func _is_here() -> bool:
	var file := stage().path_join(HERE)
	return FileAccess.file_exists(file) and FileAccess.get_file_as_string(file).strip_edges() == version


## Everything as it was, the program first. `good` when it is, else what isn't.
func _go_back(good: String) -> String:
	if FileAccess.file_exists(_old_program()):
		if FileAccess.file_exists(program) and not await _shift(program, _aside(stage(), program.get_file())):
			return LOST % _old_program()
		if not await _shift(_old_program(), program):
			return LOST % _old_program()
	_left = await Installs.on_worker(_undo_files)
	return good if _left.is_empty() else good.trim_suffix(" The launcher is as it was.") + " " + _left_words()


## A free name for a program that didn't work, among the new files.
static func _aside(of: String, name: String) -> String:
	var dir := of.path_join(TOP + "0")
	for d in DirAccess.get_directories_at(of):
		if d.begins_with(TOP):
			dir = of.path_join(d)
	DirAccess.make_dir_recursive_absolute(dir)
	for file: String in [PROGRAMS.get(Paths.platform(), name), name]:
		if not FileAccess.file_exists(dir.path_join(file)):
			return dir.path_join(file)
	return dir.path_join(name)


## The other files, on a worker. What was cut off anywhere can be done again: what is in OLD hasn't been put back yet. The names
## of those that couldn't be: they stay in OLD, and STAGE with them.
func _undo_files() -> Array:
	var note := read_note(stage())
	var old := stage().path_join(OLD)
	var fresh := stage().path_join(TOP + str(note["to"]))
	var left: Array = []
	var until := Time.get_ticks_msec() + hold_ms  # for all of them
	for name: String in _known(note, [old, home()]):
		if FileAccess.file_exists(old.path_join(name)) and name != program.get_file():
			var place := home().path_join(name)
			if FileAccess.file_exists(place) and not _move_now(place, fresh.path_join(name), until) or not _move_now(old.path_join(name), place, until):
				left.append(name)
	var list := read_list(fresh)
	if list.is_empty():
		list = read_list(home())
	for name: String in note["added"]:
		var path := home().path_join(name)
		if FileAccess.file_exists(path) and not FileAccess.file_exists(fresh.path_join(name)) and (name == LIST or FileAccess.get_sha256(path) == str(list.get(name, ""))):
			if not _move_now(path, fresh.path_join(name), until):
				left.append(name)
	return left


static func _move_now(from: String, to: String, until: int) -> bool:
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	while not move(from, to):
		if Time.get_ticks_msec() > until:
			return false
		OS.delay_msec(100)
	return true


## The launcher's own files in OLD.
static func _saved(of: String, note: Dictionary) -> Array:
	var old := of.path_join(OLD)
	return _known(note, [old]).filter(func(name: String) -> bool: return FileAccess.file_exists(old.path_join(name)))


## NOTE, with what the folder itself says where it can't be read: a power cut can empty a file that was just written.
static func read_note(of: String) -> Dictionary:
	var out := {"from": "", "to": "", "program": "", "names": [], "added": []}
	var good := RegEx.create_from_string(NAME)
	var json := JSON.new()
	if FileAccess.file_exists(of.path_join(NOTE)) and json.parse(FileAccess.get_file_as_string(of.path_join(NOTE))) == OK and json.data is Dictionary:
		for key: String in ["from", "to"]:
			out[key] = Installs.version_in(str(json.data.get(key, "")))
		out["program"] = str(json.data.get("program", "")).get_file()
		for key: String in ["names", "added"]:
			var said: Variant = json.data.get(key)
			out[key] = (said as Array).filter(func(n: Variant) -> bool: return n is String and good.search(n) != null) if said is Array else []
	if out["to"] == "" and DirAccess.dir_exists_absolute(of):
		for d in DirAccess.get_directories_at(of):
			if d.begins_with(TOP):
				out["to"] = Installs.version_in(d)
	return out


## Every name that may be the launcher's own in STAGE; `lists`: folders whose LIST says more of them.
static func _known(note: Dictionary, lists: Array) -> Array:
	var out := {}
	for dir: String in lists:
		out.merge(read_list(dir))
	for name: String in PROGRAMS.values() + [PlayerProgram.PROGRAM, LIST, "README.txt", "LICENSE.txt", "LOGO-LICENCE.txt", "CREDITS.md", "GODOT-LICENCE.txt", "GODOT-COPYRIGHT.txt",
			"WEBVIEW2-LICENCE.txt"] + note["names"] + note["added"] + ([note["program"]] if str(note["program"]) != "" else []):
		out[name] = true
	return out.keys()


## Takes STAGE away, name by name and only what the launcher put there: something of the player's keeps the folder. The old program
## goes first and NOTE last, so that one that was cut off is known for what it is.
static func clear(of: String, whole := true) -> void:
	if not DirAccess.dir_exists_absolute(of) or not is_itself(of):
		return
	var note := read_note(of)
	if Installs.newer(str(note["to"]), Net.version()) and not _saved(of, note).is_empty():
		return  # they are this launcher's own, and not back in their place
	var dirs: Array = [OLD]
	for d in DirAccess.get_directories_at(of):
		if RegEx.create_from_string("^Zenith-Launcher-[\\d.]+$").search(d) != null:
			dirs.append(d)
	for d: String in dirs:
		var dir := of.path_join(d)
		if not DirAccess.dir_exists_absolute(dir) or not is_itself(dir):
			continue
		for name: String in _known(note, [dir]):
			if FileAccess.file_exists(dir.path_join(name)):
				DirAccess.remove_absolute(dir.path_join(name))
		if DirAccess.get_files_at(dir).is_empty() and DirAccess.get_directories_at(dir).is_empty():
			DirAccess.remove_absolute(dir)
	if DirAccess.dir_exists_absolute(of.path_join(OLD)):
		return
	for name: String in [HERE + ".new", HERE, NOTE + ".new", NOTE + Paths.SPARE, NOTE]:
		if FileAccess.file_exists(of.path_join(name)):
			DirAccess.remove_absolute(of.path_join(name))
	if whole and DirAccess.get_files_at(of).is_empty() and DirAccess.get_directories_at(of).is_empty():
		DirAccess.remove_absolute(of)


# --- at a start ----------------------------------------------------------------------------------------------------

## Whether the program at `exe` was started out of an update's old files: its place is empty, or what is there doesn't start.
static func is_old(exe: String) -> bool:
	return exe.get_base_dir().get_file() == OLD and exe.get_base_dir().get_base_dir().get_file() == STAGE


## Such a launcher puts itself back and starts itself there; true when it did, and this one has to end at once: its own file, which
## res:// is, has moved. Not awaited, and nothing is loaded after the first move.
func back_to_place(args: PackedStringArray) -> bool:
	var of := program.get_base_dir().get_base_dir()
	var place := of.get_base_dir().path_join(program.get_file())
	if not is_itself(of) or not is_itself(program):
		return false
	var aside := _aside(of, program.get_file())
	var had := FileAccess.file_exists(place)
	if had and not move(place, aside):
		return false
	if not move(program, place):
		if had:
			move(aside, place)
		return false
	_between("back")
	run.call(place, args)
	return true


## Once the window is there, when STAGE is. The new launcher says so, and takes the old files away after a while. An old one finds
## an update that was cut off, and puts back what had been replaced. Awaited by nobody; the words are for the player.
func look_after() -> void:
	var of := stage()
	if step != "" or not DirAccess.dir_exists_absolute(of) or not is_itself(of):
		return  # (what a player's quick press has begun isn't one that was cut off)
	var to := str(read_note(of)["to"])
	if to != "" and Installs.newer(to, Net.version()):
		if FileAccess.file_exists(_old_program()):
			return  # another launcher is just now replacing this file
		var any := not _saved(of, read_note(of)).is_empty()
		_tidying = true
		_left = await Installs.on_worker(_undo_files)
		if _left.is_empty():
			await Installs.on_worker(clear.bind(of))
		_tidying = false
		if not _left.is_empty():
			app.call("toast", _left_words(), "warn")
			return
		if any:
			app.call("toast", "The launcher's last update didn't get to its end, so you still have %s. You can start it again." % Net.version(), "warn")
		return
	version = to
	if to == Net.version() and not _is_here():  # one of an earlier update can lie there
		Paths.write_file(of.path_join(HERE), (to + "\n").to_utf8_buffer())
		_between("said")
		app.call("toast", "The launcher is updated to %s." % to, "good")
	await get_tree().create_timer(keep_ms / 1000.0).timeout
	if step != "":
		return  # the next one is on its way, and has cleared up already
	_between("before clearing")
	_tidying = true
	await Installs.on_worker(clear.bind(of))
	await Installs.on_worker(delete_zips)
	_tidying = false
	_between("cleared")
