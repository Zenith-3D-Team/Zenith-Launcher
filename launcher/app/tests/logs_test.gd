extends SceneTree
## The logs on the page "Report a bug": reading, folding, filtering and searching them, the times of the runs, what can't be
## read, that what is shown is what the zip holds, following along, and a log of tens of MB.
##   -s res://tests/logs_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const BugReport := preload("res://scripts/core/bug_report.gd")
const LogText := preload("res://scripts/core/log_text.gd")
const Ui := preload("res://scripts/ui/ui.gd")

const GODOT := [
	"Godot Engine v4.8.stable",  # 1
	"WARNING: The separate thread is experimental.",  # 2
	"However, it can crash.",
	"So, set it to 'Safe'.",
	"   at: Main::setup2 (main\\main.cpp:3565)",
	"[belt-v2] lines 10, same 99.5%, port -1",  # 6
	"[belt-v2] lines 11, same 99.6%, port 2",
	"[belt-v2] lines 12, same 100%, port 3",
	"[belt-v2] lines 13, same 100%, port 4",
	"ERROR: Condition \"p_image.is_null()\" is true.",  # 10
	"   at: _texture_2d_update (storage.cpp:1482)",
	"   GDScript backtrace (most recent call first):",
	"       [0] run (res://scripts/net/bridge.gd:612)",
	"menu: ERROR: is a word in a sentence here",  # 14
	"ERROR: Index 4 is out of bounds.",  # 15
	"   at: get (a.cpp:1)",
	"ERROR: Index 5 is out of bounds.",
	"   at: get (a.cpp:1)",
	"[belt-v2] lines 14, same 100%, port 5",  # 19
	"ERROR: Index 6 is out of bounds.",  # 20
	"   at: get (a.cpp:1)",
	"SCRIPT ERROR: Nil",  # 22
	"quit: 0",  # 23
]
const FACTORIO := [
	"   0.001 2026-01-03 18:31:02; Factorio 2.1.28 (build 88205, win64)",
	"   0.463 Info ModManager.cpp:280: Error in a name",
	"   4.118 Warning Server.cpp:120: No players yet",
	"  12.904 Error CrashHandler.cpp:190: Something is wrong",
	"stack line 1",
	"stack line 2",
	"  13.000 Info Saving",
	"Factorio crashed. Generating symbolized stacktrace, please wait ...",
	"#0  0x01",
]

var main: Control
var page: Control
var logs: Control
var passed := 0
var failed := 0
var _dir := ""


func _initialize() -> void:
	_run()


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got).c_escape().left(600)])  # in one line: check.py looks for lines that are errors


func _write(file: String, text: String, more := false) -> void:
	var path := _dir.path_join(file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.READ_WRITE if more else FileAccess.WRITE)
	f.seek_end()
	f.store_string(text)
	f.close()


func _log(lines: Array) -> LogText:
	var log := LogText.new()
	log.read("\n".join(lines) + "\n")
	return log


func _run() -> void:
	_dir = Args.value("--scratch=")
	for old in DirAccess.get_files_at(_dir.path_join("zenith/logs")) if DirAccess.dir_exists_absolute(_dir.path_join("zenith/logs")) else PackedStringArray():
		DirAccess.remove_absolute(_dir.path_join("zenith/logs").path_join(old))
	reading()
	folding()
	blocks()
	taking_turns()
	searching()
	half_a_line()
	twenty()
	await cleaning()
	runs()
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	root.content_scale_factor = 1.0
	root.size = Vector2i(1280, 800)
	for i in 4:
		await process_frame
	while main.dialog_open():  # of a first start
		main.close_dialog()
		await process_frame
	await on_the_page()
	await by_keys()
	await taking_out()
	await one_click()
	await another_log()
	await following()
	await cannot_be_read()
	await by_kind()
	await huge()
	_press(_tab("Zenith"))  # it closes while a log is read
	main.queue_free()
	await process_frame
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


# --- core/log_text.gd ----------------------------------------------------------------------------------------------

func reading() -> void:
	var log := _log(GODOT)
	check(log.lines.size() == GODOT.size(), "every line, and none after the last line end", log.lines.size())
	check(Array(log.errors) == [9, 14, 16, 19, 21] and Array(log.warnings) == [1], "Godot's errors and warnings", [log.errors, log.warnings])
	check(log.entry(1) == Vector2i(1, 4), "a warning over several lines, with where it was", log.entry(1))
	check(log.entry(12) == Vector2i(9, 12), "an error with its stack", log.entry(12))
	check(log.level[13] == LogText.PLAIN and log.level[2] == LogText.WARNING and log.level[12] == LogText.ERROR, "the word in a sentence isn't one", log.level)
	check(log.entry(21) == Vector2i(21, 21), "an error with nothing after it takes no line that isn't its own", log.entry(21))
	log = _log(FACTORIO)
	check(Array(log.errors) == [3, 7] and Array(log.warnings) == [2], "Factorio's errors and warnings", [log.errors, log.warnings])
	check(log.entry(5) == Vector2i(3, 5) and log.entry(8) == Vector2i(7, 8), "Factorio's lines without a time go with the line before", [log.entry(5), log.entry(8)])
	log = _log(["CrashHandlerException: Program crashed", "Engine version: 4.8", "[1] a", "[2] b", "-- END OF C++ BACKTRACE --", "after"])
	check(log.entry(0) == Vector2i(0, 4) and log.errors.size() == 1, "a crash with all of its stack", log.entry(0))
	log = LogText.new()
	log.read("one\r\ntwo\r\n")
	check(Array(log.lines) == ["one", "two"], "Windows' line ends", log.lines)
	log = LogText.new()
	log.read("")
	check(log.lines.is_empty() and (log.rows(false, true, {})[0] as PackedInt32Array).is_empty() and log.find("a", log.rows(false, true, {}), false).is_empty(), "nothing at all")
	log.read("no line end")
	check(Array(log.lines) == ["no line end"], "a last line without its end", log.lines)


