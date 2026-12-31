extends SceneTree
## The launcher's core, headless and offline:
##   <godot> --headless --audio-driver Dummy --path launcher/app --log-file <file> -s res://tests/core_test.gd -- --offline
##     --scratch=<dir> --zenith-user-dir=<dir>/zenith --library-dir=<dir>/library --cache-dir=<dir>/cache --config=<dir>/launcher.cfg
## Everything it writes is in the scratch folder, which it empties first. net.download isn't covered here (it needs a server).

const Args := preload("res://scripts/core/args.gd")
const Config := preload("res://scripts/core/config.gd")
const Factorio := preload("res://scripts/core/factorio.gd")
const Game := preload("res://scripts/core/game.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Net := preload("res://scripts/core/net.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Content := preload("res://scripts/core/content.gd")
const Releases := preload("res://scripts/core/releases.gd")
const Saves := preload("res://scripts/core/saves.gd")
const Fields := preload("res://scripts/ui/fields.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")


## What main.gd is to the parts.
class App extends Node:
	var config: RefCounted
	var zenith: RefCounted
	var net: Node
	var factorio: RefCounted
	var installs: RefCounted
	var releases: RefCounted
	var saves: RefCounted
	var game: Node
	var said := ""

	func toast(text: String, _kind := "") -> void:
		said = text


## Counts the errors in scripts: one that stops a page half way shows nowhere else.
class Errors extends Logger:
	var mutex := Mutex.new()
	var seen: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, type: int, _traces: Array[ScriptBacktrace]) -> void:
		if type == ERROR_TYPE_SCRIPT:
			mutex.lock()
			seen.append("%s:%d %s: %s" % [file.get_file(), line, function, rationale if rationale != "" else code])
			mutex.unlock()


var _errors := Errors.new()
var _passed := 0
var _failed := 0
var _scratch := ""
var _app: App


func check(ok: bool, what: String) -> void:
	_passed += int(ok)
	_failed += int(not ok)
	print(("ok    " if ok else "FAIL  ") + what)


func _initialize() -> void:
	_run.call_deferred()


## A page that is closed while a worker still reads for it.
func _gone_meanwhile() -> void:
	var page := Node.new()
	root.add_child(page)
	var got: Array = []
	var wait := func() -> void:
		got.append(await Content.off_thread(page, func() -> Variant:
			OS.delay_msec(120)
			return 7))
	wait.call()
	await process_frame
	page.free()
	var until := Time.get_ticks_msec() + 20000
	while got.is_empty() and Time.get_ticks_msec() < until:
		await process_frame
	check(got == [7], "a page that is gone before a worker is done with its work: %s" % [got])


func _run() -> void:
	OS.add_logger(_errors)
	_scratch = Args.value("--scratch=").replace("\\", "/").trim_suffix("/")
	for flag: String in ["--zenith-user-dir=", "--library-dir=", "--cache-dir=", "--config="]:
		if _scratch.length() < 8 or not Args.value(flag).replace("\\", "/").begins_with(_scratch + "/"):
			print("FAIL  every folder must be in --scratch=<dir>: " + flag)
			quit(1)
			return
	for old: String in ["zenith", "cache", "appdata", "work"]:
		Releases._delete_tree(_scratch.path_join(old))
	Releases._delete_tree(Paths.default_library_dir())
	DirAccess.remove_absolute(Paths.config_file())
	OS.set_environment("APPDATA", _scratch.path_join("appdata"))  # the made-up Factorio saves
	OS.set_environment("HOME", _scratch.path_join("appdata"))
	_make_app()
	_versions()
	_parse_releases()
	await _updates()
	_zip_names()
	await _unpack_and_finish()
	_dlss_comes_along()
	await _from_an_older_one()
	_arguments()
	_names()
	await _factorio()
	await _saves()
	await _played_last()
	_zenith_settings()
	_client_settings()
	await _running()
	await _all_pages()
	await _gone_meanwhile()
	check(_errors.seen.is_empty(), "no script stopped with an error %s" % [_errors.seen])
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _make_app() -> void:
	_app = App.new()
	root.add_child(_app)
	_app.config = Config.new()
	_app.zenith = ZenithSettings.new()
	_app.net = Net.new()
	_app.net.set("config", _app.config)
	_app.add_child(_app.net)
	_app.factorio = Factorio.new()
	_app.installs = Installs.new()
	_app.releases = Releases.new()
	_app.saves = Saves.new()
	_app.game = Game.new()
	_app.add_child(_app.game)
	for part: Object in [_app.factorio, _app.installs, _app.releases, _app.saves, _app.game]:
		part.call("setup", _app)


static func _write(path: String, text := "x") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## A folder that looks like an installed Zenith; `ours`: the launcher installed it.
static func _fake_zenith(dir: String, version: String, channel := "public", ours := true) -> void:
	if ours:
		_write(dir.path_join(Installs.MARKER))
	_write(dir.path_join(Paths.program_name()), "")
	_write(dir.path_join("BUILD.json"), JSON.stringify({"version": version, "channel": channel, "addons": []}))


static func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name: String in files:
		z.start_file(name)
		z.write_file(str(files[name]).to_utf8_buffer())
		z.close_file()
	z.close()


# --- versions and releases -----------------------------------------------------------------------------------------

func _versions() -> void:
	for pair: Array in [["0.3.10", "0.3.9"], ["0.4.0", "0.3.99"], ["1.0", "0.9.9"], ["0.4.0", "0.4.0-rc1"], ["0.4.0-rc2", "0.4.0-rc1"], ["0.3.3.1", "0.3.3"], ["0.1", "unknown"]]:
		check(Installs.newer(pair[0], pair[1]) and not Installs.newer(pair[1], pair[0]), "%s is newer than %s" % pair)
	check(not Installs.newer("0.3.3", "v0.3.3"), "a version isn't newer than itself")
	check(Installs.version_in("Zenith-0.3.3-windows") == "0.3.3", "the version in a folder's name")


func _parse_releases() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/releases.json"))
	var list := Releases.parse(data, "windows")
	var versions := list.map(func(r: Dictionary) -> String: return str(r["version"]))
	check(versions == ["0.4.0-rc1", "0.3.10", "0.3.9", "0.3.1"], "drafts and other tags are left out, newest first: %s" % [versions])
	var r: Dictionary = list[1]
	check(r["asset"]["name"] == "Zenith-0.3.10-windows.zip" and int(r["asset"]["size"]) == 950000000 and r["asset"]["sha256"] == "ab".repeat(32), "the download for this system with its size and SHA-256")
	check(int(r["published"]) == int(Time.get_unix_time_from_datetime_string("2026-12-20T10:00:00")), "the time it came out")
	check(bool(list[0]["prerelease"]) and not bool(r["prerelease"]), "test versions are marked")
	check(str(list[2]["title"]) == "Zenith 0.3.9" and str(list[2]["notes"]) == "", "a release without a name or notes")
	check(str(list[3]["asset"]["sha256"]) == "", "a file without a digest has no SHA-256")
	check((Releases.parse(data, "linux")[2]["asset"] as Dictionary).is_empty(), "no download for another system")
	check(Releases.parse({"message": "rate limit"}, "windows").is_empty() and Releases.parse(null, "windows").is_empty(), "an answer that isn't a list gives none")
	# Zenith's releases carry the newest launcher's zips too, whatever its number: never taken for the game.
	var carries := func(version: String, launcher: String, systems: Array) -> Dictionary:
		var assets: Array = systems.map(func(s: String) -> Dictionary: return {"name": "Zenith-Launcher-%s-%s.zip" % [launcher, s], "size": 45, "digest": "sha256:" + "cd".repeat(32), "browser_download_url": "https://x/launcher"})
		return {"tag_name": "v" + version, "assets": assets + [{"name": "Zenith-%s-windows.zip" % version, "size": 9, "digest": "sha256:" + "ab".repeat(32), "browser_download_url": "https://x/game"}] + assets}
	for launcher: String in ["0.3.4", "0.3.1", "0.9.0"]:
		var game: Array = Releases.parse([carries.call("0.3.4", launcher, ["windows", "linux"])], "windows")
		check(game.size() == 1 and str(game[0]["version"]) == "0.3.4" and str(game[0]["asset"]["name"]) == "Zenith-0.3.4-windows.zip" and str(game[0]["asset"]["url"]) == "https://x/game", "Zenith's download is Zenith's, with launcher %s beside it" % launcher)
		check((Releases.parse([carries.call("0.3.4", launcher, ["windows", "linux"])], "linux")[0]["asset"] as Dictionary).is_empty(), "and where only the launcher is there for this system, there is none")
	var page := Releases.LAUNCHER_PAGE
	var one := func(tag: String, systems: Array, more := {}) -> Dictionary:
		var assets: Array = systems.map(func(s: String) -> Dictionary:
			var name := "Zenith-Launcher-%s-%s.zip" % [tag.trim_prefix("v"), s]
			return {"name": name, "size": 45, "digest": "sha256:" + "ab".repeat(32), "browser_download_url": page + "download/" + tag + "/" + name})
		var release := {"tag_name": tag, "html_url": page + "tag/" + tag, "body": "New", "assets": assets}
		release.merge(more, true)
		return release
	var both := ["windows", "linux"]
	var launchers: Array = [one.call("launcher-v9.9.9", both), one.call("v0.3.9", both), one.call("v0.3.10", ["windows"]), one.call("v0.4.0", both, {"draft": true}),
		one.call("v0.4.1", both, {"prerelease": true}), one.call("v0.5.0", []), one.call("v0.6", both), one.call("v0.7.0-rc1", both),
		one.call("v0.8.0", both, {"html_url": "https://github.com/Zenith-3D-Team/Zenith/releases/tag/v0.8.0"}), one.call("v0.9.0", both, {"assets": null}), 7, null]
	var found := Releases.parse_launcher(launchers, "windows")
	check(found["version"] == "0.3.10" and found["url"] == page + "tag/v0.3.10" and found["notes"] == "New" and found["asset"]["name"] == "Zenith-Launcher-0.3.10-windows.zip" and int(found["asset"]["size"]) == 45, "the newest finished launcher, by its number")
	check(str(Releases.parse_launcher(launchers, "linux").get("version", "")) == "0.3.9", "and the newest that this system has a download of")
	check(Releases.parse_launcher(null, "windows").is_empty() and Releases.parse_launcher({"message": "x"}, "windows").is_empty() and Releases.parse_launcher(data, "windows").is_empty(), "none when there is none")
	for wrong: Dictionary in [{"browser_download_url": "https://github.com/Zenith-3D-Team/Zenith/releases/download/v0.3.9/Zenith-Launcher-0.3.9-windows.zip"}, {"digest": null}, {"digest": "sha256:ab"}, {"size": 0}]:
		var release: Dictionary = one.call("v0.3.9", ["windows"])
		(release["assets"][0] as Dictionary).merge(wrong, true)
		check((Releases.parse_launcher([release], "windows")["asset"] as Dictionary).is_empty(), "nothing to update with, only the page: %s" % [wrong])
	var first: Dictionary = Releases.parse_launcher([one.call("v0.3.0", both), one.call("v1.0.0", both), one.call("v0.10.9", both)], "windows")
	check(first["version"] == "1.0.0" and first["asset"]["name"] == "Zenith-Launcher-1.0.0-windows.zip", "1.0.0 is the newest beside the versions before it")
	var plain: Dictionary = one.call("v1.0.0", both)  # beside the zips for new players, whose names have no number
	for system: String in both:
		(plain["assets"] as Array).push_front({"name": "Zenith-Launcher-%s.zip" % system, "size": 45, "digest": "sha256:" + "ef".repeat(32), "browser_download_url": page + "download/v1.0.0/Zenith-Launcher-%s.zip" % system})
	for system: String in both:
		check(str(Releases.parse_launcher([plain], system)["asset"]["name"]) == "Zenith-Launcher-1.0.0-%s.zip" % system, "the zip without a number is never taken for an update: " + system)
	for before: String in ["0.1.0", "0.2.0", "0.2.9", "0.3.0", "0.10.9"]:
		check(Content.compare_versions("1.0.0", before) > 0 and Content.compare_versions(before, "1.0.0") < 0, "launcher %s is offered 1.0.0, and 1.0.0 isn't offered it" % before)
	check(Content.compare_versions("1.0.0", "1.0.0") == 0 and Content.compare_versions("1.0.1", "1.0.0") > 0, "1.0.0 isn't offered itself, but 1.0.1")
	check(Releases.LAUNCHER_URL.contains("/repos/Zenith-3D-Team/Zenith-Launcher/") and not Releases.URL.contains("Launcher"), "each is asked for in its own repository")
	check(Releases.parse([one.call("launcher-v0.3.9", both)], "windows").is_empty(), "a launcher isn't a Zenith to install")
	var odd: Array = [null, "no", [], {}, 1].map(func(v: Variant) -> Dictionary: return one.call("v0.2.0", both, {"draft": v, "prerelease": v}))
	check(str(Releases.parse_launcher(odd + [one.call("v0.3.0", both)], "windows").get("version", "")) == "0.3.0" and Releases.parse([null, 7, "no"] + data, "windows").size() == list.size(),
		"one odd entry doesn't take the others along")
	_app.releases.set("_list", list)


