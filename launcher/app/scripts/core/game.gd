extends Node
## Starts Zenith and knows whether it runs: the one started here, and one started another way (Zenith writes its process
## number to launch.json in its user folder, client/scripts/menu/game_swap.gd).
##
## Zenith may start itself again and leave: the first start of a new version clears its shaders and does (client
## shader_refresh.gd restart_if_new_build), and launch.json is only written later. So when a Zenith ends, the system is
## asked for another process of that program before anything is unlocked, and that one is followed.
##
## Zenith is started as `<program> -- <args>`, with options every version from 0.3.3 on knows (front_end.gd open_menu), and for
## one that plays Factorio's saves as they are with those of in_place.gd.

const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Saves := preload("res://scripts/core/saves.gd")

## Factorio's map generation presets by the names Zenith knows them (client/scripts/menu/map_gen.gd PRESETS).
const PRESETS := [["Default", "default"], ["Rich resources", "rich-resources"], ["Marathon", "marathon"],
	["Death world", "death-world"], ["Death world marathon", "death-world-marathon"], ["Rail world", "rail-world"],
	["Ribbon world", "ribbon-world"], ["Lakes", "lakes"], ["Island", "island"]]
const SAFE := ["--no-addons", "--no-custom-models"]
const SAFE_SINCE := "0.3.2"  # the first Zenith with --no-addons
const DEFAULT_PORT := 34200
const FACTORIO_PORT := 34197  # the usual one of a game Factorio itself, or Zenith's "Host game", hosts
const FRIEND := "A friend who hosts from Zenith is joined from Factorio: Multiplayer, Connect to address."
const RUNNING := "Zenith is running. Close it first."
const COPYING := "A world is being copied and starts in a moment."
const LOOK_EVERY := 1.0  # seconds; asking the system about another program's process is done less often
const OTHERS_EVERY := 5000  # msec
const NO_CODE := -1
const PROC := "/proc"
const REFUSED := 9  # Unix: Godot ends the copy of itself this way when the program in its place couldn't be started
const AT_ONCE := 4000  # msec
const QUIT := "[quit] "  # begins the line Zenith writes when it is asked to end (client quit_trace.gd, since 0.3.2)
## The options that send Zenith into a world or to a page. A start has one of its own, and Zenith takes the first it finds.
const WHERE_TO := ["--menu=", "--menu-launch=", "--menu-new=", "--menu-host=", "--menu-connect=", "--play-in-place="]
const LOG_END := 256 * 1024  # bytes of Zenith's log to look for it in

signal changed
## Zenith, started from here, closed. NO_CODE: it had started itself again, and only a program's own parent hears its exit
## code. Else 0, or a crash.
signal ended(code: int)

var app: Object
## The exit code of the last Zenith started here, NO_CODE before the first one ends or when nobody knows it.
var last_code := NO_CODE
## What the system said, also when Zenith had been asked to end before and it is no news to the player.
var raw_code := NO_CODE
## A save is being copied to be played.
var preparing := false
## The two questions to the system, asked on a worker thread; tests put their own in.
var ask_running: Callable = is_program_running
var ask_named: Callable = program_named
## Asked in between and not on a worker, but only while Zenith's mark is there.
var ask_zenith: Callable = is_zenith_running
## Starts a program and gives its number; tests put their own in.
var run: Callable = func(exe: String, line: PackedStringArray) -> int: return OS.create_process(exe, line)
var _pid := -1
var _exe := ""  # of _pid
var _started_at := 0
var _started_on := 0  # the same by the clock, as files have it
var _lasted := 0  # msec
var _other := -1  # a Zenith that is running and isn't our own child
var _other_exe := ""
var _ours := false  # _other is what the one started here became
var _settling := false  # one ended, and whether it started itself again isn't known yet
var _other_file := ""  # the launch.json (time and number) already found to be of a Zenith that closed
var _asking := false
var _asked_at := -OTHERS_EVERY


func setup(a: Object) -> void:
	app = a
	var timer := Timer.new()
	timer.wait_time = LOOK_EVERY
	timer.autostart = true
	timer.timeout.connect(_look)
	add_child(timer)
	_look.call_deferred()