func folding() -> void:
	var log := _log(GODOT)
	var shown := log.rows(false, false, {})
	check((shown[0] as PackedInt32Array).size() == GODOT.size(), "without folding all lines are there")
	shown = log.rows(false, true, {})
	check(not Array(shown[0]).has(6) and not Array(shown[0]).has(8) and Array(shown[0]).has(9) and shown[1][5] == 4, "four that differ in their numbers only are one, with their number", shown)
	check(Array(shown[0]).has(14) and Array(shown[0]).has(16), "two alike stay two")
	shown = log.rows(false, true, {5: true})
	check((shown[0] as PackedInt32Array).size() == GODOT.size() and shown[1][5] == -4, "opened: all of them, and the first can close it", shown)
	shown = log.rows(true, false, {})
	check(Array(shown[0]) == [1, 2, 3, 4, 9, 10, 11, 12, 14, 15, 16, 17, 19, 20, 21], "only errors and warnings, with what belongs to them", shown[0])
	shown = log.rows(true, true, {})
	check(Array(shown[0]) == [1, 2, 3, 4, 9, 10, 11, 12, 14, 15, 21] and shown[1][8] == 3, "the same error again after other lines is one of them here", shown)
	shown = log.rows(true, true, {14: true})
	check(Array(shown[0]) == [1, 2, 3, 4, 9, 10, 11, 12, 14, 15, 16, 17, 19, 20, 21] and shown[1][8] == -3, "and opened it is all of them, without the lines between", shown)


## Godot's error of four lines, as one comes with every picture: `line` is where in main.gd.
func _error(line: int, what := "Can't add child", n := 0) -> Array:
	return ["ERROR: %s '@Node@%d', it has a parent." % [what, n], "   at: add_child (scene/main/node.cpp:1689)", "   GDScript backtrace (most recent call first):", "       [0] _process (res://main.gd:%d)" % line]


func _many(times: int, of: Callable) -> Array:
	var out: Array = []
	for i in times:
		out.append_array(of.call(i))
	return out


## The rows as text, with how often each came.
func _rows(log: LogText, problems := false, opened := {}) -> Array:
	var shown := log.rows(problems, true, opened)
	var out: Array = []
	for r in (shown[0] as PackedInt32Array).size():
		out.append(("%d " % shown[1][r] if shown[1][r] != 1 else "") + log.lines[shown[0][r]])
	return out


func blocks() -> void:
	var block := func(i: int) -> Array: return ["frame %d at %d:%02d" % [i, i / 60, i % 60], "  drawn in %.2f ms" % (i * 0.37), "  held by 0x%x" % (i * 7919 + 10), "  -"]
	var log := _log(["begin"] + _many(1000, block) + ["end"])
	var got := _rows(log)
	check(got == ["begin", "1000 frame 0 at 0:00", "  drawn in 0.00 ms", "  held by 0xa", "  -", "end"], "a block that comes 1000 times is there once; numbers, times and addresses may differ", got.slice(0, 12))
	got = _rows(log, false, {1: true})
	check(got.size() == 4002 and got[1].begins_with("-1000 ") and got[4001] == "end" and got[3997] == "frame 999 at 16:39", "opened it is every line as it was", got.size())
	log = _log(["begin"] + _many(1000, block) + ["frame 1000 at 1:1", "  drawn in 1 ms"])
	got = _rows(log)
	check(got.size() == 7 and got[1].begins_with("1000 ") and got[5] == "frame 1000 at 1:1" and got[6] == "  drawn in 1 ms", "one cut off by the end stands behind them, uncounted", got)
	log = _log(_many(400, block) + ["only once"] + _many(600, block))
	got = _rows(log)
	check(got.size() == 9 and got[0].begins_with("400 ") and got[4] == "only once" and got[5].begins_with("600 "), "another line in the middle is in sight, in its place", got)
	log = _log(_many(2, block))
	check(_rows(log).size() == 8, "twice isn't many")
	log = _log(_many(50, func(_i: int) -> Array: return ["a", "a", "a", "b"]))
	check(_rows(log) == ["150 a", "50 b"], "a line that repeats in what repeats", _rows(log))
	for size: int in [LogText.BLOCK, LogText.BLOCK + 1]:
		log = _log(_many(5, func(_i: int) -> Array: return range(size).map(func(k: int) -> String: return "line " + char(0x4e00 + k))))
		check(_rows(log).size() == (size if size == LogText.BLOCK else size * 5), "a block of %d lines" % size, _rows(log).size())


func taking_turns() -> void:
	var log := _log(["begin"] + _many(1000, func(i: int) -> Array: return _error(95 + i % 2, "Can't add child", i)) + ["end"])
	var got := _rows(log)
	check(got.size() == 10 and got[1].begins_with("500 ERROR") and got[4].contains("main.gd:95") and got[5].begins_with("500 ERROR") and got[8].contains("main.gd:96"), "two errors in turn, from two lines of a file: each once, with its own number", got)
	check(log.errors.size() == 1000, "and all of them are counted", log.errors.size())
	got = _rows(log, false, {1: true})
	check(got.size() == 4002 and got[1].begins_with("-500 ") and got[5].begins_with("-500 ") and not got[9].begins_with("-"), "opened: all, and both numbers close it", got.size())
	log = _log(_many(1001, func(i: int) -> Array: return _error([95, 96, 96, 97, 95][i % 5], "Can't add child", i)))
	got = _rows(log)
	check(got.size() == 12 and got[0].begins_with("401 ") and got[4].begins_with("400 ") and got[8].begins_with("200 "), "three, in any order", got)
	var other := _error(95, "Can't remove child")
	log = _log(_many(300, func(i: int) -> Array: return _error(95 + i % 2)) + other + _many(300, func(i: int) -> Array: return _error(95 + i % 2)))
	for problems: bool in [false, true]:
		got = _rows(log, problems)
		check(got.size() == 20 and got[8] == other[0] and got[0].begins_with("150 ") and got[12].begins_with("150 "), "a different error in between is never hidden", got)
	log = _log(_many(300, func(i: int) -> Array: return _error(95) + (["[belt-v2] lines %d" % i] if i % 50 == 7 else [])))
	got = _rows(log)
	check(got.size() == 5 and got[0].begins_with("300 ") and got[4] == "6 [belt-v2] lines 7", "a line that comes now and then doesn't tear them apart", got)
	check(_rows(log, true).size() == 4, "and isn't there among the errors", _rows(log, true))
	log = _log(_many(300, func(i: int) -> Array: return ["x%s" % char(65 + i * i % 97 % 11)]))
	check(_rows(log).size() > 100, "more than a few in any order stay lines", _rows(log).size())
	log = _log(_many(300, func(i: int) -> Array: return ["draw %d" % i, " a", " b", " c"] if i * i % 7 < 3 else ["load %d" % i, " d", " e", " f"]))
	got = _rows(log)
	check(got.size() == 8 and got[0].ends_with("draw 0") and got[4].ends_with("load 2"), "two blocks of plain lines, in any order", got)
	log = _log(_many(9, func(i: int) -> Array: return ["%8.3f Error Server.cpp:%d: No" % [i * 2.5 + 1.0, 120 + i % 2]]))
	var shown := log.rows(false, true, {})
	check(Array(shown[1]) == [5, 4] and log.between(shown[0][0], shown[3][0]) == "from 1.000 to 21.000" and log.between(shown[0][1], shown[3][1]) == "from 3.500 to 18.500", "from when to when each came", [shown, log.between(0, 8)])


