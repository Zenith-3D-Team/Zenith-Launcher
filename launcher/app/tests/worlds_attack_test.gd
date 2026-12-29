extends "res://tests/combined_test.gd"
## Attacks on the worlds of a player whose saves Zenith has combined: nothing here may cost a world, a backup or its notes, or take one
## world for another. Each part begins with the same worlds. What Zenith does meanwhile is done here to the files as
## client/scripts/menu/combine_saves.gd does it.
##   -s res://tests/worlds_attack_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const LastWorld := preload("res://scripts/core/last_world.gd")

## Opens a file so that nobody else may even read it, as a virus scanner or a sync can, until the file <flag>.end is there.
const HOLD := """import ctypes,os,sys,time
k=ctypes.WinDLL('kernel32'); k.CreateFileW.restype=ctypes.c_void_p
h=k.CreateFileW(sys.argv[1],0x80000000,0,None,3,0,None)
open(sys.argv[2],'w').write(str(h))
t=time.time()
while not os.path.exists(sys.argv[2]+'.end') and time.time()-t<30: time.sleep(.02)"""

## Names that would do something if a command line read them. The harm is always to make a folder called harm.
const EVIL := ["a & md harm & b", "&md harm&", "a && md harm && b", "a^&md harm^&b", "%COMSPEC%", "%ZENITH_TO%", "!COMSPEC!", "!ZENITH_FROM!", "!", "a!b!c", "100%", "^", "^^!^", "(md harm)", ")&md harm&(", "'&md harm&'",
	"`md harm`", "$(md harm)", "a;b,c=d", ";", ",", "=", "-n", "--", "-y md harm", "@md harm", "~", "#", "{}", "[a-z]", " lead", "a  b", "  ", ". .", "x.zip", "$HOME", "ren", "nul x", "＂&md harm&＂", " ", " "]

var user := ""
var kept := ""  # the backups
var now := 0


func _run() -> void:
	_set_up()
	user = Paths.zenith_user_dir()
	kept = user.path_join("save-backups")
	there = theirs.path_join("Zenith")
	var pack := PCKPacker.new()
	pack.pck_start(_zenith(NEW).path_join("Zenith.pck"))
	pack.add_file_from_buffer("res://data/launcher.json", JSON.stringify({"options": [InPlace.OPTION, "combine-saves"]}).to_utf8_buffer())
	pack.flush()
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\nsaves_combined=\"combined\"\n" % scratch.path_join("factorio"))
	_fresh()
	main = await _launcher()
	main.open_page("worlds")
	page = main._pages["worlds"][0]
	for part: Callable in [_name_taken_while_copying, _copy_takes_the_backups, _backup_after_rename, _backups_of_a_new_one, _played_goes_astray, _copy_deleted, _notes_unreadable,
			_notes_cut_off, _killed, _killed_while_writing, _hidden, _lists, _names, _in_the_way, _open_elsewhere, _full, _page_is_old, _asked, _links, _removing, _unix_shell, _evil_names, _evil_folder, _long_paths, _network, _alike, _clocks, _rename_left_off, _stale_spare, _at_random, _with_zenith]:
		if OS.get_environment("ZENITH_ATTACK_ONLY") != "" and not str(part.get_method()) in OS.get_environment("ZENITH_ATTACK_ONLY").split(","):
			continue
		_fresh()
		main.installs.select(_zenith(NEW))
		print("-- " + part.get_method())
		await part.call()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


## Mine is played last, then Other; Mine was moved.
func _fresh() -> void:
	for dir: String in [theirs, mine, kept, scratch.path_join("bin")]:
		_clear(dir)
	for file: String in ["save-choices.json", "saves-moved.json", "saves-moving.json"]:
		for f in DirAccess.get_files_at(user):
			if f.begins_with(file):
				DirAccess.remove_absolute(user.path_join(f))
	DirAccess.make_dir_recursive_absolute(mine)
	DirAccess.make_dir_recursive_absolute(kept)
	now = int(Time.get_unix_time_from_system())
	_make([_one(there.path_join("Mine.zip"), "m", 9000), _one(there.path_join("Other.zip"), "o", 5000), _one(theirs.path_join("Alpha.zip"), "a", 20000)])
	_say_moved([_move("Mine.zip", "Mine.zip"), _move("Other.zip", "Other.zip")])
	if main != null:
		for what: String in ["played", "copies", "backups", "since", "renaming"]:
			main.config.set_value("worlds", what, {})
		main.config.set_value("worlds", "keep_backups", 0)


func _clear(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir) or not dir.begins_with(scratch):
		return
	for sub in DirAccess.get_directories_at(dir):
		_clear(dir.path_join(sub))
		DirAccess.remove_absolute(dir.path_join(sub))
	for f in DirAccess.get_files_at(dir):
		for i in 100:  # (a thread of the launcher may read it still)
			if DirAccess.remove_absolute(dir.path_join(f)) == OK or not FileAccess.file_exists(dir.path_join(f)):
				break
			OS.delay_msec(20)


func _mark(path: String) -> String:
	return str(Worlds.look_into(path)[0])


## What every zip there is holds: {md5: its paths}.
func _all_there() -> Dictionary:
	var out := {}
	var look := [theirs, mine, kept, scratch.path_join("bin")]
	while not look.is_empty():
		var dir: String = look.pop_back()
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for sub in DirAccess.get_directories_at(dir):
			look.append(dir.path_join(sub))
		for f in DirAccess.get_files_at(dir):
			var sum := FileAccess.get_md5(dir.path_join(f))
			out[sum] = out.get(sum, []) + [dir.path_join(f)]
	return out


func _goes_on() -> String:
	return str((LastWorld.pick(LastWorld.timed(main.saves.list(), LastWorld.noted()))[0] as Dictionary).get("path", ""))


func _own(path: String) -> Array:
	return main.saves.backups(path).map(func(b: Dictionary) -> String: return str(b["path"]).get_file())


## Zenith moves mine/<name> as it does on one drive.
func _zenith_moves(from: String, to: String) -> void:
	var list := _json("saves-moved.json")
	DirAccess.make_dir_recursive_absolute(there)
	check(not FileAccess.file_exists(there.path_join(to)) and DirAccess.rename_absolute(mine.path_join(from), there.path_join(to)) == OK, "(Zenith moves %s)" % from)
	var moves: Array = list.get("moves", [])
	moves = moves.filter(func(m: Dictionary) -> bool: return not (m["from"] == mine.path_join(from) and m["to"] == there.path_join(to)))
	moves.append(_move(from, to))
	_say_moved(moves)


# --- losses ------------------------------------------------------------------------------------------------------------

## A name is free when a copy begins, and somebody has it when it ends: Zenith moves a world there, or Zenith or Factorio saves one.
func _name_taken_while_copying() -> void:
	for way: String in ["restore", "duplicate", "copy for 0.3.3"]:
		_fresh()
		_make([_one(kept.path_join("New 2026-01-01 10-00.zip"), "new", 90000), _one(mine.path_join("New.zip"), "new", 50, false, 7000), _one(scratch.path_join("factorios.zip"), "f", 50, false, 7000)])
		var into: String = {"restore": there.path_join("New.zip"), "duplicate": there.path_join("Mine copy.zip"), "copy for 0.3.3": mine.path_join("Mine.zip")}[way]
		var source := mine.path_join("New.zip") if way == "restore" else scratch.path_join("factorios.zip")
		var sum := FileAccess.get_md5(source)
		Paths.disk = func(file: String) -> void:
			if file.contains(into.get_file()):  # the launcher's copy is written, and hasn't its name yet
				DirAccess.rename_absolute(source, into)
		match way:
			"restore":
				await main.saves.restore(kept.path_join("New 2026-01-01 10-00.zip"))
			"duplicate":
				await main.saves.duplicate(there.path_join("Mine.zip"))
			_:
				main.installs.select(_zenith(OLD))
				await main.saves.bring_in(there.path_join("Mine.zip"))
				main.installs.select(_zenith(NEW))
		Paths.disk = Callable()
		check(not FileAccess.file_exists(source), "(%s: the other world got the name meanwhile)" % way)
		check(_all_there().has(sum), "LOSS %s: a world that got the name while the launcher copied is still there" % way, _all_there().values())


