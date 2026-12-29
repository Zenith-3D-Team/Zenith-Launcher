extends SceneTree
## Factorio's saves played as they are: which Zenith is given the save itself and which a copy, with which start options, and
## that nothing the launcher does changes a file of Factorio's or of Zenith's own notes. In the real window, with made-up
## versions, saves and notes; no Zenith is started.
##   -s res://tests/in_place_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")

const SAVE_BACK := "mod/factorio-3d-bridge/scripts/save_back.lua"  # docs/SAVES-IN-PLACE.md, "What the launcher needs"
const NEW := "0.3.4"
const OLD := "0.3.3"

var main: Control
var scratch := ""
var theirs := ""  # Factorio's saves
var mine := ""  # Zenith's
var lines: Array = []  # the start options of each Zenith that would have been started
var passed := 0
var failed := 0


func _initialize() -> void:
	_as_packed()
	_run()


## From here on res:// is read as in the packed launcher, where it is a pack and knows nothing of the disk's links (as in
## removal_test.gd).
func _as_packed() -> void:
	var here := Args.value("--scratch=").trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(here)
	var packer := PCKPacker.new()
	packer.pck_start(here + "packed.pck")
	packer.add_file_from_buffer("res://packed.txt", "packed".to_utf8_buffer())
	packer.flush()
	var res := DirAccess.open("res://") if ProjectSettings.load_resource_pack(here + "packed.pck", false) else null
	check(res != null and res.read_link(here) == here, "res:// is read as in the packed launcher")


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got)])


func _frames(n := 4) -> void:
	for i in n:
		await process_frame


func _file(path: String, text := "x", ago := 1000) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	_age(path, ago)


## Godot can't set a file's time.
func _age(path: String, ago: int) -> void:
	OS.execute(Args.value("--python="), ["-c", "import os,sys,time; os.utime(sys.argv[1],(time.time()-int(sys.argv[2]),)*2)", path, str(ago)])


## Every file under `path` with its size, time and contents.
func _state(path: String) -> Dictionary:
	var out := {}
	for file in DirAccess.get_files_at(path):
		var full := path.path_join(file)
		out[full] = [FileAccess.get_size(full), FileAccess.get_modified_time(full), FileAccess.get_md5(full)]
	for sub in DirAccess.get_directories_at(path):
		out[path.path_join(sub)] = "folder"
		out.merge(_state(path.path_join(sub)))
	return out


func _zenith(version: String) -> String:
	return Paths.default_library_dir().path_join(version)


func _run() -> void:
	check(InPlace.on, "on as it is delivered")
	InPlace.on = false
	scratch = Args.value("--scratch=").replace("\\", "/").trim_suffix("/")
	OS.set_environment("APPDATA", scratch.path_join("appdata"))
	OS.set_environment("HOME", scratch.path_join("home"))
	theirs = scratch.path_join("appdata/Factorio/saves")
	mine = Paths.zenith_user_dir().path_join("saves")
	var program := scratch.path_join("factorio/bin/x64").path_join("factorio.exe" if OS.get_name() == "Windows" else "factorio")
	_file(program)
	_file(scratch.path_join("factorio/data/base/info.json"), JSON.stringify({"version": "2.1.30"}))
	DirAccess.make_dir_recursive_absolute(scratch.path_join("factorio/data/base/graphics/icons"))  # without it, it is the download for servers
	_setting({})
	for version: String in [OLD, NEW]:
		_file(_zenith(version).path_join(Paths.program_name()))
		_file(_zenith(version).path_join("BUILD.json"), JSON.stringify({"version": version, "channel": "public"}))
		_file(_zenith(version).path_join(Installs.MARKER))
	_file(_zenith(NEW).path_join(SAVE_BACK))
	_pack(NEW, ["play-in-place"])
	_file(theirs.path_join("Base.zip"), "factorio's base", 5000)
	_file(theirs.path_join("Friends/Deep.zip"), "deep", 6000)
	_file(theirs.path_join("_autosave1.zip"), "auto", 50)
	_file(mine.path_join("Mine.zip"), "mine", 9000)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames()
	while main.dialog_open():
		main.close_dialog()
		await _frames()
	main.game.run = func(exe: String, line: PackedStringArray) -> int:
		lines.append([exe] + Array(line))
		return 999999
	(main.game.get_child(0) as Timer).stop()
	await _tests()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


func _tests() -> void:
	await _as_delivered()
	await _not_now()
	await _made_there()
	await _names_in_options()
	InPlace.on = true
	await _table()
	await _versions()
	await _own_options()
	await _links()
	await _new_worlds()
	await _last()
	await _held()
	await _named()
	await _listed()
	await _pages()
	await _untouched()
	_removal()


## The pack of a version, with the file that says which options for the launcher it knows (none: without that file).
func _pack(version: String, options: Array) -> void:
	var pack := PCKPacker.new()
	pack.pck_start(_zenith(version).path_join("Zenith.pck"))
	pack.add_file_from_buffer("res://data/%s" % ("launcher.json" if not options.is_empty() else "other.json"), JSON.stringify({"options": options}).to_utf8_buffer())
	pack.flush()
	_age(_zenith(version).path_join("Zenith.pck"), 3000 + options.size())


## A folder by another name: a junction, on Linux a symbolic link. DirAccess.remove_absolute() takes only the link away.
func _link(at: String, to: String) -> void:
	if OS.get_name() == "Windows":
		OS.execute("cmd.exe", ["/c", "mklink", "/J", at.replace("/", "\\"), to.replace("/", "\\")])
	else:
		DirAccess.open(at.get_base_dir()).create_link(to, at)


## Zenith's settings as Zenith writes them, behind the launcher's back.
func _setting(values: Dictionary, damaged := false) -> void:
	var text := "[factorio]\n\nexecutable=\"%s\"\n" % scratch.path_join("factorio")
	for key: String in values:
		text += "%s=%s\n" % [key, var_to_str(values[key])]
	_file(Paths.zenith_settings_file(), "[factorio\nsave_mode=" if damaged else text)


## Of the settings the launcher keeps in memory; whether saves are played as they are is never among them.
func _read_again() -> void:
	main.zenith._stamp = -1
	main.zenith.reload()


