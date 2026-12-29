extends Node
## The launcher against a real Zenith and a real Factorio, as a player would use it: installs a Zenith download that is on
## this computer, changes settings, add-ons and model packs, makes a world, plays it again, follows a Zenith that starts
## itself again, plays one of Factorio's saves and does a safe start. Zenith opens on the screen (1920x1080, muted).
##
## Only launcher/tools/trial.py starts this: it gives every program here user folders of its own.

const Args := preload("res://scripts/core/args.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Releases := preload("res://scripts/core/releases.gd")
const MAIN := preload("res://scenes/main.tscn")

const WORLD := "Trial world"
const KEPT_ADDON := "cinematic-camera"

var VERSION := Args.value("--trial-version=")
var OLD := Args.value("--trial-old-version=")  # installed first, or ""

var app: Variant
var _root := Args.value("--trial-root=")
var _out := Args.value("--trial-out=")
var _python := Args.value("--trial-python=")
var _tool := Args.value("--trial-tool=")
var _passed := 0
var _failed := 0
var _watching := false  # a Zenith was started and not closed yet
var _unlocked := 0  # frames in which the launcher took it for closed meanwhile
var _ends := 0
var _given: Array = []  # [section, key, value] Zenith has to keep


func _ready() -> void:
	if _root == "" or not Paths.zenith_user_dir().begins_with(_root) or not Paths.default_library_dir().begins_with(_root):
		print("FAIL  start this with launcher/tools/trial.py: the user folders aren't the trial's own")
		get_tree().quit(2)
		return
	var w := get_window()
	w.unfocusable = true
	app = MAIN.instantiate()
	add_child(app as Node)
	w.content_scale_factor = 1.0
	w.min_size = Vector2i.ZERO
	w.size = Vector2i(1280, 800)
	w.position = Vector2i(-6000, -6000)
	app.game.ended.connect(func(_code: int) -> void: _ends += 1)
	await _all()
	print("%d passed, %d failed" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _process(_delta: float) -> void:
	if _watching and not (bool(app.zenith.locked) and bool(app.game.running())):
		_unlocked += 1


func _all() -> void:
	await _first_start()
	if not await _install():
		return
	await _settings()
	await _content()
	await _addon_settings()
	await _viewer()
	await _news()
	if "--trial-no-game" in OS.get_cmdline_user_args():
		await _other_version()
		return
	if not await _new_world():
		return
	await _play_again()
	await _factorios_save()
	await _safe_start()
	await _other_version()


# --- the steps -----------------------------------------------------------------------------------------------------

func _first_start() -> void:
	_step("first start")
	await _until(func() -> bool: return bool(app.dialog_open()), 5.0)
	await _shot("01-question")
	_check("it asks once about looking for updates", bool(app.dialog_open()) and _press("Only when I ask"))
	await _wait(0.5)
	_check("the answer is kept", str(app.config.get_value("network", "mode")) == "manual")
	_check("no version is installed", (app.installs.list() as Array).is_empty())
	await _until(func() -> bool: return str(app.factorio.exe()) != "", 15.0)
	_check("it finds Factorio (%s)" % str(app.factorio.version()), str(app.factorio.exe()) != "")
	await _shot("02-play-empty")


func _install() -> bool:
	if OLD != "":
		_step("install %s from the home page" % OLD)
		_offer([_release("old-", OLD)])
		await _wait(0.5)
		_check("Install can be pressed", _press("Install"))
		await _until(func() -> bool: return bool(app.releases.installing()), 5.0)
		await _shot("02a-installing")
		if not await _installed(OLD):
			return false
		await _shot("02b-installed")
	_step("%s %s from the home page" % ["update to" if OLD != "" else "install", VERSION])
	var jobs: Array = []
	app.net.job_started.connect(func(job: Object) -> void: jobs.append(job))
	_offer([_release("", VERSION)])
	await _wait(0.5)
	await _shot("03-offered")
	var button := "Update" if OLD != "" else "Install"
	_check("%s can be pressed" % button, _press(button))
	await _until(func() -> bool: return not jobs.is_empty() and int(jobs[0].got) > int(jobs[0].size) / 3, 60.0)
	if jobs.is_empty():
		_check("a download starts", false)
		return false
	await _shot("03a-downloading")
	_check("it can be cancelled", _press("Cancel"))
	await _until(func() -> bool: return not bool(app.releases.installing()), 10.0)
	_check("it says that the part is kept", str(app.releases.error) == Releases.STOPPED)
	_check("only what was installed is", str((app.installs.current() as Dictionary).get("version", "")) == OLD)
	await _wait(0.5)
	_check("%s can be pressed again" % button, _press(button))
	await _until(func() -> bool: return jobs.size() > 1 and str(jobs[1].state) == "running", 10.0)
	_check("it goes on where it stopped", jobs.size() > 1 and int(jobs[1].got) >= 32 * 1024 * 1024)
	if not await _installed(VERSION):
		return false
	await _shot("04-installed")
	if OLD != "":
		var old: Array = (app.installs.list() as Array).filter(func(i: Dictionary) -> bool: return str(i["version"]) == OLD)
		_check("%s is still there to go back to" % OLD, old.size() == 1 and DirAccess.dir_exists_absolute(str(old[0]["dir"])))
	return true


func _release(which: String, version: String) -> Dictionary:
	return {"tag_name": "v" + version, "name": "Zenith " + version, "body": "", "assets": [{
		"name": "Zenith-%s-%s.zip" % [version, Paths.platform()], "size": int(Args.value("--trial-%ssize=" % which)),
		"digest": "sha256:" + Args.value("--trial-%ssha256=" % which), "browser_download_url": Args.value("--trial-%surl=" % which)}]}


## What GitHub would say, and the launcher shows it on the home page.
func _offer(releases: Array) -> void:
	app.releases._list = Releases.parse(releases, Paths.platform())
	app.open_page("play")
	app.releases.changed.emit()


func _installed(version: String) -> bool:
	var at := Time.get_ticks_msec()
	await _until(func() -> bool: return not bool(app.releases.installing()), 420.0)
	var now: Dictionary = app.installs.current()
	var there := str(now.get("version", "")) == version and bool(now.get("managed", false)) and str(app.releases.error) == ""
	_check("%s is installed and in use, %.0f s later: %s" % [version, (Time.get_ticks_msec() - at) / 1000.0, str(app.releases.error)], there)
	await _wait(1.0)
	return there


func _settings() -> void:
	_step("settings")
	app.open_page("settings")
	await _wait(0.5)
	var page: Variant = app._pages["settings"][0]
	for s: Array in [["graphics/window_mode", "windowed"], ["graphics/resolution", "1920x1080"], ["graphics/fps_cap", 60], ["sound/master", 0.0]]:
		page._apply(page._entries[str(s[0])], s[1])
		var at := str(s[0]).split("/")
		_check("%s is set" % str(s[0]), page.Fields.same(app.zenith.get_value(at[0], at[1]), s[1]))
	app.config.set_value("game", "extra_args", "--mute")
	await _shot("05-settings")


## Every add-on that came with it off but one, and the packs that belong to a look.
func _content() -> void:
	_step("add-ons and model packs")
	app.open_page("addons")
	await _wait(1.0)
	var page: Variant = app._pages["addons"][0]
	var all: Array = app.addons.list()
	var came: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(app.installs.current()["dir"]).path_join("addons/bundled.json")))
	var ids := all.map(func(m: Dictionary) -> String: return str(m["id"]))
	var wanted: Array = (came as Dictionary).keys() if came is Dictionary else []
	ids.sort()
	wanted.sort()
	_check("it lists the add-ons that came with it (%d of %d)" % [ids.size(), wanted.size()], not wanted.is_empty() and ids == wanted)
	for m: Dictionary in all:
		if str(m["id"]) != KEPT_ADDON:
			page._on_switch(m, false)
			await _wait(0.1)
			while bool(app.dialog_open()):
				_press("Switch off")
				await _wait(0.1)
	await _wait(0.5)
	var on: Array = (app.addons.list() as Array).filter(func(m: Dictionary) -> bool: return bool(m["on"])).map(func(m: Dictionary) -> String: return str(m["id"]))
	_check("only %s is on" % KEPT_ADDON, on == [KEPT_ADDON])
	await _shot("06-addons")
	app.open_page("packs")
	await _wait(1.0)
	var packs: Array = app.packs.list()
	_check("it lists the model packs (%d)" % packs.size(), packs.any(func(p: Dictionary) -> bool: return str(p["name"]) == "Zenith"))
	for p: Dictionary in packs:
		if str(p["name"]).begins_with("Placeholders"):
			_check("Placeholders is switched off", str(app.packs.set_on(str(p["id"]), false)) == "")
	await _wait(0.5)
	await _shot("07-packs")