## The last line while the game is still writing it.
func half_a_line() -> void:
	var log := LogText.new()
	log.read("one\nERROR: Some")
	check(log.lines.size() == 2 and log.errors.is_empty() and log.level[1] == LogText.PLAIN, "half a line is there, and is no error yet", [log.lines, log.errors])
	log = LogText.new()
	log.read("one\nERROR: Something\n   at: he")
	check(log.level[2] == LogText.PLAIN and log.entry(1) == Vector2i(1, 1), "nor part of one", log.level)
	log = LogText.new()
	log.read("one\nERROR: Something\n")
	check(Array(log.errors) == [1], "whole it is one", log.errors)
	log = LogText.new()
	log.read("n 1\nn 2\nn 3\nn 4")
	check(_rows(log) == ["3 n 1", "n 4"], "and it isn't counted among those that repeat", _rows(log))


## The log of an error with every picture: 20 MB, 130000 lines.
func twenty() -> void:
	var lines: Array = _many(33000, func(i: int) -> Array: return _error(95 + i % 2, "Can't add child " + "x".repeat(400), i))
	var text := "\n".join(lines) + "\n"
	lines.clear()
	var before := OS.get_static_memory_usage()
	var began := Time.get_ticks_msec()
	var log := LogText.new()
	log.read(text)
	var read_in := Time.get_ticks_msec() - began
	var shown := log.rows(false, true, {})
	var found := log.find("main.gd:96", shown, false)
	var took := Time.get_ticks_msec() - began
	print("      %.1f MB, %d lines: read in %d ms, with folds and a search %d ms, %.0f MB kept" % [text.length() / 1048576.0, log.lines.size(), read_in, took, (OS.get_static_memory_usage() - before) / 1048576.0])
	check((shown[0] as PackedInt32Array).size() == 8 and shown[1][0] == 16500 and Array(found) == [7], "20 MB of two errors are eight lines", shown)
	check(took < 15000, "and take no time worth naming", took)
	# What is made to look like a repeat everywhere and never is one: every second line, every fourth, every eighth ...
	var mean: Array = []
	for i in 130000:
		var often := 0
		while (i + 1) >> often & 1 == 0:
			often += 1
		mean.append("w" + char(65 + often))
	log = _log(mean)
	began = Time.get_ticks_msec()
	log.rows(false, true, {})
	took = Time.get_ticks_msec() - began
	print("      130000 lines made for it: %d ms, %d steps" % [took, log.looked])
	check(log.looked > log.WORK * 130000 and log.looked < log.WORK * 130000 + 2 * log.REACH, "the steps are counted, and end", log.looked)
	check(took < 15000, "nor does one that nearly repeats everywhere", took)


func searching() -> void:
	var log := _log(GODOT)
	var shown := log.rows(false, true, {})
	check(Array(log.find("BELT-V2", shown, false)) == [5, 18], "words in any case; what a line stands for isn't counted again", log.find("BELT-V2", shown, false))
	check(Array(log.find("lines 12", shown, false)) == [7], "a number that only a folded line has is found", log.find("lines 12", shown, false))
	check(LogText.fold_of(7, shown) == 5 and LogText.fold_of(5, shown) == -1 and LogText.fold_of(13, shown) == -1, "and its fold is known", LogText.fold_of(7, shown))
	shown = log.rows(true, true, {})
	check(log.find("belt", shown, true).is_empty() and Array(log.find("Index 5", shown, true)) == [16], "only in what the filter shows", log.find("Index 5", shown, true))
	check(log.find("not there", shown, true).is_empty(), "not found")
	log = _log(_many(100, func(i: int) -> Array: return _error(95 + i % 2, "Can't add child", i)))
	shown = log.rows(false, true, {})
	check(Array(log.find("main.gd", shown, false)) == [3, 7], "in blocks: where one stands for it, it is there once", log.find("main.gd", shown, false))
	check(Array(log.find("@Node@57'", shown, false)) == [228] and LogText.fold_of(228, shown) == 0 and LogText.fold_of(4, shown) == -1, "and a number of one of them leads to its fold", log.find("@Node@57'", shown, false))


# --- core/bug_report.gd --------------------------------------------------------------------------------------------

func _report() -> BugReport:
	var b := BugReport.new()
	b.app = RefCounted.new()
	b.zenith_logs = _dir.path_join("a/logs")
	b.server_dir = _dir.path_join("a/server")
	b.factorio_dir = _dir.path_join("a/factorio")
	b.launcher_logs = _dir.path_join("a/launcher")
	b.out_dir = _dir.path_join("a/out")
	b.who = {"home": "C:/" + "Users/Jo.Q", "user": "Jo.Q", "pc": "JOS-DESKTOP"}
	return b


## What is shown is, letter for letter, what is in the zip.
func cleaning() -> void:
	var b := _report()
	var private := "at C:/" + "Users/Jo.Q/x on JOS-DESKTOP\nmenu: connecting to factory.example.org:34200 from UDP 1\nmenu: connecting to other.example.org:34200 from UDP 1\nlost factory.example.org, Other.example.org and 81.2.69.142:1\n"
	_write("a/logs/godot.log", private)
	var text := str(b.text_of(b.files()[1]))
	check(text == "at %USERPROFILE%/x on <pc>\nmenu: connecting to <address>:34200 from UDP 1\nmenu: connecting to <address>:34200 from UDP 1\nlost <address>, <address> and <address>:1\n", "several servers' names, also where they are named again", text)
	var log := LogText.new()
	log.read(text)
	var zip := ZIPReader.new()
	var path: String = await b.make({"what": "x"})
	check(zip.open(path) == OK and zip.read_file("zenith/godot.log").get_string_from_utf8() == log.text and "\n".join(log.lines) + "\n" == log.text, "what is shown is what the zip holds", path)
	zip.close()
	var names := PackedStringArray()
	for i in 300:
		names.append("menu: connecting to host%d.example.org:34200 from UDP 1" % i)
	check(not b.redact("\n".join(names) + "\nhost1.example.org host12.example.org host299.example.org").contains("example"), "hundreds of servers' names")