func _extra(text: String) -> void:
	main.config.set_value("game", "extra_args", text)


## Plays or makes a world, and gives the options Zenith was started with (after "--" and the player's own), or [].
func _started(work: Callable) -> Array:
	lines.clear()
	await work.call()
	main.game._pid = -1
	main.game.changed.emit()
	if lines.size() != 1:
		return []
	var line: Array = lines[0]
	for a: String in main.game.split_args(str(main.config.get_value("game", "extra_args"))):
		line.erase(a)  # the first of that name: theirs come before the start's own
	return line.slice(2).filter(func(a: String) -> bool: return not a.begins_with("--factorio="))


# --- switched off --------------------------------------------------------------------------------------------

## Switched off, and with a Zenith that can do everything.
func _as_delivered() -> void:
	var base := theirs.path_join("Base.zip")
	var before := _state(theirs)
	main.installs.select(_zenith(NEW))
	InPlace.on = true
	check(main.game.in_place(), "(this Zenith could)")
	InPlace.on = false
	check(not main.game.in_place(), "switched off it isn't done")
	var there := []
	for work: Callable in [main.game.play_save.bind(base), main.game.play_save.bind(theirs.path_join("Friends/Deep.zip")), func() -> void: main.game.new_world("Fresh", "lakes", "7"),
			func() -> void: main.game.start()]:
		there.append(await _started(work))
		check(lines.size() == 1 and not str(lines).to_lower().contains(theirs.to_lower()), "nothing of Factorio's is on the line", lines)
	check(there == [["--menu-launch=" + mine.path_join("Base.zip")], ["--menu-launch=" + mine.path_join("Deep.zip")], ["--menu-new=Fresh:lakes:7"], []], "copies are played, and a new world is made in Zenith's folder", there)
	check(FileAccess.get_file_as_string(mine.path_join("Base.zip")) == "factorio's base" and _state(theirs) == before, "of the very save, which stays as it was")
	for f: String in ["Base.zip", "Deep.zip"]:
		DirAccess.remove_absolute(mine.path_join(f))
	# The player's own options for what is switched off.
	for option: String in ["\"--play-in-place=%s\"" % base, "--new-worlds=factorio", "--x --new-worlds=factorio --save-mode=in-place"]:
		_extra(option)
		check(await _plain() == [], "%s among the player's options: Zenith isn't started" % option, lines)
	_extra("--new-worlds=zenith")
	check(await _plain() == ["--new-worlds=zenith"], "but with the other value it is", lines)
	_extra("")
	main.config.set_value("worlds", "played", {})


## What is Zenith's alone, and Zenith moving the saves together.
func _not_now() -> void:
	var base := theirs.path_join("Base.zip")
	for half: String in ["Half.zip.zenith-old", "Base.zip.zenith-part"]:
		for dir: String in [theirs, mine]:
			_file(dir.path_join(half), "all there is")
	var before := [_state(theirs), _state(mine)]
	check(not _names().any(func(f: String) -> bool: return f.contains("zenith-")), "they aren't listed", _names())
	for dir: String in [theirs, mine]:
		for half: String in ["Half.zip.zenith-old", "Base.zip.zenith-part"]:
			var path := dir.path_join(half)
			check(await main.saves.backup(path) != "" and main.saves.rename(path, "Other") != "" and main.saves.trash(path) != "" and await main.saves.duplicate(path) != "" and await main.saves.restore(path) == ""
				and await main.saves.bring_in(path) == "", "nothing is done with %s" % half)
		check(await _started(main.game.play_save.bind(dir.path_join("Half.zip"))) == [], "nor played")
	check(await main.saves.bring_in(mine.path_join("Half.zip")) == "" and main.saves.error == InPlace.CAUGHT, "and it says that Zenith brings it back", main.saves.error)
	check(await main.saves.bring_in(theirs.path_join("Half.zip")) == "" and main.saves.error == InPlace.CAUGHT, "one of Factorio's too", main.saves.error)
	check([_state(theirs), _state(mine)] == before, "all of it is as it was")
	for dir: String in [theirs, mine]:
		for half: String in ["Half.zip.zenith-old", "Base.zip.zenith-part"]:
			DirAccess.remove_absolute(dir.path_join(half))
	# While saves are moved.
	var mark := Paths.zenith_user_dir().path_join("saves-moving.json")
	var now := Time.get_unix_time_from_system()
	var asked: Array = []
	var ask: Callable = main.game.ask_zenith
	main.game.ask_zenith = func(pid: int) -> bool:
		asked.append(pid)
		return pid == 41
	before = [_state(theirs), _state(mine)]
	_file(mark, JSON.stringify({"pid": 41, "began": now - 9000, "at": now - 7000}))
	for work: Callable in [main.game.play_save.bind(base), main.game.play_save.bind(mine.path_join("Mine.zip")), func() -> void: main.game.new_world("Fresh"), func() -> void: main.game.start()]:
		check(await _started(work) == [] and lines.is_empty(), "nothing is started while Zenith moves the saves", lines)
	var my := mine.path_join("Mine.zip")
	check(await main.saves.backup(my) == InPlace.MOVING and main.saves.rename(my, "Other") == InPlace.MOVING and main.saves.trash(my) == InPlace.MOVING and await main.saves.duplicate(my) == InPlace.MOVING
		and str(await main.installs.remove(_zenith(OLD))).contains("moving your saves"), "and no save is touched, nor a version removed")
	check([_state(theirs), _state(mine)] == before and asked.has(41), "all is as it was")
	for old: Dictionary in [{"pid": 42, "at": now}, {"pid": 41, "at": now - 7300}, {"pid": 41}, {"at": now}, {"pid": "41", "at": now}, {"pid": 0, "at": now}, {}]:
		_file(mark, JSON.stringify(old))
		check(not main.game.moving(), "a mark that counts for nothing: %s" % old)
	_file(mark, "{\"pid\": 41, ")
	check(not main.game.moving() and await _started(main.game.play_save.bind(base)) != [], "nor a broken one")
	DirAccess.remove_absolute(mark)
	main.game.ask_zenith = ask
	check(ask.call(OS.get_process_id()) and not ask.call(4), "a Zenith is known by its number")