func _addon_settings() -> void:
	_step("an add-on's settings")
	app.open_page("addons")
	await _wait(1.0)
	var page: Variant = app._pages["addons"][0]
	page._open_options(app.addons.item(KEPT_ADDON))
	var view: Variant = page._options
	await _until(func() -> bool: return bool(view._whole) and not (view._rows as Array).is_empty(), 10.0)
	_check("its settings are there (%d)" % (view._rows as Array).size(), (view._rows as Array).size() > 40)
	var want := {"fov": 62.0, "dof_amount": 0.7, "letterbox": true, "rec_rate": 60}
	for row: Dictionary in view._rows:
		var def: Dictionary = row["entry"]["def"]
		var key := str(def["id"])
		if want.has(key):
			view._apply(row["entry"], want[key])
			_check("%s is set" % key, _same(app.zenith.get_value("addon_cinematic_camera", key), want[key]))
			_given.append(["addon_cinematic_camera", key, want[key]])
	_check("all of them were there", _given.size() == want.size())
	await _shot("07a-addon-settings")
	page._close_options()


func _viewer() -> void:
	_step("the model viewer")
	app.open_page("packs")
	await _wait(1.0)
	var page: Variant = app._pages["packs"][0]
	for what: Array in [["zip:Zenith.zip", "models", "electric-mining-drill"], ["zip:Zenith.zip", "models", "character"], ["builtin:fue5", "models", "stone-furnace"],
			["builtin:placeholders", "models", "assembling-machine-3"], ["builtin:wube3dp", "models", "big-biter"], ["builtin:placeholders", "models", "lab"], ["zip:Zenith.zip", "items", "iron-plate"],
			["builtin:factorio", "icons", "iron-plate"], ["builtin:factorio", "tiles", "grass-1"], ["builtin:placeholders", "tiles", "concrete"], ["builtin:factorio", "models", "lab"]]:
		var at := Time.get_ticks_msec()
		page.open_viewer(what[0], {"tab": what[1], "key": what[2]})
		var there := false
		var longest := 0
		while not there and Time.get_ticks_msec() - at < 20000:
			var t := Time.get_ticks_msec()
			await get_tree().process_frame
			longest = maxi(longest, Time.get_ticks_msec() - t)
			var v: Variant = page._viewer
			there = v != null and str(v._details.key) == str(what[2]) and not bool(v._details.view.busy)
		_check("%s of %s is shown after %d ms, longest frame %d ms" % [what[2], what[0], Time.get_ticks_msec() - at, longest], there)
		if str(what[1]) in ["icons", "tiles"]:  # a flat picture: there only when it was read
			await _until(func() -> bool: return _flat_pictures(page) > 0, 10.0)
			_check("%s of %s has its picture" % [what[2], what[0]], _flat_pictures(page) > 0)
		await _wait(1.0)
		await _shot("07b-viewer-%s-%s-%s" % [str(what[0]).get_slice(":", 1).get_basename(), what[1], str(what[2]).replace("/", "-")])
	var choices: Variant = page._viewer.choices
	_check("another pack's furnace is chosen", str(choices.choose("models", "stone-furnace", "builtin:fue5")) == "")
	_check("a pack's belt is switched off", str(choices.set_disabled("zip:Zenith.zip", "models", ["transport-belt"], true)) == "")
	for key: String in ["choices", "disabled"]:
		_given.append(["model_packs", key, app.zenith.get_value("model_packs", key)])
	page.close_viewer()