func _updates() -> void:
	var library := str(_app.config.call("library_dir"))
	check((_app.releases.call("update") as Dictionary).is_empty() and (_app.installs.call("current") as Dictionary).is_empty(), "nothing installed: no update, no current version")
	check(str(_app.releases.call("newest")["version"]) == "0.3.10", "the newest release isn't the test version")
	_fake_zenith(library.path_join("0.3.9"), "0.3.9")
	_fake_zenith(library.path_join(".partial-0.3.10"), "0.3.10")
	_write(library.path_join("notes/readme.txt"))
	_app.installs.call("rescan")
	check((_app.installs.call("list") as Array).size() == 1, "an unfinished install and other folders aren't versions")
	check(str(_app.releases.call("update")["version"]) == "0.3.10", "an update when it is newer than what is installed")
	var own := _scratch.path_join("work/mine/Zenith-0.3.10-windows")
	_fake_zenith(own, "0.3.10", "dev", false)
	check(str(_app.installs.call("add_folder", _scratch.path_join("work/mine"))) == "", "a folder is added, the program one folder down")
	check((_app.releases.call("update") as Dictionary).is_empty(), "no update when the newest is installed somewhere")
	var current: Dictionary = _app.installs.call("current")
	check(str(current["version"]) == "0.3.10" and not bool(current["managed"]) and str(current["channel"]) == "dev", "the newest is used when none was chosen")
	_app.installs.call("select", library.path_join("0.3.9"))
	check(str(_app.installs.call("current")["version"]) == "0.3.9", "an older one can be chosen")
	check(str(_app.releases.call("update").get("version", "")) == "0.3.10", "with an older one in use the newer one is one, installed or not")
	_app.config.call("set_value", "versions", "noticed", "")
	check(bool(_app.releases.call("unnoticed")), "which nobody has set aside")
	_app.releases.call("notice")
	check(not bool(_app.releases.call("unnoticed")) and str(_app.config.call("get_value", "versions", "noticed")) == "0.3.10", "until they do")
	_app.config.call("set_value", "versions", "noticed", "0.3.9")
	check(bool(_app.releases.call("unnoticed")), "and a still newer one is news again")
	_app.releases.set("_answer", "no connection")
	check((_app.releases.call("update") as Dictionary).is_empty(), "nothing is said while GitHub can't be reached")
	_app.releases.set("_answer", "")
	check(str(_app.installs.call("add_folder", own)) != "" and str(_app.installs.call("add_folder", _scratch.path_join("work"))) != "", "the same folder twice, or one without Zenith, is refused")
	check(str(await _app.installs.call("remove", own)) != "" and FileAccess.file_exists(own.path_join("BUILD.json")), "a folder of the player's isn't removed")
	var unpacked := library.path_join("my own 0.2.2")
	_fake_zenith(unpacked, "0.2.2", "public", false)
	_app.installs.call("rescan")
	check((_app.installs.call("list") as Array).any(func(i: Dictionary) -> bool: return str(i["version"]) == "0.2.2" and not bool(i["managed"])) \
		and str(await _app.installs.call("remove", unpacked)) != "" and DirAccess.dir_exists_absolute(unpacked), "nor one the player unpacked into the library")
	Releases._delete_tree(unpacked)
	var worlds := library.path_join("0.2.1")
	_fake_zenith(worlds, "0.2.1")
	_write(worlds.path_join("server/saves/old/world.zip"))
	_app.installs.call("rescan")
	check(str(await _app.installs.call("remove", worlds)).contains("worlds") and FileAccess.file_exists(worlds.path_join("server/saves/old/world.zip")), "a version with worlds in it isn't removed")
	DirAccess.remove_absolute(worlds.path_join("server/saves/old/world.zip"))
	_write(worlds.path_join("mine/level.txt"))
	_app.zenith.call("set_value", "factorio", "server_data", worlds.path_join("mine"))
	check(str(await _app.installs.call("remove", worlds)).contains("settings") and DirAccess.dir_exists_absolute(worlds), "nor one that has Zenith's server data")
	_app.zenith.call("reset_value", "factorio", "server_data")
	Releases._delete_tree(worlds)
	_app.installs.call("rescan")
	_app.installs.call("forget", own)
	check((_app.installs.call("list") as Array).size() == 1 and DirAccess.dir_exists_absolute(own), "taking it off the list leaves the folder")
	_fake_zenith(unpacked, "0.2.2", "public", false)
	_app.installs.call("rescan")
	_app.installs.call("forget", unpacked)
	_app.installs.call("rescan")
	check((_app.installs.call("list") as Array).size() == 1 and DirAccess.dir_exists_absolute(unpacked), "one the player unpacked into the library goes off it too")
	check(str(_app.installs.call("add_folder", unpacked)) == "" and (_app.installs.call("list") as Array).size() == 2, "and comes back when its folder is added")
	_app.installs.call("forget", unpacked)
	_write(unpacked.path_join(Installs.MARKER))
	_app.installs.call("rescan")
	check((_app.installs.call("list") as Array).size() == 2, "a version installed there by the launcher is listed again")
	Releases._delete_tree(unpacked)
	_app.installs.call("rescan")


# --- installing ----------------------------------------------------------------------------------------------------

func _zip_names() -> void:
	for bad: String in ["../x", "a/../../x", "/etc/x", "C:/x", "C:x", "a\\..\\x", "\\\\pc\\x", ""]:
		check(not Releases.name_ok(bad), "a zip may not have \"%s\"" % bad)
	check(Releases.name_ok("Zenith-0.3.3/models/a..b.glb"), "dots in a name are fine")
	var program := Paths.program_name()
	var slip := _scratch.path_join("work/slip.zip")
	_zip(slip, {"Zenith-1/" + program: "", "Zenith-1/../../evil.txt": "x"})
	check(Releases.zip_problem(slip).contains("outside"), "a zip with a file outside its folder is refused")
	var other := _scratch.path_join("work/other.zip")
	_zip(other, {"readme.txt": "x"})
	check(Releases.zip_problem(other) != "", "a zip without Zenith is refused")
	_write(_scratch.path_join("work/broken.zip"), "not a zip")
	check(Releases.zip_problem(_scratch.path_join("work/broken.zip")) != "", "a file that isn't a zip is refused")