## A world of Zenith 0.3.4 lies in Factorio's folder. Where it is played as a copy, that is said beside the button.
func _made_there() -> void:
	const TWO := "the two go on separately"
	var base := theirs.path_join("Base.zip")
	_choices(JSON.stringify({"worlds": {"x": {"path": base, "made": true}}}), 10)
	main.open_page("worlds")
	var page: Control = main._pages["worlds"][0]
	main.installs.select(_zenith(OLD))
	await _again(page)
	var words: String = await _choose(page, base)
	check(_button("Play a copy", page._side) != null and words.contains(TWO) and words.contains("choose Zenith 0.3.4 or newer"), "%s: a copy, and the two go on separately" % OLD, words)
	check(not (await _choose(page, theirs.path_join("Friends/Deep.zip")) as String).contains(TWO), "not said of a save of Factorio's own")
	main.installs.select(_zenith(NEW))
	await _again(page)
	words = await _choose(page, base)
	check(_button("Play a copy", page._side) != null and words.contains(TWO) and words.contains("press Load game in Zenith"), "%s, switched off: the same, and how to play it itself" % NEW, words)
	InPlace.on = true
	await _again(page)
	words = await _choose(page, base)
	check(_button("Play", page._side) != null and not words.contains(TWO), "switched on it is played itself", words)
	# Both ways round.
	main.installs.select(_zenith(OLD))
	check(await _started(main.game.play_save.bind(base)) == ["--menu-launch=" + mine.path_join("Base.zip")], "made in %s and played with %s: a copy" % [NEW, OLD], lines)
	_file(mine.path_join("Base.zip"), "played on in the copy", 5)
	main.installs.select(_zenith(NEW))
	check(await _started(main.game.play_save.bind(base)) == ["--play-in-place=" + base], "and with %s the world itself again" % NEW, lines)
	check(await _started(main.game.play_save.bind(mine.path_join("Base.zip"))) == ["--menu-launch=" + mine.path_join("Base.zip")] and _names().count("Base.zip") == 2, "the copy is a save of its own", lines)
	check(FileAccess.get_file_as_string(base) == "factorio's base" and FileAccess.get_file_as_string(mine.path_join("Base.zip")) == "played on in the copy", "and neither was written over")
	InPlace.on = false
	DirAccess.remove_absolute(mine.path_join("Base.zip"))
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("save-choices.json"))
	main.config.set_value("worlds", "played", {})


## Zenith started without a world: all its options but Factorio's place, or [] when it wasn't.
func _plain() -> Array:
	lines.clear()
	main.game.start()
	main.game._pid = -1
	return (lines[0] as Array).slice(2).filter(func(a: String) -> bool: return not a.begins_with("--factorio=")) if lines.size() == 1 else []


## An older Zenith looks a bare name up in its saves folder, and plays what it finds there.
func _names_in_options() -> void:
	var before := _state(theirs)
	for version: String in [OLD, NEW]:
		main.installs.select(_zenith(version))
		# The folder is Zenith's own, whatever names Factorio's.
		_setting({"saves": theirs})
		_read_again()
		check(await _plain() == ["--saves-dir=" + mine], "%s, with its saves set to Factorio's folder: it is given its own" % version, lines)
		_setting({})
		_read_again()
		_extra("\"--saves-dir=%s\"" % theirs)
		check(await _plain() == ["--saves-dir=" + mine, "--saves-dir=" + theirs], "with an option too, and ours is the first", lines)
		_extra("--settings-file=C:/other.cfg")
		check((await _plain()).has("--saves-dir=" + mine), "and with settings the launcher doesn't know", lines)
		var other := scratch.path_join("my worlds")
		_extra("\"--saves-dir=%s\"" % other)
		check(await _plain() == ["--saves-dir=" + other], "another folder of the player's stays", lines)
		_extra("")
		check(await _plain() == [] and lines.size() == 1, "and nothing is added when all is as usual", lines)
		# What an option names.
		var back := theirs.replace("/", "\\")
		for bad: String in ["--menu-launch=Base", "--menu-launch=Base.zip", "\"--menu-launch=%s/Base.zip\"" % theirs, "\"--menu-launch=%s/Friends/../Base.zip\"" % theirs,
				"--menu-launch=saves/Base.zip", "--menu-launch=./Base.zip", "\"--menu-launch=user://saves/Base.zip\"", "--menu-launch=../Base.zip"]:
			_extra("--x " + bad)
			check(await _plain() == [], "%s: not started with %s" % [version, bad], lines)
		if OS.get_name() == "Windows":
			_extra("\"--menu-launch=%s\\Base.zip\"" % back)
			check(await _plain() == [], "nor with Windows' own slashes", lines)
			_extra("\"--menu-launch=%s\"" % theirs.path_join("Base.zip").substr(2))
			check(await _plain() == [], "nor without the drive", lines)
		for good: String in ["--menu-launch=Mine", "--menu-launch=Nowhere", "--menu-host=Mine:34197", "--menu-host=Mine", "--menu-new=Fresh:lakes", "\"--menu-launch=%s\"" % mine.path_join("Mine.zip")]:
			_extra(good)
			check(await _plain() == Array(main.game.split_args(good)), "%s: started with %s" % [version, good], lines)
		_extra("")
	# Zenith's own folder is a link into Factorio's: then every name in it is one of Factorio's.
	DirAccess.rename_absolute(mine, scratch.path_join("mine for now"))
	_link(mine, theirs)
	for bad: String in ["--menu-launch=Base", "--menu-host=Base:34197", "--menu-host=Base", "--menu-new=Fresh"]:
		_extra(bad)
		check(await _plain() == [], "through a link: not started with %s" % bad, lines)
	_extra("")
	check(await _started(func() -> void: main.game.new_world("Fresh")) == [], "nor is a new world made there", lines)
	check(str(main.game.new_world_problem("Fresh", "default", "")).contains("leads into Factorio's own folder"), "and the form says why", main.game.new_world_problem("Fresh", "default", ""))
	DirAccess.remove_absolute(mine)
	DirAccess.rename_absolute(scratch.path_join("mine for now"), mine)
	check(_state(theirs) == before, "and Factorio's folder is as it was")


