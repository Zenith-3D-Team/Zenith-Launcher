extends "res://tests/worlds_test.gd"
## Zenith's worlds after Zenith has moved them among Factorio's (docs/SAVES-IN-PLACE.md of the repository, "Combining the worlds"): they are
## the same worlds here as before, with all that can be done with one, and while Zenith isn't done with moving nothing is.
##   -s res://tests/combined_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Moved := preload("res://scripts/core/moved.gd")
const Removal := preload("res://scripts/core/removal.gd")

const BEFORE := "0.3.4-a"  # plays them as they are, and knows nothing of combining

var there := ""  # Zenith's folder among Factorio's


func _run() -> void:
	_set_up()
	there = theirs.path_join("Zenith")
	_file(_zenith(BEFORE).path_join(Paths.program_name()))
	_file(_zenith(BEFORE).path_join("BUILD.json"), JSON.stringify({"version": BEFORE, "channel": "public"}))
	_file(_zenith(BEFORE).path_join(Installs.MARKER))
	_file(_zenith(BEFORE).path_join("mod/factorio-3d-bridge/scripts/save_back.lua"))
	for version: Array in [[BEFORE, [InPlace.OPTION]], [NEW, [InPlace.OPTION, "combine-saves"]]]:
		var pack := PCKPacker.new()
		pack.pck_start(_zenith(version[0]).path_join("Zenith.pck"))
		pack.add_file_from_buffer("res://data/launcher.json", JSON.stringify({"options": version[1]}).to_utf8_buffer())
		pack.flush()
	_make([_one(theirs.path_join("Alpha.zip"), "a", 5000), _one(there.path_join("Mine.zip"), "m", 9000, true), _one(there.path_join("Beta (2).zip"), "b", 20000),
		_one(there.path_join("One/Two/Three/Deep.zip"), "deep", 30000), _one(there.path_join("Beta.zip"), "other", 40000),
		_one(mine.path_join(Moved.KEPT + "/Mine.zip"), "m", 9000), _one(mine.path_join("One/" + Moved.KEPT + "/Deep.zip"), "deep", 30000)])
	_say_moved([_move("Mine.zip", "Mine.zip"), _move("Beta.zip", "Beta (2).zip"), _move("One/Two/Three/Deep.zip", "One/Two/Three/Deep.zip")])
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\nsaves_combined=\"combined\"\n" % scratch.path_join("factorio"))
	main = await _launcher()
	main.installs.select(_zenith(NEW))
	main.open_page("worlds")
	page = main._pages["worlds"][0]
	await _again()
	await _shown()
	await _times()
	await _backups_of()
	await _changed()
	await _new_ones()
	await _older()
	await _only_copies()
	await _will_ask()
	await _no_replacing()
	await _sure_of_it()
	await _half()
	await _going()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


func _move(from: String, to: String, state := "done") -> Dictionary:
	return {"from": mine.path_join(from), "to": there.path_join(to), "state": state, "mark": "x", "at": Time.get_unix_time_from_system()}


func _say_moved(moves: Array) -> void:
	_file(Paths.zenith_user_dir().path_join("saves-moved.json"), JSON.stringify({"about": "x", "folder": there, "moves": moves}))


func _save(path: String) -> Dictionary:
	for s: Dictionary in main.saves.list():
		if s["path"] == path:
			return s
	return {}


func _json(file: String) -> Dictionary:
	return InPlace._json(Paths.zenith_user_dir().path_join(file))


func _choose(path: String) -> String:
	await _again()
	page._show_save(path)
	await _frames()
	return _words(page._side)


