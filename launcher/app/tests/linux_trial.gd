extends Node
## Presses the packed launcher's buttons for launcher/tools/linux_trial.py, which puts this script beside the program as an
## autoload (override.cfg): the launcher under trial is the one players get, with nothing changed in it. What it finds goes
## line by line into <out>/steps.jsonl: {step, what, ok (null: not run), detail}.

const Args := preload("res://scripts/core/args.gd")
const Game := preload("res://scripts/core/game.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Releases := preload("res://scripts/core/releases.gd")

const SIZES := [Vector2i(1280, 800), Vector2i(960, 620)]
const WORLD := "Erste Welt ü"
const INSTALL := 3600.0  # seconds; most of it is the download
const IN_GAME := 900.0  # Zenith and Factorio without a graphics card are slow

var app: Variant
var _out := Args.value("--trial-out=")
var _old := Args.value("--trial-old=")
var _new := Args.value("--trial-new=")
var _step := ""
var _ends: Array = []


func _ready() -> void:
	for i in 3:
		await get_tree().process_frame
	app = get_tree().current_scene
	if app == null or app.get("releases") == null:
		_step = "the launcher"
		_say("it opened its window", false, "the main scene isn't there")
		get_tree().quit(1)
		return
	app.game.ended.connect(func(code: int) -> void: _ends.append(code))
	await _first_start()
	await _pages()
	await _factorio()
	await _links()
	await _menu_entry()
	if await _versions():
		await _world()
		await _report()
		await _remove()
	_step = "the end"
	_say("every step was gone through", true)
	get_tree().quit(0)


# --- the steps -------------------------------------------------------------------------------------------------------

func _first_start() -> void:
	_step = "first start"
	await _until(func() -> bool: return bool(app.dialog_open()), 5.0)
	_say("it asks about looking for updates, and the answer is kept", bool(app.dialog_open()) and _press("Only when I ask") and await _until(func() -> bool:
		return str(app.config.get_value("network", "mode")) == "manual", 3.0))
	var own := OS.get_user_data_dir()
	_say("its files are where the guide says", own.ends_with("/godot/app_userdata/Zenith Launcher") or OS.get_name() == "Windows", own)
	_say("versions go into the data folder", str(app.config.library_dir()).ends_with("/Zenith/versions"), str(app.config.library_dir()))
	_say("what it draws on", true, "%s, %s, scale %.2f, %d dpi, %s" % [DisplayServer.get_name(), DisplayServer.screen_get_size(), get_window().content_scale_factor,
		DisplayServer.screen_get_dpi(), RenderingServer.get_video_adapter_name()])
	await _shot("as-it-opened")


func _pages() -> void:
	_step = "pages"
	if not _drawn():
		_say("pictures of every page", null, "nothing is drawn in this run")
		return
	var w := get_window()
	var was := w.size
	var scale := w.content_scale_factor
	w.min_size = Vector2i.ZERO
	w.content_scale_factor = 1.0
	for size: Vector2i in SIZES:
		w.size = size
		await _wait(0.5)
		var missing := PackedStringArray()
		for p: Array in app.PAGES:
			app.open_page(str(p[0]))
			await _wait(0.6)
			if not await _shot("%dx%d/%s" % [size.x, size.y, p[0]]):
				missing.append(str(p[0]))
		_say("%d pages at %s" % [(app.PAGES as Array).size(), w.size], missing.is_empty() and w.size == size, "empty: " + ", ".join(missing) if not missing.is_empty() else "")
	w.content_scale_factor = scale
	w.size = was


func _factorio() -> void:
	_step = "Factorio"
	var there := Args.value("--trial-factorio=")
	if there == "":
		_say("Factorio in another library of Steam's is found", null, "there is no Factorio in this run")
		return
	await app.factorio.look_again()
	_say("Factorio in another library of Steam's is found", str(app.factorio.exe()) == there, "%s %s" % [app.factorio.version(), app.factorio.exe()])
	_say("a Factorio without pictures is said to be the download for servers", str(app.factorio.problem()).contains("full game"), str(app.factorio.problem()))
	for sub: String in ["core/graphics/icons", "base/graphics/icons"]:  # empty: enough to go on with the free download
		DirAccess.make_dir_recursive_absolute(str(app.factorio.data_dir()).path_join(sub))
	_say("Zenith can play with it", str(app.factorio.problem()) == "", str(app.factorio.problem()))


## The stand-in for xdg-open writes down what it was asked to open.
func _links() -> void:
	_step = "links and folders"
	var opened := Args.value("--trial-opened=")
	if opened == "":
		_say("folders and pages open", null, "xdg-open has no stand-in in this run")
		return
	app.open_page("versions")
	await _wait(0.5)
	for one: Array in [["Open the library folder", "the library folder", str(app.config.library_dir())], ["Discord", "Discord", "https://discord.gg/"]]:
		var pressed := _press(str(one[0]))
		_say("%s opens" % one[1], pressed and await _until(func() -> bool: return _last_line(opened).begins_with(str(one[2])), 5.0), _last_line(opened))
	app.open_page("news")
	await _wait(1.0)
	(app._pages["news"][0] as Variant)._show_kind("video")
	await _wait(0.5)
	var toasts: int = app._toasts.get_child_count()
	_say("a video opens in the browser, without a word about a missing program", _press("Watch on YouTube") and await _until(func() -> bool:
		return _last_line(opened).begins_with("https://www.youtube.com/watch?v="), 5.0) and int(app._toasts.get_child_count()) == toasts)
	DisplayServer.clipboard_set("Zenith ü 1")
	_say("the clipboard", DisplayServer.clipboard_get() == "Zenith ü 1" if _drawn() else null)


func _menu_entry() -> void:
	_step = "applications menu"
	var entry: GDScript = load("res://scripts/core/menu_entry.gd")
	if not bool(entry.call("possible")):
		_say("the switch for it", null, "only on Linux")
		return
	app.open_page("settings", {"group": "Launcher", "key": "system/menu_entry"})
	await _wait(1.0)
	await _shot("settings-launcher")
	var page: Variant = app._pages["settings"][0]
	page._apply(page._entries["system/menu_entry"], true)
	_say("switched on, the entry is there", bool(entry.call("there")), str(entry.call("file")))
	DirAccess.copy_absolute(str(entry.call("file")), _out.path_join("zenith-launcher.desktop"))
	page._apply(page._entries["system/menu_entry"], false)
	_say("switched off, it is gone", not FileAccess.file_exists(str(entry.call("file"))))


## The older version from the Versions page without any program for zips, then the newest from the home page.
func _versions() -> bool:
	_step = "versions"
	app.open_page("versions")
	await _wait(0.5)
	var kept := Args.value("--trial-releases=")
	if Args.has("--trial-no-github"):
		_say("GitHub's list of versions comes", null, "it isn't asked in this run")
	else:
		_press("Check for updates")
		await _until(func() -> bool: return not (app.releases.list() as Array).is_empty() or str(app.releases._answer) != "", 60.0)
		_say("GitHub's list of versions comes", not (app.releases.list() as Array).is_empty(), str(app.releases._answer))
	if (app.releases.list() as Array).is_empty() and kept != "":
		app.releases._list = Releases.parse(JSON.parse_string(FileAccess.get_file_as_string(kept)), Paths.platform())
	for which: Array in [[_old, "--trial-old-url="], [_new, "--trial-new-url="]]:
		for r: Dictionary in app.releases.list():
			if str(r["version"]) == str(which[0]) and Args.value(which[1]) != "":
				r["asset"]["url"] = Args.value(which[1])  # the same file, from this computer; its size and SHA-256 are GitHub's
	app.releases.changed.emit()
	var all: Array = app.releases.list()
	_say("the list has versions for this system", not (app.releases.newest() as Dictionary).is_empty(), "%d, the newest is %s" % [all.size(), app.releases.newest().get("version", "none")])
	await _wait(0.5)
	await _shot("versions")
	if all.is_empty():
		return false
	_new = str(app.releases.newest().get("version", _new))  # Update takes the newest, which may be younger than this trial
	var path := OS.get_environment("PATH")
	if OS.get_name() != "Windows":
		OS.set_environment("PATH", "/nowhere")
	var reader := (Releases.unpacker("a", "b") as Array).is_empty()
	var ok := await _install("Install, " + _old, _old, "with Godot's own reader" if reader else "with a program of the system's")
	OS.set_environment("PATH", path)
	if not ok:
		return false
	app.open_page("play")
	await _wait(1.0)
	await _shot("play-update")
	var tool: Array = Releases.unpacker("a", "b")
	ok = await _install("Update", _new, "with " + (str(tool[0]).get_file() if not tool.is_empty() else "Godot's own reader"))
	_say("the older one is still there", (app.installs.list() as Array).size() == 2)
	await _wait(1.0)
	await _shot("play-updated")
	return ok


func _install(button: String, version: String, how: String) -> bool:
	var at := Time.get_ticks_msec()
	if not _press(button):
		_say("%s is installed" % version, false, "no button \"%s\"" % button)
		return false
	await _until(func() -> bool: return app.releases.job != null and int(app.releases.job.got) > 0 or not bool(app.releases.installing()), 60.0)
	await _shot("downloading-" + version)
	var unpacking := [Time.get_ticks_msec() if str(app.releases.step) != "Downloading" else 0]
	await _until(func() -> bool:
		if unpacking[0] == 0 and str(app.releases.step) == "Unpacking":
			unpacking[0] = Time.get_ticks_msec()
		return not bool(app.releases.installing()), INSTALL)
	var now: Dictionary = app.installs.current()
	var ok := str(now.get("version", "")) == version and bool(now.get("managed", false)) and str(app.releases.error) == ""
	_say("%s is installed and in use" % version, ok, "%s; %.0f s in all, %.0f s to unpack %s, at most %s of memory" % [str(app.releases.error) if not ok else str(now["dir"]),
		(Time.get_ticks_msec() - at) / 1000.0, (Time.get_ticks_msec() - int(unpacking[0])) / 1000.0, how, _memory()])
	return ok


## Where a new world of the version in use is made.
func _worlds_dir() -> String:
	var theirs := InPlace.factorios_dir() if bool(app.game.in_place()) else ""
	return theirs if theirs != "" else Paths.zenith_user_dir().path_join("saves")


func _world() -> void:
	_step = "a world"
	if not Args.has("--trial-game"):
		_say("Zenith plays a new world", null, "there is no Factorio, or no screen, in this run")
		return
	app.open_page("settings")
	await _wait(0.5)
	var page: Variant = app._pages["settings"][0]
	for id: String in page._entries:
		if str(page._entries[id]["type"]) == "preset":
			page._apply(page._entries[id], "low")
	for s: Array in [["graphics/window_mode", "windowed"], ["graphics/resolution", "960x540"], ["graphics/fps_cap", 30], ["sound/master", 0.0]]:
		if page._entries.has(s[0]):
			page._apply(page._entries[s[0]], s[1])
	# All shaders built ahead take over 13 GB without a graphics card; the world's own come as they are needed. Two parts of Zenith build ahead.
	app.config.set_value("game", "extra_args", "--mute --warm-shaders=off --pipe-warm-extra=off")
	var exe := str(app.installs.current()["exe"])
	# A released Godot program keeps the last few KB of its log to itself: "in the game" would stand in the file only much later.
	FileAccess.open(exe.get_base_dir().path_join("override.cfg"), FileAccess.WRITE).store_string("[application]\n\nrun/flush_stdout_on_print=true\n")
	FileAccess.set_unix_permissions(exe, 0x1A4)  # rw-r--r--, as after a program that forgets it
	var started := bool(await app.game.new_world(WORLD, "default", "12345"))
	_say("Zenith is started, though its right to run was taken away before", started and Game.may_run(int(FileAccess.get_unix_permissions(exe))), str(app.game._pid))
	if not started:
		return
	await _wait(8.0)
	_say("the launcher sees that it runs", bool(app.game.running()) and bool(app.zenith.locked))
	_say("a second one isn't started, and no setting is changed", not bool(app.game.start([])) and not bool(app.zenith.set_value("sound", "master", 0.5)))
	await _shot("while-zenith-runs")
	var file := _worlds_dir().path_join(WORLD + ".zip")
	var at := Time.get_ticks_msec()
	_say("the world is made", await _until(func() -> bool: return FileAccess.file_exists(file) or not bool(app.game.running()), IN_GAME) and FileAccess.file_exists(file), "after %.0f s" % ((Time.get_ticks_msec() - at) / 1000.0))
	var server := Paths.zenith_user_dir().path_join("server-data/factorio-current.log")
	_say("Factorio runs it", await _until(func() -> bool: return _text(server).contains("to(InGame)") or not bool(app.game.running()), IN_GAME) and _text(server).contains("to(InGame)"), "after %.0f s" % ((Time.get_ticks_msec() - at) / 1000.0))
	var log_file := Paths.zenith_logs_dir().path_join("godot.log")
	var shown := await _until(func() -> bool: return _text(log_file).contains("menu: in the game (") or not bool(app.game.running()), IN_GAME)
	_say("Zenith shows it", shown and _text(log_file).contains("menu: in the game ("), "after %.0f s; without a graphics card this may never come" % ((Time.get_ticks_msec() - at) / 1000.0))
	_say("Zenith is still running", bool(app.game.running()), "" if bool(app.game.running()) else "exit code %d" % int(app.game.last_code))
	_helper(["picture", _zenith(), _out.path_join("zenith.png")], "a picture of Zenith")
	if bool(app.game.running()):
		await _close_zenith("it closes, and the launcher sees that")
	await _own_end()
	app.open_page("worlds")
	await _wait(2.0)
	await _shot("worlds")


func _close_zenith(what: String) -> void:
	_ends.clear()
	_helper(["close", _zenith()], "Zenith's window is asked to close")
	var gone := await _until(func() -> bool: return not bool(app.game.running()), 120.0)
	_say(what, gone and not bool(app.zenith.locked) and _ends.size() == 1 and _ends[0] in [0, Game.NO_CODE], "told as %s, the system said %d" % [_ends, int(app.game.raw_code)])


## Zenith's program after everything is done, closed from its menu. Up to 0.3.3 its belt_sim library isn't marked to stay
## loaded, and the program can die of that at its end (signal 11). The mark is one bit: set in the installed library, the
## end has to be clean.
func _own_end() -> void:
	_step = "Zenith's own end"
	var library := str(app.installs.current()["dir"]).path_join("libbelt_sim.linux.template_release.x86_64.so")
	if not FileAccess.file_exists(library) or bool(app.game.running()):
		_say("its program ends cleanly", null, "Zenith still runs, or has no such library")
		return
	for marked: bool in [false, true]:
		var has := int(_ask(["marked", "0", library])[0]) == 0
		if has and not marked:
			continue  # a newer Zenith: once is enough
		if marked and not has:
			_helper(["mark", "0", library], "the library is marked to stay loaded")
		if not bool(app.game.start([])):
			_say("its program ends cleanly", false, "it wasn't started")
			return
		await _until(func() -> bool: return int(_ask(["window", _zenith()])[0]) == 0 or not bool(app.game.running()), 300.0)
		await _wait(20.0)
		await _close_zenith("closed from its menu, the launcher calls it no crash")
		var raw := int(app.game.raw_code)
		if raw == 9 and _text(Paths.zenith_logs_dir().path_join("godot.log")).contains("ended by exit_guard.gd"):
			_say("its program ends cleanly", null, "without a graphics card it takes longer than its own guard waits, which ended it (code 9)")
			return
		_say("its program ends cleanly" + (", its library marked to stay loaded" if marked else ""), raw == 0 if marked and raw != Game.NO_CODE else null if raw != 0 else true,
			"code %d%s" % [raw, "" if marked or raw == 0 else ", which this version is known for" if raw != Game.NO_CODE else ": it had started itself again, and nobody heard it"])


func _report() -> void:
	_step = "bug report"
	var zip := str(await app.bug_report.make({"what": "A trial", "expected": "", "how": "", "version": _new, "addons": ""}))
	_say("it is written", zip != "", str(app.bug_report.problem))
	if zip != "":
		DirAccess.copy_absolute(zip, _out.path_join("bug-report.zip"))
		print(str(app.bug_report.system_text()))
	app.open_page("report")
	await _wait(1.0)
	await _shot("report")


func _remove() -> void:
	_step = "removing a version"
	if OS.get_name() == "Windows":
		_say("%s is removed" % _old, null, "it would go into the recycle bin of whoever uses this computer")
		return
	var dir := str(app.config.library_dir()).path_join(_old)
	app.open_page("versions")
	await _wait(1.0)
	var pressed := _press("Remove, Zenith " + _old)
	await _until(func() -> bool: return bool(app.dialog_open()), 3.0)
	await _shot("remove")
	pressed = pressed and _press("Remove")
	_say("%s is removed" % _old, pressed and await _until(func() -> bool: return not DirAccess.dir_exists_absolute(dir) and (app.installs.list() as Array).size() == 1, 600.0), dir)


# --- pieces ----------------------------------------------------------------------------------------------------------

func _say(what: String, ok: Variant, detail := "") -> void:
	var file := _out.path_join("steps.jsonl")
	var f := FileAccess.open(file, FileAccess.READ_WRITE if FileAccess.file_exists(file) else FileAccess.WRITE)
	f.seek_end()
	f.store_line(JSON.stringify({"step": _step, "what": what, "ok": ok, "detail": detail}))


## Presses the visible button with this text or, for those that are there more than once, this name for a screen reader; in the question when one is open.
func _press(text: String) -> bool:
	var where: Node = app as Node
	if bool(app.dialog_open()):
		where = (app._dialogs as Node).get_child(-1)
	for n in where.find_children("*", "Button", true, false):
		var b := n as Button
		if text in [b.text, b.accessibility_name] and not b.disabled and b.is_visible_in_tree():
			b.pressed.emit()
			return true
	return false


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not bool(done.call()):
		if Time.get_ticks_msec() >= end:
			return false
		await get_tree().create_timer(0.2).timeout
	return true


func _drawn() -> bool:
	return DisplayServer.get_name() != "headless"


## Whether there is a picture with something on it.
func _shot(name: String) -> bool:
	if not _drawn():
		return false
	OS.low_processor_usage_mode = false  # else no frame is drawn while nothing changes
	await _wait(0.2)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	OS.low_processor_usage_mode = true
	var file := _out.path_join("pages").path_join(name + ".png")
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	image.save_png(file)
	image.resize(48, 30, Image.INTERPOLATE_BILINEAR)
	var seen := {}
	for y in image.get_height():
		for x in image.get_width():
			seen[image.get_pixel(x, y).to_rgba32()] = true
	return seen.size() > 20


func _text(file: String) -> String:
	return FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""


func _last_line(file: String) -> String:
	var lines := _text(file).strip_edges().split("\n")
	return lines[lines.size() - 1]


func _zenith() -> String:
	return str(app.game._pid if int(app.game._pid) > 0 else app.game._other)


func _helper(args: Array, what: String) -> void:
	var answer := _ask(args)
	_say(what, int(answer[0]) == 0, str(answer[1]))


## [the exit code, what it said] of linux_trial.py --helper.
func _ask(args: Array) -> Array:
	var output: Array = []
	var code := OS.execute(Args.value("--trial-python="), PackedStringArray([Args.value("--trial-tool="), "--helper"] + args), output, true)
	return [code, "".join(PackedStringArray(output)).strip_edges()]


## The most this program had in memory so far.
static func _memory() -> String:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ) if FileAccess.file_exists("/proc/self/status") else null
	while f != null and not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("VmHWM:"):
			return "%d MB" % (int(line) / 1024)
	return "an unknown amount"