# --- which Zenith gets what ----------------------------------------------------------------------------------------

func _table() -> void:
	var base := theirs.path_join("Base.zip")
	var before := _state(theirs)
	var copy := ["--menu-launch=" + mine.path_join("Base.zip")]
	var itself := ["--play-in-place=" + base]
	for row: Array in [  # version, Zenith's setting (null: none), the player's options, played as it is
			[NEW, null, "", true], [NEW, "in_place", "", true], [NEW, "copy", "", false], [NEW, "", "", false], [NEW, "something new", "", false],
			[NEW, null, "--x --save-mode=copy", false], [NEW, null, "\"--save-mode=copy\" --save-mode=in-place", false], [NEW, null, "--save-mode=in-place", true],
			[NEW, null, "--save-mode copy", false], [NEW, "copy", "--save-mode=in-place", false], [NEW, null, "--settings-file=C:/other.cfg", false], [NEW, null, "--x=save-mode", true],
			[OLD, null, "", false], [OLD, "in_place", "", false], [OLD, "copy", "", false], [OLD, "in_place", "--save-mode=in-place", false]]:
		main.installs.select(_zenith(row[0]))
		_setting({} if row[1] == null else {"save_mode": row[1]})
		_extra(row[2])
		var got := await _started(main.game.play_save.bind(base))
		if str(row[2]).begins_with("--settings-file"):
			check(not got.is_empty() and got.pop_front() == "--saves-dir=" + mine, "with other settings Zenith is told its folder for saves", lines)
		check(got == (itself if row[3] else copy), "%s, setting %s, options \"%s\": %s" % [row[0], row[1], row[2], "the save itself" if row[3] else "a copy"], got)
		check(main.game.in_place() == bool(row[3]), "and the pages say the same")
		check(str(lines[0][0]).begins_with(_zenith(row[0]) + "/"), "with that version")
	_extra("")
	_setting({}, true)
	main.installs.select(_zenith(NEW))
	check(await _started(main.game.play_save.bind(base)) == copy, "a settings file that can't be read: a copy")
	DirAccess.remove_absolute(Paths.zenith_settings_file())
	check(main.game.in_place(), "none at all: as Zenith does without one")
	_setting({})
	check(await _started(main.game.play_save.bind(mine.path_join("Mine.zip"))) == ["--menu-launch=" + mine.path_join("Mine.zip")], "a save of Zenith's own as ever")
	check(await _started(main.game.play_save.bind(theirs.path_join("Friends/Deep.zip"))) == ["--play-in-place=" + theirs.path_join("Friends/Deep.zip")], "one in a folder of Factorio's")

	# What isn't a save in the folder Zenith knows as Factorio's is never given as it is.
	_file(scratch.path_join("factorio/config-path.cfg"), "use-system-read-write-data-directories=false")
	var unpacked := scratch.path_join("factorio/saves/Elsewhere.zip")
	_file(unpacked, "elsewhere")
	check(await _started(main.game.play_save.bind(unpacked)) == ["--menu-launch=" + mine.path_join("Elsewhere.zip")], "a save of a Factorio unpacked from a zip, which Zenith would keep no untouched copy of: a copy", lines)
	var other := scratch.path_join("elsewhere/World.zip")
	_file(other, "world")
	check(await _started(main.game.play_save.bind(other)) == ["--menu-launch=" + mine.path_join("World.zip")], "nor is a file from anywhere else")
	check(await _started(main.game.play_save.bind(theirs.path_join("../saves/../secret.zip"))) == [], "nor one beside the saves folder")
	DirAccess.remove_absolute(scratch.path_join("factorio/config-path.cfg"))

	# Whoever calls start(), an older Zenith isn't given a save of Factorio's.
	main.installs.select(_zenith(OLD))
	check(await _started(func() -> void: main.game.start(["--play-in-place=" + base])) == [], "start() itself refuses it for %s" % OLD, lines)
	check(await _started(func() -> void: main.game.start(["--menu-launch=" + base])) == [], "with the option it knows too", lines)
	main.installs.select(_zenith(NEW))
	check(await _started(func() -> void: main.game.start(["--play-in-place=" + base])) == itself, "and not for %s" % NEW)
	check(await _started(func() -> void: main.game.start(["--menu-launch=" + base])) == [], "which isn't given one with the old option either", lines)
	# The version's folder changes under the launcher.
	DirAccess.remove_absolute(_zenith(NEW).path_join(SAVE_BACK))
	check(await _started(main.game.play_save.bind(base)) == copy, "the version was replaced by one that can't: a copy, though the launcher never looked at the folder again")
	_file(_zenith(NEW).path_join(SAVE_BACK))
	check(_state(theirs) == before, "and Factorio's folder is as it was")
	for made: String in ["Base.zip", "Elsewhere.zip", "World.zip"]:
		DirAccess.remove_absolute(mine.path_join(made))
	main.config.set_value("worlds", "played", {})


## A version is known by its own files, whatever else lies in its folder.
func _versions() -> void:
	var base := theirs.path_join("Base.zip")
	var copy := ["--menu-launch=" + mine.path_join("Base.zip")]
	var build := _zenith(NEW).path_join("BUILD.json")
	var is_new := FileAccess.get_file_as_string(build)
	for said: String in [JSON.stringify({"version": OLD}), JSON.stringify({"version": "unknown"}), "{\"version\": \"0.3.4", ""]:
		_file(build, said)
		check(await _started(main.game.play_save.bind(base)) == ["--play-in-place=" + base], "its pack has the sign, and BUILD.json says %s: it can" % said, lines)
	# 0.3.3 unpacked over it: BUILD.json and the pack are 0.3.3's, and save_back.lua is left.
	_file(build, JSON.stringify({"version": OLD}))
	_pack(NEW, [])
	check(await _started(main.game.play_save.bind(base)) == copy, "an older version unpacked over it: a copy", lines)
	_file(build, is_new)
	for options: Array in [[], ["something-else"]]:
		_pack(NEW, options)
		check(await _started(main.game.play_save.bind(base)) == copy, "its pack says it knows %s: a copy" % [options], lines)
	DirAccess.remove_absolute(_zenith(NEW).path_join("Zenith.pck"))
	check(await _started(main.game.play_save.bind(base)) == copy, "no pack: a copy", lines)
	_file(_zenith(NEW).path_join("Zenith.pck"), "GDPC and no more")
	check(await _started(main.game.play_save.bind(base)) == copy, "a damaged one: a copy", lines)
	_pack(NEW, ["other", "play-in-place"])
	check(await _started(main.game.play_save.bind(base)) == ["--play-in-place=" + base], "with all of it the save itself", lines)
	DirAccess.remove_absolute(mine.path_join("Base.zip"))


