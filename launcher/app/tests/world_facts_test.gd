extends SceneTree
## What Zenith notes of a world (core/world_facts.gd): what is shown of it, and that no file can do more than show nothing.
##   -s res://tests/world_facts_test.gd -- --scratch=<dir> --zenith-user-dir=<dir>/zenith

const Args := preload("res://scripts/core/args.gd")
const Facts := preload("res://scripts/core/world_facts.gd")

const ID := "0a1b2c3d"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	if Args.value("--scratch=") == "" or not Facts.file_of(ID).begins_with(Args.value("--scratch=").replace("\\", "/")):
		print("FAIL  give --scratch, and --zenith-user-dir inside it")
		quit(1)
		return
	_run()
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _same(what: String, got: Variant, wanted: Variant) -> void:
	var ok: bool = str(got) == str(wanted)
	print("ok    " if ok else "FAIL  ", what, "" if ok else "  got %s, wanted %s" % [got, wanted])
	_passed += int(ok)
	_failed += int(not ok)


func _write(what: Variant, id := ID) -> void:
	DirAccess.make_dir_recursive_absolute(Facts.file_of(id).get_base_dir())
	var f := FileAccess.open(Facts.file_of(id), FileAccess.WRITE)
	if what is PackedByteArray:
		f.store_buffer(what)
	else:
		f.store_string(what if what is String else JSON.stringify(what))
	f.close()


func _lines(d: Dictionary) -> Array:
	var all := {"format": 1}
	all.merge(d, true)
	_write(all)
	return Facts.lines(Facts.read(ID)).map(func(l: Array) -> String: return "%s: %s" % [l[0], l[1]])