## NVIDIA's three files come along when the player added them, never those that came with Zenith 0.3.2 and 0.3.3.
func _dlss_comes_along() -> void:
	var sum := "0".repeat(64)
	var old := "# Zenith's self-built Streamline. sha256  file\r\n%s  sl.interposer.dll\r\n%s  sl.common.dll\r\n%s  sl.dlss.dll\r\n" % [sum, sum, sum]
	var now := "# Zenith's self-built Streamline interposer. sha256  file\r\n%s  sl.interposer.dll\r\n" % sum
	var all := ["nvngx_dlss.dll", "sl.common.dll", "sl.dlss.dll", "nvngx_dlss.license.txt"]  # (and their licence)
	var cases := [
		["0.3.3 with the one file added", old, all, ["nvngx_dlss.dll", "nvngx_dlss.license.txt"]],
		["0.3.3 with none added", old, ["sl.common.dll", "sl.dlss.dll"], []],
		["0.3.4 with all three", now, all, all],
		["0.3.4 with none", now, [], []],
	]
	for i in cases.size():
		var c: Array = cases[i]
		var was := _scratch.path_join("dlss/%d/was" % i)
		var to := _scratch.path_join("dlss/%d/to" % i)
		for f: String in ["sl.interposer.dll"] + (c[2] as Array):
			_write(was.path_join("vendor/nvidia").path_join(f), "from the old one")
		_write(was.path_join("vendor/nvidia/zenith-sl-manifest.txt"), c[1])
		_write(to.path_join("vendor/nvidia/sl.interposer.dll"), "new")
		_write(to.path_join("vendor/nvidia/zenith-sl-manifest.txt"), "new")
		var brought: Array = []
		var why := Releases.carry_over(was, to, "", brought)
		var there := Array(DirAccess.get_files_at(to.path_join("vendor/nvidia")))
		there.sort()
		var wanted: Array = ["sl.interposer.dll", "zenith-sl-manifest.txt"] + (c[3] as Array)
		wanted.sort()
		check(why == "" and there == wanted and brought == c[3], "DLSS's files from %s %s" % [c[0], [why, there, brought]])
		check(FileAccess.get_file_as_string(to.path_join("vendor/nvidia/sl.interposer.dll")) == "new" and FileAccess.get_file_as_string(to.path_join("vendor/nvidia/zenith-sl-manifest.txt")) == "new", "Zenith's own there stay the new ones (%s)" % c[0])
	var had := _scratch.path_join("dlss/2/had")
	_write(had.path_join("vendor/nvidia/sl.common.dll"), "its own")
	Releases.carry_over(_scratch.path_join("dlss/2/was"), had)
	check(FileAccess.get_file_as_string(had.path_join("vendor/nvidia/sl.common.dll")) == "its own" and FileAccess.file_exists(had.path_join("vendor/nvidia/sl.dlss.dll")), "one that the new version has already isn't replaced")


func _unpack_and_finish() -> void:
	var program := Paths.program_name()
	var library := str(_app.config.call("library_dir"))
	var zip := _scratch.path_join("work/good.zip")
	_zip(zip, {"Zenith-0.3.10-windows/" + program: "program", "Zenith-0.3.10-windows/BUILD.json": "{\"version\": \"0.3.10\"}",
		"Zenith-0.3.10-windows/models/Zenith.zip": "new pack", "Zenith-0.3.10-windows/models/README.txt": "new readme",
		"Zenith-0.3.10-windows/addons/bundled.json": "{\"weather\": false}", "Zenith-0.3.10-windows/addons/weather_1.1.zip": "weather"})
	var was := library.path_join("0.3.9")
	_write(was.path_join("vendor/nvidia/nvngx_dlss.dll"), "dlss")
	_write(was.path_join("models/Zenith.zip"), "old pack")
	_write(was.path_join("models/README.txt"), "old readme")
	_write(was.path_join("models/Mine.zip"), "mine")
	_write(was.path_join("models/Cozy.zip"), "came with 0.3.3")
	_write(was.path_join("models/GrimIndustrial.zip"), "came with 0.3.3")
	_write(was.path_join("models/loose/a.glb"), "glb")
	_write(was.path_join("addons/bundled.json"), "{\"weather\": true, \"old_one\": false, \"cozy-shaders\": true}")
	for a: String in ["weather_1.0.zip", "old_one_1.0.zip", "mine_2.0.zip", "cozy-shaders_0.7.0.zip", "folder_addon/addon.json", "weather/addon.json"]:
		_write(was.path_join("addons").path_join(a), "add-on")
	for how: String in ["tool", "reader"]:
		var partial := library.path_join(".partial-0.3.10")
		var target := library.path_join("0.3.10-" + how)
		var why := str(await _app.releases.call("_unpack", zip, partial)) if how == "tool" else Releases.unpack_here(zip, partial)
		check(why == "", "unpacks (%s) %s" % [how, why])
		why = Releases.finish(partial, target, was)
		check(why == "" and FileAccess.get_file_as_string(target.path_join(program)) == "program", "the version is in its folder (%s) %s" % [how, why])
		check(FileAccess.get_file_as_string(target.path_join("vendor/nvidia/nvngx_dlss.dll")) == "dlss" and FileAccess.get_file_as_string(target.path_join("models/Mine.zip")) == "mine"
			and FileAccess.get_file_as_string(target.path_join("models/loose/a.glb")) == "glb", "what the player added comes along (%s)" % how)
		check(FileAccess.get_file_as_string(target.path_join("models/Zenith.zip")) == "new pack" and FileAccess.get_file_as_string(target.path_join("models/README.txt")) == "new readme", "what the download has isn't replaced (%s)" % how)
		check(not FileAccess.file_exists(target.path_join("models/Cozy.zip")) and not FileAccess.file_exists(target.path_join("models/GrimIndustrial.zip")), "an older download's look packs aren't taken over as the player's (%s)" % how)
		var addons := Array(DirAccess.get_files_at(target.path_join("addons"))) + Array(DirAccess.get_directories_at(target.path_join("addons")))
		addons.sort()
		check(addons == ["bundled.json", "folder_addon", "mine_2.0.zip", "weather_1.1.zip"] and FileAccess.get_file_as_string(target.path_join("addons/bundled.json")).contains("false"), "the player's add-ons come along, the old bundled ones don't (%s) %s" % [how, addons])
		check(bool(Installs.read(target, true).get("managed", false)) and FileAccess.file_exists(target.path_join(Installs.MARKER)), "it is marked as the launcher's (%s)" % how)
		check(FileAccess.file_exists(was.path_join("models/Mine.zip")) and FileAccess.file_exists(was.path_join("vendor/nvidia/nvngx_dlss.dll")), "the old version keeps its own (%s)" % how)
		Releases.delete_partial(partial)
		check(not DirAccess.dir_exists_absolute(partial), "nothing unfinished is left (%s)" % how)
	# Of the three looks that left the download, only the one in use in Settings > Graphics > Look comes along.
	var three := library.path_join("0.3.7")
	var settings_were := FileAccess.get_file_as_string(Paths.zenith_settings_file()) if FileAccess.file_exists(Paths.zenith_settings_file()) else ""
	var had_settings := FileAccess.file_exists(Paths.zenith_settings_file())
	var zenith_was: RefCounted = _app.zenith
	_write(three.path_join("addons/bundled.json"), "{\"cozy-shaders\": true, \"grim-industrial\": true, \"cell-shaded-shaders\": true}")
	for a: String in ["cozy-shaders_0.7.0.zip", "grim-industrial_0.1.0.zip", "cell-shaded-shaders_0.1.0.zip"]:
		_write(three.path_join("addons").path_join(a), "look")
	for case: Array in [["cozy-shaders/pastel", null, "cozy-shaders_0.7.0.zip"], ["cell-shaded-shaders/ink", true, "cell-shaded-shaders_0.1.0.zip"],
			["grim-industrial/grim", false, ""], ["factorio", true, ""]]:
		_write(Paths.zenith_settings_file(), "[graphics]\n\nlook=\"%s\"\n%s" % [case[0],
			"" if case[1] == null else "\n[addons]\n\n%s=%s\n" % [str(case[0]).get_slice("/", 0), case[1]]])
		_app.zenith = ZenithSettings.new()
		var keep := str(_app.releases.call("look_in_use"))
		var into := library.path_join(".partial-0.3.12")
		check(Releases.unpack_here(zip, into) == "" and Releases.finish(into, library.path_join("0.3.12"), three, [], keep) == "", "updates with the look %s" % case[0])
		var got := Array(DirAccess.get_files_at(library.path_join("0.3.12/addons"))).filter(func(f: String) -> bool: return f != "bundled.json" and f != "weather_1.1.zip")
		check(got == ([] if case[2] == "" else [case[2]]), "the look %s, switch %s: comes along %s" % [case[0], case[1], got])
		Releases.delete_partial(into)
		Releases._delete_tree(library.path_join("0.3.12"))
	Releases._delete_tree(three)
	if had_settings:
		_write(Paths.zenith_settings_file(), settings_were)
	else:
		DirAccess.remove_absolute(Paths.zenith_settings_file())
	_app.zenith = zenith_was
	# Uninstalled add-ons stay out of an update.
	var again := _scratch.path_join("work/again.zip")
	_zip(again, {program: "program", "addons/bundled.json": "{\"weather\": true, \"gone\": true}", "addons/weather_1.1.zip": "weather",
		"addons/gone_1.0.zip": "gone", "addons/gone_too_2.0.zip": "another", "addons/folder_gone/addon.json": "{}"})
	var old := library.path_join("0.3.8")
	_write(old.path_join("addons/bundled.json"), "{\"cell-shaded-shaders\": true, \"weather\": true}")
	_write(old.path_join("addons/cell-shaded-shaders_0.1.0.zip"), "look")
	var fresh := library.path_join(".partial-0.3.11")
	check(Releases.unpack_here(again, fresh) == "", "unpacks")
	check(Releases.finish(fresh, library.path_join("0.3.11"), old, ["gone", "folder_gone"]) == "", "finishes")
	var left := Array(DirAccess.get_files_at(library.path_join("0.3.11/addons"))) + Array(DirAccess.get_directories_at(library.path_join("0.3.11/addons")))
	left.sort()
	check(left == ["bundled.json", "gone_too_2.0.zip", "weather_1.1.zip"], "uninstalled ones are left out, Cell Shaded isn't taken along %s" % [left])
	_app.config.call("set_value", "addons", "uninstalled", ["gone"])
	check(_app.releases.call("left_out") == ["gone"], "an install is told what was uninstalled")
	_app.config.call("set_value", "addons", "uninstalled", [])
	Releases.delete_partial(fresh)
	for version: String in ["0.3.8", "0.3.11"]:
		Releases._delete_tree(library.path_join(version))
	Releases.delete_partial(was)
	check(FileAccess.file_exists(was.path_join("BUILD.json")), "only an unfinished install is ever deleted")
	_write(library.path_join(".partial-0.0.1/big.bin"))
	_write(library.path_join(".partial-backup/2.0/mine.txt"))
	if OS.get_name() == "Windows":
		FileAccess.set_hidden_attribute(library.path_join(".partial-0.0.1"), true)  # as every name with a dot is on Linux
	var downloads := _scratch.path_join("work/downloads")
	for f: String in ["Zenith-0.3.9-windows.zip.part", "Zenith-0.3.9-windows.zip.part.txt", "Zenith-0.3.9-linux-arm64-unsupported.zip.part", "Zenith-0.3.10-windows.zip.part",
			"Zenith-0.3.10-windows.zip.part.txt", "Zenith-0.3.10-windows.zip.part.piece", "zenith-weather_1.0.zip.part", "Zenith-0.3.9-windows.zip", "Zenith-mine.zip.part", "notes.part"]:
		_write(downloads.path_join(f))
	Releases.delete_parts(downloads.path_join("Zenith-0.3.10-windows.zip"))
	var stay := Array(DirAccess.get_files_at(downloads))
	stay.sort()
	check(stay == ["Zenith-0.3.10-windows.zip.part", "Zenith-0.3.10-windows.zip.part.txt", "Zenith-0.3.9-windows.zip", "Zenith-mine.zip.part", "notes.part", "zenith-weather_1.0.zip.part"], "old versions' unfinished downloads go, and nothing else: %s" % [stay])
	Releases.delete_parts(downloads.path_join("gone/x.zip"))
	# Offline here, so the download fails.
	var release: Dictionary = _app.releases.call("newest")
	check(str(await _app.releases.call("install", release)) != "" and str(_app.installs.call("current")["version"]) == "0.3.9", "a failed install leaves the version in use")
	check(not DirAccess.dir_exists_absolute(library.path_join(".partial-0.0.1")), "what an earlier install left is cleared away")
	check(FileAccess.file_exists(library.path_join(".partial-backup/2.0/mine.txt")), "a folder of the player's with nearly such a name isn't")
	_app.releases.set("_asking", true)
	_app.releases.set("_asked_manual", true)
	_app.releases.set("_answer", "no connection")
	var answers: Array = []
	var ask := func() -> void: answers.append(await _app.releases.call("refresh", true))
	ask.call()
	await process_frame
	check(answers.is_empty(), "a second refresh waits for the first")
	_app.releases.set("_asking", false)
	_app.releases.emit_signal("_answered")
	await process_frame
	check(answers.size() == 1 and str(answers[0]).contains("no connection"), "and has its answer")
	var bare := release.duplicate(true)
	bare["asset"]["sha256"] = ""
	check(str(await _app.releases.call("install", bare)).contains("SHA-256"), "a download nobody can check isn't installed")
	check(Releases.room_problem(library, library, 1 << 50) != "" and Releases.room_problem(library, library, 1024) == "", "the room on the disk is looked at")
	var half := DirAccess.open(library).get_space_left() / 2  # download and unpacked together don't fit, unpacked alone does
	check(Releases.room_problem(library, library, half) != "" and Releases.room_problem(library, library, half, half) == "", "what is downloaded already needs no more room")
	if OS.get_name() == "Windows":
		var outside := _scratch.path_join("work/outside")
		_write(outside.path_join("keep.txt"), "keep")
		var linked := library.path_join("0.2.0")
		_fake_zenith(linked, "0.2.0")
		OS.execute("cmd.exe", ["/c", "mklink", "/J", linked.path_join("models").replace("/", "\\"), outside.replace("/", "\\")])
		_app.installs.call("rescan")
		check(Installs.has_link(linked) and not Installs.has_link(was), "a junction in a folder is seen")
		check(str(await _app.installs.call("remove", linked)).contains("link") and FileAccess.file_exists(outside.path_join("keep.txt")), "a version with a junction isn't removed")
		Releases._delete_tree(linked)
		check(FileAccess.file_exists(outside.path_join("keep.txt")), "deleting never goes through a junction")
		_app.installs.call("rescan")