## An option of the player's own that leads to another world or page.
func _own_options() -> void:
	var base := theirs.path_join("Base.zip")
	var line := func(extra: String, work: Callable) -> Array:
		_extra(extra)
		lines.clear()
		await work.call()
		main.game._pid = -1
		_extra("")
		return (lines[0] as Array).slice(2).filter(func(a: String) -> bool: return not a.begins_with("--factorio=")) if lines.size() == 1 else []
	for other: String in ["--menu-launch=Other", "--menu-new=Other", "--menu-host=Other", "--menu-connect=pc:1", "--play-in-place=C:/Other.zip", "--menu=settings"]:
		check(await line.call("--x %s --y" % other, main.game.play_save.bind(base)) == ["--x", "--y", "--play-in-place=" + base], "%s doesn't win over the world that was chosen" % other, lines)
	check(await line.call("--menu-launch=Other", main.game.play_save.bind(mine.path_join("Mine.zip"))) == ["--menu-launch=" + mine.path_join("Mine.zip")], "nor over one of Zenith's", lines)
	check(await line.call("--menu-launch=Other", func() -> void: main.game.start()) == ["--menu-launch=Other"], "started without a world it does what it says", lines)
	main.installs.select(_zenith(OLD))
	check(await line.call("\"--menu-launch=%s\"" % base, func() -> void: main.game.start()) == [], "but never with a save of Factorio's", lines)
	main.installs.select(_zenith(NEW))


## Factorio's saves folder is a link to a folder that Zenith's setting names by its own name.
func _links() -> void:
	var real := scratch.path_join("other disk/x")
	DirAccess.make_dir_recursive_absolute(real.get_base_dir())
	DirAccess.rename_absolute(theirs, real)
	_link(theirs, real)
	_setting({"saves": real})
	_read_again()
	main.installs.select(_zenith(OLD))
	var before := _state(real)
	check(FileAccess.file_exists(theirs.path_join("Base.zip")), "(the link is there)")
	check(main.saves.is_factorios(real) and main.saves.zenith_dir() == mine, "the folder is Factorio's by either name", main.saves.zenith_dir())
	check(main.saves.rename(real.path_join("Base.zip"), "Other") != "" and main.saves.trash(real.path_join("Base.zip")) != "", "nothing in it is renamed or deleted")
	for path: String in [real.path_join("Base.zip"), theirs.path_join("Base.zip")]:
		check(await _started(main.game.play_save.bind(path)) == ["--saves-dir=" + mine, "--menu-launch=" + mine.path_join("Base.zip")], "%s gets a copy" % OLD, lines)
	check(_state(real) == before, "and the folder is as it was")
	# A folder in it that is a link.
	var deep := scratch.path_join("other disk/deep")
	DirAccess.make_dir_recursive_absolute(deep)
	_link(theirs.path_join("linked"), deep)
	check(main.saves.is_factorios(deep.path_join("A.zip")), "a linked folder in it is Factorio's too")
	DirAccess.remove_absolute(theirs.path_join("linked"))
	check(not main.saves.is_factorios(deep.path_join("A.zip")) and not main.saves.is_factorios(mine), "and another isn't")
	_setting({})
	_read_again()
	# Zenith's usual folder is the link.
	DirAccess.remove_absolute(mine.path_join("Base.zip"))
	DirAccess.rename_absolute(mine, scratch.path_join("mine for now"))
	_link(mine, real)
	before = _state(real)
	check(await _started(main.game.play_save.bind(theirs.path_join("Base.zip"))) == [] and _state(real) == before, "with Zenith's folder leading there nothing is copied into it", lines)
	DirAccess.remove_absolute(mine)
	DirAccess.rename_absolute(scratch.path_join("mine for now"), mine)
	DirAccess.remove_absolute(theirs)
	DirAccess.rename_absolute(real, theirs)
	main.installs.select(_zenith(NEW))


# --- new worlds ----------------------------------------------------------------------------------------------------

func _new_worlds() -> void:
	var before := _state(theirs)
	var make := func(name: String) -> Array: return await _started(func() -> void: main.game.new_world(name, "lakes", "7"))
	check(await make.call("Fresh") == ["--menu-new=Fresh:lakes:7", "--new-worlds=factorio", "--save-mode=in-place"], "a new world is made among Factorio's", lines)
	check(await make.call("Base") == [], "not under the name of a save there", lines)
	check(await make.call("bAsE") == [] or OS.get_name() != "Windows", "nor with its letters in another size, where that is the same file", lines)
	check(await make.call("Mine") == [], "nor under that of a world of Zenith's", lines)
	_file(theirs.path_join("Halfway.zip.zenith-old"), "the player's only save")
	check(await make.call("Halfway") == [], "nor under one that Zenith was stopped in the middle of writing", lines)
	DirAccess.remove_absolute(theirs.path_join("Halfway.zip.zenith-old"))
	_setting({"saves": theirs})
	_read_again()
	check(await make.call("Fresh") == ["--saves-dir=" + mine, "--menu-new=Fresh:lakes:7", "--new-worlds=factorio", "--save-mode=in-place"], "with Zenith's saves set to Factorio's folder the way back is told as ever", lines)
	_setting({"save_mode": "copy"})
	_read_again()
	check(await make.call("Fresh") == ["--menu-new=Fresh:lakes:7"] and await make.call("Base") != [] and await make.call("Mine") == [], "with the setting to copy: in Zenith's folder, as before", lines)
	_setting({})
	main.installs.select(_zenith(OLD))
	check(await make.call("Fresh") == ["--menu-new=Fresh:lakes:7"], "and for %s" % OLD, lines)
	main.installs.select(_zenith(NEW))
	check(_state(theirs) == before, "Factorio's folder is as it was")