func _run() -> void:
	_same("no file, no facts", Facts.read(ID), {})
	_same("nor lines", Facts.lines({}), [])
	_same("all of it", _lines({"id": ID, "name": "My world", "save": "My world.zip", "written": 1790000000, "zenith": "0.3.5", "factorio": "2.1.28", "ticks": 8928000,
		"zenith_seconds": 45000, "mods": [{"name": "flib", "version": "0.16.2"}, {"name": "Krastorio2", "version": "2.0.1"}], "planets": ["nauvis", "vulcanus"],
		"unlocked": ["nauvis", "vulcanus", "solar-system-edge"], "platforms": 3, "rockets": 1234, "research": {"done": 142, "total": 197}, "current": "rocket-fuel", "won": true,
		"seen": {"nauvis": 18}}),
		["Factorio: 2.1.28", "Time played: 41 h 20 min", "In Zenith: 12 h 30 min", "Planets: Nauvis, Vulcanus", "Space platforms: 3", "Rockets launched: 1,234", "Research: 142 of 197", "Game won: Yes", "Mods: 2"])
	var tips: Array = Facts.lines(Facts.read(ID)).map(func(l: Array) -> String: return str(l[2]))
	_same("the rest on a closer look", [tips[-3], tips[-1]], ["Now: Rocket fuel", "flib 0.16.2\nKrastorio2 2.0.1"])
	_same("only what is there", _lines({"rockets": 0, "platforms": 0, "ticks": 0}), ["Time played: less than a minute"])
	var science := {"science": {"done": ["automation-science-pack", 5], "all": ["automation-science-pack", "logistic-science-pack", 7, ""]}}
	_same("science packs", _lines(science), ["Science packs: 1 of 2"])
	_same("which they are", Facts.lines(Facts.read(ID))[0][2], "Something was researched with:\nAutomation science pack")
	for bad: Variant in [[], "x", {"all": []}, {"done": ["a"]}, {"all": "a"}]:
		_same("science that is %s says nothing" % JSON.stringify(bad), _lines({"science": bad}), [])
	_same("no mods is a fact too", _lines({"mods": []}), ["Mods: None"])
	var game: Array = ["base", "space-age", "quality", "elevated-rails", "recycler"].map(func(n: String) -> Dictionary: return {"name": n, "version": "2.1.28"})
	_same("the game's own parts are no mods", _lines({"factorio": "2.1.28", "mods": game}), ["Factorio: 2.1.28, Space Age", "Mods: None"])
	_same("beside them there are", _lines({"mods": game + [{"name": "flib", "version": "0.16.2"}]}), ["Mods: 1"])
	_same("a list that can't be read isn't none", _lines({"mods": [1, "x", {"title": "y"}]}), [])
	for c: Array in [[59, "less than a minute"], [60, "1 min"], [3599, "59 min"], [3600, "1 h"], [3660, "1 h 1 min"], [359999, "99 h 59 min"], [3600 * 1234 + 60, "1,234 h"]]:
		_same("%d seconds" % c[0], Facts.span(c[0]), c[1])
	_same("a newer way of writing it isn't guessed at", _lines({"format": 2, "ticks": 100000}), [])
	_same("another world's isn't this one's", _lines({"id": "ffffffff", "ticks": 100000}), [])
	for bad: Variant in ["", "{", "[]", "null", "7", "\"x\"", PackedByteArray([0xff, 0xfe, 0, 1, 2])]:
		_write(bad)
		_same("a damaged file is none", Facts.read(ID), {})
	for id: String in ["", "0A1B2C3D", "../0a1b2c3d", "0a1b2c3d/..", "0a1b2c3", "0a1b2c3d0", "0a1b2c3g"]:
		_same("%s is no world" % JSON.stringify(id), Facts.read(id), {})
	_write("{\"format\": 1, \"ticks\": 60000, \"x\": \"" + "a".repeat(Facts.MOST_BYTES) + "\"}")
	_same("one far too large isn't read", Facts.read(ID), {})
	# The example in docs/SAVES-IN-PLACE.md of the repository, "What is written down about a world", word for word.
	_write("""{
  "format": 1, "id": "5d3c01af", "name": "My Factory", "save": "My Factory.zip", "written": 1766577600,
  "zenith": "0.3.4", "factorio": "2.1.28", "ticks": 5184000, "zenith_seconds": 7260,
  "mods": [{"name": "base", "version": "2.1.28"}, {"name": "space-age", "version": "2.1.28"}],
  "planets": ["nauvis", "vulcanus"], "unlocked": ["fulgora", "nauvis", "vulcanus"], "platforms": 2, "rockets": 14,
  "research": {"done": 87, "total": 254}, "science": {"done": ["automation-science-pack"], "all": ["automation-science-pack", "logistic-science-pack"]}, "current": "rocket-silo", "won": false,
  "seen": {"nauvis": 18, "vulcanus": 3100000}
}""", "5d3c01af")
	var said: Array = Facts.lines(Facts.read("5d3c01af")).map(func(l: Array) -> String: return "%s: %s" % [l[0], l[1]])
	_same("as Zenith writes it", said, ["Factorio: 2.1.28, Space Age", "Time played: 24 h", "In Zenith: 2 h 1 min", "Planets: Nauvis, Vulcanus", "Space platforms: 2", "Rockets launched: 14", "Science packs: 1 of 2", "Research: 87 of 254", "Mods: None"])
	_same("and what is being researched", str(Facts.lines(Facts.read("5d3c01af"))[-2][2]), "Now: Rocket silo")
	_same("also when nothing says how much there is", _lines({"current": "rocket-silo"}), ["Research now: Rocket silo"])
	_same("and it can be said when that was", Facts.dated(Facts.read("5d3c01af")), true)
	var now := int(Time.get_unix_time_from_system())
	for c: Array in [[{}, false], [{"written": 0}, false], [{"written": 1577836799}, false], [{"written": 1577836800}, true], [{"written": now}, true], [{"written": now + 60}, true],
			[{"written": now + 3600}, false], [{"written": 9e14}, false], [{"written": "now"}, false], [{"written": -5}, false]]:
		_lines(c[0])
		_same("a date can be told from %s" % c[0], Facts.dated(Facts.read(ID)), c[1])
	_same("nonsense in place of numbers is left out", _lines({"ticks": "many", "zenith_seconds": -5, "platforms": 1.5, "rockets": 1e300, "research": {"done": 9, "total": 3},
		"planets": "nauvis", "mods": {"name": "x"}, "won": "yes"}), [])
	_same("and in place of names", _lines({"planets": [1, null, "", "nauvis", "nauvis", ["x"]], "mods": [null, "flib", {"version": "1"}, {"name": "ok"}, {"name": 3}]}), ["Planet: Nauvis", "Mods: 1"])
	var trick := "a\nb\tc" + char(0x202e) + "d" + char(0x200b) + "[url=x]e[/url]"
	_same("a name is one short line of plain text", Facts.plain(trick), "abcd[url=x]e[/url]")
	_same("and no longer than there is room", Facts.plain("x".repeat(5000)).length(), Facts.LONGEST)
	var many: Array = range(2000).map(func(i: int) -> Dictionary: return {"name": "mod-%d" % i, "version": "1.0.0"})
	_same("thousands of mods are cut", _lines({"mods": many}), ["Mods: more than 500"])
	_same("as many as Zenith writes may not be all", _lines({"mods": game + many.slice(0, 495)}), ["Mods: 495 or more"])
	_same("one fewer is all", _lines({"mods": many.slice(0, 499)}), ["Mods: 499"])
	_lines({"mods": many.slice(0, 499)})
	var tip := str(Facts.lines(Facts.read(ID))[0][2])
	_same("and only some are named", [tip.count("\n"), tip.ends_with("and 459 more")], [40, true])
	_changes()
	_largest()