## How many pictures the viewer shows on a tab without a 3D view.
func _flat_pictures(page: Variant) -> int:
	var n := 0
	for r: Node in (page._viewer._details._pictures as Node).find_children("*", "TextureRect", true, false):
		n += int((r as TextureRect).texture != null)
	return n


## Without asking anybody: the videos the launcher came with, and what GitHub said at the install.
func _news() -> void:
	_step("news")
	app.open_page("news")
	await _wait(1.0)
	await _shot("07c-news")
	(app._pages["news"][0] as Variant)._show_kind("video")
	await _wait(0.5)
	await _shot("07d-news-videos")


func _kept_by_zenith() -> void:
	for g: Array in _given:
		var now: Variant = app.zenith.get_value(g[0], g[1])
		_check("Zenith kept %s %s" % [g[0], g[1]], _same(now, g[2]))


static func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and (is_equal_approx(a, b) if a is float else a == b)


## Where a new world of the version in use is made.
func _worlds_dir() -> String:
	var theirs := InPlace.factorios_dir() if bool(app.game.in_place()) else ""
	return theirs if theirs != "" else Paths.zenith_user_dir().path_join("saves")


func _new_world() -> bool:
	_step("new world")
	app.open_page("play")
	await _wait(0.3)
	_check("Zenith is started with a new world", _start(await app.game.new_world(WORLD, "default", "12345")))
	_check("a second one isn't started", not bool(app.game.start([])))
	_check("settings can't be changed while it runs", not bool(app.zenith.set_value("sound", "master", 0.5)))
	var there: bool = await _in_game("new", 420.0)
	_check("the world's file is where this Zenith makes new ones", FileAccess.file_exists(_worlds_dir().path_join(WORLD + ".zip")))
	await _shot("08-while-running")
	var said: String = await _close("new")
	_check("Zenith says it is in the game", said.contains("menu: in the game ("))
	_check("the add-on that is on was started", said.contains("addons: Cinematic camera"))
	_check("no other add-on was", _started(said) == 1)
	_kept_by_zenith()
	_say_profile(said)
	return there