## The newest is installed while the Zenith that ran before isn't in the list: what the player put into that folder comes along.
func _from_an_older_one() -> void:
	var library := str(_app.config.call("get_value", "library", "dir"))
	var chosen := str(_app.config.call("get_value", "library", "current"))
	var old := _scratch.path_join("work/My Zenith")
	var note := Paths.zenith_user_dir().path_join("launch.json")
	_fake_zenith(old, "0.3.3", "public", false)
	for f: String in ["models/Mine.zip", "models/Zenith.zip", "models/Cozy.zip", "models/loose/a.glb", "addons/weather_1.0.zip", "addons/mine_2.0.zip"]:
		_write(old.path_join(f), "old")
	_write(old.path_join("addons/bundled.json"), "{\"weather\": true}")
	var zip := Paths.cache_dir().path_join("downloads/Zenith-0.3.20-test.zip")
	for found: bool in [true, false]:
		_zip(zip, {"Z/" + Paths.program_name(): "program", "Z/BUILD.json": "{\"version\": \"0.3.20\"}", "Z/models/Zenith.zip": "new", "Z/addons/bundled.json": "{\"weather\": true}", "Z/addons/weather_1.1.zip": "new"})
		var release := {"version": "0.3.20", "asset": {"name": zip.get_file(), "size": FileAccess.get_size(zip), "sha256": FileAccess.get_sha256(zip), "url": "http://127.0.0.1:9/none"}}
		_app.config.call("set_value", "library", "dir", _scratch.path_join("work/library %s" % found))
		_app.config.call("set_value", "library", "current", "")
		_app.installs.call("rescan")
		if found:
			_write(note, JSON.stringify({"exe": old.path_join(Paths.program_name()), "pid": -1}))
		else:
			DirAccess.remove_absolute(note)
		check(str(_app.installs.call("found_elsewhere")) == (old if found else ""), "the older one is found: %s" % found)
		_app.said = ""
		var why := str(await _app.releases.call("install", release))
		var now := str((_app.installs.call("current") as Dictionary).get("dir", ""))
		var got := []
		for sub: String in ["models", "addons"]:
			got.append_array(Array(DirAccess.get_files_at(now.path_join(sub))) + Array(DirAccess.get_directories_at(now.path_join(sub))))
		got.sort()
		var news := ["Zenith.zip", "bundled.json", "weather_1.1.zip"]
		check(why == "" and got == (["Mine.zip", "Zenith.zip", "bundled.json", "loose", "mine_2.0.zip", "weather_1.1.zip"] if found else news), "what the player had in it comes along, and nothing that came with it: %s %s %s" % [found, why, got])
		check(FileAccess.get_file_as_string(now.path_join("models/Zenith.zip")) == "new", "nothing of the new one is replaced")
		check(_app.said == ("Copied from %s: Mine.zip, loose, mine_2.0.zip." % old if found else ""), "and it is said: " + _app.said)
	check(FileAccess.get_file_as_string(old.path_join("models/Mine.zip")) == "old" and FileAccess.file_exists(old.path_join("addons/mine_2.0.zip")) and not FileAccess.file_exists(old.path_join(Installs.MARKER)), "the old folder is as it was")
	_app.config.call("set_value", "library", "dir", library)
	_app.config.call("set_value", "library", "current", chosen)
	_app.installs.call("rescan")


# --- starting ------------------------------------------------------------------------------------------------------