func _shown() -> void:
	var all: Array = main.saves.list()
	check(all.size() == 5 and all.filter(func(s: Dictionary) -> bool: return str(s["name"]) == "Mine").size() == 1, "each world once, and not the files kept from before a copy", all.map(func(s: Dictionary) -> String: return s["path"]))
	check(not _save(there.path_join("One/Two/Three/Deep.zip")).is_empty(), "as deep in folders as before")
	check(_save(there.path_join("Mine.zip")).get("source") == "zenith" and _save(theirs.path_join("Alpha.zip")).get("source") == "factorio", "Zenith's are Zenith's and Factorio's are Factorio's")
	_make([_one(mine.path_join("_autosave1.zip"), "m", 8000)])
	_file(InPlace.data_dir(main).path_join("autosave-origins.json"), JSON.stringify({"by_path": {mine.path_join("_autosave1.zip").to_lower(): {"origin": "", "origin_path": "", "moved_to": there.path_join("Mine.zip"), "moved_name": "Mine"}}}))
	check(_save(mine.path_join("_autosave1.zip")).get("title") == "Autosave 1 of Mine", "its autosaves in the old folder are still of it", _save(mine.path_join("_autosave1.zip")))
	DirAccess.remove_absolute(mine.path_join("_autosave1.zip"))
	var id := str(Worlds.look_into(there.path_join("Mine.zip"))[0])
	_file(Facts.file_of(id), JSON.stringify({"format": 1, "id": id, "ticks": 60 * 3600 * 41, "written": 1790000000}))
	await _choose(there.path_join("Mine.zip"))
	await _noted()
	var side := _words(page._side)
	check(side.contains("41 h") and side.contains("in the folder Zenith among Factorio's saves") and not side.contains("Zenith keeps a copy of it"), "its card has what Zenith noted, and says where it is", side)
	for button: String in ["Play", "Back up", "Duplicate", "Rename", "Backups", "Mods", "Delete"]:
		check(_button(button, page._side) != null, "it has " + button)
	page._set_filter("zenith")
	await _frames()
	check(_words(page._rows).contains("Mine") and not _words(page._rows).contains("Alpha"), "it is under Zenith", _words(page._rows))
	page._set_filter("factorio")
	await _frames()
	check(_words(page._rows).contains("Alpha") and not _words(page._rows).contains("Mine"), "and not under Factorio", _words(page._rows))
	page._set_filter("")
	check(Worlds.place(_save(there.path_join("One/Two/Three/Deep.zip"))) == "in Factorio's saves, Zenith/One/Two/Three", "where it is, in words")


func _times() -> void:
	var now := int(Time.get_unix_time_from_system())
	var path := there.path_join("Mine.zip")
	check(absi(int(_save(path)["played"]) - (now - 9000)) < 60, "played when its file was saved, not never", _save(path))
	main.config.set_value("worlds", "played", {Saves._key(mine.path_join("Mine.zip")): now - 700, Saves._key(theirs.path_join("Alpha.zip")): now - 800})
	check(int(_save(path)["played"]) == now - 700 and main.saves.latest()["name"] == "Mine", "what the launcher noted under its old path holds", _save(path))
	main.saves.was_played(theirs.path_join("Alpha.zip"))
	check(int(_save(path)["played"]) == now - 700, "also after the next note", _save(path))
	var old := mine.path_join("Mine.zip")
	var twice := [_move("Mine.zip", "Mine (2).zip").merged({"at": 2000.0}, true), _move("Mine.zip", "Mine.zip").merged({"at": 1000.0}, true)]
	check(Moved.now_at(old, 500, twice) == path and Moved.now_at(old, 1500, twice) == there.path_join("Mine (2).zip") and Moved.now_at(old, 2500, twice, 2400) == old and Moved.now_at(old, 2500, twice) == path, "an old path means the save that was there at the time of the note")
	check(Moved.now_at(old, 500, [_move("Mine.zip", "Mine.zip", "back")]) == old, "of a save that went back it means itself")
	main.config.set_value("worlds", "played", {})
	# Zenith wrote its notes while it moved them: nobody played then.
	_file(Paths.zenith_user_dir().path_join("save-choices.json"), JSON.stringify({"last": path, "last_at": now - 8000, "worlds": {}}))
	check(int(_save(path)["played"]) == now - 8000, "played last when Zenith says so, not when it wrote that file", _save(path))
	check((await _stage()).contains("Mine"), "Continue goes on with it", await _stage())
	lines.clear()
	await main.game.play_save(path)
	check(not lines.is_empty() and lines[0].has("--play-in-place=" + path), "and plays it as it is", lines)
	_started()
	main.config.set_value("worlds", "played", {})
	main.open_page("worlds")