## With the option that makes Zenith start itself again, as it does by itself after some updates.
func _play_again() -> void:
	_step("the world again, and Zenith starts itself again")
	app.config.set_value("game", "extra_args", "--mute --shader-refresh=force")
	app.open_page("worlds")
	await _wait(1.0)
	var all: Array = app.saves.list()
	_check("the world is in the list", all.any(func(s: Dictionary) -> bool: return str(s["path"]).get_file() == WORLD + ".zip"))
	await _shot("09-worlds")
	var path := _worlds_dir().path_join(WORLD + ".zip")
	_check("the world is started", _start(await app.game.play_save(path)))
	var first := int(app.game._pid)
	await _in_game("again", 420.0)
	_check("Zenith did start itself again", int(app.game._pid) <= 0 and int(app.game._other) > 0 and int(app.game._other) != first)
	var said: String = await _close("again")
	_check("Zenith says it is in the game", said.contains("menu: in the game ("))
	_check("nobody knows its exit code", int(app.game.last_code) == int(app.game.NO_CODE))
	app.config.set_value("game", "extra_args", "--mute")


func _factorios_save() -> void:
	_step("one of Factorio's saves, with another add-on")
	var theirs := OS.get_environment("APPDATA").replace("\\", "/").path_join("Factorio/saves/From Factorio.zip")
	DirAccess.make_dir_recursive_absolute(theirs.get_base_dir())
	DirAccess.copy_absolute(_worlds_dir().path_join(WORLD + ".zip"), theirs)
	var before := FileAccess.get_sha256(theirs)
	app.addons.set_on(KEPT_ADDON, false)
	app.addons.set_on("immersive-weather", true)
	app.open_page("worlds")
	await _wait(1.0)
	_check("it is in the list as Factorio's", (app.saves.list() as Array).any(func(s: Dictionary) -> bool: return Installs.same_path(str(s["path"]), theirs)))
	_check("it is started", _start(await app.game.play_save(theirs)))
	await _in_game("factorio", 300.0)
	var said: String = await _close("factorio")
	_check("Zenith says it is in the game", said.contains("menu: in the game ("))
	_check("this Zenith was given the save itself, or an older one a copy", FileAccess.file_exists(Paths.zenith_user_dir().path_join("saves/From Factorio.zip")) != bool(app.game.in_place()))
	_check("Factorio's own file is as it was", FileAccess.get_sha256(theirs) == before)
	_check("the add-on switched on was started", said.contains("addons: Immersive Weather"))
	_check("the one switched off wasn't", not said.contains("addons: Cinematic camera"))