func _at(unix: int) -> String:
	return Ui.when_text(unix, true)


## Which run was when: Godot moves the old log away when the next run begins, and names it after that moment.
func runs() -> void:
	var b := _report()
	for f: String in ["godot2026-01-03T20.14.09.log", "godot2026-01-02T18.30.51.log", "godot2026-01-02T17.02.40.log", "godot2026-01-01T09.00.00.log"]:
		_write("a/logs/" + f, "x\n")
	_write("a/server/factorio-current.log", "\n".join(FACTORIO))
	_write("a/launcher/godot.log", "")
	var kinds: Dictionary = {}
	for k: Dictionary in b.kinds():
		kinds[k["id"]] = k["runs"]
	var zenith: Array = kinds["zenith"]
	check(zenith.map(func(r: Dictionary) -> String: return str(r["name"])) == ["zenith/godot.log", "zenith/godot2026-01-03T20.14.09.log", "zenith/godot2026-01-02T18.30.51.log"], "the last three runs", zenith)
	check(_at(zenith[0]["from"]).contains("3 Jan") and _at(zenith[0]["from"]).ends_with("20:14") and _at(zenith[1]["from"]).ends_with("18:30") and _at(zenith[2]["from"]).ends_with("17:02"),
		"each began when the one before was moved away", zenith.map(func(r: Dictionary) -> String: return _at(r["from"])))
	DirAccess.remove_absolute(_dir.path_join("a/logs/godot2026-01-02T17.02.40.log"))
	DirAccess.remove_absolute(_dir.path_join("a/logs/godot2026-01-01T09.00.00.log"))
	zenith = b.kinds()[1]["runs"]
	check(int(zenith[2]["from"]) == 0 and _at(zenith[2]["to"]).ends_with("18:30"), "of the oldest only the end is known", zenith[2])
	check((kinds["server"] as Array).size() == 1 and _at(kinds["server"][0]["from"]).ends_with("18:31"), "Factorio's own time", kinds["server"])
	check(str(kinds["factorio"][0]["state"]) == "missing" and str(kinds["launcher"][0]["state"]) == "empty" and str(kinds["system"][0]["state"]) == "", "one that isn't there, and an empty one", [kinds["factorio"], kinds["launcher"]])
	check(b.files().all(func(f: Dictionary) -> bool: return str(f["state"]) == "") and b.files().size() == 5, "the zip has only what can be read", b.files())


# --- the page ------------------------------------------------------------------------------------------------------