# --- the last world ------------------------------------------------------------------------------------------------

func _choices(text: String, ago: int) -> void:
	_file(Paths.zenith_user_dir().path_join("save-choices.json"), text, ago)


func _last_name() -> String:
	return str((main.saves.latest() as Dictionary).get("name", ""))


func _last() -> void:
	var base := theirs.path_join("Base.zip")
	main.config.set_value("worlds", "played", {})
	check(_last_name() == "Mine", "Factorio's saves are newer, but Zenith never played one", _last_name())
	var says := JSON.stringify({"last": base, "worlds": {}})
	_choices(says, 3000)
	check(_last_name() == "Base", "Zenith notes one as its last: that one", _last_name())
	check(int(main.saves.latest()["played"]) == int(FileAccess.get_modified_time(Paths.zenith_user_dir().path_join("save-choices.json"))), "played when Zenith wrote that down")
	_choices(says.replace("/", "\\\\"), 3000)
	check(_last_name() == "Base" or OS.get_name() != "Windows", "also with Windows' own slashes", _last_name())
	_choices(says, 20000)
	check(_last_name() == "Mine", "a world of Zenith's saved after that note is newer", _last_name())
	var now := int(Time.get_unix_time_from_system())
	main.config.set_value("worlds", "played", {main.saves._key(theirs.path_join("Friends/Deep.zip")): now - 2000})
	_choices(says, 3000)
	check(_last_name() == "Deep", "started from here after that note", _last_name())
	_choices(says, 1500)
	check(_last_name() == "Base", "and before it", _last_name())
	_choices(JSON.stringify({"last": theirs.path_join("Gone.zip")}), 10)
	check(_last_name() == "Deep", "a save that is gone is passed over", _last_name())
	for bad: String in ["{\"last\": ", "[1, 2]", "{\"last\": 5}", "{\"last\": null}", "{\"last\": {\"a\": 1}}", ""]:
		_choices(bad, 10)
		check(_last_name() == "Deep", "save-choices.json is \"%s\"" % bad, _last_name())
	_choices(says, 10)
	main.installs.select(_zenith(OLD))
	check(_last_name() == "Mine", "for %s a save of Factorio's isn't one to go on with" % OLD, _last_name())
	main.installs.select(_zenith(NEW))
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("save-choices.json"))
	main.config.set_value("worlds", "played", {})
	check(_last_name() == "Mine", "no such file: as before", _last_name())


# --- what Zenith holds ---------------------------------------------------------------------------------------------

func _words(node: Node) -> String:
	var out: Array = []
	for c in node.find_children("*", "Control", true, false):
		if (c is Label or c is Button) and (c as Control).is_visible_in_tree():
			out.append(str(c.get("text")))
	return "\n".join(out)


func _held() -> void:
	const SAYS := "may have newer progress of this world"
	var base := theirs.path_join("Base.zip")
	var playing := Paths.zenith_user_dir().path_join("server-data/playing")
	var line := func() -> String: return InPlace.held_line(main, base, "Play")
	check(line.call() == "", "nothing held, nothing said", line.call())
	var note := {"path": base, "name": "Base", "working": playing.path_join("Base.zip"), "pending": true}
	_file(playing.path_join("Base.zip"), "played on")
	_file(playing.path_join("world.json"), JSON.stringify(note))
	check(line.call().contains(SAYS), "Zenith's copy may hold more than the save", line.call())
	var held := _state(playing)
	check(await _started(main.game.play_save.bind(base)) == ["--play-in-place=" + base], "Zenith is started with the same path, and does the rest")
	check(_state(playing) == held, "and what is held is left alone")
	for off: Dictionary in [{"pending": false}, {"pending": "true"}, {"working": playing.path_join("Gone.zip")}, {"path": theirs.path_join("Other.zip")}]:
		_file(playing.path_join("world.json"), JSON.stringify(note.merged(off, true)))
		check(line.call() == "", "not with %s" % off, line.call())
	_file(playing.path_join("world.json"), "{\"pending\": tr")
	check(line.call() == "", "nor with a damaged note", line.call())
	_file(Paths.zenith_settings_file(), "")
	check(not main.game.in_place(), "an empty settings file may have said \"Always play a copy\"")
	_setting({})
	_file(playing.path_join("kept/Base 2026-01-02 03-04.zip"), "kept")
	_file(playing.path_join("kept/Base 2026-01-02 03-04.json"), JSON.stringify(note))
	check(line.call().contains(SAYS), "put aside by Zenith: said too", line.call())
	_setting({"server_data": scratch.path_join("server")})
	_read_again()
	check(line.call() == "" and InPlace.data_dir(main) == scratch.path_join("server"), "looked for where Zenith's server has its files", InPlace.data_dir(main))
	_extra("--server-data=C:/given")
	check(InPlace.data_dir(main) == "C:/given", "the player's option before its setting")
	_extra("")
	_setting({})
	_read_again()
	for f: String in ["kept/Base 2026-01-02 03-04.zip", "kept/Base 2026-01-02 03-04.json", "Base.zip", "world.json"]:
		DirAccess.remove_absolute(playing.path_join(f))