## The backups of a moved world that the launcher made before the move, once 0.3.3 plays a copy of it in the old folder.
func _copy_takes_the_backups() -> void:
	var path := there.path_join("Mine.zip")
	var notes := {}
	for day: int in [1, 2]:
		var file := "Mine 2026-01-0%d 10-00.zip" % day
		_make([_one(kept.path_join(file), "m", 900000 - day)])
		notes[file] = {"is": Saves._stamp(kept.path_join(file)), "of": Saves._key(mine.path_join("Mine.zip")), "at": 1767261600 + day * 86400}
	main.config.set_value("worlds", "backups", notes)
	main.config.set_value("worlds", "keep_backups", 2)
	check((await main.saves.over_limit(2)).is_empty(), "(two of two: none is too many)")
	main.installs.select(_zenith(OLD))
	lines.clear()
	await main.game.play_save(path)
	_started()
	var copy := mine.path_join("Mine.zip")
	check(FileAccess.file_exists(copy), "(0.3.3 plays a copy)")
	for i in 2:
		_make([_one(copy, "m", 100 - i, false, 1000 + i)])  # played on
		check(await main.saves.backup(copy) == "", "(the copy is backed up)")
	var left := Array(DirAccess.get_files_at(kept)).filter(func(f: String) -> bool: return f.begins_with("Mine 2026-01-0"))
	check(left.size() == 2, "LOSS backups of the copy don't push out those of the world itself (each save has its own count)", DirAccess.get_files_at(kept))


## A backup made after the move, and the save gets another name.
func _backup_after_rename() -> void:
	check(await main.saves.backup(there.path_join("Mine.zip")) == "", "(backed up)")
	var made := _own(there.path_join("Mine.zip"))
	check(made.size() == 1, "(it is its backup)", made)
	main.saves.rename(there.path_join("Mine.zip"), "Ours")
	check(_own(there.path_join("Ours.zip")) == made, "ASTRAY a renamed world keeps the backup made after the move", _own(there.path_join("Ours.zip")))
	_make([_one(there.path_join("Mine.zip"), "quite another", 10)])
	check(_own(there.path_join("Mine.zip")).is_empty(), "ASTRAY and a new world that gets the old name isn't given it as its own", _own(there.path_join("Mine.zip")))


## The same with one made before the move; then 0.3.3 makes a new world of the old name, and Zenith moves that too.
func _backups_of_a_new_one() -> void:
	var file := "Mine 2026-01-01 10-00.zip"
	_make([_one(kept.path_join(file), "m", 900000)])
	main.config.set_value("worlds", "backups", {file: {"is": Saves._stamp(kept.path_join(file)), "of": Saves._key(mine.path_join("Mine.zip")), "at": 1}})
	main.saves.rename(there.path_join("Mine.zip"), "Ours")
	check(_own(there.path_join("Ours.zip")) == [file], "a renamed world keeps the backup made before the move", _own(there.path_join("Ours.zip")))
	_make([_one(mine.path_join("Mine.zip"), "quite another", 10)])
	check(_own(there.path_join("Ours.zip")) == [file], "ASTRAY also when 0.3.3 makes a new world with its old name", _own(there.path_join("Ours.zip")))
	_zenith_moves("Mine.zip", "Mine.zip")
	check(_own(there.path_join("Ours.zip")) == [file] and _own(there.path_join("Mine.zip")).is_empty(), "ASTRAY and when Zenith has moved that one as well", [_own(there.path_join("Ours.zip")), _own(there.path_join("Mine.zip"))])


## When it was played, by the launcher's note under its old path, and that path is used again.
func _played_goes_astray() -> void:
	var path := there.path_join("Mine.zip")
	main.config.set_value("worlds", "played", {Saves._key(mine.path_join("Mine.zip")): now - 700})
	check(_goes_on() == path, "(Mine was played last)", _goes_on())
	_make([_one(mine.path_join("Mine.zip"), "quite another", 30000)])  # an old world the player puts there, or renames so
	check(_goes_on() == path, "ASTRAY Continue still goes on with it when another save gets its old place", _goes_on())
	_fresh()
	main.config.set_value("worlds", "played", {Saves._key(mine.path_join("Mine.zip")): now - 700})
	_make([_one(mine.path_join("Left.zip"), "left", 30000)])
	check(main.saves.rename(mine.path_join("Left.zip"), "Mine") == "", "(a world that stayed in the old folder is renamed to that)")
	check(_goes_on() == path, "ASTRAY also when it is renamed in the launcher", _goes_on())


## A restored copy in the old folder (0.3.3 is chosen) that is deleted again.
func _copy_deleted() -> void:
	var path := there.path_join("Mine.zip")
	_make([_one(path, "m", 900)])
	check(_goes_on() == path, "(Mine is newest)", _goes_on())
	check(await main.saves.backup(path) == "", "(backed up)")
	main.installs.select(_zenith(OLD))
	var back: String = await main.saves.restore(main.saves.backups(path)[0]["path"])
	check(back == mine.path_join("Mine.zip"), "(it comes back in the old folder)", back)
	check(main.saves.trash(back) == "", "(and is deleted)")
	main.installs.select(_zenith(NEW))
	check(_goes_on() == path, "ASTRAY a deleted copy's note doesn't make the world itself one nobody played", [_goes_on(), _save(path)])