func running() -> bool:
	return _pid > 0 or _other > 0 or _settling


## Whether it is the one started here, and not one that was open already.
func started_here() -> bool:
	return _pid > 0


## Why no world can be started now, or "".
func busy_problem() -> String:
	return RUNNING if running() else COPYING if preparing else _version_changes()


## Zenith is moving the player's saves: none is played, copied or changed meanwhile. The system is only asked about its process
## while there is a mark.
func moving() -> bool:
	return InPlace.moving(ask_zenith)


## A version is being removed, or gets files: said in a sentence, or "".
func _version_changes() -> String:
	var installs: Object = app.get("installs")
	return Installs.FILLING if Installs.files_held() else Installs.REMOVING if installs != null and bool(installs.call("removing")) else ""


## Starts Zenith; false (and a message) when it can't be. `args` go after the player's own (Settings, Launcher), `first`
## before them: of two of the same option Zenith takes the first.
func start(args: Array = [], first: Array = []) -> bool:
	if running():
		return _no("Zenith is running already. Close it first.")
	if preparing:
		return _no(COPYING)
	if _version_changes() != "":
		return _no(_version_changes())
	if moving():
		return _no(InPlace.MOVING)
	var now: Dictionary = (app.get("installs") as Object).call("current")
	if now.is_empty() or not FileAccess.file_exists(str(now["exe"])):
		return _no("Zenith isn't installed yet. Install it under Versions.")
	var config: Object = app.get("config")
	var line := command(str(config.call("get_value", "game", "extra_args")), args + factorio_option(), first)
	# Zenith's own folder for saves is never Factorio's in a start from here: an older one writes into what it finds there.
	var mine := str((app.get("saves") as Object).call("zenith_dir"))
	if not _is_own(_saves_of(line)) and not Installs.same_path(_saves_of(line), mine):
		line.insert(1, "--saves-dir=" + mine)
	var no := line_problem(line, now)
	if no != "":
		return _no(no)
	var why := rights_problem(str(now["exe"]))
	if why != "":
		return _no(why)
	_exe = str(now["exe"])
	_ours = false
	_pid = int(run.call(_exe, line))
	if _pid <= 0:
		_pid = -1
		return _no("%s couldn't be started. Check under Versions that the folder is whole." % str(now["exe"]))
	_started_at = Time.get_ticks_msec()
	_started_on = int(Time.get_unix_time_from_system())
	last_code = NO_CODE
	raw_code = NO_CODE
	changed.emit()
	if not bool(config.call("get_value", "game", "keep_open")):
		get_tree().create_timer(1.5).timeout.connect(_leave)
	return true


## The folder for saves of a Zenith started with this line, "" when it can't be known: another settings file names it.
func _saves_of(line: PackedStringArray) -> String:
	var saves: Object = app.get("saves")
	var given: Variant = null
	var elsewhere := false
	for a in line:
		if a.begins_with("--saves-dir=") and given == null:  # Zenith looks at the first alone
			given = a.trim_prefix("--saves-dir=")
		elsewhere = elsewhere or a.begins_with("--settings-file=")
	if given != null and str(given) != "":
		return str(saves.call("zenith_path", str(given), "saves"))
	return "" if elsewhere else str(saves.call("setting_dir"))


func _is_own(folder: String) -> bool:
	return folder != "" and not bool((app.get("saves") as Object).call("is_factorios", folder))