## After a crash Zenith knows what it holds by the save's place alone: under another name the save would be cut off from it.
func _named() -> void:
	const FIRST := "Start Zenith once with this world first"
	var my := mine.path_join("Mine.zip")
	var other := mine.path_join("Other.zip")
	var playing := Paths.zenith_user_dir().path_join("server-data/playing")
	var note := {"path": my, "name": "Mine", "working": playing.path_join("Mine.zip"), "pending": true, "began": int(Time.get_unix_time_from_system()) - 3000}
	var said := [""]
	var refused := func() -> bool:
		var why: String = main.saves.rename(my, "Other")
		var no: bool = why.contains(FIRST) and FileAccess.file_exists(my) and InPlace.waits(main, my).contains(FIRST)
		said[0] = why
		# Back under its name before anything else is asked: Windows refuses while a virus scanner, say, has the file open.
		var until := Time.get_ticks_msec() + 5000
		while FileAccess.file_exists(other) and DirAccess.rename_absolute(other, my) != OK and Time.get_ticks_msec() < until:
			OS.delay_msec(5)
		if FileAccess.file_exists(other):
			check(false, "the test's save has its name back")
		return no
	check(not refused.call(), "nothing held: it is renamed")
	_file(playing.path_join("Mine.zip"), "played on", 500)
	_file(playing.path_join("world.json"), JSON.stringify(note))
	check(refused.call(), "Zenith's copy is newer: it isn't", [said, FileAccess.file_exists(my), InPlace.held(main)])
	check(InPlace.waits(main, theirs.path_join("Base.zip")) == "", "another save has nothing to do with it")
	main.open_page("worlds")
	await _frames(8)
	var page: Control = main._pages["worlds"][0]
	await _choose(page, my)
	_button("Delete", page._side).pressed.emit()
	await _frames()
	check(main.dialog_open() and _words(main).contains(FIRST), "before it is deleted the same is said")
	main.close_dialog()
	await _frames()
	check(FileAccess.file_exists(my), "and nothing is deleted unasked")
	# A crash with nothing but autosaves since.
	note["pending"] = false
	_file(playing.path_join("world.json"), JSON.stringify(note))
	check(not refused.call(), "all of it is in the save")
	_file(playing.path_join("_autosave2.zip"), "auto", 400)
	check(refused.call(), "a newer autosave of a session that crashed")
	for off: Dictionary in [{"ended": true}, {"discarded": true}, {"path": theirs.path_join("Base.zip")}, {"began": int(Time.get_unix_time_from_system())}]:
		_file(playing.path_join("world.json"), JSON.stringify(note.merged(off, true)))
		check(not refused.call(), "not with %s" % off)
	DirAccess.remove_absolute(playing.path_join("world.json"))
	DirAccess.remove_absolute(playing.path_join("_autosave2.zip"))
	# Put aside by Zenith.
	var kept := playing.path_join("kept/Mine 2026-01-02 03-04")
	_file(kept + ".zip", "kept", 400)
	_file(kept + ".json", JSON.stringify(note))
	check(refused.call(), "what it put aside and still offers")
	_file(kept + ".json", JSON.stringify(note.merged({"offer": false})))
	check(not refused.call(), "the player went on from the save instead: never asked again, so nothing is in the way")
	_file(kept + ".json", JSON.stringify(note))
	_choices(JSON.stringify({"worlds": {"x": {"path": my, "at": int(Time.get_unix_time_from_system()) - 100}, "y": 3}}), 10)
	check(not refused.call(), "nor when Zenith has saved that world since")
	for f: String in [kept + ".zip", kept + ".json", playing.path_join("Mine.zip"), Paths.zenith_user_dir().path_join("save-choices.json")]:
		DirAccess.remove_absolute(f)


# --- the pages -----------------------------------------------------------------------------------------------------

func _names() -> Array:
	return (main.saves.list() as Array).map(func(s: Dictionary) -> String: return str(s["path"]).get_file())


func _listed() -> void:
	var half := ["Base.zip.zenith-part", "Base.zip.zenith-old", "Base.tmp.zip", "Base.bak.zip"]
	for f: String in half:
		_file(theirs.path_join(f), "half")
	var names := _names()
	check(names.size() == 4 and not half.any(func(f: String) -> bool: return names.has(f)), "what is half written isn't listed", names)
	check(await _started(main.game.play_save.bind(theirs.path_join("Base.tmp.zip"))) != ["--play-in-place=" + theirs.path_join("Base.tmp.zip")], "nor played as it is")
	main.installs.select(_zenith(OLD))
	names = _names()
	check(not names.has(half[0]) and not names.has(half[1]), "for %s neither" % OLD, names)
	main.installs.select(_zenith(NEW))
	for f: String in half:
		DirAccess.remove_absolute(theirs.path_join(f))
	DirAccess.remove_absolute(mine.path_join("Base.tmp.zip"))


func _button(text: String, under: Node) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


## The Worlds page drawn again, as after a change.
func _again(page: Control) -> void:
	main.saves.changed.emit()
	await _frames(8)
	page._reload()
	await _frames(8)


func _choose(page: Control, path: String) -> String:
	page._show_save(path)
	await _frames()
	return _words(page._side)