func _backups_of() -> void:
	var dir := Paths.zenith_user_dir().path_join("save-backups")
	_make([_one(dir.path_join("Beta 2026-01-01 10-00.zip"), "b", 900000), _one(dir.path_join("Beta 2026-01-02 10-00.zip"), "other", 800000), _one(dir.path_join("Beta 2026-01-03 10-00.zip"), "b", 700000)])
	main.config.set_value("worlds", "backups", {"Beta 2026-01-01 10-00.zip": {"is": Saves._stamp(dir.path_join("Beta 2026-01-01 10-00.zip")), "of": Saves._key(mine.path_join("Beta.zip")), "at": 1}})
	_file(dir.path_join("zenith-backups.json"), JSON.stringify({"made": {"Beta 2026-01-03 10-00.zip": {"world": there.path_join("Beta (2).zip") + "|x", "first": false}}}))
	var names := func(path: String) -> Array: return main.saves.backups(path).map(func(b: Dictionary) -> String: return str(b["path"]).get_file().substr(5, 10))
	check(names.call(there.path_join("Beta (2).zip")) == ["2026-01-03", "2026-01-01"], "a world whose name was taken there keeps its backups", names.call(there.path_join("Beta (2).zip")))
	check(names.call(there.path_join("Beta.zip")) == ["2026-01-02"], "and the one that has the name doesn't get them", names.call(there.path_join("Beta.zip")))
	var back: String = await main.saves.restore(dir.path_join("Beta 2026-01-01 10-00.zip"))
	check(back == there.path_join("Beta (3).zip") and FileAccess.file_exists(back), "a backup comes back beside them, not into the old folder", [back, main.saves.error])
	check(main.saves.trash(back) == "" and not FileAccess.file_exists(back), "and can be deleted", back)


func _changed() -> void:
	var path := there.path_join("Mine.zip")
	var to := there.path_join("Ours.zip")
	var now := int(Time.get_unix_time_from_system())
	var mark := str(Worlds.look_into(path)[0])
	_file(Paths.zenith_user_dir().path_join("save-choices.json"), JSON.stringify({"about": "z", "last": path, "last_at": now - 8000, "worlds": {
		Saves._key(path) + "|" + mark: {"path": path, "name": "Mine", "mark": mark, "made": true, "choice": "backup", "kept": "K.zip"}, "b": {"path": theirs.path_join("Alpha.zip"), "choice": "plain"}}}))
	main.config.set_value("worlds", "played", {Saves._key(mine.path_join("Mine.zip")): now - 700})
	check(main.saves.rename(path, "Ours") == "" and FileAccess.file_exists(to) and not FileAccess.file_exists(path), "it is renamed where it is")
	var notes := _json("save-choices.json")
	var its: Dictionary = notes["worlds"].get(Saves._key(to) + "|" + mark, {})
	check(notes["last"] == to and int(notes["last_at"]) == now - 8000 and its.get("choice") == "backup" and its.get("kept") == "K.zip" and its.get("path") == to and its.get("name") == "Ours" and notes["worlds"].size() == 2 and notes["worlds"]["b"]["choice"] == "plain" and notes["about"] == "z", "what Zenith remembers of it goes along, and of others stays", notes)
	check(_json("saves-moved.json")["moves"][0]["to"] == to and _json("saves-moved.json")["moves"].size() == 3 and _json("saves-moved.json")["folder"] == there, "Zenith's list of what it moved too")
	check(int(_save(to)["played"]) == now - 700, "and when it was played", _save(to))
	# Zenith's note without the time in it: the file's own is kept, as writing gives it another.
	_file(Paths.zenith_user_dir().path_join("save-choices.json"), JSON.stringify({"last": to, "worlds": {}}))
	OS.execute(Args.value("--python="), ["-c", "import os,sys,time; os.utime(sys.argv[1],(time.time()-6000,)*2)", Paths.zenith_user_dir().path_join("save-choices.json")])
	check(main.saves.rename(to, "Mine") == "" and absi(int(_json("save-choices.json")["last_at"]) - (now - 6000)) < 60, "with an older note the last time played stays as well", _json("save-choices.json"))
	# It can't be written: nothing is changed.
	var bytes := FileAccess.get_file_as_bytes(Paths.zenith_user_dir().path_join("save-choices.json"))
	Paths.disk = func(file: String) -> void:
		if file.contains("saves-moved.json"):
			_file(file, "cut")
	var why: String = main.saves.rename(path, "Ours")
	Paths.disk = Callable()
	check(why.contains("keeps its name") and FileAccess.file_exists(path) and not FileAccess.file_exists(to) and _json("save-choices.json")["last"] == path and FileAccess.get_file_as_bytes(Paths.zenith_user_dir().path_join("save-choices.json")) == bytes, "when that can't be written it keeps its name, and all of it is as it was", why)
	check(await main.saves.duplicate(path) == "" and FileAccess.file_exists(there.path_join("Mine copy.zip")), "its copy lies beside it")
	check(main.saves.rename(there.path_join("Mine copy.zip"), "Trial") == "" and main.saves.trash(there.path_join("Trial.zip")) == "" and not FileAccess.file_exists(there.path_join("Trial.zip")), "and is renamed and deleted like any")
	check(DirAccess.get_files_at(mine).is_empty(), "nothing is put into the old folder, for Zenith would ask again", DirAccess.get_files_at(mine))
	for no: String in [main.saves.rename(theirs.path_join("Alpha.zip"), "X"), await main.saves.duplicate(theirs.path_join("Alpha.zip")), main.saves.trash(theirs.path_join("Alpha.zip"))]:
		check(no.contains("Factorio's own"), "Factorio's own aren't touched", no)