func _arguments() -> void:
	check(Game.split_args("  --a  \"--b=c d\" --e=\"f g\"h \"\" ") == PackedStringArray(["--a", "--b=c d", "--e=f gh", ""]), "options are split outside quotes")
	check(Game.split_args("").is_empty() and Game.split_args("   ").is_empty(), "no options")
	check(Game.command("--x", ["--menu=settings"]) == PackedStringArray(["--", "--x", "--menu=settings"]), "the player's options come after --, then the start's own")
	check(Game.new_world_arg(" My: world ", "rail-world", " 42 ") == "--menu-new=My world:rail-world:42", "a colon in a name can't change the preset: " + Game.new_world_arg(" My: world ", "rail-world", " 42 "))
	check(Game.new_world_arg("A", "default", "") == "--menu-new=A:default", "no seed: a random map")
	check(Game.parse_address("192.168.1.20") == "192.168.1.20:34200" and Game.parse_address(" pc:35000 ") == "pc:35000" and Game.parse_address("34201") == "127.0.0.1:34201", "addresses")
	for bad: String in ["", "a b", "pc:", "pc:x", "pc:99999", "fe80::1", "pc:1 --x", "me@pc", "0x7f.1", "127.1", "010.0.0.1"]:
		check(Game.parse_address(bad) == "", "\"%s\" isn't an address" % bad)
	check(Game.address_problem("pc") == "" and Game.address_problem("pc:x") != "" and Game.address_problem("pc:34197").contains("joined from Factorio"), "the port of a game in Factorio is said, not tried")
	_app.said = ""
	check(not bool(_app.game.call("join", "pc:34197")) and _app.said.contains("34197"), "and join() doesn't start Zenith for it")
	check(Game.before_options("0.3.1") and Game.before_options("0.2.2") and not Game.before_options("0.3.2") and not Game.before_options("0.3.2-dev") and not Game.before_options("0.10.0") and not Game.before_options("unknown"), "which versions are from before --no-addons")
	check(str(_app.game.call("new_world_problem", "A", "nothing", "")) != "" and str(_app.game.call("new_world_problem", "A", "default", "4294967296")) != ""
		and str(_app.game.call("new_world_problem", "A", "default", "-1")) != "" and str(_app.game.call("new_world_problem", "A", "default", "4294967295")) == "", "presets and seeds are checked")


func _names() -> void:
	check(Saves.clean_name(" a/b\\c:d*e?.zip ") == "abcde", "a name loses what a file can't have: " + Saves.clean_name(" a/b\\c:d*e?.zip "))
	check(Saves.clean_name("Größe 2 (neu)") == "Größe 2 (neu)" and Saves.clean_name("..") == "" and Saves.clean_name("end...") == "end", "letters stay, dots at the end go")
	for bad: String in ["", "_autosave1", "_AutoSave-x", "con", "NUL.txt"]:
		check(Saves.name_problem(bad) != "", "\"%s\" is refused as a name" % bad)
	check(Saves.name_problem("console") == "", "console is a fine name")
	for bad: String in ["World.tmp", "World.BAK", "World.tmp.", "World.bak.zip"]:
		check(Saves.name_problem(Saves.clean_name(bad)).contains(".tmp or .bak"), "\"%s\" would be taken for half a save" % bad)
	for bad: String in ["CON", "nul", "COM1.x", "lpt9", "_AUTOSAVE 3"]:
		check(Saves.name_problem(Saves.clean_name(bad)) != "" and str(_app.game.call("new_world_problem", bad, "default", "")) != "", "\"%s\" is no world's name" % bad)
	for odd: Array in [["CON", "_CON"], ["nul.x", "_nul.x"], ["Conny", "Conny"]]:
		check(Saves.usable(odd[0]) == odd[1], "a copy of \"%s\" is called \"%s\"" % odd)
	for fine: String in ["World.tmp 2", "tmp", "World tmp", "a.temp"]:
		check(Saves.name_problem(fine) == "" and Saves.usable(fine) == fine, "\"%s\" isn't" % fine)
	check(Saves.usable("World.tmp") == "World.tmp_" and Saves.name_problem(Saves.usable("World.BAK")) == "", "a copy of such a save has another name")
	check(Installs.link_said("\\\\?\\C:\\x") == "" and Installs.link_said("C:\\x") == "C:\\x" and Installs.link_said("UNC\\pc\\x") == "//pc\\x", "what Windows says of a link, and when it says nothing")


## Factorio's program on this system.
var program_name: String = "factorio.exe" if OS.get_name() == "Windows" else "factorio"


func _factorio() -> void:
	check(Factorio.is_older("2.0.76", "2.1") and Factorio.is_older("1.1.110", "2.1") and not Factorio.is_older("2.1.0", "2.1") and not Factorio.is_older("2.10.1", "2.1") and not Factorio.is_older("3.0.0", "2.1"), "Factorio before 2.1 is too old")
	check(Factorio.library_paths("\"libraryfolders\"\n{\n\"0\"\n{\n\"path\"\t\t\"D:\\\\Games\\\\Steam\"\n}\n}") == (["D:/Games/Steam"] as Array[String]), "Steam's other libraries")
	var fake := _scratch.path_join("work/factorio")
	_write(fake.path_join("bin/x64/" + program_name), "")
	_write(fake.path_join("data/base/info.json"), "{\"version\": \"2.0.76\"}")
	_write(fake.path_join("data/base/graphics/icons/x.png"))
	_app.zenith.call("set_value", "factorio", "executable", fake.replace("/", "\\"))
	check(str(_app.factorio.call("exe")) == fake.path_join("bin/x64/" + program_name) and str(_app.factorio.call("version")) == "2.0.76", "the install Zenith's settings name is used")
	check(str(_app.factorio.call("problem")).contains("2.0.76") and str(_app.factorio.call("fonts_dir")) == fake.path_join("data/core/fonts"), "an old one is said")
	_app.zenith.call("set_value", "factorio", "executable", _scratch.path_join("nowhere"))
	check(str(_app.factorio.call("exe")) == "" and str(_app.factorio.call("problem")).contains("nowhere"), "a wrong setting is said")
	await _looks_again(fake)
	_app.zenith.call("reset_value", "factorio", "executable")
	var steam := _scratch.path_join("work/steam")
	var library := _scratch.path_join("work/steam-library")
	_write(steam.path_join("steamapps/libraryfolders.vdf"), "\"path\"\t\t\"%s\"" % library.replace("/", "\\\\"))
	_write(library.path_join("steamapps/common/Factorio/bin/x64/" + program_name), "")
	check(Factorio._find([steam]) == library.path_join("steamapps/common/Factorio/bin/x64/" + program_name), "Factorio in another of Steam's libraries is found")
	check(not Factorio._steam_folders().is_empty(), "Steam's usual folders")
	_write(_scratch.path_join("work/notes.txt"))
	_write(_scratch.path_join("work/alone/" + program_name))
	_write(_scratch.path_join("work/whole/bin/x64/" + program_name))
	_write(_scratch.path_join("work/whole/data/base/info.json"), "{\"version\": \"2.1.9\"}")
	for described: String in ["core/graphics/shaders/font.vsh", "base/graphics/entity/lab/lab.lua"]:  # as that of 2.1.28 has them
		_write(_scratch.path_join("work/whole/data").path_join(described))
	var chosen: Variant = _app.zenith.call("get_value", "factorio", "executable", "")
	var refused := str(_app.factorio.call("use", _scratch.path_join("work/whole")))
	check(refused.contains("full game") and _app.zenith.call("get_value", "factorio", "executable", "") == chosen, "Factorio's download for servers isn't taken, and it says why: " + refused)
	_app.zenith.call("set_value", "factorio", "executable", _scratch.path_join("work/whole"))
	check(str(_app.factorio.call("problem")).contains("full game"), "nor when Zenith's settings name it")
	_write(_scratch.path_join("work/whole/data/core/graphics/icons/x.png"))
	var set_to: Variant = _app.zenith.call("get_value", "factorio", "executable", "")
	for one: Array in [["work/notes.txt", ""], ["work/alone/" + program_name, ""], ["work/alone", ""], ["work/whole/bin/x64/" + program_name, "2.1.9"], ["work/whole", "2.1.9"]]:
		_app.zenith.call("set_value", "factorio", "executable", _scratch.path_join(one[0]))
		check(str(_app.factorio.call("version")) == one[1] and (str(_app.factorio.call("exe")) != "") == (one[1] != "") and (str(_app.factorio.call("problem")) == "") == (one[1] != ""),
			"%s set as Factorio's program: %s" % [one[0], "found" if one[1] != "" else "not found"])
	_app.zenith.call("set_value", "factorio", "executable", set_to)
	var ini := Factorio.values_from("[sound]\nmaster-volume=0.300000\n; music-volume=0.5\n[graphics]\nfull-screen=false\nshow-smoke=false\n[interface]\nui-scale-mode=custom\ncustom-ui-scale=1.3\n[other]\nautosave-interval=5\n")
	check(ini == {"sound/master": 0.3, "graphics/window_mode": "windowed", "graphics/effects": false, "interface/ui_scale": "1.25", "factorio/autosave_interval": 5}, "the settings changed in Factorio: %s" % ini)
	var client := _client("scripts/menu/factorio_settings.gd")
	if not _has_client():
		print("left out: Factorio's settings against Zenith's own list, Zenith's scripts aren't in this repository")
	for key: String in Factorio.GAME_SETTINGS if _has_client() else {}:
		var to := str(Factorio.GAME_SETTINGS[key]).split("/")
		check(client.contains("\"%s\": [\"%s\", \"%s\"" % [key, to[0], to[1]]), "Zenith reads Factorio's %s the same" % key)
	OS.set_environment("ZENITH_NO_FACTORIO", "1")
	var none := Factorio.new()
	check(none.saves_dir() == "" and none.exe() == "", "ZENITH_NO_FACTORIO=1 finds none")
	OS.unset_environment("ZENITH_NO_FACTORIO")