## Why Zenith isn't started with this line, or "". Whoever asks for it, the player's own options too: one of Factorio's saves is
## given only with the option that an older Zenith doesn't know, and only to one that plays saves as they are.
func line_problem(line: PackedStringArray, now: Dictionary) -> String:
	const OUT := "Take it out under Settings, Launcher, and play the save from the Worlds page."
	for a in line:
		if a.begins_with("--%s=" % InPlace.OPTION) and not InPlace.plays(app, a.substr(InPlace.OPTION.length() + 3), now):
			return "Zenith wasn't started: with this version and these settings the launcher only lets it play copies of Factorio's saves, and --%s names a save itself. %s" % [InPlace.OPTION, OUT]
		if a.begins_with(InPlace.NEW_WORLDS) and not InPlace.applies(app, now):
			return "Zenith wasn't started: with this version and these settings new worlds are made in Zenith's own folder, and %s says otherwise. Take it out under Settings, Launcher." % InPlace.NEW_WORLDS
		for option: String in ["--menu-launch=", "--menu-host=", "--menu-new="]:
			if not a.begins_with(option) or a == option:
				continue
			var path := _save_of(option, a.trim_prefix(option), _saves_of(line))
			if path == "":
				return "Zenith wasn't started: it can't be told which save %s names. Write its whole path. Your options are under Settings, Launcher." % a
			if option == "--menu-launch=" and bool((load("res://scripts/core/moved.gd") as GDScript).call("plays", app, path, now)):
				continue
			if bool((app.get("saves") as Object).call("is_factorios", path)):
				return "Zenith wasn't started: %s leads to Factorio's own saves, and Zenith could write into one without asking. %s" % [a, OUT]
	return ""


## The save such an option means, as Zenith reads it (client/scripts/menu/front_end.gd open_menu()), or "" when that can't be told.
static func _save_of(option: String, said: String, folder: String) -> String:
	if option == "--menu-launch=" and (said.contains("/") or said.contains("\\")):
		said = said.replace("\\", "/")
		var whole := said.substr(1, 2) == ":/" or said.begins_with("//") if OS.get_name() == "Windows" else said.begins_with("/")
		return said if whole else ""  # else it depends on the folder Zenith is started in
	var name := (said if option == "--menu-launch=" else said.get_slice(":", 0)).trim_suffix(".zip") + ".zip"
	var there := folder.path_join(name) if folder != "" else ""
	# A newer Zenith looks for a bare name among Factorio's saves too.
	var theirs := InPlace.factorios_dir()
	if option == "--menu-launch=" and theirs != "" and not FileAccess.file_exists(there) and FileAccess.file_exists(theirs.path_join(name)):
		return theirs.path_join(name)
	var moved := str((load("res://scripts/core/moved.gd") as GDScript).call("dir"))
	if option == "--menu-launch=" and moved != "" and not FileAccess.file_exists(there) and FileAccess.file_exists(moved.path_join(name)):
		return moved.path_join(name)
	return there


## Why Linux won't run this program, or "". Many programs that unpack zips drop the right to; here it is given back.
static func rights_problem(exe: String, give := Callable()) -> String:
	if OS.get_name() == "Windows":
		return ""
	var has := int(FileAccess.get_unix_permissions(exe))
	if not may_run(has):
		if give.is_valid():  # (a test's)
			give.call(exe, has | 0x49)
		else:
			FileAccess.set_unix_permissions(exe, has | 0x49)  # as chmod +x
		if not may_run(int(FileAccess.get_unix_permissions(exe))):
			return "%s has no right to be run, and the launcher can't give it one. Is the folder yours? This does it in a terminal: chmod +x \"%s\"" % [exe.get_file(), exe]
	return ""


static func may_run(permissions: int) -> bool:
	return permissions & 0x49 != 0  # of anybody: x for user, group or others


## Whether a program that ended was never there: on Linux Godot says "started" before the system has looked at the file. One
## that was there has written a log. (Zenith ends itself with the same code when it starts itself again.)
static func never_ran(code: int, after: int, wrote: String, system := OS.get_name()) -> bool:
	return system != "Windows" and code == REFUSED and after < AT_ONCE and wrote == ""


## Whether Zenith had been asked to end, going by its log. What went wrong after that cost the player nothing: all is saved
## before it writes the line. On Linux a normal end of 0.3.3 can look like that (its belt_sim library is unloaded too early:
## signal 11), and so does one that took too long and ended itself (client exit_guard.gd: signal 9).
static func was_asked_to_end(wrote: String) -> bool:
	return ("\n" + wrote).contains("\n" + QUIT)