func _pages() -> void:
	var base := theirs.path_join("Base.zip")
	main.open_page("worlds")
	await _frames(8)
	var page: Control = main._pages["worlds"][0]
	var rows := _words(page._rows)
	check(rows.contains("Base") and rows.contains("Mine") and not rows.contains("Zenith's saves") and not rows.contains("Factorio's saves") and not rows.contains("copy"), "one list, and no word of a copy", rows)
	var words: String = await _choose(page, base)
	check(_button("Play", page._side) != null and words.contains("Saving in Zenith goes back into this save. Zenith keeps a copy of it from before its first write.") and words.contains("Don't open it in Factorio at the same time"), "the button is Play, and it says where saving goes", words)
	check(_button("Back up", page._side) != null and _button("Backups", page._side) != null and _button("Delete", page._side) == null and _button("Rename", page._side) == null, "it can be backed up, and nothing that changes it is offered", words)
	_choices(JSON.stringify({"worlds": {"x": {"path": base, "made": true}}}), 10)
	words = await _choose(page, base)
	check(words.contains("goes back into this save.") and not words.contains("keeps a copy"), "of a world made in Zenith no copy is kept unasked, and none is promised", words)
	_choices(JSON.stringify({"worlds": {"x": {"path": base}, "y": 3}}), 10)
	var playing := Paths.zenith_user_dir().path_join("server-data/playing")
	_file(playing.path_join("world.json"), JSON.stringify({"path": base, "name": "Base", "pending": true}))
	words = await _choose(page, base)
	check(words.contains("keeps a copy") and words.contains("may have newer progress of this world than this save. If it has, Play goes on"), "what Zenith holds is said beside Play here too", words)
	check(not (await _choose(page, theirs.path_join("Friends/Deep.zip")) as String).contains("progress"), "and not at another world")
	DirAccess.remove_absolute(playing.path_join("world.json"))
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("save-choices.json"))
	words = await _choose(page, theirs.path_join("_autosave1.zip"))
	check(words.contains("autosave stays as it is") and not words.contains("goes back"), "an autosave of Factorio's is never written to, and it says so", words)
	# The version is another one by the time Play is pressed: the page still says the save itself.
	await _choose(page, base)
	main.config.set_value("library", "current", _zenith(OLD))
	check(_button("Play", page._side) != null, "(the page hasn't been drawn again)")
	check(await _started(func() -> void:
		_button("Play", page._side).pressed.emit()
		while lines.is_empty():
			await process_frame) == ["--menu-launch=" + mine.path_join("Base.zip")], "%s was chosen meanwhile: a copy" % OLD, lines)
	page._reload()
	await _frames(8)
	rows = _words(page._rows)
	words = await _choose(page, base)
	check(rows.contains("Zenith's saves") and rows.contains("Factorio's saves (loaded as a copy)") and _button("Play a copy", page._side) != null and words.contains("Factorio's own save stays as it is: Zenith plays a copy in its own folder.")
		and _button("Back up", page._side) == null, "and drawn again it reads as it did before", rows + words)
	main.open_page("play")
	await _frames()
	check(_words(main._pages["play"][0]).contains("Play a copy of one of yours"), "the Play page too")
	main.installs.select(_zenith(NEW))
	await _frames()
	check(_words(main._pages["play"][0]).contains("Play one of yours in 3D"), "until the newer one is used again")
	DirAccess.remove_absolute(mine.path_join("Base.zip"))
	# With no world yet.
	DirAccess.rename_absolute(mine.path_join("Mine.zip"), scratch.path_join("Mine.zip"))
	main.config.set_value("worlds", "played", {})
	main.saves.changed.emit()
	await _frames(6)
	words = _words(main._pages["play"][0]._stage)
	check(words.contains("Your first world") and words.contains("goes back into it") and not words.contains("plays a copy"), "the first world's text", words)
	DirAccess.rename_absolute(scratch.path_join("Mine.zip"), mine.path_join("Mine.zip"))
	# A save that goes while the page shows it.
	main.open_page("worlds")
	_file(theirs.path_join("Leaving.zip"), "leaving")
	main.saves.changed.emit()
	await _frames(8)
	await _choose(page, theirs.path_join("Leaving.zip"))
	DirAccess.remove_absolute(theirs.path_join("Leaving.zip"))
	check(await _started(func() -> void: await page._play(theirs.path_join("Leaving.zip"))) == [], "a save that is gone isn't started")
	await _frames(8)
	check(not _words(page._rows).contains("Leaving") and not FileAccess.file_exists(mine.path_join("Leaving.zip")), "and leaves the list", _words(page._rows))


# --- nothing is changed --------------------------------------------------------------------------------------------

func _untouched() -> void:
	var base := theirs.path_join("Base.zip")
	var user := Paths.zenith_user_dir()
	_choices(JSON.stringify({"last": base}), 100)
	_file(user.path_join("save-backups/zenith-backups.json"), "{\"made\": {}}")
	_file(user.path_join("server-data/playing/world.json"), JSON.stringify({"path": base, "name": "Base", "pending": true}))
	var look := func() -> Array:
		return [_state(theirs), _state(user.path_join("server-data")), FileAccess.get_md5(user.path_join("save-choices.json")), FileAccess.get_modified_time(user.path_join("save-choices.json")),
			FileAccess.get_md5(user.path_join("save-backups/zenith-backups.json"))]
	var before: Array = look.call()
	var page: Control = main._pages["worlds"][0]
	for a: Array in [
			["listed", func() -> void: main.saves.list()],
			["its picture read", func() -> void: Installs.Work.done(main.saves.read_preview.bind(base))],
			["backed up", func() -> void: check(await main.saves.backup(base) == "", "a save of Factorio's can be backed up")],
			["brought back", func() -> void: check(Installs.is_under(await main.saves.restore(main.saves.backups(base)[0]["path"]), mine), "its backup comes back among Zenith's")],
			["renamed", func() -> void: check(main.saves.rename(base, "Other") != "", "it isn't renamed")],
			["deleted", func() -> void: check(main.saves.trash(base) != "", "nor deleted")],
			["duplicated", func() -> void: check(await main.saves.duplicate(base) != "", "nor duplicated")],
			["copied", func() -> void: await main.saves.bring_in(base)],
			["played", func() -> void: await _started(main.game.play_save.bind(base))],
			["played by %s" % OLD, func() -> void:
				main.installs.select(_zenith(OLD))
				await _started(main.game.play_save.bind(base))
				main.installs.select(_zenith(NEW))],
			["a world made", func() -> void: await _started(func() -> void: main.game.new_world("Fresh 2"))],
			["the pages opened", func() -> void:
				for p: Array in main.PAGES:
					main.open_page(str(p[0]))
					await _frames()],
			["shown", func() -> void: await _choose(page, base)]]:
		await (a[1] as Callable).call()
		check(look.call() == before, "%s: Factorio's saves and Zenith's notes are as they were" % a[0])
	var backups: Array = main.saves.backups(base)
	check(backups.size() == 1 and RegEx.create_from_string("^Base \\d{4}-\\d\\d-\\d\\d \\d\\d-\\d\\d\\.zip$").search(str(backups[0]["path"]).get_file()) != null
		and FileAccess.get_file_as_string(str(backups[0]["path"])) == "factorio's base", "the backup has the name Zenith gives its own", backups)


## The dialog that removes a version counts worlds: once some are among Factorio's, the number would be wrong.
func _removal() -> void:
	var removal: GDScript = load("res://scripts/core/removal.gd")
	var folders := [mine, mine, mine]
	check(int(removal.call("_look", _zenith(OLD), [], [], folders, true)["count"]) == -1, "Zenith has played worlds in Factorio's folder: no number is said")
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("save-choices.json"))
	check(int(removal.call("_look", _zenith(OLD), [], [], folders, true)["count"]) > 0, "else there is one, as before")