## The setting names a folder without Factorio, which is installed there while the launcher is open.
func _looks_again(old: String) -> void:
	var changes := [0]
	var count := func() -> void: changes[0] += 1
	_app.factorio.connect("changed", count)
	check(str(await _app.factorio.call("look_again")).contains("nowhere") and changes[0] == 0, "looking again finds the same: nothing is drawn again")
	_write(_scratch.path_join("nowhere/bin/x64/" + program_name), "")
	_write(_scratch.path_join("nowhere/data/base/info.json"), "{\"version\": \"2.0.76\"}")
	_app.factorio.set("_looked_at", -100000)
	root.focus_entered.emit()
	for i in 500:
		if changes[0] > 0:
			break
		await process_frame
	check(changes[0] == 1 and str(_app.factorio.call("version")) == "2.0.76", "one installed meanwhile is found when the window gets the focus")
	_write(_scratch.path_join("nowhere/data/base/info.json"), "{\"version\": \"2.1.30\"}")
	_write(_scratch.path_join("nowhere/data/base/graphics/icons/x.png"))
	root.focus_entered.emit()
	check(not bool(_app.factorio.get("_looking")), "not again at once")
	check(str(await _app.factorio.call("look_again")) == "" and changes[0] == 2, "one updated meanwhile solves the problem")
	_app.factorio.set("_looked_at", -100000)
	root.focus_entered.emit()
	check(not bool(_app.factorio.get("_looking")), "and with none there is nothing to look for")
	_app.factorio.disconnect("changed", count)
	check(str(_app.factorio.call("use", _scratch.path_join("zenith"))) != "" and str(_app.factorio.call("exe")).contains("nowhere"), "a folder without Factorio isn't taken")
	var program := old.path_join("bin/x64/" + program_name)
	check(str(_app.factorio.call("use", program)).contains("2.0.76") and str(_app.zenith.call("get_value", "factorio", "executable")) == program, "a chosen one goes into Zenith's settings, and what is wrong with it is said")


# --- saves ---------------------------------------------------------------------------------------------------------

func _saves() -> void:
	var own := _scratch.path_join("appdata/Factorio/saves")
	var mine := _scratch.path_join("zenith/saves")
	_write(own.path_join("base.zip"), "factorio's save")
	_write(mine.path_join("world.zip"), "world")
	_write(mine.path_join("old/deep.zip"), "deep")
	_write(mine.path_join("_autosave1.zip"), "auto")
	_write(mine.path_join("notes.txt"), "no")
	_write(_scratch.path_join("zenith/server-data/autosave-origins.json"), JSON.stringify({"by_path": {mine.path_join("_autosave1.zip").to_lower(): {"origin": "world", "size": 4}}}))
	var list: Array = _app.saves.call("list")
	check(list.size() == 4 and list.filter(func(s: Dictionary) -> bool: return str(s["source"]) == "factorio").size() == 1, "Zenith's saves and Factorio's: %d" % list.size())
	check(list.any(func(s: Dictionary) -> bool: return str(s["title"]) == "Autosave 1 of world"), "an autosave says which world it is of")

	var copy := str(await _app.saves.call("bring_in", own.path_join("base.zip")))
	check(copy == mine.path_join("base.zip") and FileAccess.get_file_as_string(copy) == "factorio's save", "a Factorio save is played as a copy: " + copy.get_file())
	check(str(await _app.saves.call("bring_in", own.path_join("base.zip"))) == copy, "the same copy is used again")
	_write(copy, "played since")
	var second := str(await _app.saves.call("bring_in", own.path_join("base.zip")))
	check(second == mine.path_join("base (2).zip") and FileAccess.get_file_as_string(copy) == "played since", "a copy that was played isn't written over")
	check(FileAccess.get_file_as_string(own.path_join("base.zip")) == "factorio's save", "Factorio's own stays as it was")
	check(str(await _app.saves.call("bring_in", mine.path_join("world.zip"))) == mine.path_join("world.zip"), "a Zenith save is played in place")
	check(str(await _app.saves.call("bring_in", own.path_join("gone.zip"))) == "" and str(_app.saves.get("error")) != "", "a save that is gone")
	# Zenith's own setting pointing into Factorio's folder.
	_app.zenith.call("set_value", "factorio", "saves", own)
	var kept := str(await _app.saves.call("bring_in", own.path_join("base.zip")))
	check(kept != "" and not Installs.is_under(kept, own) and not bool(_app.saves.call("is_zenith", own.path_join("base.zip"))), "never Factorio's file, whatever the setting says")
	check(str(_app.saves.call("rename", own.path_join("base.zip"), "x")) != "" and str(_app.saves.call("trash", own.path_join("base.zip"))) != "" and FileAccess.file_exists(own.path_join("base.zip")), "Factorio's saves can't be renamed or deleted")
	check(_app.game.call("saves_option") == ["--saves-dir=" + mine], "a new world isn't made in Factorio's folder")
	_app.zenith.call("reset_value", "factorio", "saves")
	check((_app.game.call("saves_option") as Array).is_empty(), "nothing is added when Zenith's folder is the one looked in")
	_app.config.call("set_value", "game", "extra_args", "--x \"--saves-dir=%s\"" % own)
	check(_app.game.call("saves_option") == ["--saves-dir=" + mine] and Game.command("--saves-dir=b", ["--menu-new=A"], ["--saves-dir=a"]) == PackedStringArray(["--", "--saves-dir=a", "--saves-dir=b", "--menu-new=A"]), "nor where the player's options say, and ours comes first")
	_app.config.call("set_value", "game", "extra_args", "")
	var other := _scratch.path_join("appdata/.factorio/saves")
	_write(other.path_join("second.zip"), "second")
	check(not bool(_app.saves.call("is_zenith", other.path_join("second.zip"))) and bool(_app.saves.call("is_factorios", other)), "every folder Factorio may use is Factorio's")
	_app.game.set("preparing", true)
	check(not bool(await _app.game.call("play_save", mine.path_join("world.zip"))) and not bool(_app.game.call("running")), "a second press while a save is copied does nothing")
	_app.game.set("preparing", false)

	check(str(_app.saves.call("rename", mine.path_join("world.zip"), "my: world")) == "" and FileAccess.file_exists(mine.path_join("my world.zip")), "renamed, with a clean name")
	check(str(_app.saves.call("rename", mine.path_join("my world.zip"), "base")) != "" and str(_app.saves.call("rename", mine.path_join("my world.zip"), "_autosave9")) != "", "a taken or reserved name is refused")
	check(str(await _app.saves.call("duplicate", mine.path_join("my world.zip"))) == "" and FileAccess.get_file_as_string(mine.path_join("my world copy.zip")) == "world", "duplicated")
	check(str(await _app.saves.call("backup", mine.path_join("my world.zip"))) == "", "backed up")
	# Names that end as Factorio's half saves do.
	check(str(_app.saves.call("rename", mine.path_join("my world.zip"), "x.tmp")).contains(".tmp or .bak") and FileAccess.file_exists(mine.path_join("my world.zip")), "a world isn't renamed to one")
	check(str(_app.game.call("new_world_problem", "x.bak", "default", "")).contains(".tmp or .bak"), "nor a new one called so")
	_write(own.path_join("odd.tmp.zip"), "odd")
	var odd := str(await _app.saves.call("bring_in", own.path_join("odd.tmp.zip")))
	check(odd == mine.path_join("odd.tmp_.zip") and str(await _app.saves.call("bring_in", own.path_join("odd.tmp.zip"))) == odd, "a copy gets a name of a whole save, and is used again: " + odd.get_file())
	_write(_scratch.path_join("zenith/save-backups/odd.tmp 2026-01-02 03-04.zip"), "odd")
	var again := str(await _app.saves.call("restore", _scratch.path_join("zenith/save-backups/odd.tmp 2026-01-02 03-04.zip")))
	check(again == mine.path_join("odd.tmp_ (2).zip"), "so does a backup that comes back: " + again.get_file())
	_write(mine.path_join("odd.bak.zip"), "odd")
	check(str(await _app.saves.call("duplicate", mine.path_join("odd.bak.zip"))) == "" and FileAccess.file_exists(mine.path_join("odd.bak copy.zip")), "and a second one of it")
	_write(mine.path_join("caught.zip.zenith-old"), "the only one")
	check(Saves.free_path(mine, "caught").get_file() == "caught (2).zip" and str(_app.saves.call("rename", mine.path_join("odd.bak.zip"), "caught")) != "", "the name of a save that Zenith was stopped in the middle of writing isn't free")
	for made: String in [odd, again, mine.path_join("odd.bak.zip"), mine.path_join("odd.bak copy.zip"), mine.path_join("caught.zip.zenith-old"), own.path_join("odd.tmp.zip"), _scratch.path_join("zenith/save-backups/odd.tmp 2026-01-02 03-04.zip")]:
		DirAccess.remove_absolute(made)
	var backups := DirAccess.get_files_at(_scratch.path_join("zenith/save-backups"))
	check(backups.size() == 1 and RegEx.create_from_string("^my world \\d{4}-\\d\\d-\\d\\d \\d\\d-\\d\\d\\.zip$").search(backups[0]) != null, "with the date in its name: %s" % [backups])
	check(str(_app.game.call("new_world_problem", "Base", "default", "")) != "" or OS.get_name() == "Linux", "a new world never takes an existing one's name")
	_app.game.set("_pid", OS.get_process_id())
	check(str(_app.saves.call("rename", mine.path_join("my world.zip"), "other")) != "" and str(_app.saves.call("trash", mine.path_join("my world.zip"))) != "", "nothing is renamed or deleted while Zenith runs")
	check(not bool(_app.game.call("start")) and _app.said != "", "a second start is refused")
	_app.game.set("_pid", -1)

	var image := Image.create(900, 600, false, Image.FORMAT_RGB8)
	image.fill(Color.ORANGE)
	var z := ZIPPacker.new()
	z.open(mine.path_join("pictured.zip"))
	z.start_file("pictured/preview.jpg")
	z.write_file(image.save_jpg_to_buffer())
	z.close_file()
	z.close()
	var texture: Texture2D = _app.saves.call("preview", mine.path_join("pictured.zip"))
	check(texture == null, "a preview isn't waited for")
	await _app.saves.preview_ready
	texture = _app.saves.call("preview", mine.path_join("pictured.zip"))
	check(texture != null and texture.get_width() == 512, "the preview comes, no larger than needed")
	check(Saves.read_preview(mine.path_join("base.zip")) == null, "a save without one")
	var huge := image.save_jpg_to_buffer()
	for i in huge.size() - 9:
		if huge[i] == 0xFF and huge[i + 1] == 0xC0:
			huge[i + 5] = 0xFF
			break
	var padded := image.save_jpg_to_buffer()
	padded.resize(20 * 1024 * 1024)
	for bad: Array in [["says it is 65000 pixels high", huge], ["takes 20 MB unpacked", padded]]:
		z.open(mine.path_join("bad.zip"))
		z.start_file("bad/preview.jpg")
		z.write_file(bad[1])
		z.close_file()
		z.close()
		check(Saves.read_preview(mine.path_join("bad.zip")) == null, "a picture that %s isn't opened" % bad[0])
	DirAccess.remove_absolute(mine.path_join("bad.zip"))