func _safe_start() -> void:
	_step("safe start")
	_check("it is started", _start(app.game.safe_start()))
	await _wait(25.0)
	_picture("safe")
	var said: String = await _close("safe")
	_check("no add-on was started", said != "" and _started(said) == 0)
	_say_profile(said)
	var kept: Array = (app.addons.list() as Array).filter(func(m: Dictionary) -> bool: return bool(m["on"]))
	_check("the add-on is still on for the next start", kept.size() == 1)


## A folder with another version in it, only looked at.
func _other_version() -> void:
	var other := Args.value("--trial-other=")
	if other == "":
		return
	_step("a folder the player has already")
	_check("it can be added", str(app.installs.add_folder(other)) == "")
	_check("it isn't the launcher's to remove", (app.installs.list() as Array).any(func(i: Dictionary) -> bool: return Installs.same_path(str(i["dir"]), other) and not bool(i["managed"])))
	app.open_page("versions")
	await _wait(1.5)
	await _shot("10-two-versions")
	app.installs.forget(other)
	_check("it can be taken off the list, and the folder stays", (app.installs.list() as Array).size() == (1 if OLD == "" else 2) and DirAccess.dir_exists_absolute(other))


# --- Zenith --------------------------------------------------------------------------------------------------------

func _start(ok: Variant) -> bool:
	_ends = 0
	_unlocked = 0
	_watching = bool(ok)
	return bool(ok)


## Until Factorio's log says that the game runs and Zenith's that it shows it. Zenith writes its log in pieces, so its
## line may only be there once it closed: a while after Factorio's then.
func _in_game(name: String, seconds: float) -> bool:
	var at := Time.get_ticks_msec()
	var server := Paths.zenith_user_dir().path_join("server-data/factorio-current.log")
	var since := int(Time.get_unix_time_from_system()) - 2
	var up := func() -> bool: return not bool(app.game.running()) or (FileAccess.file_exists(server) \
		and int(FileAccess.get_modified_time(server)) >= since and FileAccess.get_file_as_string(server).contains("to(InGame)"))
	await _until(up, seconds)
	var there := bool(app.game.running()) and FileAccess.file_exists(server) and FileAccess.get_file_as_string(server).contains("to(InGame)")
	_check("%s: the game runs after %.0f s" % [name, (Time.get_ticks_msec() - at) / 1000.0], there)
	if there:
		await _until(func() -> bool: return _log().contains("menu: in the game ("), 90.0)
		await _wait(12.0)
		_picture(name)
	return there