## Zenith's notes are there and can't be read at that moment. docs/ARCHITECTURE.md: "when it fails the save keeps its name".
func _notes_unreadable() -> void:
	if OS.get_name() != "Windows":
		return
	var path := there.path_join("Mine.zip")
	for file: String in ["save-choices.json", "saves-moved.json"]:
		_fresh()
		_choices(path)
		var flag := scratch.path_join("held-" + file)
		for f: String in [flag, flag + ".end"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(f)
		var pid := OS.create_process(Args.value("--python="), ["-c", HOLD, user.path_join(file), flag])
		var until := Time.get_ticks_msec() + 10000
		while not FileAccess.file_exists(flag) and Time.get_ticks_msec() < until:
			OS.delay_msec(20)
		var closed := FileAccess.open(user.path_join(file), FileAccess.READ) == null
		var why: String = main.saves.rename(path, "Ours")
		_file(flag + ".end")
		while OS.is_process_running(pid):
			OS.delay_msec(20)
		check(closed, "(%s is held)" % file)
		check(why != "" and FileAccess.file_exists(path), "NOTES a save keeps its name when %s can't be read" % file, [why, _json(file)])


func _choices(path: String) -> void:
	_file(user.path_join("save-choices.json"), JSON.stringify({"last": path, "last_at": now - 600, "worlds": {
		Saves._key(path) + "|" + _mark(path): {"path": path, "name": "Mine", "mark": _mark(path), "choice": "plain", "kept": "K.zip"}}}))


func _notes_cut_off() -> void:
	var path := there.path_join("Mine.zip")
	for file: String in ["save-choices.json", "saves-moved.json"]:
		_fresh()
		_choices(path)
		var text := FileAccess.get_file_as_string(user.path_join(file))
		_file(user.path_join(file), text.left(text.length() / 2))
		var before := FileAccess.get_file_as_bytes(user.path_join(file))
		var why: String = main.saves.rename(path, "Ours")
		check(FileAccess.get_file_as_bytes(user.path_join(file)) == before, "a damaged %s isn't written over" % file)
		check(why != "" and FileAccess.file_exists(path), "NOTES a save keeps its name when %s is damaged (Zenith takes its spare copy, with the old path)" % file, why)


## The launcher is killed between two steps of rename(): the file, save-choices.json, saves-moved.json, its own notes.
func _killed() -> void:
	var path := there.path_join("Mine.zip")
	var to := there.path_join("Ours.zip")
	for steps in 3:
		_fresh()
		_choices(path)
		main.config.set_value("worlds", "played", {Saves._key(path): now - 600})
		await main.saves.backup(path)
		var all := _all_there()
		main.saves._begin_rename(path, to)  # what rename() writes down before it touches the file
		DirAccess.rename_absolute(path, to)
		if steps == 1:
			var list := FileAccess.get_file_as_bytes(user.path_join("saves-moved.json"))
			Moved.follow(path, to)
			Paths.write_file(user.path_join("saves-moved.json"), list)
		elif steps == 2:
			Moved.follow(path, to)
		check(all.keys().all(func(s: String) -> bool: return _all_there().has(s)) and _save(to).get("source") == "zenith", "killed after step %d of a rename: world and backup are there, and it is listed" % (steps + 1))
		check(_goes_on() == to, ("ASTRAY " if steps == 0 else "") + "killed after step %d: Continue goes on with it" % (steps + 1), _goes_on())


## Windows: Godot deletes the old file, then gives the new one its name (paths.gd replace_file). Killed there, both lie beside it. The state is
## made here; no program is killed.
func _killed_while_writing() -> void:
	var path := there.path_join("Mine.zip")
	_choices(path)
	var file := user.path_join("save-choices.json")
	DirAccess.copy_absolute(file, file + Paths.SPARE)
	DirAccess.rename_absolute(file, file + ".new")
	main.saves.list()
	_goes_on()
	var why: String = main.saves.rename(there.path_join("Other.zip"), "Third")
	check(_json("save-choices.json").get("last") == path, "NOTES what Zenith remembers comes back from the launcher's spare copy", [why, DirAccess.get_files_at(user)])
	for end: String in ["", Paths.SPARE, ".new"]:
		if FileAccess.file_exists(file + end):
			DirAccess.remove_absolute(file + end)


## Zenith was stopped after the rename and before its list said "done"; then 0.3.3 made a new world of that name.
func _hidden() -> void:
	_say_moved([_move("Mine.zip", "Mine.zip", "moving"), _move("Other.zip", "Other.zip")])
	check(not _save(there.path_join("Mine.zip")).is_empty(), "stopped after the rename: the world is listed")
	_make([_one(mine.path_join("Mine.zip"), "quite another", 10)])
	check(not _save(there.path_join("Mine.zip")).is_empty(), "HIDDEN and still is when another world lies in its old place", main.saves.list().map(func(s: Dictionary) -> String: return s["path"]))


# --- the rest ------------------------------------------------------------------------------------------------------------

func _lists() -> void:
	var path := there.path_join("Mine.zip")
	var file := user.path_join("saves-moved.json")
	var good := FileAccess.get_file_as_string(file)
	var alpha := theirs.path_join("Alpha.zip")
	var away := scratch.path_join("away/X.zip")
	var texts := {"empty": "", "cut off": good.left(good.length() - 40), "not json": "\u0000\u0001", "a list": "[1,2]", "newer": JSON.stringify({"version": 9, "moves": {"a": 1}}), "null": "null",
		"wrong kinds": JSON.stringify({"moves": [1, null, "x", {"from": 1, "to": 2}, {"from": path}, {"to": path, "state": 5}, {"from": "", "to": "", "state": "moving"}]}),
		"outside": JSON.stringify({"moves": [{"from": path, "to": away, "state": "done"}, {"from": away, "to": "../../x.zip", "state": "done"}, {"from": alpha, "to": "C:/Windows/notepad.exe", "state": "done"}]}),
		"round": JSON.stringify({"moves": [{"from": mine.path_join("A.zip"), "to": mine.path_join("B.zip"), "state": "done"}, {"from": mine.path_join("B.zip"), "to": mine.path_join("A.zip"), "state": "done"}]}),
		"twice": JSON.stringify({"moves": [_move("Mine.zip", "Mine.zip"), _move("Mine.zip", "Mine.zip"), _move("Mine.zip", "Other.zip", "left")]})}
	for what: String in texts:
		_fresh()
		main.config.set_value("worlds", "played", {Saves._key(mine.path_join("A.zip")): now - 7000})
		_file(file, texts[what])
		var before := _all_there()
		var names: Array = main.saves.list().map(func(s: Dictionary) -> String: return s["path"])
		names.sort()
		check(names == [alpha, path, there.path_join("Other.zip")], "list %s: every world once" % what, names)
		await main.saves.backup(path)
		await main.saves.duplicate(path)
		main.saves.rename(path, "Ours")
		await main.saves.restore(main.saves.backups()[0]["path"])
		main.saves.rename(there.path_join("Ours.zip"), "Mine")
		check(main.saves.trash(alpha) != "" and FileAccess.file_exists(alpha), "list %s: Factorio's own stays" % what)
		check(before.keys().all(func(s: String) -> bool: return _all_there().has(s)), "list %s: nothing is lost by all that can be done" % what)
	check(not DirAccess.dir_exists_absolute(scratch.path_join("away")), "nothing is written outside")
	# It changes between two looks.
	_fresh()
	await _again()
	_say_moved([])
	await _again()
	check(main.saves.list().size() == 3, "a list that was emptied while the page is open costs no world")


func _names() -> void:
	var long := "L".repeat(180)
	for name: String in ["Grüße aus Öst", "a.b.c", "dot.", "Trailing ", " Leading", "MINE", "日本", "İzmir", "x.zip", long, "Mine 2026-01-01 10-00", "_autosave1", "half.tmp", "CON", "aux.x", "com1", "..", "a/b\\c:d*e", "", "straße"]:
		_fresh()
		var path := there.path_join("Mine.zip")
		var sum := FileAccess.get_md5(path)
		await main.saves.backup(path)
		var why: String = main.saves.rename(path, name)
		var its: Array = _all_there()[sum].filter(func(p: String) -> bool: return p.get_base_dir() == there)
		check(its.size() == 1, "\"%s\": the world is in its folder after a rename" % name.left(30), _all_there()[sum])
		if its.is_empty():
			continue
		check((why == "") or its[0] == path, "\"%s\": and has its name when it was refused" % name.left(30), [why, its])
		var at := there.path_join(DirAccess.get_files_at(there)[Array(DirAccess.get_files_at(there)).find(str(its[0]).get_file())])
		check(not _save(at).is_empty() and _save(at)["source"] == "zenith", "\"%s\": and in the list" % name.left(30), at)
		main.saves.was_played(at)
		main.saves.was_played(there.path_join("Other.zip"))
		check(int(_save(at).get("started", 0)) > 0, "\"%s\": and when it was played is kept" % name.left(30), main.config.get_value("worlds", "played"))
		await main.saves.duplicate(at)
		await main.saves.backup(at)
		main.saves.trash(at)
		check(_all_there()[sum].any(func(p: String) -> bool: return p.begins_with(scratch.path_join("bin"))), "\"%s\": deleted, it is in the bin" % name.left(30))


func _in_the_way() -> void:
	var path := there.path_join("Mine.zip")
	var before := _all_there()
	for name: String in ["Other", "OTHER", "other"]:
		check(main.saves.rename(path, name).contains("already"), "a rename to %s is refused" % name)
	# The same name in three folders.
	_make([_one(mine.path_join("Mine.zip"), "m2", 100), _one(theirs.path_join("Mine.zip"), "m3", 200), _one(theirs.path_join("Old/Mine.zip"), "m4", 300)])
	before = _all_there()
	check(main.saves.list().filter(func(s: Dictionary) -> bool: return s["name"] == "Mine").size() == 4, "worlds of one name in four folders are four")
	var sum := FileAccess.get_md5(path)
	check(main.saves.rename(path, "Ours") == "" and FileAccess.get_md5(there.path_join("Ours.zip")) == sum and before.keys().all(func(s: String) -> bool: return _all_there().has(s)), "and a rename changes the one")
	check(main.saves.trash(there.path_join("Ours.zip")) == "" and FileAccess.file_exists(mine.path_join("Mine.zip")) and FileAccess.file_exists(theirs.path_join("Mine.zip")) and FileAccess.file_exists(theirs.path_join("Old/Mine.zip")), "and deleting too")
	# A folder has the name.
	_fresh()
	DirAccess.make_dir_recursive_absolute(there.path_join("Dir.zip"))
	_make([_one(kept.path_join("Dir 2026-01-01 10-00.zip"), "d", 90000)])
	before = _all_there()
	check(main.saves.rename(there.path_join("Mine.zip"), "Dir") != "" and FileAccess.file_exists(there.path_join("Mine.zip")), "a rename to a folder's name is refused")
	var back: String = await main.saves.restore(kept.path_join("Dir 2026-01-01 10-00.zip"))
	check(before.keys().all(func(s: String) -> bool: return _all_there().has(s)), "nothing is lost by it")
	check(back != "", "MINOR a backup comes back though a folder has its name", main.saves.error)
	check(not FileAccess.file_exists(there.path_join("Dir.zip.part")), "MINOR and no half file stays")
	# The folder is gone, or a file.
	_fresh()
	_make([_one(kept.path_join("Back 2026-01-01 10-00.zip"), "d", 90000)])
	DirAccess.rename_absolute(there, scratch.path_join("moved-away"))
	back = await main.saves.restore(kept.path_join("Back 2026-01-01 10-00.zip"))
	check(back != "" and FileAccess.file_exists(back), "without the folder a backup comes back", back)
	_clear(there)
	DirAccess.remove_absolute(there)
	_file(there, "a file")
	back = await main.saves.restore(kept.path_join("Back 2026-01-01 10-00.zip"))
	check(back.begins_with(mine) and FileAccess.get_file_as_string(there) == "a file", "a file of that name stays, and the backup goes to the old folder", back)
	DirAccess.remove_absolute(there)
	DirAccess.rename_absolute(scratch.path_join("moved-away"), there)


func _open_elsewhere() -> void:
	if OS.get_name() != "Windows":
		return
	var path := there.path_join("Mine.zip")
	_choices(path)
	var notes := FileAccess.get_file_as_bytes(user.path_join("save-choices.json"))
	var f := FileAccess.open(path, FileAccess.READ)  # as a Factorio that loads it
	check(main.saves.rename(path, "Ours") != "" and FileAccess.file_exists(path) and not FileAccess.file_exists(there.path_join("Ours.zip")), "a save another program has open keeps its name")
	check(main.saves.trash(path) != "" and FileAccess.file_exists(path), "and isn't deleted")
	check(FileAccess.get_file_as_bytes(user.path_join("save-choices.json")) == notes, "and its notes stay")
	f.close()
	# The launcher's own threads read saves too, for a picture or the mark, and are done in a moment: on a slow PC a longer one.
	for given: Array in [["Mine", "Ours"], ["Ours", "Mine"]]:
		var from := there.path_join(given[0] + ".zip")
		var reads := [FileAccess.open(from, FileAccess.READ)]
		var reader := Thread.new()
		reader.start(func() -> void:
			OS.delay_msec(400)
			reads.clear())
		var why: String = main.saves.rename(from, given[1])
		reader.wait_to_finish()
		check(why == "" and FileAccess.file_exists(there.path_join(given[1] + ".zip")) and not FileAccess.file_exists(from), "a save that is read for a moment gets its name all the same", why)
	# Meanwhile another file comes to the new name: between two tries, and in the very moment before Godot's own rename, which would delete it.
	var free := there.path_join("Ours.zip")
	for at_once: bool in [false, true]:
		var open := [FileAccess.open(path, FileAccess.READ)]
		var came := []
		if at_once:
			Paths.before_godots = func() -> void:
				came.append(1)
				_file(free, "somebody's")
		var other := Thread.new()
		other.start(func() -> void:
			OS.delay_msec(150)
			if not at_once:
				_file(free, "somebody's")
			OS.delay_msec(250)
			open.clear())
		var given := Paths.give_name(path, free)
		other.wait_to_finish()
		Paths.before_godots = Callable()
		if at_once:
			check(came.is_empty() and given, "Godot's own rename isn't used for a save that is only in use", [came.size(), given])
		else:
			check(not given and FileAccess.get_file_as_string(free) == "somebody's" and FileAccess.file_exists(path), "a file that comes to the new name while the save is read stays, with what is in it", DirAccess.get_files_at(there))
		if given:
			DirAccess.rename_absolute(free, path)
		DirAccess.remove_absolute(free)
	var began := Time.get_ticks_msec()
	f = FileAccess.open(path, FileAccess.READ)
	check(not Paths.give_name(path, free, 1) and Time.get_ticks_msec() - began < 600, "one try alone doesn't wait", Time.get_ticks_msec() - began)
	f.close()
	notes = FileAccess.get_file_as_bytes(user.path_join("save-choices.json"))
	# It is opened between the rename and the notes, and these can't be written.
	var list := FileAccess.open(user.path_join("saves-moved.json"), FileAccess.READ)
	check(main.saves.rename(path, "Ours") != "" and FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(user.path_join("save-choices.json")) == notes, "a list that can be read and not written: all is as it was")
	list.close()


func _full() -> void:
	var path := there.path_join("Mine.zip")
	await main.saves.backup(path)
	var before := _all_there()
	var backup: String = main.saves.backups()[0]["path"]
	Paths.disk = func(file: String) -> void:
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_string("cut")
		f.close()
	var said := [await main.saves.duplicate(path), await main.saves.backup(path), await main.saves.restore(backup), main.saves.rename(path, "Ours")]
	Paths.disk = Callable()
	check(said[0] != "" and said[1] != "" and said[2] == "" and said[3] != "", "a full disk is said", said)
	var after := _all_there()
	check(before.size() == after.size() and before.keys().all(func(s: String) -> bool: return after.has(s)), "and changes nothing", after.values())


## Zenith, or somebody else, changes the files while the page shows them.
func _page_is_old() -> void:
	_make([_one(mine.path_join("New.zip"), "new", 50)])
	await _choose(mine.path_join("New.zip"))
	_zenith_moves("New.zip", "New.zip")
	var before := _all_there()
	page._do("delete")
	await _frames()
	page._do("rename")
	await _frames()
	page._do("duplicate")
	await _frames()
	check(main.dialog == null if "dialog" in main else true, "no question about a save that is gone")
	check(_all_there().keys().size() == before.size() and FileAccess.file_exists(there.path_join("New.zip")), "nothing is done to one that was moved meanwhile")
	_make([_one(mine.path_join("New.zip"), "0.3.3's", 5, false, 900)])
	await _choose(there.path_join("New.zip"))
	_make([_one(there.path_join("New.zip"), "other", 3, false, 1200)])
	before = _all_there()
	page._do("delete")
	await _frames()
	check(_all_there().size() == before.size(), "nor to another world that got its place")


## What the question before a delete says, and what goes then.
func _asked() -> void:
	_make([_one(mine.path_join("Mine.zip"), "m2", 100), _one(theirs.path_join("Mine.zip"), "m3", 200), _one(mine.path_join(Moved.KEPT + "/Mine.zip"), "m", 9000)])
	await _choose(there.path_join("Mine.zip"))
	var sum := FileAccess.get_md5(there.path_join("Mine.zip"))
	var before := _all_there()
	page._do("delete")
	await _frames()
	var words := _words(main)
	check(words.contains("This one save") and words.contains("recycle bin") and words.contains("deleted for good"), "a delete is asked, with where it goes")
	check(_all_there().size() == before.size() and FileAccess.file_exists(there.path_join("Mine.zip")), "and nothing goes before the answer")
	for b: Button in main.find_children("*", "Button", true, false):
		if b.text == "Delete" and b.is_visible_in_tree() and not page._side.is_ancestor_of(b):
			b.pressed.emit()
	await _frames()
	check(not FileAccess.file_exists(there.path_join("Mine.zip")) and _all_there()[sum].any(func(p: String) -> bool: return p.begins_with(scratch.path_join("bin"))), "then that one is in the bin")
	check(FileAccess.file_exists(mine.path_join("Mine.zip")) and FileAccess.file_exists(theirs.path_join("Mine.zip")) and FileAccess.file_exists(mine.path_join(Moved.KEPT + "/Mine.zip")), "and the others of its name are where they were")


func _links() -> void:
	if OS.get_name() != "Windows":
		return
	var away := scratch.path_join("elsewhere")
	_make([_one(away.path_join("Far.zip"), "far", 40)])
	var link := there.path_join("Linked")
	OS.execute("cmd.exe", ["/c", "mklink", "/J", link.replace("/", "\\"), away.replace("/", "\\")])
	check(FileAccess.file_exists(link.path_join("Far.zip")), "(a folder in Zenith's leads elsewhere)")
	check(not main.saves.list().any(func(s: Dictionary) -> bool: return s["name"] == "Far"), "what is behind a link isn't listed")
	DirAccess.remove_absolute(link)
	check(FileAccess.file_exists(away.path_join("Far.zip")), "(only the link went)")
	# The folder itself is a link.
	DirAccess.rename_absolute(there, scratch.path_join("moved-away"))
	OS.execute("cmd.exe", ["/c", "mklink", "/J", there.replace("/", "\\"), away.replace("/", "\\")])
	check(Moved.dir() == "" and main.saves.trash(there.path_join("Far.zip")) != "" and main.saves.rename(there.path_join("Far.zip"), "X") != "" and FileAccess.file_exists(away.path_join("Far.zip")), "a folder Zenith that is a link: nothing in it is changed")
	DirAccess.remove_absolute(there)
	DirAccess.rename_absolute(scratch.path_join("moved-away"), there)
	# A save that is a link.
	var said: Array = []
	if OS.execute(Args.value("--python="), ["-c", "import os,sys; os.symlink(sys.argv[1],sys.argv[2])", away.path_join("Far.zip"), there.path_join("Link.zip")], said, true) != 0:
		print("NOT RUN  a save that is a link: this account may not make one")
		return
	main.saves.rename(there.path_join("Link.zip"), "Link 2")
	main.saves.trash(there.path_join("Link 2.zip"))
	check(FileAccess.file_exists(away.path_join("Far.zip")), "a save that is a link: what it points to stays")
	for f: String in ["Link.zip", "Link 2.zip"]:
		if FileAccess.file_exists(there.path_join(f)):
			DirAccess.remove_absolute(there.path_join(f))


## A version whose folder holds the worlds, with the originals that Zenith kept.
func _removing() -> void:
	var version := _zenith(OLD)
	var old := version.path_join("server/saves")
	_make([_one(old.path_join("Mine.zip"), "in", 100), _one(old.path_join(Moved.KEPT + "/Mine.zip"), "kept", 9000), _one(mine.path_join("Mine.zip"), "third", 50)])
	var sees: Dictionary = Removal._look(version, [], [old], [mine, mine, mine], true)
	check(sees["problem"] == "" and sees["worlds"].size() == 2, "both kinds are found before a version goes", sees)
	var sums: Array = sees["worlds"].map(func(w: Dictionary) -> String: return FileAccess.get_md5(w["path"]))
	check(await Removal.take_in(main, sees["worlds"], mine, version) == "", "and copied")
	_clear(old)
	check(sums.all(func(s: String) -> bool: return _all_there().has(s)) and FileAccess.file_exists(mine.path_join(Moved.KEPT + "/Mine.zip")), "each has a copy, the kept one in the folder of that name", _all_there().values())


## On Linux and macOS Godot's OS.execute() puts every argument between double quotes, escapes nothing, and gives that one line to popen(), a
## shell. The same line is built here and read by Git Bash's sh, with printf in the place of mv. The repair is Paths.argument(text), used for
## each name and path given to OS.execute() there. (create_process and execute_with_pipe start the program without a shell.)
func _unix_shell() -> void:
	var sh := "C:/Program Files/Git/usr/bin/sh.exe" if OS.get_name() == "Windows" else "/bin/sh"
	if not FileAccess.file_exists(sh):
		print("NOT RUN  what a shell makes of a name: no sh here")
		return
	var escapes: bool = (Paths as GDScript).get_script_method_list().any(func(m: Dictionary) -> bool: return m["name"] == "argument")
	for name: String in ["a $(printf RAN) b", "a `printf RAN` b", "a $HOME b", "a\"; printf RAN; \"b", "a\\\\b", "a\\", "a'b", "-n", "a\nb", "a !! b", "a & * ? ~"]:
		var args := ["-n", "--", "/saves/Zenith/" + name + ".zip.part", "/saves/Zenith/" + name + ".zip"]
		var line := "\"printf\" \"[%s]\""
		for i in args.size():
			line += " \"%s\"" % ((Paths as GDScript).call("argument", args[i]) if escapes and i > 1 else args[i])
		_file(scratch.path_join("line.sh"), line + " 2>/dev/null")
		var said: Array = []
		OS.execute(sh, [scratch.path_join("line.sh")], said)
		var want := "".join(args.map(func(a: String) -> String: return "[%s]" % a))
		check(str(said[0]) == want, "MUST-FIX Linux and macOS: the shell takes a name for a name: " + name.c_escape(), said)
	var code := FileAccess.get_file_as_string("res://scripts/core/paths.gd")
	check(not code.contains("OS.execute(\"mv\"") or (code.contains("argument(from)") and code.contains("argument(to)")), "MUST-FIX Linux and macOS: mv is given names made safe for the shell")


## A save somebody downloaded has a name that a command line would read; the launcher gives names through one.
func _harmed() -> Array:
	var out := []
	for dir: String in [".", scratch, theirs, there, mine, kept, scratch.path_join("bin"), OS.get_executable_path().get_base_dir(), OS.get_environment("SystemRoot").path_join("System32"), ProjectSettings.globalize_path("res://")]:
		if DirAccess.dir_exists_absolute(dir.path_join("harm")):
			out.append(dir)
	return out


## Every file below `dir`.
func _files(dir: String) -> Array:
	var out := []
	for f in DirAccess.get_files_at(dir):
		out.append(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_files(dir.path_join(sub)))
	return out


func _evil_names() -> void:
	var from := scratch.path_join("evil/from.part")
	for name: String in EVIL:
		for ways: Array in [[from, scratch.path_join("evil/" + name + ".zip")], [scratch.path_join("evil/" + name + ".zip"), scratch.path_join("evil/plain.zip")]]:
			_clear(scratch.path_join("evil"))
			_file(ways[0], "world " + name)
			check(Paths.system_moves(ways[0], ways[1]) and _files(scratch.path_join("evil")) == [ways[1]] and FileAccess.get_file_as_string(ways[1]) == "world " + name, "named right by the system itself: " + str(ways).replace(scratch, ""), _files(scratch.path_join("evil")))
			_file(ways[0], "second")
			check(not Paths.system_moves(ways[0], ways[1]) and not Paths.give_name(ways[0], ways[1]) and FileAccess.get_file_as_string(ways[1]) == "world " + name and FileAccess.get_file_as_string(ways[0]) == "second", "and refused when it is taken: " + str(ways).replace(scratch, ""))
			check(Paths.system_moves(ways[0], ways[1], true) and _files(scratch.path_join("evil")) == [ways[1]] and FileAccess.get_file_as_string(ways[1]) == "second", "a note of that name is replaced: " + str(ways).replace(scratch, ""), _files(scratch.path_join("evil")))
	check(_harmed().is_empty(), "no name was run", _harmed())
	# All that can be done with such a save.
	for name: String in EVIL:
		_fresh()
		var path := there.path_join(name + ".zip")
		_make([_one(scratch.path_join("plain.zip"), "evil", 60)])
		DirAccess.rename_absolute(scratch.path_join("plain.zip"), path)
		var sum := FileAccess.get_md5(path)
		var before := _all_there()
		var said := [await main.saves.backup(path), await main.saves.duplicate(path), main.saves.rename(path, "Tame")]
		var backups: Array = main.saves.backups(there.path_join("Tame.zip"))
		check(said == ["", "", ""] and FileAccess.get_md5(there.path_join("Tame.zip")) == sum and _all_there()[sum].size() == 3, "backed up, duplicated, renamed: " + name, [said, _all_there().get(sum)])
		check(backups.size() == 1 and await main.saves.restore(backups[0]["path"]) != "" and _all_there()[sum].size() == 4, "and restored: " + name, main.saves.error)
		check(before.keys().all(func(s: String) -> bool: return _all_there().has(s)), "nothing else changed: " + name)
	check(_harmed().is_empty(), "no save's name was run", _harmed())


func _evil_folder() -> void:
	for name: String in EVIL:
		if name.ends_with(" ") or name.ends_with("."):
			continue
		_fresh()
		var path := there.path_join(name).path_join("In.zip")
		_make([_one(scratch.path_join("plain.zip"), "evil", 60)])
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		DirAccess.rename_absolute(scratch.path_join("plain.zip"), path)
		var sum := FileAccess.get_md5(path)
		var said := [await main.saves.duplicate(path), main.saves.rename(path, "Out")]
		check(said == ["", ""] and FileAccess.get_md5(path.get_base_dir().path_join("Out.zip")) == sum and DirAccess.get_files_at(path.get_base_dir()).size() == 2, "in a folder called " + name, [said, _all_there().get(sum)])
	check(_harmed().is_empty(), "no folder's name was run", _harmed())


func _long_paths() -> void:
	var dir := there.path_join("d".repeat(90)).path_join("e".repeat(90)).path_join("f & md harm & f".repeat(5))
	_file(scratch.path_join("evil/x.zip"), "x")
	_make([_one(scratch.path_join("plain.zip"), "long", 60)])
	if DirAccess.make_dir_recursive_absolute(dir) != OK or DirAccess.rename_absolute(scratch.path_join("plain.zip"), dir.path_join("Long.zip")) != OK:
		print("NOT RUN  paths over 260 letters: they can't be made here")
		return
	var path := dir.path_join("Long.zip")
	var sum := FileAccess.get_md5(path)
	print("(%d letters)" % path.length())
	_file(dir.path_join("Taken.zip"), "taken")
	check(not Paths.give_name(path, dir.path_join("Taken.zip")) and FileAccess.get_file_as_string(dir.path_join("Taken.zip")) == "taken" and FileAccess.get_md5(path) == sum, "a long path: a taken name is refused")
	print("(the system itself: %s)" % Paths.system_moves(path, dir.path_join("Free.zip")))
	if FileAccess.file_exists(dir.path_join("Free.zip")):
		Paths.give_name(dir.path_join("Free.zip"), path)
	var said := [await main.saves.duplicate(path), await main.saves.backup(path), main.saves.rename(path, "Longer")]
	check(said == ["", "", ""] and FileAccess.get_md5(dir.path_join("Longer.zip")) == sum and _all_there()[sum].size() == 3, "all is done with a save there", [said, _all_there().get(sum)])
	check(_harmed().is_empty(), "and nothing is run", _harmed())


func _network() -> void:
	if OS.get_name() != "Windows":
		return
	for base: String in ["//localhost/%s$%s" % [scratch.left(1), scratch.substr(2)], "//?/" + scratch]:
		var dir := base.path_join("net & md harm &")
		DirAccess.make_dir_recursive_absolute(scratch.path_join("net & md harm &"))
		_file(scratch.path_join("net & md harm &/a.zip"), "a world")
		_file(scratch.path_join("net & md harm &/b.zip"), "another")
		if not FileAccess.file_exists(dir.path_join("a.zip")):
			print("NOT RUN  %s can't be reached here" % base.left(14))
			continue
		check(not Paths.give_name(dir.path_join("a.zip"), dir.path_join("b.zip")) and FileAccess.get_file_as_string(dir.path_join("b.zip")) == "another", "%s: a taken name is refused" % base.left(14))
		check(Paths.give_name(dir.path_join("a.zip"), dir.path_join("c & d.zip")) and FileAccess.get_file_as_string(scratch.path_join("net & md harm &/c & d.zip")) == "a world", "%s: a free one given" % base.left(14))
		_clear(scratch.path_join("net & md harm &"))
	check(_harmed().is_empty(), "nothing is run", _harmed())


## Two names that are one for the launcher (Paths.place) and two for the disk: a rename from one to the other must not cost the other world.
func _alike() -> void:
	var dir := scratch.path_join("alike")
	DirAccess.make_dir_recursive_absolute(dir)
	var pairs := []
	for c in range(128, 0xFFFE):
		if c >= 0xD800 and c <= 0xF8FF:
			continue
		var up := String.chr(c)
		var low := up.to_lower()
		if low == up or Paths.place("C:/" + up) != Paths.place("C:/" + low):
			continue
		_file(dir.path_join(up + ".zip"), "upper")
		if not FileAccess.file_exists(dir.path_join(low + ".zip")):
			pairs.append([up, low])
		DirAccess.remove_absolute(dir.path_join(up + ".zip"))
	print("(%d pairs of letters are one for the launcher and two for this disk: %s)" % [pairs.size(), " ".join(pairs.slice(0, 40).map(func(p: Array) -> String: return "%X" % (p[0] as String).unicode_at(0)))])
	if pairs.is_empty():
		return
	for back: bool in [false, true]:
		_fresh()
		var one := "Base " + str(pairs[0][int(back)])
		var two := "Base " + str(pairs[0][1 - int(back)])
		_make([_one(scratch.path_join("1.zip"), "one", 60), _one(scratch.path_join("2.zip"), "two", 50)])
		DirAccess.rename_absolute(scratch.path_join("1.zip"), there.path_join(one + ".zip"))
		DirAccess.rename_absolute(scratch.path_join("2.zip"), there.path_join(two + ".zip"))
		var sums := [FileAccess.get_md5(there.path_join(one + ".zip")), FileAccess.get_md5(there.path_join(two + ".zip"))]
		check(sums[0] != sums[1] and sums[0] != "", "(they are two worlds)")
		var why: String = main.saves.rename(there.path_join(one + ".zip"), two)
		check(sums.all(func(s: String) -> bool: return _all_there().has(s)), "LOSS a rename to a name the launcher takes for the same, and the disk doesn't: both worlds are there", [why, DirAccess.get_files_at(there)])
		var listed: Array = main.saves.list().filter(func(l: Dictionary) -> bool: return str(l["name"]).begins_with("Base ")).map(func(l: Dictionary) -> String: return l["path"])
		check(listed.size() == 2 and FileAccess.get_md5(there.path_join(one + ".zip")) == sums[0] and FileAccess.get_md5(there.path_join(two + ".zip")) == sums[1], "HIDDEN and both are in the list, each under its own name", [why, DirAccess.get_files_at(there)])
		if back:
			check(why != "", "and it is refused", why)


## Clocks: a note and a move in one second, a list without times, one moved while the clock was wrong.
func _clocks() -> void:
	var path := there.path_join("Mine.zip")
	var old := mine.path_join("Mine.zip")
	var at := func(when: Variant) -> void:
		var m := _move("Mine.zip", "Mine.zip")
		if when == null:
			m.erase("at")
		else:
			m["at"] = when
		_say_moved([m, _move("Other.zip", "Other.zip")])
	at.call(float(now - 700) + 0.6)
	main.config.set_value("worlds", "played", {Saves._key(old): now - 700})
	check(_goes_on() == path, "ASTRAY a note from the second in which Zenith began to move the world still means it (nothing else is there)", _goes_on())
	at.call(null)
	check(_goes_on() == path, "ASTRAY a list without times: with nothing in the old place the note means the world that was moved", _goes_on())
	at.call(float(now - 86400 * 365))
	check(_goes_on() == path, "ASTRAY moved while the clock was a year behind: the same", _goes_on())
	# A year ahead: from then on all that is noted at the old place would seem to be from before.
	_fresh()
	at.call(float(now + 86400 * 365))
	main.config.set_value("worlds", "keep_backups", 2)
	for i in 2:
		_make([_one(path, "m", 8000 - i, false, 700 + i)])
		check(await main.saves.backup(path) == "", "(backed up)")
	var its := _own(path)
	main.installs.select(_zenith(OLD))
	lines.clear()
	await main.game.play_save(path)
	_started()
	for i in 2:
		_make([_one(old, "m", 100 - i, false, 1000 + i)])
		await main.saves.backup(old)
	check(its.size() == 2 and its.all(func(f: String) -> bool: return FileAccess.file_exists(kept.path_join(f))), "LOSS moved while the clock was a year ahead: a copy's backups don't push out the world's own", [its, DirAccess.get_files_at(kept)])


## A rename was written down and cut off, and something else happens before the launcher starts again.
func _rename_left_off() -> void:
	var path := there.path_join("Mine.zip")
	var to := there.path_join("Ours.zip")
	for what: String in ["played on", "a new one has the old name", "the new name is another's", "both are gone", "renamed again by hand", "nothing"]:
		_fresh()
		_choices(path)
		await main.saves.backup(path)
		var backup := _own(path)
		main.config.set_value("worlds", "played", {Saves._key(path): now - 600})
		main.saves._begin_rename(path, to)
		if what != "the new name is another's":
			DirAccess.rename_absolute(path, to)
		match what:
			"played on":
				_make([_one(to, "m", 30, false, 1234)])
			"a new one has the old name":
				_make([_one(path, "quite another", 20)])
			"the new name is another's":
				_make([_one(to, "quite another", 20)])
			"both are gone":
				DirAccess.rename_absolute(to, scratch.path_join("bin/gone.zip"))
			"renamed again by hand":
				DirAccess.rename_absolute(to, there.path_join("Third.zip"))
		var before := _all_there()
		main.saves.list()
		main.saves.list()
		check(before.keys().all(func(s: String) -> bool: return _all_there().has(s)) and before.size() == _all_there().size(), "cut off, then %s: no file is touched" % what)
		var open: Dictionary = main.saves._renaming()
		var why: String = main.saves.rename(there.path_join("Other.zip"), "Third 2")
		check(open.is_empty() and why == "", "cut off, then %s: it is settled, and renames go on" % what, {"still written down": open, "why not": why, "there": before.values()})
		if what in ["played on", "a new one has the old name", "nothing"]:
			check(_own(to) == backup, ("ASTRAY " if what != "nothing" else "") + "cut off, then %s: the world keeps its backup" % what, _own(to))
		if what in ["a new one has the old name", "the new name is another's"]:
			var other := path if what.begins_with("a new") else to
			check(_own(other).is_empty(), "cut off, then %s: the other world isn't given that backup" % what, _own(other))
		if what == "played on":
			check(int(_json("save-choices.json")["worlds"].values()[0].get("path") == to) == 1, "NOTES cut off, then played on: Zenith's notes get the new name", _json("save-choices.json"))


## A spare copy that a killed launcher left beside a note that was already written, and later Zenith is stopped between its own two names.
func _stale_spare() -> void:
	var file := user.path_join("save-choices.json")
	_file(file + Paths.SPARE, JSON.stringify({"last": "old", "worlds": {}}))
	_file(file, JSON.stringify({"last": "new", "worlds": {}}))
	main.saves.list()
	DirAccess.rename_absolute(file, file + InPlace.OLD)
	main.saves.list()
	check(_json("save-choices.json").get("last", "new") == "new", "NOTES an old spare copy isn't put in the place of Zenith's newer one", _json("save-choices.json"))


## Everything in any order, with what Zenith and 0.3.3 do between; no save that was ever there may be gone.
func _at_random() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var names := ["Mine", "MINE", "Other", "Ours", "ours", "Öl", "a.b", "Mine copy", "Other (2)", "Mine (2)", "Ours copy"]
	var ever := _all_there().keys()
	var count := ever.size()
	var made := 0
	var lost := []
	var steps := 0
	var ends := int(200000 * maxf(1.0, float(OS.get_environment("ZENITH_CHECK_PATIENCE"))))  # since the start: check.py stops the test at 300 s
	for i in 260:
		if Time.get_ticks_msec() > ends:
			break
		steps += 1
		var all: Array = main.saves.list()
		var path := str((all[rng.randi() % all.size()] as Dictionary)["path"]) if not all.is_empty() else ""
		var did := rng.randi() % 9
		var before := {}
		for paths: Array in _all_there().values():
			for p: String in paths:
				before[p] = true
		main.installs.select(_zenith(OLD if rng.randi() % 4 == 0 else NEW))
		match did:
			0, 1:
				main.saves.rename(path, names[rng.randi() % names.size()])
			2:
				await main.saves.duplicate(path)
			3:
				await main.saves.backup(path)
			4:
				var backups: Array = main.saves.backups()
				if not backups.is_empty():
					await main.saves.restore(backups[rng.randi() % backups.size()]["path"])
			5:
				main.saves.trash(path)
			6:
				await main.saves.bring_in(path)
			7:  # 0.3.3 makes a world
				var to := mine.path_join(names[rng.randi() % names.size()] + ".zip")
				if not FileAccess.file_exists(to):
					made += 1
					_make([_one(to, "w%d" % made, 100, false, 400 + made)])
			8:  # Zenith moves what it can
				for f in DirAccess.get_files_at(mine):
					if f.ends_with(".zip") and not FileAccess.file_exists(there.path_join(f)) and DirAccess.rename_absolute(mine.path_join(f), there.path_join(f)) == OK:
						var list: Array = _json("saves-moved.json").get("moves", [])
						_say_moved(list.filter(func(m: Dictionary) -> bool: return not (m["from"] == mine.path_join(f) and m["to"] == there.path_join(f))) + [_move(f, f)])
		var have := _all_there()
		for sum: String in ever:
			if not have.has(sum):
				lost.append([i, did, path])
		if did in [2, 4, 6]:  # each new copy is played on, so that no save has a twin that hides its loss
			for paths: Array in have.values():
				for p: String in paths:
					if not before.has(p):
						made += 1
						_make([_one(p, "w%d" % made, 100, false, 400 + made)])
			have = _all_there()
		ever = have.keys()
		count = maxi(count, ever.size())
	print("%d of 260 random steps%s" % [steps, "" if steps == 260 else ": the PC was slow, and the time was up"])
	check(lost.is_empty(), "%d steps in any order: every save ever made is somewhere" % steps, lost)
	check(count > 40 or steps < 260, "(many were made)", count)


# --- with the real Zenith's combining ----------------------------------------------------------------------------------------------

## Runs in the client's project. Combines as the menu does, and is killed at a step when one is named.
const DRIVER := """extends SceneTree
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	load("res://scripts/menu/paths.gd").user_data_dir = a[0]
	load("res://scripts/menu/paths.gd").keep_in_user_data = true
	var c: GDScript = load("res://scripts/menu/combine_saves.gd")
	c.ask_factorio = func() -> bool: return false
	c.other_drive = a[2] == "drive"
	var seen := [int(a[3])]
	c.step = func(name: String) -> void:
		if name == a[1]:
			seen[0] -= 1
			if seen[0] == 0:
				OS.kill(OS.get_process_id())
				OS.delay_msec(5000)
	print("SAVES ", load("res://scripts/menu/paths.gd").saves_dir(), " TO ", c.target(), " NATIVE ", c.system() != null)
	c.resume()
	if a[1] != "resume":
		var run: Dictionary = c.go()
		print("DONE ", run["done"], " LEFT ", run["left"], " WHY ", run["why"])
	quit()
"""


func _zenith_combines(client: String, at: String, drive: bool, nth := 1) -> String:
	var said: Array = []
	OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path", client, "--log-file", scratch.path_join("driver.log"), "--quit-after", "600", "-s", scratch.path_join("driver.gd"), "--", user, at, "drive" if drive else "same", str(nth)], said, true)
	return "".join(said)


## As _at_random, longer, and Zenith's own combine_saves.gd moves the worlds, is killed in the middle, and ends it the next time.
func _with_zenith() -> void:
	var client := OS.get_environment("ZENITH_COMBINE_CLIENT")
	if client == "":
		print("NOT RUN  with the real combining: ZENITH_COMBINE_CLIENT names no client that has it")
		return
	_file(scratch.path_join("driver.gd"), DRIVER)
	_make([_one(mine.path_join("First.zip"), "first", 100)])
	_say_moved([])
	var said := _zenith_combines(client, "never", false)
	check(FileAccess.file_exists(there.path_join("First.zip")) and said.contains("NATIVE true"), "(the real Zenith moves a world)", said.right(900))
	if not FileAccess.file_exists(there.path_join("First.zip")):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("ZENITH_ATTACK_SEED")) if OS.get_environment("ZENITH_ATTACK_SEED") != "" else 340
	var steps := ["never", "never", "never", "listed", "copying", "copied", "arrived", "kept", "moved", "followed", "done", "noted"]
	var names := ["Mine", "MINE", "Other", "Ours", "Öl", "a & b", "100% !x!", "Mine copy", "Other (2)", "First"]
	var made := 0
	var lost := []
	var wrong := []
	var unlisted := []
	var kills := 0
	var combined := 0
	var ever := _all_there().keys()
	for i in maxi(300, int(OS.get_environment("ZENITH_ATTACK_STEPS"))):
		var all: Array = main.saves.list()
		var path := str((all[rng.randi() % all.size()] as Dictionary)["path"]) if not all.is_empty() else ""
		var did := rng.randi() % 10
		var before := {}
		for paths: Array in _all_there().values():
			for p: String in paths:
				before[p] = true
		main.installs.select(_zenith(OLD if rng.randi() % 4 == 0 else NEW))
		var why := ""
		var killed := ""
		match did:
			0, 1:
				why = main.saves.rename(path, names[rng.randi() % names.size()])
			2:
				why = await main.saves.duplicate(path)
			3:
				why = await main.saves.backup(path)
			4:
				var backups: Array = main.saves.backups()
				if not backups.is_empty():
					why = "" if await main.saves.restore(backups[rng.randi() % backups.size()]["path"]) != "" else main.saves.error
			5:
				why = main.saves.trash(path)
			6:
				why = "" if await main.saves.bring_in(path) != "" else main.saves.error
			7, 8:
				var to := (mine if rng.randi() % 3 > 0 else there).path_join(names[rng.randi() % names.size()] + ".zip")
				if not FileAccess.file_exists(to):
					made += 1
					_make([_one(to, "w%d" % made, 100, false, 400 + made)])
			9:
				killed = steps[rng.randi() % steps.size()]
				kills += int(not _zenith_combines(client, killed, rng.randi() % 3 == 0).contains("DONE"))
				combined += 1
		var have := _all_there()
		for sum: String in ever:
			if not have.has(sum):
				lost.append([i, did, killed, path.get_file(), why])
		if did in [2, 4, 6] and why == "":
			for paths: Array in have.values():
				for p: String in paths:
					if not before.has(p):
						made += 1
						_make([_one(p, "w%d" % made, 100, false, 400 + made)])
			have = _all_there()
		ever = have.keys()
		var under_way := {}
		for m: Dictionary in Moved.moves():
			if m["state"] == "moving":
				under_way[m["to"]] = true
		if i % 20 == 0:  # every world Zenith isn't in the middle of is in the list, and no world has another's backup
			var listed := {}
			for s: Dictionary in main.saves.list():
				listed[str(s["path"])] = true
				for b: Dictionary in main.saves.backups(str(s["path"])):
					if _mark(str(b["path"])) != _mark(str(s["path"])):
						wrong.append([i, s["path"], b["path"]])
			for dir: String in [mine, there]:
				for f in DirAccess.get_files_at(dir):
					if f.ends_with(".zip") and not listed.has(dir.path_join(f)) and not under_way.has(dir.path_join(f)):
						unlisted.append([i, dir.path_join(f)])
	check(kills > 3 and combined > kills, "(Zenith combined %d times and was killed in the middle of %d)" % [combined, kills])
	check(lost.is_empty(), "steps with the real combining, killed anywhere: every save ever made is somewhere", lost)
	check(wrong.is_empty(), "no world is given another's backup", wrong)
	check(unlisted.is_empty(), "every world is in the list", unlisted)
	check(made > 50, "(%d saves were made)" % made)
	said = _zenith_combines(client, "resume", false)
	check(not FileAccess.file_exists(user.path_join("saves-moving.json")) and not Moved.moves().any(func(m: Dictionary) -> bool: return m["state"] == "moving"), "and the last start leaves nothing half done", [said.right(500), Moved.moves().filter(func(m: Dictionary) -> bool: return m["state"] == "moving")])