## What Zenith writes is read when it is new, and only then.
func _changes() -> void:
	_lines({"rockets": 1})
	OS.execute(Args.value("--python="), ["-c", "import os,sys; os.utime(sys.argv[1],(1700000000,)*2)", Facts.file_of(ID)])
	var first: Array = Facts.if_changed(ID, "")
	_same("read the first time", first[1], {"rockets": 1})
	_same("not again while the file is the same", Facts.if_changed(ID, first[0]), [])
	_lines({"rockets": 2})
	var second: Array = Facts.if_changed(ID, first[0])
	_same("but when it changed", second[1], {"rockets": 2})
	DirAccess.remove_absolute(Facts.file_of(ID))
	_same("and when it is gone", Facts.if_changed(ID, second[0]), ["none", {}])
	_same("once", Facts.if_changed(ID, "none"), [])


## As much as the limits let through, all of it names that need cleaning.
func _largest() -> void:
	var dirty := (char(0x200b) + "a").repeat(120)
	var mods: Array = range(Facts.MOST_MODS).map(func(i: int) -> Dictionary: return {"name": "%d%s" % [i, dirty], "version": dirty})
	var planets: Array = range(40).map(func(i: int) -> String: return "%d%s" % [i, dirty])
	var d := {"format": 1, "mods": mods, "planets": planets, "current": dirty, "x": ""}
	d["x"] = "x".repeat(maxi(0, Facts.MOST_BYTES - JSON.stringify(d).to_utf8_buffer().size() - 10))
	_write(d)
	var f := FileAccess.open(Facts.file_of(ID), FileAccess.READ)
	_same("(it is as large as may be)", f.get_length() <= Facts.MOST_BYTES and f.get_length() > Facts.MOST_BYTES * 9 / 10, true)
	f.close()
	var best := 1000000
	for i in 3:
		var at := Time.get_ticks_usec()
		var got := Facts.read(ID)
		best = mini(best, Time.get_ticks_usec() - at)
		_same("all of it is read", [(got.get("mods", []) as Array).size(), (got.get("planets", []) as Array).size()], [500, 40])
	print("      the largest file takes %.0f ms" % (best / 1000.0))
	_same("the largest file there can be is read in under 250 ms", best < 250000, true)