## Closes Zenith's window as the X does; its whole log, which is then moved away so that the next start's is a new one.
func _close(name: String) -> String:
	_check("%s: the launcher never took Zenith for closed (%d frames)" % [name, _unlocked], _unlocked == 0 and _ends == 0)
	_watching = false
	var pid := int(app.game._pid) if int(app.game._pid) > 0 else int(app.game._other)
	var ending := _root.path_join("ending-%s.txt" % name)
	OS.create_process(_python, PackedStringArray([_tool, "--helper", _root, "ending", str(pid), ending]))
	await _until(func() -> bool: return FileAccess.file_exists(ending), 15.0)
	var at := Time.get_ticks_msec()
	_check("%s: the window is asked to close" % name, _helper(["close", str(pid)]))
	await _until(func() -> bool: return not bool(app.game.running()), 90.0)
	_check("%s: it closed after %.0f s, and the launcher knows" % [name, (Time.get_ticks_msec() - at) / 1000.0],
		not bool(app.game.running()) and not bool(app.zenith.locked) and _ends == 1)
	await _wait(3.0)
	var code := FileAccess.get_file_as_string(ending) if FileAccess.file_exists(ending) else "unknown"
	_check("%s: Zenith ended by itself, exit code %s (the launcher says %d)" % [name, code, int(app.game.last_code)], code == "0")
	var said := _log()
	for f in DirAccess.get_files_at(Paths.zenith_logs_dir()):
		DirAccess.rename_absolute(Paths.zenith_logs_dir().path_join(f), _out.path_join("zenith-%s-%s" % [name, f]))
	return said


func _log() -> String:
	var file := Paths.zenith_logs_dir().path_join("godot.log")
	return FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""


## How many add-ons Zenith's log says were started.
func _started(said: String) -> int:
	var n := 0
	for line in said.split("\n"):
		n += int(line.begins_with("addons: ") and line.contains(" started ("))
	return n


func _say_profile(said: String) -> void:
	for line in said.split("\n"):
		if line.begins_with("[profile]"):
			print("      ", line.strip_edges())


func _picture(name: String) -> void:
	var pid := int(app.game._pid) if int(app.game._pid) > 0 else int(app.game._other)
	_check("%s: a picture of Zenith's window" % name, _helper(["picture", str(pid), _out.path_join("zenith-%s.png" % name)]))


func _helper(args: Array) -> bool:
	var output: Array = []
	var code := OS.execute(_python, PackedStringArray([_tool, "--helper", _root] + args), output, true)
	if code != 0:
		print("      ", "".join(PackedStringArray(output)).strip_edges())
	return code == 0


# --- pieces --------------------------------------------------------------------------------------------------------

func _step(name: String) -> void:
	print("\n== %s (%.0f s)" % [name, Time.get_ticks_msec() / 1000.0])


func _check(what: String, ok: bool) -> void:
	print("ok    " if ok else "FAIL  ", what)
	if ok:
		_passed += 1
	else:
		_failed += 1


## Presses the visible button with this text, in the question when one is open.
func _press(text: String) -> bool:
	var where: Node = app as Node
	if bool(app.dialog_open()):
		where = (app._dialogs as Node).get_child(-1)
	for n in where.find_children("*", "Button", true, false):
		var b := n as Button
		if b.text == text and not b.disabled and b.is_visible_in_tree():
			b.pressed.emit()
			return true
	return false


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end and not bool(done.call()):
		await get_tree().create_timer(0.1).timeout


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return  # nothing is drawn there
	OS.low_processor_usage_mode = false  # else no frame is drawn, and none waited for ends, while nothing changes
	await _wait(0.3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join("launcher-%s.png" % name))
	OS.low_processor_usage_mode = true  # as the launcher runs beside the game