func _new_ones() -> void:
	check(main.game.new_world_problem("Deep one", "default", "") == "" and main.game.new_world_problem("Mine", "default", "").contains("already") and main.game.new_world_problem("Alpha", "default", "").contains("already"), "a new world's name is free in both folders")
	check(await main.worlds.duplicate(_save(theirs.path_join("Alpha.zip"))) == "" and FileAccess.file_exists(there.path_join("Alpha copy.zip")), "a copy of a world in Factorio's folder goes there too")
	main.saves.trash(there.path_join("Alpha copy.zip"))
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\nsaves_combined=\"myself\"\n" % scratch.path_join("factorio"))
	check(Moved.home(main, mine) == there, "somebody who did it himself and has none left in the old folder")
	_make([_one(mine.path_join("Left.zip"), "left", 100)])
	check(Moved.home(main, mine) == mine, "and one who has: as before")
	DirAccess.remove_absolute(mine.path_join("Left.zip"))
	# A file has the name: there is no such folder to use.
	DirAccess.rename_absolute(there, scratch.path_join("away"))
	_file(there)
	check(Moved.dir() == "" and Moved.home(main, mine) == mine, "a file of that name isn't taken for the folder")
	DirAccess.remove_absolute(there)
	DirAccess.rename_absolute(scratch.path_join("away"), there)
	# A folder called Zenith that has nothing to do with it.
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\n" % scratch.path_join("factorio"))
	DirAccess.rename_absolute(Paths.zenith_user_dir().path_join("saves-moved.json"), scratch.path_join("list.json"))
	main.installs.select(_zenith(BEFORE))
	check(_save(there.path_join("Mine.zip")).get("source") == "factorio" and main.saves.trash(there.path_join("Mine.zip")) != "", "before Zenith can combine, a folder of that name is the player's own")
	DirAccess.rename_absolute(scratch.path_join("list.json"), Paths.zenith_user_dir().path_join("saves-moved.json"))
	main.installs.select(_zenith(NEW))