## Continue goes on with the world played last: a copy of a world is newer, but wasn't played. File times are whole
## seconds, and nothing here can set them, so this waits.
func _played_last() -> void:
	var mine := _scratch.path_join("work/played")
	_app.zenith.call("set_value", "factorio", "saves", mine)
	var last := func() -> String: return str((_app.saves.call("latest") as Dictionary).get("name", ""))
	_write(mine.path_join("old.zip"), "old")
	await create_timer(1.1).timeout
	_write(mine.path_join("last.zip"), "last")
	await create_timer(1.1).timeout
	check(last.call() == "last", "the world saved last")
	for name: String in ["last", "old"]:
		var no := str(await _app.saves.call("duplicate", mine.path_join(name + ".zip")))
		check(no == "" and last.call() == "last", "also after a copy of \"%s\" was made: %s" % [name, last.call()])
	check(str(await _app.saves.call("backup", mine.path_join("old.zip"))) == "", "a backup")
	var made: Array = _app.saves.call("backups", mine.path_join("old.zip"))
	check(made.size() == 1 and str(made[0]["name"]) == "old" and absf(int(made[0]["made"]) - Time.get_unix_time_from_system()) < 180.0, "is listed under its world, with when it was made: %s" % [made])
	var back := str(await _app.saves.call("restore", made[0]["path"]))
	check(back == mine.path_join("old (2).zip") and FileAccess.get_file_as_string(back) == "old" and FileAccess.file_exists(made[0]["path"]), "it comes back under a free name, and stays: " + back.get_file())
	check(last.call() == "last", "a world that was brought back wasn't played")
	check(str(await _app.saves.call("restore", mine.path_join("old.zip"))) == "" and str(_app.saves.get("error")) != "", "only a backup is restored")
	check(str(_app.saves.call("rename", back, "Renamed")) == "" and last.call() == "last", "nor is a copy played by getting another name")
	_app.saves.call("was_played", mine.path_join("Renamed.zip"))
	check(last.call() == "Renamed", "one that Zenith was started with is")
	check(str(_app.saves.call("rename", mine.path_join("Renamed.zip"), "Again")) == "" and last.call() == "Again", "under its new name too")
	var copy := str(await _app.saves.call("bring_in", _scratch.path_join("appdata/Factorio/saves/base.zip")))
	check(copy != "" and last.call() == "Again", "a copy of a Factorio save isn't until it is played")
	await create_timer(2.1).timeout
	_write(copy, "saved by Zenith")
	check(last.call() == "base", "but is once Zenith has saved it: " + last.call())
	check(str(_app.saves.call("under_way")) == "", "nothing is under way")
	_app.saves.call("duplicate", copy)
	check(str(_app.saves.call("under_way")).contains("being copied"), "but while a world is copied")
	while str(_app.saves.call("under_way")) != "":
		await process_frame
	_app.zenith.call("reset_value", "factorio", "saves")


# --- Zenith's settings ---------------------------------------------------------------------------------------------

func _zenith_settings() -> void:
	var file := _scratch.path_join("work/fresh/settings.cfg")
	var z := ZenithSettings.new(file)
	check(z.set_value("graphics", "vsync", false), "a settings file is made when there is none")
	var cfg := ConfigFile.new()
	cfg.load(file)
	check(ZenithSettings.FRESH_META.all(func(m: String) -> bool: return cfg.get_value("meta", m, false) == true), "with every mark of a new one, so no add-on turns on by itself")
	check(not cfg.has_section("addons") and cfg.get_value("graphics", "vsync") == false and cfg.get_section_keys("graphics").size() == 1, "and only what was changed")
	cfg.set_value("controls", "jump", "Space,")
	cfg.set_value("model_packs", "order", ["zip:A.zip", "loose"])
	cfg.set_value("addons", "weather", true)
	cfg.save(file)
	check(z.set_value("sound", "master", 0.5) and z.reset_value("graphics", "vsync"), "changed and reset")
	cfg = ConfigFile.new()
	cfg.load(file)
	check(cfg.get_value("controls", "jump") == "Space," and cfg.get_value("model_packs", "order") == ["zip:A.zip", "loose"] and cfg.get_value("addons", "weather") == true and cfg.get_value("sound", "master") == 0.5 and not cfg.has_section_key("graphics", "vsync"), "everything else in the file stays")
	var before := FileAccess.get_file_as_string(file)
	z.locked = true
	check(not z.set_value("sound", "master", 0.1) and not z.reset_value("sound", "master") and FileAccess.get_file_as_string(file) == before, "nothing is changed while Zenith runs")
	z.locked = false
	var bad := "[graphics\nvsync=false\n=="
	_write(file, bad)
	check(not z.set_value("sound", "master", 0.1) and FileAccess.get_file_as_string(file) == bad, "a damaged file is left as it is")
	check(z.setting_problem().contains("Start Zenith"), "and it says what to do: " + z.setting_problem())
	for empty: String in ["", " \n", "\n\n"]:
		_write(file, empty)
		check(not z.set_value("sound", "master", 0.1) and not z.reset_value("sound", "master") and FileAccess.get_file_as_string(file) == empty, "an empty one too: Zenith would take what is written now for all there was")
		check(z.setting_problem().contains("Start Zenith"), "with the same words: " + z.setting_problem())
	DirAccess.rename_absolute(file, file + ".zenith-old")
	check(not z.set_value("sound", "master", 0.1) and not FileAccess.file_exists(file), "Zenith was stopped between two names: no new file is made in the old one's place")
	DirAccess.remove_absolute(file + ".zenith-old")
	_write(file, "[sound]\n\nmaster=0.4\n")
	check(z.reset_value("sound", "master") and z.set_value("sound", "master", 0.3) and z.setting_problem() == "", "the last setting taken out leaves a file that can still be changed")


## The launcher's own repository has only the launcher; what is compared with Zenith's scripts is left out there.
static func _has_client() -> bool:
	return FileAccess.file_exists(ProjectSettings.globalize_path("res://").path_join("../../client/project.godot").simplify_path())


## One of Zenith's own scripts as text, whatever line ends Git gave it.
static func _client(path: String) -> String:
	var client := ProjectSettings.globalize_path("res://").path_join("../../client").simplify_path()
	return FileAccess.get_file_as_string(client.path_join(path)).replace("\r", "")


## An app with one installed Zenith of `version`.
class FakeInstalls extends Control:
	var installs: Object = self
	var version := ""
	func current() -> Dictionary:
		return {"version": version}