func _until(done: Callable, seconds := 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not bool(done.call()):
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	await process_frame
	return true


func _tab(text: String) -> Button:
	for b in page._tabs.get_children():
		if str((b as Button).text) == text:
			return b
	return null


func _press(b: Button) -> void:
	b.button_pressed = true
	b.pressed.emit()


## Opens a log and waits until it is there.
func _open(tab: String) -> void:
	_press(_tab(tab))
	await _until(func() -> bool: return not logs._reading and (logs._log != null and logs._view.visible or logs._none.visible and logs._none_text.text != "Reading…"))
	await _settled()


func _settled() -> void:
	for i in 3:
		await process_frame
	var quiet := 0
	var end := Time.get_ticks_msec() + 20000  # on a busy computer the worker comes to it late
	while quiet < 6 and Time.get_ticks_msec() < end:
		quiet = 0 if logs.is_busy() else quiet + 1
		await process_frame


## No page may be larger than the smallest window, whatever it says.
func _fits(what: String) -> void:
	await process_frame
	var least := main.get_combined_minimum_size()
	check(least.x <= main.SMALLEST.x and least.y <= main.SMALLEST.y, "it fits in the smallest window: " + what, least)


func _shown() -> String:
	return "\n".join(logs._view.drawn().filter(func(d: Array) -> bool: return str(d[0]) == "text").map(func(d: Array) -> String: return str(d[2])))


func on_the_page() -> void:
	_write("zenith/logs/godot.log", "\n".join(GODOT) + "\n")
	_write("zenith/logs/godot2026-01-02T18.30.51.log", "an earlier run\n")
	_write("zenith/server-data/factorio-current.log", "\n".join(FACTORIO) + "\n")
	main.open_page("report")
	page = main._pages["report"][0]
	logs = page._logs
	check(page._report.visible and not logs.visible, "the report is first")
	check(await _until(func() -> bool: return _tab("Zenith").get_child_count() > 0 and _tab("Server").get_child_count() > 0), "the numbers are beside the kinds without opening one")
	check(_tab("Zenith").accessibility_name == "Zenith, 5 errors, 1 warning" and _tab("Server").tooltip_text.contains("2 errors and 1 warning"), "how many errors and warnings", [_tab("Zenith").accessibility_name, _tab("Server").tooltip_text])
	await _fits("the report")
	await _open("Zenith")
	check(logs.visible and not page._report.visible and _tab("Zenith").button_pressed and not _tab("The report").button_pressed, "one click to a kind")
	check(page.subtitle.contains("private"), "it says that this is the cleaned copy", page.subtitle)
	check(_shown().contains("quit: 0") and _shown().contains("×4") and logs._view.at_end(), "the log is there, at its end, with what repeats once", _shown())
	check(logs._all.text == "All 23" and logs._only.text == "Errors and warnings 6" and logs._problem.text == "5 errors", "its numbers", [logs._all.text, logs._only.text, logs._problem.text])
	await _fits("a log")
	_press(logs._only)
	await _settled()
	check(not _shown().contains("quit: 0") and _shown().contains("Main::setup2"), "only errors and warnings", _shown())
	_press(logs._runs.get_child(1))
	await _until(func() -> bool: return logs._log != null and logs._none.visible)
	check(logs._none_text.text.contains("no errors or warnings") and logs._run == 1 and not logs._follow.visible, "none in an earlier run", logs._none_text.text)
	_press(logs._all)
	await _settled()
	check(_shown().contains("an earlier run"), "and that run")
	page._look(main.bug_report.files()[3])
	await _until(func() -> bool: return logs._kind == "server" and logs._log != null and logs._view.visible)
	await _settled()
	check(_tab("Server").button_pressed and _shown().contains("Factorio 2.1.28"), "Look at it goes to that log", [logs._kind, _shown()])
	await _open("System")
	check(_shown().contains("Launcher ") and logs._folder.disabled and not logs._follow.visible, "versions and system", _shown())
	await _fits("the system")
	main.open_page("play")
	main.open_page("report")
	check(logs.visible and logs._kind == "system", "it is as it was after another page")
	var wide: Font = Ui.mono()
	var step: float = logs._view._wide
	check(absf(wide.get_string_size("m[1] .W".repeat(40), HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x - step * 280.0) < step, "every letter is as wide as the next, or marks would stand beside their words", [step, wide.get_string_size("m[1] .W".repeat(40), HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x / 280.0])


func _key(code: Key, shift := false, ctrl := false) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		e.shift_pressed = shift
		e.ctrl_pressed = ctrl
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await _settled()


func by_keys() -> void:
	await _open("Zenith")
	var view: Control = logs._view
	await _key(KEY_F8)
	check(view.here() == 9 and view.chosen_text()[2] == 12 and logs._problem.text == "Error 1 of 5", "F8: the first error, with its stack", [view.here(), logs._problem.text])
	await _key(KEY_F8)
	check(view.here() == 14, "the next", view.here())
	await _key(KEY_F8, true)
	await _key(KEY_F8, true)
	check(view.here() == 21, "back, and round to the last", view.here())
	await _key(KEY_F, false, true)
	check(root.gui_get_focus_owner() == logs._find, "Ctrl+F is the search")
	logs._find.text = "lines 12"
	logs._find.text_changed.emit("lines 12")
	await _until(func() -> bool: return view.here() == 7, 3.0)
	check(view.here() == 7 and _shown().contains("lines 12") and logs._found.text == "1 of 1", "what a fold hides is found, and the fold opened", [view.here(), logs._found.text])
	logs._find.text = "index"
	logs._find.text_changed.emit("index")
	await _until(func() -> bool: return view.here() == 14, 3.0)
	await _key(KEY_ENTER)
	check(view.here() == 16 and logs._found.text == "2 of 3" and root.gui_get_focus_owner() == logs._find, "Enter: the next with it, and typing goes on", [view.here(), logs._found.text])
	await _key(KEY_F3, true)
	check(view.here() == 14, "Shift+F3: the one before", view.here())
	logs._find.text = "nowhere"
	logs._find.text_changed.emit("nowhere")
	await _until(func() -> bool: return logs._found.text == "Not found", 3.0)
	check(logs._found.text == "Not found" and logs._find_buttons[0].disabled, "words that aren't there", logs._found.text)
	logs._find.text = ""
	logs._search()
	await _settled()
	view.grab_focus()
	await _key(KEY_HOME)
	check(view.here() == 0, "Home", view.here())
	for i in 5:
		await _key(KEY_DOWN)
	check(view.here() == 5, "down, line by line", view.here())
	logs._opened.clear()
	logs._refill()
	await _settled()
	await _key(KEY_ENTER)
	check(logs._opened.has(5) and view.shows(7), "Enter opens a fold")
	await _key(KEY_ENTER)
	check(not view.shows(7), "and closes it")
	await _key(KEY_DOWN, true)
	check(view.chosen_text()[0].contains("(4 times in the log)") and view.chosen_text()[2] == 9, "Shift+Down chooses more", view.chosen_text())
	await _key(KEY_A, false, true)
	check(view.chosen_text()[2] == GODOT.size() - 1, "Ctrl+A chooses all")
	await _key(KEY_TAB)
	check(root.gui_get_focus_owner() != view, "Tab goes on to the buttons")
	_click(view, 1)
	check(view.here() == 1, "a click chooses a line", view.here())
	_click(view, 3, true)
	check(view.here() == 1 and view.chosen_text()[2] == 4, "a double click chooses the warning with all of its lines", view.chosen_text())


func _click(view: Control, row: int, twice := false) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.double_click = twice and down
		e.position = Vector2(view._text_x() + 20.0, 4.0 + (row - int(view._top) + 0.5) * float(view._high))
		view._gui_input(e)


func _ticked() -> Array:
	return page._ticks.keys().filter(func(n: String) -> bool: return (page._ticks[n] as CheckBox).button_pressed)


func _about(id: String) -> void:
	page._choose(id)
	page._about.item_selected.emit(page._about.selected)


## The kind of bug ticks the logs that help with it; what the player ticked themselves stays.
func by_kind() -> void:
	for old in DirAccess.get_files_at(main.bug_report.zenith_logs):
		DirAccess.remove_absolute(main.bug_report.zenith_logs.path_join(old))
	var launchers: String = main.bug_report.launcher_logs
	main.bug_report.launcher_logs = _dir.path_join("launcher-logs")
	_write("launcher-logs/godot.log", "the launcher\n")
	_write("zenith/logs/godot.log", "now\n")
	_write("zenith/logs/godot2026-01-02T18.30.51.log", "an earlier run\n")
	_write("zenith/server-data/factorio-current.log", "\n".join(FACTORIO) + "\n")
	_write("zenith/server-data/factorio-previous.log", "\n".join(FACTORIO) + "\n")
	page._own.clear()
	page._about.select(0)
	page._open_tab(0)
	page._fill_files()
	var all: Array = page._ticks.keys()
	const LAST := "zenith/godot.log"
	const BEFORE := "zenith/godot2026-01-02T18.30.51.log"
	const NOW := "server/factorio-current.log"
	check(all.has(LAST) and all.has(BEFORE) and all.has("server/factorio-previous.log") and _ticked() == all, "without a kind everything is ticked, as before", [all, _ticked()])
	_about("looks")
	check(_ticked() == ["system.txt", LAST], "what looks wrong is in Zenith's last run", _ticked())
	_about("slow")
	check(_ticked() == ["system.txt", LAST, NOW], "for a slow one the server's too", _ticked())
	_about("crash")
	check(_ticked() == all.filter(func(n: String) -> bool: return n == "system.txt" or n.begins_with("zenith/") or n.begins_with("server/")), "a crash may have been in an earlier run", _ticked())
	_about("launcher")
	check(_ticked() == ["system.txt", "launcher/godot.log"], "the launcher's is only its own", _ticked())
	_about("other")
	check(_ticked() == all, "something else: everything", _ticked())
	(page._ticks[NOW] as CheckBox).button_pressed = false
	(page._ticks["system.txt"] as CheckBox).button_pressed = false
	for id: String in ["slow", "crash", "friends", "other"]:
		_about(id)
		check(not _ticked().has(NOW) and not _ticked().has("system.txt"), "what the player took out stays out for %s" % id, _ticked())
	_about("looks")
	(page._ticks[BEFORE] as CheckBox).button_pressed = true
	_about("sound")
	check(_ticked() == [LAST, BEFORE], "and what they put in stays in", _ticked())
	check(page._why.text.contains("Sound or music") and page._why.text.contains("yourself"), "the page says why", page._why.text)
	page._what.text = "No engine sound"
	var said: Dictionary = page._details()
	check(said["files"] == [LAST, BEFORE], "only these go into the zip", said)
	var url := str(main.bug_report.issue(said, "a.zip")["url"]).uri_decode()
	check(url.contains("title=Sound: No engine sound&") and url.contains("**Kind of bug:** Sound or music"), "the kind is in the report and its title", url)
	said["about"] = ""
	url = str(main.bug_report.issue(said, "a.zip")["url"]).uri_decode()
	check(url.contains("title=No engine sound&") and not url.contains("Kind of bug"), "without one it is as before", url)
	page._own.clear()
	page._about.select(0)
	page._what.text = ""
	page.shown({"crash": 3})
	check(page._kind() == "crash" and not _ticked().has("launcher/godot.log"), "after a crash that is chosen", page._kind())
	page._choose("slow")
	page.shown({"crash": 3})
	check(page._kind() == "slow", "but not over the player's own choice")
	await _fits("the report with a kind")
	page._own.clear()
	page._about.select(0)
	page._what.text = ""
	DirAccess.remove_absolute(main.bug_report.zenith_logs.path_join("godot2026-01-02T18.30.51.log"))
	main.bug_report.launcher_logs = launchers
	page._fill_files()


func taking_out() -> void:
	await _key(KEY_F8)
	logs._next_problem(false)
	while logs._view.here() != 9:
		logs._next_problem(false)
	page._what.text = ""
	logs._add.pressed.emit()
	check(page._what.text.contains("From zenith/godot.log, lines 10 to 13:\n```\nERROR: Condition") and page._what.text.contains("bridge.gd:612)\n```"), "the lines are in the report, with where they are from", page._what.text)
	await page._make()
	check(DirAccess.get_files_at(main.bug_report.out_dir).is_empty() if DirAccess.dir_exists_absolute(main.bug_report.out_dir) else true, "lines alone are no report: it asks what happened")
	page._what.text = "The picture was black" + page._what.text
	check(page._own_words() == "The picture was black", "the player's own words", page._own_words())
	logs._view.choose_all()
	logs._add.pressed.emit()
	check(page._own_words() == "The picture was black", "with lines added twice", page._own_words())
	var issue: Dictionary = main.bug_report.issue({"what": "Black " + "\nFrom a:\n```\n" + "a line of the log\n".repeat(400) + "```", "expected": "More"}, "a.zip", 2000)
	var body := str(issue["url"]).uri_decode()
	check(bool(issue["cut"]) and body.count("```") == 2 and body.find("**What you expected**") > body.rfind("```") and str(issue["url"]).length() <= 2000, "cut in the middle of a log's lines, the rest of the report isn't part of them", body)
	var long: Array = []
	for i in 100:
		long.append("%s %s" % [char(65 + i % 26) + char(97 + i / 26), "x".repeat(500)])
	_write("zenith/logs/godot.log", "\n".join(long) + "\n")
	await _open("Zenith")
	page._what.text = ""
	logs._view.choose_all()
	logs._say_chosen()
	await _fits("a hundred lines chosen")
	logs._add.pressed.emit()
	check(page._what.text.count("\n") < 50 and page._what.text.length() < 13000, "no more than fits", page._what.text.length())
	page._what.text = ""


func _mouse(view: Control, row: int, down: bool, shift := false, lower := 0.0) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.shift_pressed = shift
	e.position = Vector2(view._text_x() + 20.0, _y(view, row) + lower)
	view._gui_input(e)


func _y(view: Control, row: int) -> float:
	return 4.0 + (row - int(view._top) + 0.5) * float(view._high)


func _move(view: Control, y: float, held := true) -> void:
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	e.position = Vector2(view._text_x() + 20.0, y)
	view._gui_input(e)


## One click is one line, wherever the mouse is when the next picture comes; what is folded goes into the report once.
func one_click() -> void:
	_write("zenith/logs/godot.log", "\n".join(["first", "second"] + _many(1000, func(i: int) -> Array: return _error(95 + i % 2, "Can't add child", i)) + _many(50, func(i: int) -> Array: return ["line " + char(0x4e00 + i)])) + "\n")
	await _open("Zenith")
	var view: Control = logs._view
	view._scroll_to(0)
	await _settled()
	_mouse(view, 12, true, false, 7.0)
	for i in 5:
		await process_frame
	check(logs._add.text == "Add 1 line to the report" and view.chosen() == Vector2i(12, 13), "one click chooses one line, also when the button stays down a while", [logs._add.text, view.chosen()])
	_move(view, _y(view, 12) + 10.0)
	check(view.chosen() == Vector2i(12, 13), "and with a hand that isn't quite still", view.chosen())
	_mouse(view, 12, false)
	_move(view, _y(view, 15), false)
	check(view.chosen() == Vector2i(12, 13), "nothing more after it is let go", view.chosen())
	_mouse(view, 11, true)
	_move(view, _y(view, 14))
	_mouse(view, 14, false)
	check(logs._add.text == "Add 4 lines to the report" and view.chosen() == Vector2i(11, 15), "dragging chooses up to the mouse", [logs._add.text, view.chosen()])
	_mouse(view, 11, true)
	_move(view, view.size.y + 50.0)
	for i in 8:
		await process_frame
	check(view.chosen().y == (view._at as PackedInt32Array).size() or int(view._top) > 3, "and on past the edge", view.chosen())
	_move(view, view.size.y + 50.0, false)
	var stands: int = view._top
	for i in 3:
		await process_frame
	check(view._top == stands and not view._dragging, "until it is let go, also where nobody heard it")
	view._scroll_to(0)
	_mouse(view, 1, true)
	_mouse(view, 1, false)
	_mouse(view, 10, true, true)
	_mouse(view, 10, false, true)
	check(logs._add.text == "Add 10 lines to the report", "Shift takes all between", logs._add.text)
	page._what.text = ""
	logs._add.pressed.emit()
	var said: String = page._what.text
	check(said.begins_with("From zenith/godot.log, lines 2 to 4003:\n```\nsecond\nERROR") and said.count("main.gd") == 2 and said.count("(500 times in the log, with the 3 lines under it)") == 2 and said.count("\n") == 13, "what is folded is in the report once, with its number, and no empty lines before it", said)
	page._what.text = "It broke\n\n"
	logs._add.pressed.emit()
	check(page._what.text.begins_with("It broke\n\nFrom "), "one empty line under what the player wrote", page._what.text.left(40))
	_mouse(view, 5, true)
	_mouse(view, 5, false)
	check(str(view.chosen_text()[0]).ends_with("main.gd:95)   (500 times in the log)"), "a line out of the middle of what is folded has the number too", view.chosen_text())
	view.choose_all()
	logs._say_chosen()
	check(logs._add.text == "Add 40 lines to the report" and logs._add.tooltip_text.contains("first 40"), "never says more than it adds", logs._add.text)
	page._what.text = ""
	# The line down the fold's side opens it as its number does.
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = Vector2(view._text_x() - 20.0, _y(view, 8))
	view._gui_input(e)
	await _settled()
	check(logs._opened.has(2) and view.shows(50), "a click beside any of its lines opens a fold", logs._opened)
	view._scroll_to(2000)
	e.position.y = _y(view, 2003)
	view._gui_input(e)
	await _settled()
	check(not view.shows(50) and view._top <= 2, "and closes it from its middle, with the fold in sight", view._top)


## What was chosen or asked for in one log says nothing about another.
func another_log() -> void:
	_write("zenith/logs/godot.log", "\n".join(GODOT) + "\n")
	await _open("Server")
	logs._view.go_to(2)
	check(logs._copy.text.begins_with("Copy 1 line") or logs._copy.text.contains("lines"), "a line of the server's is chosen", logs._copy.text)
	_press(_tab("Zenith"))
	var had: String = page._what.text
	logs._add_lines()
	# On a busy computer the other log can be there at once: then all of it can be copied, and still nothing is chosen.
	check(logs._add.disabled and (logs._copy.disabled or logs._there) and page._what.text == had, "nothing goes into the report under another log's name while that one is read", [logs._add.disabled, logs._copy.disabled, logs._there])
	await _until(func() -> bool: return not logs._reading and logs._log != null)
	await _settled()
	check(logs._view.here() == -1 and logs._add.disabled and logs._copy.text == "Copy all" and not logs._copy.disabled, "in the next log nothing is chosen", [logs._view.here(), logs._copy.text])
	# A long one is read before it is in sight, and the player can still click into the one before.
	_write("zenith/logs/godot.log", "a line of another log\n".repeat(100000))
	await _open("Server")
	_press(_tab("Zenith"))
	await _until(func() -> bool: return logs._log != null)
	var between: bool = not logs._there
	_click(logs._view, int(logs._view._top) + 2)
	logs._say_chosen()
	var could: bool = not logs._add.disabled and between
	logs._add_lines()
	check(not could and not page._what.text.contains("Factorio 2.1") and (page._what.text == had or not between), "nor when it is read but not yet in sight", [between, page._what.text])
	await _until(func() -> bool: return logs._there)
	await _settled()
	check(not between or logs._view.here() == -1, "and what was clicked in the one before isn't chosen in it", logs._view.here())
	print("      clicked while the log before was still in sight: %s" % between)
	page._what.text = had
	_write("zenith/logs/godot.log", "\n".join(GODOT) + "\n")
	await _open("Zenith")
	logs._view.go_to(0)
	logs.open("zenith", 0, true)
	await _until(func() -> bool: return logs._view.here() > 0)
	check(logs._view.here() == logs._log.errors[-1], "after a crash it opens at the last error, wherever one was before", logs._view.here())
	logs.open("zenith", 0, true)
	logs.open("server")
	await _until(func() -> bool: return not logs._reading and logs._log != null)
	await _settled()
	check(logs._kind == "server" and logs._view.here() == -1, "another log asked for meanwhile isn't searched for it", logs._view.here())


func following() -> void:
	var text := ""
	for i in 200:
		text += "line %s\n" % char(0x4e00 + i)  # no two alike
	_write("zenith/logs/godot.log", text)
	await _open("Zenith")
	check(logs._following and logs._follow.visible and logs._follow.button_pressed and logs._view.at_end(), "the last run is followed")
	_write("zenith/logs/godot.log", "ERROR: new\nthe newest\n", true)
	check(await _until(func() -> bool: return _shown().contains("the newest"), 5.0) and logs._view.at_end(), "what is written meanwhile appears by itself, at the end", _shown().right(80))
	check(_tab("Zenith").accessibility_name.contains("1 error"), "and its error is counted", _tab("Zenith").accessibility_name)
	_write("zenith/logs/godot.log", "ERROR: hal", true)
	check(await _until(func() -> bool: return _shown().contains("ERROR: hal"), 5.0) and _tab("Zenith").accessibility_name == "Zenith, 1 error" and logs._problem.text == "1 error", "one that is written half is in sight and not counted", [_tab("Zenith").accessibility_name, logs._problem.text])
	_write("zenith/logs/godot.log", "f\n", true)
	check(await _until(func() -> bool: return _shown().contains("ERROR: half"), 5.0) and _tab("Zenith").accessibility_name == "Zenith, 2 errors", "until it is whole", _tab("Zenith").accessibility_name)
	logs._view._scroll_to(20)
	check(not logs._following and not logs._follow.button_pressed, "scrolling up stops it")
	_write("zenith/logs/godot.log", "and more\n", true)
	logs._next_look = 0
	logs._look()
	await _settled()
	check(logs._view._top == 20 and not "\n".join(logs._log.lines).contains("and more"), "and nothing moves then")
	logs._follow.button_pressed = true
	check(await _until(func() -> bool: return _shown().contains("and more"), 5.0) and logs._view.at_end(), "Follow along goes on with it", _shown().right(80))
	logs._view._scroll_to(20)
	logs._view._scroll_to(99999)
	check(logs._following, "so does scrolling to the end")
	# From an error among the errors to what is around it.
	logs._view.forget()
	_press(logs._only)
	await _settled()
	check(logs._following, "with few errors all of them are in sight, and it goes on following")
	logs._view.go_to(200)
	_press(logs._all)
	await _settled()
	check(logs._view.here() == 200 and _shown().contains("ERROR: new"), "the chosen error stays in sight with what is around it", _shown().left(200))
	_write("zenith/logs/godot.log", "x\n".repeat(3) + text, true)
	logs._follow.button_pressed = true
	await _until(func() -> bool: return logs._log.lines.size() > 300)
	_press(logs._only)
	await _settled()
	logs._view.go_to(200)
	_press(logs._all)
	await _settled()
	check(not logs._following and _shown().contains("ERROR: new"), "in the middle of the log it doesn't follow", [logs._following, logs._view._top])
	var top: int = logs._view._top
	_write("zenith/logs/godot.log", "more again\n", true)
	logs._next_look = 0
	logs._look()
	await _settled()
	check(logs._view._top == top, "and isn't pulled away by what is written", logs._view._top)
	# Zenith starts again: the old log gets another name.
	DirAccess.rename_absolute(_dir.path_join("zenith/logs/godot.log"), _dir.path_join("zenith/logs/godot2026-01-03T10.00.00.log"))
	_write("zenith/logs/godot.log", "a run between\n")
	logs._look()
	await _settled()
	check(logs._run == 1 and (logs._runs.get_child(1) as Button).button_pressed and logs._view._top == top and not logs._follow.visible, "a new run leaves what is being read open, now as the run before", [logs._run, logs._view._top])
	main.open_page("play")
	_write("zenith/logs/godot2026-01-03T11.00.00.log", "one more\n")
	_write("zenith/logs/godot2026-01-03T12.00.00.log", "and one more\n")
	main.open_page("report")
	await _until(func() -> bool: return _shown().contains("a run between"))
	check(logs._run == 0 and _shown().contains("a run between"), "when it isn't among the last three any more, the last run is opened", [logs._run, _shown().left(80)])
	# And while it is followed.
	_write("zenith/logs/godot2026-01-04T10.00.00.log", text)
	_write("zenith/logs/godot.log", "a new run\n")
	check(await _until(func() -> bool: return _shown().contains("a new run"), 5.0) and logs._runs.get_child_count() == 3, "a new run takes its place", _shown().left(200))


func cannot_be_read() -> void:
	_write("zenith/logs/godot.log", "")
	await _open("Zenith")
	check(logs._none.visible and logs._none_text.text == logs.EMPTY and not logs._again.visible, "an empty log says so", logs._none_text.text)
	await _open("Your Factorio")
	check(logs._none_text.text == logs.NONE["factorio"] and logs._folder.disabled and logs._copy.disabled, "one that isn't there", logs._none_text.text)
	_write("zenith/logs/godot.log", "held\n")
	var path := _dir.path_join("zenith/logs/godot.log")
	var sign := _dir.path_join("held.txt")
	if OS.get_name() == "Windows":
		var code := "import ctypes,sys,time;k=ctypes.windll.kernel32;k.CreateFileW.restype=ctypes.c_void_p;h=k.CreateFileW(sys.argv[1],0x80000000,0,None,3,0,None);open(sys.argv[2],'w').write(str(h));time.sleep(40)"
		var pid := OS.create_process(Args.value("--python="), ["-c", code, path, sign])
		check(await _until(func() -> bool: return FileAccess.file_exists(sign)), "a program that keeps the log to itself")
		await _open("Zenith")
		check(logs._none_text.text == logs.LOCKED and logs._again.visible, "it says that another program has it", logs._none_text.text)
		_press(_tab("Server"))
		_press(_tab("Zenith"))  # before the other one was read
		await _settled()
		check(not logs._reading and logs._none_text.text == logs.LOCKED, "and still when another log was asked for just before", logs._none_text.text)
		check(not main.bug_report.files().any(func(f: Dictionary) -> bool: return str(f["name"]) == "zenith/godot.log"), "and it isn't offered for the zip")
		if pid > 0:
			OS.kill(pid)
		await _until(func() -> bool: return FileAccess.open(path, FileAccess.READ) != null)
		logs._again.pressed.emit()
		check(await _until(func() -> bool: return logs._log != null and _shown().contains("held"), 5.0), "Try again opens it once it is free", logs._none_text.text)


## 30 MB: the window goes on meanwhile, and only what is in sight is drawn.
func huge() -> void:
	var part := ""
	for i in 2000:
		part += "[belt-v2] lines %d (lanes 162; v1 lanes 0), reads compared %d, same 99.4%%\n" % [i, i * 7] if i % 40 > 3 else "[models] thing %s: menu: connecting to host%d.example.org:34200, shoulder (0.1, 0.4)\n" % [char(65 + i % 26), i] if i % 400 != 1 else "ERROR: Something %s\n   at: here (a.cpp:%d)\n" % [char(65 + i % 25), i]
	var f := FileAccess.open(_dir.path_join("zenith/logs/godot.log"), FileAccess.WRITE)
	while f.get_length() < 30 * 1024 * 1024:
		f.store_string(part)
	f.store_string("the very end\n")
	f.close()
	var longest := 0
	var last := 0
	for again in 3:  # a busy computer can hold any frame up; what the page does itself is there every time
		_press(_tab("Server"))
		await _settled()
		var began := Time.get_ticks_msec()
		longest = 0
		last = Time.get_ticks_usec()
		_press(_tab("Zenith"))
		while logs._log == null or logs.is_busy() or not logs._view.visible or logs._log.lines.size() < 1000:
			await process_frame
			var now := Time.get_ticks_usec()
			longest = maxi(longest, now - last)
			last = now
			if Time.get_ticks_msec() - began > 30000:
				break
		if logs._log == null:  # which of the two: still being read, or it could not be opened just then
			check(false, "30 MB are there within 30 s", [logs._none_text.text, "reading" if logs._reading else "not reading", logs._file()["state"]])
			return
		print("      30 MB: there after %d ms, the longest frame took %.0f ms, %d lines" % [Time.get_ticks_msec() - began, longest / 1000.0, logs._log.lines.size()])
		if longest < 250000:
			break
	check(_shown().contains("the very end"), "a log of 30 MB opens at its end", _shown().right(100))
	check(longest < 250000, "and holds the window up for no moment one would notice", longest)
	check("\n".join(logs._log.lines.slice(0, 40000)).contains("MB left out here"), "it is as short as in the zip")
	last = Time.get_ticks_usec()
	for i in 50:
		logs._view._scroll_to(i * 700)
		logs._view.drawn()
	var each := (Time.get_ticks_usec() - last) / 50000.0
	print("      a screenful takes %.2f ms" % each)
	check(each < 8.0 and logs._view.drawn().size() < 400, "scrolling through it is quick", each)
	last = Time.get_ticks_usec()
	_press(logs._only)
	await _settled()
	check(not _shown().contains("[belt-v2]") and _shown().contains("ERROR"), "the filter")
	logs._find.text = "Something B"
	logs._search()
	await _settled()
	check(logs._found.text.contains(" of "), "the search", logs._found.text)