func _older() -> void:
	main.installs.select(_zenith(OLD))
	var path := there.path_join("Mine.zip")
	var side: String = await _choose(path)
	check(_button("Play a copy", page._side) != null and side.contains("the two go on separately") and side.contains("0.3.4 or newer") and _button("Rename", page._side) != null, "%s plays a copy of it, and that is said" % OLD, side)
	main.config.set_value("worlds", "played", {})
	var words := await _stage()
	check(words.contains("Mine") and words.contains("Play a copy") and words.contains("the two go on separately"), "also where one goes on", words)
	main.open_page("worlds")
	var before := FileAccess.get_md5(path)
	lines.clear()
	await main.game.play_save(path)
	check(not lines.is_empty() and lines[0].has("--menu-launch=" + mine.path_join("Mine.zip")) and FileAccess.get_md5(path) == before, "the copy is played, in the folder it knows", lines)
	_started()
	check(int(_save(mine.path_join("Mine.zip")).get("played", 0)) >= int(_save(path)["played"]), "and is what it goes on with next")
	DirAccess.remove_absolute(mine.path_join("Mine.zip"))
	main.installs.select(_zenith(NEW))


## "Always play a copy" is about Factorio's own saves. The worlds in the folder Zenith are played themselves, as Zenith does it.
func _only_copies() -> void:
	var set_so := FileAccess.get_file_as_string(Paths.zenith_settings_file())
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\nsaves_combined=\"combined\"\nsave_mode=\"copy\"\n" % scratch.path_join("factorio"))
	var path := there.path_join("Mine.zip")
	var alpha := theirs.path_join("Alpha.zip")
	await _choose(path)
	check(_button("Play", page._side) != null and _button("Play a copy", page._side) == null, "with the setting to copy: a world in the folder Zenith is played itself, and the button says so", _words(page._side))
	lines.clear()
	await main.game.play_save(path)
	check(lines.size() == 1 and lines[0].has("--menu-launch=" + path) and not FileAccess.file_exists(mine.path_join("Mine.zip")), "by the option that leaves the setting as it is, and no copy is made", lines)
	_started()
	await _choose(alpha)
	check(_button("Play a copy", page._side) != null, "one of Factorio's own is copied, and the button says so", _words(page._side))
	lines.clear()
	await main.game.play_save(alpha)
	check(lines.size() == 1 and lines[0].has("--menu-launch=" + mine.path_join("Alpha.zip")) and FileAccess.file_exists(mine.path_join("Alpha.zip")), "and so it is", lines)
	_started()
	DirAccess.remove_absolute(mine.path_join("Alpha.zip"))
	var now: Dictionary = main.installs.current()
	check(main.game.line_problem(PackedStringArray(["--menu-launch=" + path]), now) == "" and main.game.line_problem(PackedStringArray(["--menu-launch=" + alpha]), now) != "", "Factorio's own are never given to it so")
	main.installs.select(_zenith(BEFORE))
	check(main.game.line_problem(PackedStringArray(["--menu-launch=" + path]), main.installs.current()) != "", "nor any of them to a Zenith that doesn't know the folder")
	main.installs.select(_zenith(NEW))
	_file(Paths.zenith_settings_file(), set_so)


## One line while Zenith's question is still to come.
func _will_ask() -> void:
	const LINE := "Zenith will ask once whether to move its own worlds"
	var set_so := FileAccess.get_file_as_string(Paths.zenith_settings_file())
	var plain := "[factorio]\n\nexecutable=\"%s\"\n" % scratch.path_join("factorio")
	_make([_one(mine.path_join("Waits.zip"), "waits", 100)])
	for case: Array in [["", NEW, true], ["saves_combined=\"myself\"\n", NEW, false], ["saves_combined=\"combined\"\n", NEW, false], ["", BEFORE, false], ["", NEW, true]]:
		_file(Paths.zenith_settings_file(), plain + case[0])
		main.installs.select(_zenith(case[1]))
		await _again()
		await _frames()
		check(_words(page).contains(LINE) == case[2], "that Zenith will ask is said with \"%s\", %s: %s" % [str(case[0]).strip_edges(), case[1], case[2]])
	DirAccess.remove_absolute(mine.path_join("Waits.zip"))
	await _again()
	await _frames()
	check(not _words(page).contains(LINE), "and not when there is nothing to move")
	_file(Paths.zenith_settings_file(), set_so)