## data/settings.json and FRESH_META against Zenith's own settings.gd, read as text (it needs the client's project to load).
func _client_settings() -> void:
	if not _has_client():
		print("left out: the settings, presets and marks against Zenith's own, Zenith's scripts aren't in this repository")
		return
	var text := _client("scripts/menu/settings.gd")
	var defaults := text.substr(text.find("const DEFAULTS := {"), text.find("\nconst RESOLUTIONS") - text.find("const DEFAULTS := {"))
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/settings.json"))
	var wrong: Array = []
	var count := 0
	for g: Dictionary in (data["groups"] as Array) + [{"settings": data["linked"]}]:
		for e: Dictionary in g["settings"]:
			count += 1
			if str(e["type"]) == "preset":
				continue
			var id := "%s/%s" % [e["section"], e["key"]]
			var from := defaults.find("\n\t\"%s\": {" % e["section"])
			var block := defaults.substr(from, defaults.find("\n\t}", from) - from)
			var m := RegEx.create_from_string("(?m)^[^#]*?\"%s\": (\"[^\"]*\"|-?[0-9.]+|true|false)" % e["key"]).search(block)
			var want: Variant = str_to_var(m.get_string(1)) if m != null else null
			var have: Variant = Fields.typed(e, e["default"])
			if m == null or typeof(want) != typeof(have) or want != have:
				wrong.append("%s: %s here, %s in Zenith" % [id, have, want])
			if str(e["type"]) == "choice" and not (e["options"] as Array).any(func(o: Array) -> bool: return Fields.same(o[1], e["default"])):
				wrong.append(id + ": its default isn't among its options")
			if e["type"] == "slider" and (float(e["default"]) < float(e["min"]) or float(e["default"]) > float(e.get("max", INF))):
				wrong.append(id + ": its default isn't on its slider")
	check(wrong.is_empty() and count > 40, "%d settings have Zenith's keys, types and defaults %s" % [count, wrong])
	var modes := RegEx.create_from_string("\"(\\w+)\": \\[").search_all(_client("scripts/world/decoratives.gd").get_slice("const GRASS_MODES := {", 1).get_slice("}", 0)).map(func(m: RegExMatch) -> String: return m.get_string(1))
	var grass: Array = []
	for g: Dictionary in data["groups"]:
		for e: Dictionary in g["settings"]:
			if e["key"] == "grass_3d":
				grass = e["options"]
	check(modes.size() > 3 and grass.map(func(o: Array) -> String: return o[1]) == modes, "the grass distances are Zenith's %s" % [modes])
	check(Fields.too_new(grass[-1], "0.3.3") and not Fields.too_new(grass[-1], "0.3.4") and not Fields.too_new(grass[-1], "") and not Fields.too_new(grass[0], "0.3.3"),
		"an option newer than the installed Zenith is known")
	var one := FakeInstalls.new()
	var fields := Fields.new()
	fields.version = func() -> String: return one.version
	var made: Array = fields.choice({"section": "graphics", "key": "grass_3d", "type": "choice", "default": "normal", "options": grass})
	var o: OptionButton = made[0]
	var seen: Array = []
	for version in ["0.3.3", "0.3.4"]:
		one.version = version
		(made[1] as Callable).call("horizon", false)
		seen.append([o.selected == o.item_count - 1, o.is_item_disabled(o.selected), o.text.contains("from 0.3.4"), o.is_item_disabled(0)])
	o.free()
	one.free()
	check(seen == [[true, true, true, false], [true, false, false, false]], "it says which Zenith it needs and can't be chosen before that %s" % [seen])
	var at := text.find("const PRESETS := ") + "const PRESETS := ".length()
	var presets: Variant = str_to_var(text.substr(at, text.find("\n}\n", at) + 2 - at))
	check(presets is Dictionary and JSON.stringify(presets, "", true) == JSON.stringify(_as_numbers(data["presets"], presets), "", true), "the graphics presets are Zenith's")
	var missing: Array = []
	var marks: Array = []
	for m in RegEx.create_from_string("_cfg\\.get_value\\(\"meta\", \"(\\w+)\", false\\)").search_all(text):
		marks.append(m.get_string(1))
	# And those set to true by a name, a constant's too, in settings.gd and by the add-ons' first scan.
	var both := text + _client("scripts/addons/addon_loader.gd")
	for m in RegEx.create_from_string("set_value\\(\"meta\", (?:Settings\\.)?(\"\\w+\"|[A-Z_]+), true").search_all(both):
		var named := m.get_string(1)
		if not named.begins_with("\""):
			var is_const := RegEx.create_from_string("const %s := (\"\\w+\")" % named).search(text)
			named = is_const.get_string(1) if is_const != null else named
		marks.append(named.trim_prefix("\"").trim_suffix("\""))
	check(marks.has("looks_left_download"), "the marks are found however they're written %s" % [marks])
	for mark: String in marks:
		# "migrated" is of the older ui.cfg and audio.cfg, which Zenith still has to read into a new file.
		if mark != "migrated" and not ZenithSettings.FRESH_META.has(mark) and not missing.has(mark):
			missing.append(mark)
	check(missing.is_empty() and text.contains("ADDONS_OFF_BY_DEFAULT := \"%s\"" % ZenithSettings.FRESH_META[0]), "a new settings file has every mark Zenith looks for %s" % [missing])


## `values` with whole numbers where `like` has them.
static func _as_numbers(values: Variant, like: Variant) -> Variant:
	if values is Dictionary and like is Dictionary:
		var out := {}
		for k: Variant in values:
			out[k] = _as_numbers(values[k], (like as Dictionary).get(k))
		return out
	return int(values) if values is float and like is int else values


# --- is Zenith running ---------------------------------------------------------------------------------------------

func _running() -> void:
	(_app.game.get_child(0) as Timer).stop()  # looked at by hand here
	var me := OS.get_executable_path()
	check(bool(await Installs.on_worker(Game.is_program_running.bind(OS.get_process_id(), me))), "a program that runs is seen")
	check(not bool(await Installs.on_worker(Game.is_program_running.bind(OS.get_process_id(), "C:/x/Zenith.exe"))), "a number another program has now doesn't count")
	check(not Game.is_program_running(OS.get_process_id(), "C:/Windows/explorer.exe") and not Game.is_program_running(-1, me), "nor one that isn't Zenith")
	check(Game.named_in("INFO: No tasks are running which match the specified criteria.\r\n", "zenith.exe", 1) == -1 and Game.named_in("\"Zenith.exe\",\"12\",\"Console\",\"1\",\"1,024 K\"\r\n\"Zenith.exe\",\"345\",\"Console\",\"1\",\"9 K\"\r\n", "zenith.exe", 12) == 345, "a program found by its name, but not this one")
	await Installs.on_worker(Game.program_named.bind("no-such-program.exe"))
	var file := Paths.zenith_user_dir().path_join("launch.json")
	_write(file, JSON.stringify({"exe": me, "pid": OS.get_process_id()}))
	await _app.game.call("_look")
	check(bool(_app.game.call("running")), "a Zenith started another way counts as running")
	var codes: Array = []
	_app.game.connect("ended", func(code: int) -> void: codes.append(code))
	_app.game.set("ask_named", func(_exe: String) -> int: return -1)
	_app.game.set("ask_running", func(_pid: int, _exe: String) -> bool: return false)
	_app.game.set("_asked_at", -100000)
	await _app.game.call("_look")
	check(not bool(_app.game.call("running")) and codes.is_empty(), "until it closes, which is no news about one started here")
	await _app.game.call("_look")
	check(not bool(_app.game.call("running")), "an old launch.json doesn't count")

	# One started here that starts itself again: 999999 stands for our child, ended already.
	_app.game.set("_exe", "C:/x/Zenith.exe")
	_app.game.set("_pid", 999999)
	var during: Array = []
	_app.game.set("ask_named", func(_exe: String) -> int:
		during.append(bool(_app.game.call("running")))
		return 4242)
	await _app.game.call("_look")
	check(during == [true] and bool(_app.game.call("running")) and codes.is_empty(), "one that started itself again is still running, also while that is found out")
	_app.game.set("ask_named", func(_exe: String) -> int: return -1)
	_app.game.set("_asked_at", -100000)
	await _app.game.call("_look")
	check(not bool(_app.game.call("running")) and codes == [Game.NO_CODE], "it ends when the second one does, without an exit code: %s" % [codes])
	_app.game.set("_pid", 999999)
	await _app.game.call("_look")
	check(not bool(_app.game.call("running")) and codes.size() == 2, "one that just closes ends at once")


## The Worlds page's list: Zenith's saves under their heading, then Factorio's, as in Zenith's own Load game.
func _worlds_list(page: Control) -> void:
	var saves: Array = []
	for i in 60:  # newest first, in turns: more than one frame's rows
		var title := "%s %02d" % ["f" if i % 2 == 0 else "z", i]
		saves.append({"path": "nowhere/%s.zip" % title, "name": title, "title": title, "modified": 9000 - i, "size": 1, "source": "factorio" if i % 2 == 0 else "zenith",
			"under": "", "started": 0, "played": 0, "in_place": false})
	page.set("_all", (load("res://scripts/core/worlds.gd") as GDScript).new().call("told", saves, false))
	page.set("_joined", false)
	page.set("_drawn", true)
	var shown := func() -> Array:
		return (page.get("_rows").get("entries") as Array).map(func(e: Dictionary) -> String: return str(e["title"]))
	var filled := func(filter: String, words: String) -> Array:
		(page.get("_search") as LineEdit).text = words
		page.call("_set_filter", filter)
		for i in 5:
			await process_frame
		return shown.call()
	var got: Array = await filled.call("", "")
	var zenith := got.slice(1, 31)
	var factorio := got.slice(32)
	check(got.size() == 62 and got[0] == "Zenith's saves" and got[31] == "Factorio's saves (loaded as a copy)", "All has a heading over Zenith's saves and one over Factorio's: %s" % [got.slice(0, 2) + got.slice(30, 33)])
	check(zenith[0] == "z 01" and zenith[29] == "z 59" and factorio[0] == "f 00" and factorio[29] == "f 58", "each newest first")
	check(str(page.get("_chosen")["title"]) == "z 01", "the first of them is the chosen one")
	got = await filled.call("", "f 0")
	check(got == ["Factorio's saves (loaded as a copy)", "f 00", "f 02", "f 04", "f 06", "f 08"], "a search leaves out a heading with nothing under it: %s" % [got])
	got = await filled.call("zenith", "")
	check(got.size() == 30 and got[0] == "z 01", "one kind alone needs no heading: %s" % [got.slice(0, 2)])


## Every page of the real window, with nothing installed and with a Zenith.
func _all_pages() -> void:
	var config: RefCounted = _app.config
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("launch.json"))
	for installed: bool in [false, true]:
		config.call("set_value", "library", "added", [])
		config.call("set_value", "library", "current", "")
		config.call("set_value", "library", "dir", Paths.default_library_dir() if installed else _scratch.path_join("work/nothing"))
		var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		root.add_child(main)
		await process_frame
		check((main.get("installs").call("current") as Dictionary).is_empty() != installed, "the window with%s Zenith" % ("" if installed else "out"))
		for p: Array in main.get("PAGES"):
			var id := str(p[0])
			main.call("open_page", id)
			for i in 3:
				await process_frame
			var made: Dictionary = main.get("_pages")
			check(str(main.get("current_page")) == id and made.has(id) and (made[id][0] as Control).get_child_count() > 0, "the page %s is there" % id)
		if installed:
			await _worlds_list(main.get("_pages")["worlds"][0])
		main.queue_free()
		for i in 3:
			await process_frame