## The end of what Zenith wrote since the last start from here, "" when it wrote nothing.
func _wrote() -> String:
	var file := Paths.zenith_logs_dir().path_join("godot.log")
	if not FileAccess.file_exists(file) or int(FileAccess.get_modified_time(file)) < _started_on - 1:
		return ""
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return ""
	f.seek(maxi(0, f.get_length() - LOG_END))
	return f.get_buffer(LOG_END).get_string_from_utf8().replace("\r", "")


## Closes the launcher after the start, unless Zenith closed at once or something is still being installed or copied.
func _leave() -> void:
	if running() and (not app.has_method("under_way") or str(app.call("under_way")) == ""):
		if app.has_method("leave"):
			app.call("leave")
		else:
			get_tree().quit()


## On Linux Zenith knows fewer places than core/factorio.gd and may take Factorio for Windows, so it is told which one was
## found: last, after an option of the player's. Nothing when Zenith's own setting names one.
func factorio_option(system := OS.get_name()) -> Array:
	var factorio: Object = app.get("factorio")
	if system == "Windows" or factorio == null or str((app.get("zenith") as Object).call("get_value", "factorio", "executable", "")) != "":
		return []
	var exe := str(factorio.call("exe"))
	return ["--factorio=" + exe] if exe != "" else []


static func command(extra: String, args: Array, first: Array = []) -> PackedStringArray:
	var out := PackedStringArray(["--"])
	for a: Variant in first:
		out.append(str(a))
	var goes := args.any(func(a: Variant) -> bool: return _where_to(str(a)))
	for a in split_args(extra):
		if not (goes and _where_to(a)):
			out.append(a)
	for a: Variant in args:
		out.append(str(a))
	return out


static func _where_to(option: String) -> bool:
	return WHERE_TO.any(func(o: String) -> bool: return option.begins_with(o))