## The end of a copy and of a rename, when the name was taken after the last look.
func _no_replacing() -> void:
	var from := scratch.path_join("names/a.part")
	for name: String in ["b.zip", "100% %OS% & (x) !y! ^.zip", "İ 日本.zip"]:
		var to := scratch.path_join("names").path_join(name)
		_file(from, "new")
		_file(to, "a world")
		check(not Paths.system_moves(from, to) and FileAccess.get_file_as_string(to) == "a world" and FileAccess.get_file_as_string(from) == "new", "the system replaces nothing: " + name)
		DirAccess.remove_absolute(to)
		check(Paths.system_moves(from, to) and FileAccess.get_file_as_string(to) == "new" and not FileAccess.file_exists(from), "and gives a free name: " + name)
		_file(from, "newer")
		check(Paths.system_moves(from, to, true) and FileAccess.get_file_as_string(to) == "newer", "a note is replaced: " + name)
		for without: bool in [false, true]:
			Paths.no_command = without
			_file(from, "new")
			check(not Paths.give_name(from, to) and FileAccess.get_file_as_string(to) == "newer", "also with a look first%s: %s" % [", and without the command" if without else "", name])
			DirAccess.remove_absolute(to)
			check(Paths.give_name(from, to), "free: " + name)
			_file(to, "newer")
		Paths.no_command = false


## Notes when Zenith's list can't be read just then, a delete's question, and a launcher that is stopped before a save has its new name.
func _sure_of_it() -> void:
	var path := there.path_join("Mine.zip")
	var file := Paths.zenith_user_dir().path_join("saves-moved.json")
	var good := FileAccess.get_file_as_bytes(file)
	var old := Saves._key(mine.path_join("Mine.zip"))
	main.config.set_value("worlds", "since", {})  # (a copy lay there before)
	main.config.set_value("worlds", "played", {old: 1000})
	_file(file, "{")
	main.saves.was_played(theirs.path_join("Alpha.zip"))
	check((main.config.get_value("worlds", "played") as Dictionary).has(old), "a note isn't dropped as one of a save that is gone while the list can't be read")
	main.config.set_value("worlds", "backups", {})
	check((await main.saves.over_limit(1)).is_empty(), "and no backup is too many then")
	Paths.write_file(file, good)
	main.saves._begin_rename(path, there.path_join("Never.zip"))
	main.saves.list()
	check(main.saves._renaming().is_empty() and FileAccess.file_exists(path) and int(_save(path)["started"]) == 1000, "stopped before the file had its new name: nothing has happened")
	# The page reads the list again whenever a setting changes.
	var reads := func(_a: String, _b: String) -> void: main.saves.list()
	var noted := [false]
	main.config.changed.connect(reads)
	Paths.disk = func(f: String) -> void: noted[0] = noted[0] or (f.contains("saves-moved.json") and not main.saves._renaming().is_empty())
	check(main.saves.rename(path, "Ours") == "" and noted[0] and main.saves._renaming().is_empty(), "a rename stays written down until all of it is done")
	Paths.disk = Callable()
	main.config.changed.disconnect(reads)
	main.saves.rename(there.path_join("Ours.zip"), "Mine")
	good = FileAccess.get_file_as_bytes(file)
	main.config.set_value("worlds", "played", {})
	var list := _json("saves-moved.json")
	var kept := mine.path_join(Moved.KEPT + "/Mine.zip")
	for m: Dictionary in list["moves"]:
		if m["to"] == path:
			m["kept"] = kept
	_file(file, JSON.stringify(list))
	await _choose(path)
	page._do("delete")
	await _frames()
	var words := _words(main)
	check(words.contains("in Factorio's saves, Zenith") and words.contains("stays in the folder " + Moved.KEPT), "a delete says which one it is, and what stays")
	main.close_dialog()
	await _frames()
	check(FileAccess.file_exists(path), "(and wasn't answered)")
	Paths.write_file(file, good)


func _half() -> void:
	var mark := Paths.zenith_user_dir().path_join("saves-moving.json")
	var from := mine.path_join("Late.zip")
	var to := there.path_join("Late.zip")
	_make([_one(from, "late", 300), _one(from, "late", 300).merged({"path": to}, true)])
	_say_moved([_move("Mine.zip", "Mine.zip"), _move("Late.zip", "Late.zip", "moving")])
	check(not _save(from).is_empty() and _save(to).is_empty(), "stopped in the middle of a copy: it is one save", main.saves.list().map(func(s: Dictionary) -> String: return s["path"]))
	for path: String in [from, to]:
		for work: Array in [["renamed", func() -> String: return main.saves.rename(path, "Later")], ["deleted", func() -> String: return main.saves.trash(path)],
				["duplicated", func() -> String: return await main.saves.duplicate(path)], ["backed up", func() -> String: return await main.saves.backup(path)],
				["copied", func() -> String: return main.saves.error if await main.saves.bring_in(path) == "" else ""]]:
			var why: String = await (work[1] as Callable).call()
			check(why.contains("Open Zenith once to finish"), "it isn't %s" % work[0], why)
	check(FileAccess.file_exists(from) and FileAccess.file_exists(to), "both files are there")
	check(await main.saves.backup(there.path_join("Mine.zip")) == "", "with another world all goes on")
	var side: String = await _choose(from)
	check(side.contains("Open Zenith once to finish") and _button("Open Zenith", page._side) != null and _button("Delete", page._side) == null and _button("Rename", page._side) == null, "the page says so and offers just that", side)
	lines.clear()
	await main.game.play_save(from)
	check(not lines.is_empty() and lines[0].filter(func(a: String) -> bool: return a.begins_with("--menu") or a.begins_with("--play")).is_empty(), "Zenith is started without a world, so it puts that right first", lines)
	_started()
	main.installs.select(_zenith(OLD))
	lines.clear()
	check(not await main.game.play_save(from) and lines.is_empty(), "%s couldn't: it isn't started" % OLD, lines)
	main.installs.select(_zenith(NEW))
	# The mark of a Zenith that is gone.
	DirAccess.remove_absolute(to)
	_say_moved([_move("Mine.zip", "Mine.zip")])
	_file(mark, JSON.stringify({"pid": 999999, "program": "Zenith.exe", "at": Time.get_unix_time_from_system()}))
	main.game.ask_zenith = func(_pid: int) -> bool: return false
	check(main.saves.rename(there.path_join("Mine.zip"), "Q").contains("Open Zenith once") and main.saves.trash(from).contains("Open Zenith once"), "until it was started again none of Zenith's is changed")
	check(await main.saves.restore(main.saves.backups()[0]["path"]) == "" and main.saves.error.contains("Open Zenith once"), "nor a backup brought back", main.saves.error)
	check(await main.saves.backup(theirs.path_join("Alpha.zip")) == "", "Factorio's own can be backed up")
	main.game.ask_zenith = func(_pid: int) -> bool: return true
	check(main.saves.rename(there.path_join("Mine.zip"), "Q") == InPlace.MOVING, "while it moves them, nothing at all")
	DirAccess.remove_absolute(mark)
	DirAccess.remove_absolute(from)
	check(main.saves.rename(there.path_join("Mine.zip"), "Q") == "" and main.saves.rename(there.path_join("Q.zip"), "Mine") == "", "afterwards it is as ever")


## The dialog that removes a version.
func _going() -> void:
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("save-choices.json"))
	_make([_one(mine.path_join("New.zip"), "new", 100)])
	var sees: Dictionary = Removal._look(_zenith(OLD), [], [], [mine, mine, mine], true)
	check(int(sees["count"]) == -1 and sees["worlds"].is_empty(), "removing a version tells no wrong number of worlds", sees)
	_say_moved([])
	DirAccess.rename_absolute(there, scratch.path_join("away"))
	sees = Removal._look(_zenith(OLD), [], [], [mine, mine, mine], true)
	check(int(sees["count"]) == 1, "and doesn't count what Zenith kept from before a copy", sees)