## Splits at spaces, but not inside "quotes", which are taken off: --a "--b=c d" is two arguments.
static func split_args(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var word := ""
	var quoted := false
	var any := false
	for ch in text:
		if ch == "\"":
			quoted = not quoted
			any = true
		elif ch in " \t\r\n" and not quoted:
			if any:
				out.append(word)
			word = ""
			any = false
		else:
			word += ch
			any = true
	if any:
		out.append(word)
	return out


## The value of an option among the player's own, "" when it isn't there; the first counts, as for Zenith.
func extra_value(prefix: String) -> String:
	var all := extra_values(prefix)
	return all[0] if not all.is_empty() else ""


## Every one of them, for the options of which Zenith takes the last.
func extra_values(prefix: String) -> PackedStringArray:
	var out := PackedStringArray()
	for a in split_args(str((app.get("config") as Object).call("get_value", "game", "extra_args"))):
		if a.begins_with(prefix):
			out.append(a.substr(prefix.length()))
	return out


func safe_start() -> bool:
	var no := safe_problem()
	return start(SAFE) if no == "" else _no(no)


## Why Safe start can't be done with the version in use, or "". An older one would start with everything on.
func safe_problem() -> String:
	var now: Dictionary = (app.get("installs") as Object).call("current")
	if now.is_empty() or not before_options(str(now["version"])):
		return ""
	return "Zenith %s can't leave its add-ons out, so Safe start needs %s or newer. Choose another version under Versions." % [now["version"], SAFE_SINCE]


## Whether a version is from before SAFE_SINCE. One whose number isn't known isn't.
static func before_options(version: String) -> bool:
	var number := Installs.version_in(version)
	return number != "" and Installs.newer(SAFE_SINCE, number)


## Whether the version in use, started now, plays Factorio's saves as they are.
func in_place() -> bool:
	return InPlace.applies(app, (app.get("installs") as Object).call("current"))


## Whether the version in use names this option in its pack.
func knows(option: String) -> bool:
	return InPlace.knows(str(((app.get("installs") as Object).call("current") as Dictionary).get("dir", "")), option)


## Starts Zenith in this world; awaited. One of Factorio's is played as it is where Zenith can (in_place.gd): nothing is waited
## for between that question and the start. Any other save that isn't in Zenith's folder is copied there first and the copy played.
func play_save(path: String) -> bool:
	if preparing:
		return false
	if running():
		return _no("Zenith is running already. Close it first.")
	if _version_changes() != "":
		return _no(_version_changes())
	if moving():
		return _no(InPlace.MOVING)
	var saves: Object = app.get("saves")
	var moved := load("res://scripts/core/moved.gd") as GDScript  # (not there at the start)
	if bool(moved.call("unfinished", app, path)):  # Zenith ends that itself, before its menu
		return start() if knows(str(moved.get("OPTION"))) else _no(str(moved.get("HALF")) + " That takes Zenith 0.3.4 or newer: choose it under Versions.")
	var now: Dictionary = (app.get("installs") as Object).call("current")
	var itself: Array = InPlace.play_options(path) if InPlace.plays(app, path, now) else ["--menu-launch=" + path] if bool(moved.call("plays", app, path, now)) else []
	if not itself.is_empty():
		if not FileAccess.file_exists(path):
			saves.emit_signal("changed")
			return _no(InPlace.gone_words(path))
		if not start(itself):
			return false
		saves.call("was_played", path)
		return true
	preparing = true
	changed.emit()
	var mine := str(await saves.call("bring_in", path))
	preparing = false
	changed.emit()
	if mine == "":
		return _no(str(saves.get("error")))
	if not bool(saves.call("is_zenith", mine)):
		return _no("This save isn't in Zenith's folder, so it wasn't started.")
	_also(path, mine)
	if not start(["--menu-launch=" + mine]):
		return false
	saves.call("was_played", mine)
	return true


## Mods chosen for a world (world_mods.gd) hold for its copy too.
func _also(path: String, mine: String) -> void:
	if DirAccess.dir_exists_absolute(Paths.zenith_user_dir().path_join("world-mods")):
		(load("res://scripts/core/world_mods.gd") as GDScript).call("also", path, mine)


## Why a new world can't be made with these, or "". `seed_text` may be empty: a random map.
func new_world_problem(world: String, preset: String, seed_text: String) -> String:
	var clean := Saves.clean_name(world)
	var no := Saves.name_problem(clean)
	if no != "":
		return no
	if not PRESETS.any(func(p: Array) -> bool: return str(p[1]) == preset):
		return "Choose one of the presets."
	seed_text = seed_text.strip_edges()
	if seed_text != "" and (not RegEx.create_from_string("^\\d{1,10}$").search(seed_text) or int(seed_text) > 4294967295):
		return "A seed is a whole number from 0 to 4294967295. Leave it empty for a random map."
	# An older Zenith makes the new world's file without asking, over one of that name. Among Factorio's a name counts as taken
	# when either folder has it: the list shows both, and Zenith makes the world in its own when Factorio's has gone.
	var joined := in_place()
	if not joined and str((app.get("saves") as Object).call("folder_problem")) != "":
		return str((app.get("saves") as Object).call("folder_problem"))
	var moved := str((load("res://scripts/core/moved.gd") as GDScript).call("dir"))
	if InPlace.taken(str((app.get("saves") as Object).call("zenith_dir")), clean) or (joined and (InPlace.taken(InPlace.factorios_dir(), clean) or InPlace.taken(moved, clean))):
		return "There is a world named %s already. Choose another name." % clean
	return ""


## `file`: its settings and mods (client/scripts/menu/world_mods.gd new_world()), for a Zenith that knows NEW_WORLD_FILE.
func new_world(world: String, preset := "default", seed_text := "", file := "") -> bool:
	var no := new_world_problem(world, preset, seed_text)
	if no != "":
		return _no(no)
	var args: Array = [new_world_arg(world, preset, seed_text)]
	if file != "":
		if not knows(InPlace.NEW_WORLD_FILE):
			return _no("This version of Zenith can't take a new world's settings from the launcher. Choose a newer one under Versions.")
		args.append("--%s=%s" % [InPlace.NEW_WORLD_FILE, file])
	if in_place():
		args.append_array(InPlace.new_world_options())
	return start(args, saves_option())


## What makes Zenith put a new world where new_world_problem() looked, when it isn't made among Factorio's. Its own setting or the player's options may name
## another folder, Factorio's even, and Zenith would write over a save of that name there without asking.
func saves_option() -> Array:
	var saves: Object = app.get("saves")
	var wanted := str(saves.call("zenith_dir"))
	var given := extra_value("--saves-dir=")
	var used := str(saves.call("zenith_path", given, "saves")) if given != "" else str(saves.call("setting_dir"))
	return [] if Installs.same_path(used, wanted) else ["--saves-dir=" + wanted]


## Zenith splits it at the colons, so none may be in the name (clean_name takes them out).
static func new_world_arg(world: String, preset: String, seed_text: String) -> String:
	var arg := "--menu-new=%s:%s" % [Saves.clean_name(world), preset]
	return arg + (":" + seed_text.strip_edges() if seed_text.strip_edges() != "" else "")


## (Loaded when an address is judged: the first page needs none.)
static func _address_rule() -> GDScript:
	return load("res://scripts/core/net_address.gd")


## "host", "host:port" or a port alone -> "host:port"; "" when it isn't an address (net_address.gd; no IPv6 here: Zenith's
## option has none).
static func parse_address(text: String) -> String:
	var NetAddress := _address_rule()
	var found: Array = NetAddress.parse(text)
	return "" if found.is_empty() or str(found[0]).contains(":") else NetAddress.text_of(str(found[0]), int(found[1]))


## Why Zenith can't connect to this address, or "". What it connects to is the relay beside a server (server/relay.py);
## a game somebody hosts is another thing, and Zenith would only wait for an answer there.
static func address_problem(text: String) -> String:
	var clean := parse_address(text)
	if clean == "":
		var NetAddress := _address_rule()
		return "Write an IPv6 address in Zenith itself: Multiplayer, Connect to address." if not NetAddress.parse(text).is_empty() else NetAddress.NOT_AN_ADDRESS
	return "%d is the port of a game in Factorio. %s" % [FACTORIO_PORT, FRIEND] if int(clean.get_slice(":", 1)) == FACTORIO_PORT else ""


## `ip`: the address its name was looked up to; `agreed`: the public one the player has just been asked about. (Zenith
## itself asks once more, but not every version the launcher starts.)
func join(address: String, ip := "", agreed := "") -> bool:
	var no := address_problem(address)
	if no != "":
		return _no(no)
	var clean := parse_address(address)
	if running():
		return _no("Zenith is running already. Close it first.")
	if ip == "":
		ip = clean.get_slice(":", 0)
	var NetAddress := _address_rule()
	var where: String = NetAddress.kind(ip)
	if where == "" or ip.contains(":"):
		return _no("Can't find %s." % clean)
	if where == "public" and agreed != ip:
		return _no(NetAddress.REFUSED % clean + ".")
	(app.get("zenith") as Object).call("set_value", "factorio", "last_address", clean)
	return start(["--menu-connect=" + NetAddress.text_of(ip, int(clean.get_slice(":", 1)))])


func _no(why: String) -> bool:
	if app.has_method("toast"):
		app.call("toast", why, "bad")
	return false


# --- is it running -------------------------------------------------------------------------------------------------

func _look() -> void:
	if _asking:
		return
	if _pid > 0:
		if OS.is_process_running(_pid):
			return
		var code := OS.get_process_exit_code(_pid)
		_lasted = Time.get_ticks_msec() - _started_at
		_ours = true
		_settling = true
		_pid = -1
		await _after(_exe, code)
	elif _other > 0:
		if Time.get_ticks_msec() - _asked_at >= OTHERS_EVERY and not bool(await _ask(ask_running.bind(_other, _other_exe))):
			_settling = true
			_other = -1
			await _after(_other_exe, NO_CODE)
	else:
		await _look_for_other()


## A Zenith ended: the one it started itself again as is followed, or the launcher is unlocked.
func _after(exe: String, code: int) -> void:
	var again := int(await _ask(ask_named.bind(exe)))
	if again > 0:
		_other = again
		_other_exe = exe
		_settling = false
		return
	_settling = false
	changed.emit()
	if _ours:
		_ours = false
		raw_code = code
		if not code in [0, NO_CODE]:
			var wrote := _wrote()
			if was_asked_to_end(wrote):
				print("Zenith was asked to end, and then ended with code %d." % code)
				code = 0
			elif never_ran(code, _lasted, wrote):
				code = NO_CODE  # no crash, and nothing a safe start would help with
				_no("Linux refused to start %s. Is its folder on a disk that is mounted with \"noexec\"? Choose another library folder under Versions." % exe)
		last_code = code
		ended.emit(code)


## One started another way.
func _look_for_other() -> void:
	var file := Paths.zenith_user_dir().path_join("launch.json")
	if not FileAccess.file_exists(file):
		return
	var text := FileAccess.get_file_as_string(file)
	var stamp := "%d %s" % [FileAccess.get_modified_time(file), text.md5_text()]
	if stamp == _other_file:
		return  # that Zenith closed: nothing to ask until another one writes the file
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return
	var pid := int((json.data as Dictionary).get("pid", -1))
	var exe := str((json.data as Dictionary).get("exe", ""))
	var alive := bool(await _ask(ask_running.bind(pid, exe)))
	if _pid > 0:
		return  # started here meanwhile
	if alive:
		_other = pid
		_other_exe = exe
		changed.emit()
	else:
		_other_file = stamp


func _ask(question: Callable) -> Variant:
	_asking = true
	_asked_at = Time.get_ticks_msec()
	var answer: Variant = await Installs.on_worker(question)
	_asking = false
	return answer


## The process number of a running program with `exe`'s file name (not this one), or -1. On a worker thread only.
static func program_named(exe: String) -> int:
	var want := exe.replace("\\", "/").get_file().to_lower()
	if want == "":
		return -1
	var output: Array = []
	if OS.get_name() == "Windows":
		var tool := OS.get_environment("SystemRoot").path_join("System32/tasklist.exe")
		if OS.execute(tool, ["/FI", "IMAGENAME eq " + want, "/FO", "CSV", "/NH"], output) != 0 or output.is_empty():
			return -1
		return named_in(str(output[0]), want, OS.get_process_id())
	if DirAccess.dir_exists_absolute(PROC):
		return named_in_proc(PROC, want, OS.get_process_id(), exe)
	if OS.execute("ps", ["-A", "-o", "pid=,comm="], output) != 0 or output.is_empty():
		return -1
	for line in str(output[0]).split("\n", false):
		var words := line.strip_edges()
		var pid := int(words.get_slice(" ", 0))
		if pid > 0 and pid != OS.get_process_id() and _same_program(words.substr(words.find(" ") + 1), want):
			return pid
	return -1


## The first process of that name in tasklist's CSV lines ("Zenith.exe","1234",...), but not `me`.
static func named_in(csv: String, want: String, me: int) -> int:
	for line in csv.split("\n", false):
		var cells := line.strip_edges().split("\",\"")
		if cells.size() > 1 and cells[0].trim_prefix("\"").to_lower() == want and int(cells[1]) > 0 and int(cells[1]) != me:
			return int(cells[1])
	return -1


## The same out of Linux's /proc, which needs no other program and has the numbers of all that run as folders.
## `exe`: its whole path; one of that name in another folder, or another user's, isn't it.
static func named_in_proc(proc: String, want: String, me: int, exe := "", program_of: Callable = _program_in_proc) -> int:
	var real := real_path(exe) if exe != "" else ""
	for dir in DirAccess.get_directories_at(proc):
		if dir.is_valid_int() and int(dir) != me and _same_program(_name_in_proc(proc, int(dir)), want) \
				and (real == "" or same_file(str(program_of.call(proc, int(dir))), real)):
			return int(dir)
	return -1


## The path of the program process `pid` runs, "" when that is another user's business.
static func _program_in_proc(proc: String, pid: int) -> String:
	var dir := DirAccess.open(proc)
	return dir.read_link("%s/%d/exe" % [proc, pid]) if dir != null else ""


## Whether /proc's `said` is the program `real`. A file replaced since it was started is said to be deleted, and Godot
## reads no more than 256 bytes of a link.
static func same_file(said: String, real: String) -> bool:
	said = said.trim_suffix(" (deleted)")
	return said != "" and (said == real or (said.to_utf8_buffer().size() >= 250 and real.begins_with(said.left(-4))))


## `path` with the links in it followed, as /proc has it: the library may be on another disk through one.
static func real_path(path: String, link_of: Callable = _link_at) -> String:
	for round in 16:
		var at := ""
		var led := false
		var parts := path.split("/", false)
		for i in parts.size():
			var here := at + "/" + parts[i] if path.begins_with("/") or i > 0 else parts[i]
			var to := str(link_of.call(here))
			if to != "":
				var rest := "/".join(parts.slice(i + 1))
				path = (to if to.begins_with("/") else (at + "/" + to).simplify_path()) + ("/" + rest if rest != "" else "")
				led = true
				break
			at = here
		if not led:
			break
	return path


static func _link_at(path: String) -> String:
	var dir := DirAccess.open(path.get_base_dir())
	return dir.read_link(path) if dir != null and dir.is_link(path) else ""


## The name of process `pid`, "" when there is none or it has ended and only waits for its parent to notice (Z). Its line
## is "1234 (Zenith.x86_64) S 1 ...", and a name can have brackets in it.
static func _name_in_proc(proc: String, pid: int) -> String:
	var f := FileAccess.open("%s/%d/stat" % [proc, pid], FileAccess.READ)
	var line := f.get_line() if f != null else ""
	var from := line.find("(")
	var to := line.rfind(")")
	return "" if from < 0 or to < from or line.substr(to + 2, 1) in ["Z", "X", ""] else line.substr(from + 1, to - from - 1)


## ps gives the name, on macOS with its path; both cut it at 15 letters on Linux.
static func _same_program(said: String, want: String) -> bool:
	var name := said.strip_edges().get_file().to_lower()
	return name != "" and (name == want or (name.length() >= 15 and want.begins_with(name)))


## Whether process `pid` is there and is a Zenith, whatever its file is called after that.
static func is_zenith_running(pid: int) -> bool:
	var name := ""
	if OS.get_name() == "Windows":
		var output: Array = []
		if OS.execute(OS.get_environment("SystemRoot").path_join("System32/tasklist.exe"), ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], output) == 0 and not output.is_empty():
			name = str(output[0]).strip_edges().trim_prefix("\"")
	elif DirAccess.dir_exists_absolute(PROC):
		name = _name_in_proc(PROC, pid)
	else:
		var output: Array = []
		if OS.execute("ps", ["-p", str(pid), "-o", "comm="], output) == 0 and not output.is_empty():
			name = str(output[0]).strip_edges().get_file()
	return name.to_lower().begins_with("zenith") or name.to_lower().begins_with("godot")


## Whether process `pid` is there and is `exe`; a number is used again once its program closed, so the name must fit
## too. Starts a small system program: on a worker thread only.
static func is_program_running(pid: int, exe: String) -> bool:
	var want := exe.replace("\\", "/").get_file().to_lower()
	if pid <= 0 or not (want.begins_with("zenith") or want.begins_with("godot")):
		return false
	var output: Array = []
	if OS.get_name() == "Windows":
		var tool := OS.get_environment("SystemRoot").path_join("System32/tasklist.exe")
		if OS.execute(tool, ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], output) != 0 or output.is_empty():
			return false
		return str(output[0]).strip_edges().to_lower().begins_with("\"%s\"" % want)
	if DirAccess.dir_exists_absolute(PROC):
		var said := _program_in_proc(PROC, pid)  # (unreadable: then the name has to do)
		return _same_program(_name_in_proc(PROC, pid), want) and (said == "" or same_file(said, real_path(exe.replace("\\", "/"))))
	if OS.execute("ps", ["-p", str(pid), "-o", "comm="], output) != 0 or output.is_empty():
		return false
	return _same_program(str(output[0]), want)
