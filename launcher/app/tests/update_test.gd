extends SceneTree
## The launcher replaces itself (scripts/core/self_update.gd): in a made-up folder, from a server in this process, with
## programs that are only files and are only said to run. Whatever goes wrong, and wherever it is cut off, afterwards there is a
## launcher that starts, and nothing of the player's has changed.
##   -s res://tests/update_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)
## The real programs are tried by launcher/tools/update_trial.py.

const Args := preload("res://scripts/core/args.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Net := preload("res://scripts/core/net.gd")
const NetTest := preload("res://tests/net_test.gd")
const OneWindow := preload("res://scripts/core/one_window.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Releases := preload("res://scripts/core/releases.gd")
const SelfUpdate := preload("res://scripts/core/self_update.gd")

const NEW := "99.0.0"
const PID := 2147480000  # nobody's
const MINE := {"notes of mine.txt": "mine", "Save game.zip": "a world", "Zenith-Launcher-0.0.9.zip": "an old download", "photos/one.png": "picture"}


class App extends RefCounted:
	var net: Net
	var said: Array = []
	func toast(text: String, _kind := "") -> void:
		said.append(text)


var passed := 0
var failed := 0
var dir := ""
var own := ""  # this launcher's version
var app := App.new()
var site: NetTest.Site
var part: SelfUpdate
var program := str(SelfUpdate.PROGRAMS.get(Paths.platform(), ""))
var started: Array = []  # what was run
var runs := false  # what `alive` says of the new launcher
var opens := "opens"  # what the new launcher does in its place
var later: Array = []  # the new launchers' parts
var offered := NEW
var tried := "right"  # and when it is tried


func _initialize() -> void:
	dir = Args.value("--scratch=")
	if dir == "" or not Paths.cache_dir().begins_with(dir) or not Paths.config_file().begins_with(dir) or program == "":
		print("FAIL  give --scratch, and the other folders inside it; on Windows or Linux")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	own = Net.version()
	app.net = Net.new()
	root.add_child(app.net)
	app.net.quiet_ms = 300  # (and it tries four times: 12 s)
	site = NetTest.Site.new()
	root.add_child(site)
	check("the test's server listens", site.start())
	await _goes_well()
	await _folder_names()
	await _nothing_replaced()
	await _held()
	await _put_back()
	await _not_all_back()
	await _two_in_a_row()
	await _quick_press()
	await _slow_to_open()
	await _cut_off()
	await _other_folders()
	_refused()
	await _one_window()
	_same_words()
	part.queue_free()
	app.net.queue_free()
	await process_frame
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(what: String, good: bool, detail: Variant = "") -> void:
	passed += int(good)
	failed += int(not good)
	if not good:
		print("FAIL  ", what, "   ", detail)
	elif Args.has("--every"):
		print("ok    ", what)


# --- a launcher's folder, and a newer one's zip ------------------------------------------------------------------------

func _put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


static func _package(version: String, added := NEW) -> Dictionary:
	var out := {SelfUpdate.PROGRAMS[Paths.platform()]: "program " + version, "Zenith-Launcher-Player.exe": "player " + version, "README.txt": "readme " + version, "LICENSE.txt": "the licence"}
	if version in [NEW, added]:
		out["ADDED.txt"] = "only in the new one"
	else:
		out["GONE.txt"] = "only in the old one"
	out[SelfUpdate.LIST] = _list(out)
	return out


static func _list(files: Dictionary) -> String:
	var lines := ""
	for name: String in files:
		if name != SelfUpdate.LIST:
			lines += str(files[name]).sha256_text() + "  " + name + "\n"
	return lines


## A folder with this launcher and things of the player's; what is in it.
func _folder(name: String, files := {}) -> Dictionary:
	var home := dir.path_join(name)
	Releases._delete_tree(home)
	var all: Dictionary = MINE.duplicate()
	all.merge(files if not files.is_empty() else _package(own))
	for file: String in all:
		_put(home.path_join(file), all[file])
	_part(home.path_join(program))
	return _seen(home)


func _part(exe: String) -> void:
	if part != null:
		part.queue_free()
	part = SelfUpdate.new()
	part.setup(app)
	part.program = exe
	part.packed = true
	part.hold_ms = 300
	part.start_ms = 600
	part.try_ms = 1000
	part.keep_ms = 0
	part.run = _start
	part.alive = func(_pid: int) -> bool: return runs
	part.stop = func(_pid: int) -> void: runs = false
	root.add_child(part)
	started.clear()
	runs = false
	opens = "opens"
	tried = "right"


## {path: what is in it} of all files in a folder, and of empty folders.
static func _seen(home: String, under := "") -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(home.path_join(under)):
		out[under.path_join(f)] = FileAccess.get_file_as_string(home.path_join(under).path_join(f))
	for d in DirAccess.get_directories_at(home.path_join(under)):
		var more := _seen(home, under.path_join(d))
		out.merge(more if not more.is_empty() else {under.path_join(d) + "/": ""})
	return out


## What the folder has to be after the update.
func _after(before: Dictionary) -> Dictionary:
	var out := before.duplicate()
	out.erase("GONE.txt")
	out.merge(_package(NEW), true)
	return out


## A zip of the new launcher at the server, and what releases.gd would say of it.
func _offer(files := {}, more := {}, version := NEW) -> Dictionary:
	if files.is_empty():
		files = _package(version, version)
	offered = version
	var name := "Zenith-Launcher-%s-%s.zip" % [version, Paths.platform()]
	var zip := dir.path_join("made.zip")
	var z := ZIPPacker.new()
	z.open(zip)
	for file: String in files:
		z.start_file(file if file.contains("/") else "Zenith-Launcher-%s/%s" % [version, file])
		z.write_file(str(files[file]).to_utf8_buffer())
		z.close_file()
	z.close()
	var bytes := FileAccess.get_file_as_bytes(zip)
	site.says[name] = func(request: String) -> PackedByteArray: return NetTest.Site.part(bytes, request)
	var asset := {"name": name, "url": site.url(name), "size": bytes.size(), "sha256": FileAccess.get_sha256(zip)}
	asset.merge(more, true)
	SelfUpdate.delete_zips()
	return {"version": version, "url": "https://example.invalid/", "asset": asset}


## In place of the system: a program is a file with the words of its version.
func _start(exe: String, line: PackedStringArray) -> int:
	started.append([exe, line, FileAccess.get_file_as_string(exe)])
	var check_file := ""
	for a in line:
		if a.begins_with("--update-check="):
			check_file = a.trim_prefix("--update-check=")
	if check_file != "":
		if tried == "won't start":
			return -1
		runs = tried == "hangs"
		if tried in ["right", "old"]:
			_put(check_file, "zenith-launcher " + (offered if tried == "right" else own))
		return PID
	runs = opens in ["opens", "hangs", "really"]
	if opens == "really":  # with the new launcher's own part of it
		var before := Net.version()
		ProjectSettings.set_setting("application/config/version", offered)
		var next := SelfUpdate.new()
		next.setup(app)
		next.program = exe
		next.keep_ms = 3600000
		root.add_child(next)
		next.look_after()
		ProjectSettings.set_setting("application/config/version", before)
		later.append(next)
	if opens == "opens":
		_put(part.stage().path_join(SelfUpdate.HERE), NEW + "\n")
	return PID if opens != "won't start" else -1


# --- the tests ---------------------------------------------------------------------------------------------------------

## The folder of each download, without a number and with one: it keeps its name, and the launcher in it is the new one.
func _folder_names() -> void:
	for name: String in ["Zenith-Launcher", "Zenith-Launcher-" + own]:
		var before := _folder(name)
		var home := part.home()
		var why := await part.get_ready(_offer())
		check("in the folder %s: updated" % name, why == "" and await part.swap(PackedStringArray(["--"])), [why, part.error])
		await _finish()
		check("in the folder %s: the new one is there" % name, DirAccess.dir_exists_absolute(home) and _seen(home) == _after(before), _seen(home).keys())

func _goes_well() -> void:
	var before := _folder("Mein Launcher ü (1)")
	var steps: Array = []
	part.changed.connect(func() -> void:
		if steps.is_empty() or steps[-1] != part.step:
			steps.append(part.step))
	var why := await part.get_ready(_offer())
	check("the new launcher is got and tried", why == "" and part.step == "ready" and steps == ["Downloading", "Checking", "ready"], [why, steps])
	check("in a folder of its own", started.size() == 1 and str(started[0][0]) == part.stage().path_join("Zenith-Launcher-" + NEW).path_join(program) and str(started[0][2]) == "program " + NEW, started)
	var line: PackedStringArray = started[0][1]
	check("without a window, the internet or the player's own folders", line[0] == "--headless" and line.has("--offline") and Array(line).filter(func(a: String) -> bool:
		return a.contains("-dir=") or a.begins_with("--config=")).all(func(a: String) -> bool: return a.contains(Paths.cache_dir())), line)
	var now := _seen(part.home())
	check("nothing in the launcher's folder has changed for it", before.keys().all(func(k: String) -> bool: return now.get(k) == before[k]))
	var args := PackedStringArray(["--", "--config=" + Paths.config_file(), "--page=news"])
	var calls: Array = []
	check("it takes the place", await part.swap(args, func() -> void: calls.append("let go"), func() -> void: calls.append("back")) and calls == ["let go"], [part.error, calls])
	check("and is started there, with what this one had", started[-1] == [part.program, args, "program " + NEW], started[-1])
	now = _seen(part.home())
	var want := _after(before)
	check("every file is the new one's, and the player's are as they were", want.keys().all(func(k: String) -> bool: return now.get(k) == want[k]) and not now.has("GONE.txt"), now.keys())
	check("the old launcher is still there", now.get(SelfUpdate.STAGE.path_join(SelfUpdate.OLD).path_join(program)) == "program " + own, now.keys())
	# The new one's own part of it.
	ProjectSettings.set_setting("application/config/version", NEW)
	DirAccess.remove_absolute(part.stage().path_join(SelfUpdate.HERE))
	_part(part.program)
	var said: Array = []
	part.between = func(what: String) -> void: said.append([what, FileAccess.file_exists(part._old_program()), FileAccess.get_file_as_string(part.stage().path_join(SelfUpdate.HERE)).strip_edges() if what == "said" else ""])
	await part.look_after()
	check("the new one says that it is there, and only then the old files go", said == [["said", true, NEW], ["before clearing", true, ""], ["cleared", false, ""]], said)
	check("nothing is left of the update", _seen(part.home()) == want, _seen(part.home()).keys())
	check("nor of the download", DirAccess.get_files_at(Paths.cache_dir().path_join("downloads")).is_empty())
	check("the player is told", app.said.size() == 1 and str(app.said[0]).contains(NEW), app.said)
	app.said.clear()
	ProjectSettings.set_setting("application/config/version", own)


## What goes wrong before anything is replaced leaves the folder as it was.
func _nothing_replaced() -> void:
	var with := func(more: Dictionary) -> Dictionary:
		var files := _package(NEW)
		files.merge(more, true)
		return files
	var bad_list: Dictionary = _package(NEW)
	bad_list["README.txt"] = "changed on the way"
	var no_list: Dictionary = _package(NEW)
	no_list.erase(SelfUpdate.LIST)
	var no_program: Dictionary = _package(NEW)
	no_program.erase(program)
	no_program[SelfUpdate.LIST] = _list(no_program)
	for t: Array in [["no connection", {}, {"url": "http://127.0.0.1:1/x.zip"}, "wasn't downloaded"], ["the file isn't there", {}, {"url": site.url("nothing")}, "404"],
			["a wrong checksum", {}, {"sha256": "ab".repeat(32)}, "SHA-256"], ["another size", {}, {"size": 200}, "SHA-256"], ["not from https", {}, {"url": "http://example.invalid/x.zip"}, "https"],
			["not a zip", {}, {"raw": true}, "can't be read"], ["a name that leads out of the folder", with.call({"../out.txt": "x"}), {}, "the name"], ["a folder in it", with.call({"Zenith-Launcher-%s/more/x.txt" % NEW: "x"}), {}, "/more/"],
			["a file in another folder", with.call({"Other/x.txt": "x"}), {}, "Other/"], ["a file its list doesn't have", with.call({"MORE.txt": "x"}), {}, "MORE.txt"],
			["a file that isn't what its list says", bad_list, {}, "README.txt"], ["no list", no_list, {}, "didn't arrive whole"], ["no program", no_program, {}, "didn't arrive whole"]]:
		var before := _folder("one")
		var newer := _offer(t[1], t[2])
		if (t[2] as Dictionary).has("raw"):
			var bytes := "not a zip at all".to_utf8_buffer()
			site.says[str(newer["asset"]["name"])] = func(request: String) -> PackedByteArray: return NetTest.Site.part(bytes, request)
			(newer["asset"] as Dictionary).merge({"size": bytes.size(), "sha256": NetTest.sha(bytes)}, true)
		var why := await part.get_ready(newer)
		check("%s: it says so" % t[0], why.contains(str(t[3])) and why == part.error and part.step == "", why)
		check("%s: all is as it was, and nothing was started" % t[0], _seen(part.home()) == before and started.is_empty(), [_seen(part.home()).keys(), started])
	for how: String in ["won't start", "ends", "hangs", "old"]:
		var before := _folder("one")
		tried = how
		var why := await part.get_ready(_offer())
		check("tried, the new one %s: it isn't taken" % how, why.contains("didn't start when it was tried") and _seen(part.home()) == before, why)
	# The disk is full: what is unpacked doesn't arrive.
	var had := _folder("one")
	var newer := _offer()
	Paths.disk = func(path: String) -> void:
		if path.contains("Zenith-Launcher-" + NEW):
			_put(path, "")
	var full := await part.get_ready(newer)
	Paths.disk = Callable()
	check("a full disk", full.contains("room") and _seen(part.home()) == had, full)
	# The folder can't be written to: here because something else has the name.
	_folder("one", {program: "program " + own, SelfUpdate.STAGE: "a file of that name"})
	had = _seen(part.home())
	var closed := await part.get_ready(_offer())
	check("a folder that can't be written to", closed.contains("can't write into its own folder") and _seen(part.home()) == had, closed)
	# Stopped by the player.
	had = _folder("one")
	newer = _offer()
	site.says[str(newer["asset"]["name"])] = PackedByteArray()  # never answers
	part.changed.connect(func() -> void:
		if part.job != null:
			part.job.cancel())
	check("cancelled: no error", await part.get_ready(newer) == "" and part.step == "" and _seen(part.home()) == had, part.error)
	# What was unpacked is looked at again before it takes the place: it can lie there for hours.
	had = _folder("one")
	await part.get_ready(_offer())
	_put(part._new_dir().path_join(program), "something else")
	check("changed while it waited: not taken", not await part.swap(PackedStringArray()) and part.error.contains(program) and _seen(part.home()) == had and started.size() == 1, [part.error, started])


## Somebody else has a file open. Only Windows keeps it from being moved then.
func _held() -> void:
	if OS.get_name() != "Windows":
		return
	for name: String in [program, "README.txt", "Zenith-Launcher-Player.exe"]:
		var before := _folder("one")
		await part.get_ready(_offer())
		var open := FileAccess.open(part.home().path_join(name), FileAccess.READ)
		check("%s is held: nothing is replaced" % name, not await part.swap(PackedStringArray()) and part.error.contains(name) and part.step == "", part.error)
		open.close()
		check("%s is held: all is as it was" % name, _seen(part.home()) == before and started.size() == 1, _seen(part.home()).keys())
		# For a moment only: it waits.
		_folder("one")
		await part.get_ready(_offer())
		open = FileAccess.open(part.home().path_join(name), FileAccess.READ)
		create_timer(0.15).timeout.connect(open.close)
		check("%s is held for a moment: it goes on" % name, await part.swap(PackedStringArray()), part.error)


## The new one doesn't open in its place.
func _put_back() -> void:
	for how: String in ["won't start", "ends", "hangs"]:
		var before := _folder("one")
		await part.get_ready(_offer())
		opens = how
		var calls: Array = []
		var good := await part.swap(PackedStringArray(["--"]), func() -> void: calls.append("let go"), func() -> void: calls.append("back"))
		check("the new one %s: the old one goes on" % how, not good and part.error == SelfUpdate.PUT_BACK % own and calls == ["let go", "back"] and part.step == "" and not runs, [part.error, calls])
		check("the new one %s: every file is back" % how, _seen(part.home()) == before, _seen(part.home()).keys())
		opens = "opens"
		check("and it can be tried again", await part.get_ready(_offer()) == "" and await part.swap(PackedStringArray(["--"])), part.error)


## Somebody has a file open just when it should be put back: nothing of the old launcher is lost, and what is said is so.
func _not_all_back() -> void:
	if OS.get_name() != "Windows":
		return
	var open: Array = [null]
	var hold := func(name: String) -> void:
		part.between = func(what: String) -> void:
			if what == "started":
				open[0] = FileAccess.open(part.home().path_join(name), FileAccess.READ)
	# The program itself.
	var before := _folder("one")
	await part.get_ready(_offer())
	opens = "ends"
	hold.call(program)
	var good := await part.swap(PackedStringArray(["--"]))
	var old := part.stage().path_join(SelfUpdate.OLD).path_join(program)
	check("the program can't be put back: it says where the old one is, and it is there", not good and part.error == SelfUpdate.LOST % old and FileAccess.get_file_as_string(old) == "program " + own, [part.error, _seen(part.home()).keys()])
	part.between = Callable()
	check("nothing is updated over it", (await part.get_ready(_offer())).contains(old) and FileAccess.file_exists(old), part.error)
	(open[0] as FileAccess).close()
	_part(old)
	opens = "ends"
	check("that one puts itself back", part.back_to_place(PackedStringArray()))
	_part(dir.path_join("one").path_join(program))
	await part.look_after()
	check("and all its files with it", _seen(part.home()) == before, _seen(part.home()).keys())
	# One of the other files; the old one and the one that only the new launcher has.
	for name: String in ["Zenith-Launcher-Player.exe", "ADDED.txt"]:
		before = _folder("one")
		await part.get_ready(_offer())
		opens = "ends"
		hold.call(name)
		good = await part.swap(PackedStringArray(["--"]))
		part.between = Callable()
		check("%s can't be put back: it says so" % name, not good and part.error.contains("the old one was put back") and part.error.contains("Not everything is back yet: %s, in the folder %s." % [name, part.home()]), part.error)
		var kept := part.stage().path_join(SelfUpdate.OLD).path_join(name)
		check("%s: the old one is kept" % name, FileAccess.get_file_as_string(part.program) == "program " + own and (name == "ADDED.txt" or FileAccess.get_file_as_string(kept) == "player " + own), _seen(part.home()).keys())
		check("%s: no other update before it is back" % name, (await part.get_ready(_offer())).contains(name) and (name == "ADDED.txt" or FileAccess.file_exists(kept)), part.error)
		app.said.clear()
		await part.look_after()  # the next start, while it is still held
		check("%s: still held at the next start, it stays kept and is named" % name, app.said.size() == 1 and str(app.said[0]).contains(name) and (name == "ADDED.txt" or FileAccess.file_exists(kept)), app.said)
		(open[0] as FileAccess).close()
		await part.look_after()
		check("%s: at the start after that all is back" % name, _seen(part.home()) == before, _seen(part.home()).keys())
	app.said.clear()


## A file that can't go keeps the folder of the first update, and what that one wrote there: the second one works all the same.
func _two_in_a_row() -> void:
	const NEXT := "99.0.1"
	var before := _folder("one")
	opens = "really"
	check("the first of two updates", await part.get_ready(_offer()) == "" and await part.swap(PackedStringArray()), part.error)
	_put(part.stage().path_join(SelfUpdate.OLD).path_join("mine too.txt"), "mine")
	await _finish()
	check("something is left of it", FileAccess.get_file_as_string(part.stage().path_join(SelfUpdate.HERE)).strip_edges() == NEW, _seen(part.home()).keys())
	ProjectSettings.set_setting("application/config/version", NEW)
	_part(part.program)
	opens = "really"
	check("the second one opens, and is heard", await part.get_ready(_offer({}, {}, NEXT)) == "" and await part.swap(PackedStringArray()), part.error)
	ProjectSettings.set_setting("application/config/version", NEXT)
	_part(part.program)
	await part.look_after()
	ProjectSettings.set_setting("application/config/version", own)
	var want := before.duplicate()
	want.erase("GONE.txt")
	want.merge(_package(NEXT, NEXT), true)
	var now := _seen(part.home())
	check("and is whole", want.keys().all(func(k: String) -> bool: return now.get(k) == want[k]) and FileAccess.file_exists(part.stage().path_join(SelfUpdate.OLD).path_join("mine too.txt")), now.keys())
	for next: Node in later:
		next.queue_free()
	later.clear()
	# A file of the version before can't go yet: it stays what it is, whatever version is offered meanwhile.
	for name: String in ["Zenith-Launcher-Player.exe", program] if OS.get_name() == "Windows" else []:
		_folder("one")
		opens = "really"
		await part.get_ready(_offer())
		await part.swap(PackedStringArray())
		var held := FileAccess.open(part.stage().path_join(SelfUpdate.OLD).path_join(name), FileAccess.READ)
		ProjectSettings.set_setting("application/config/version", NEW)
		_part(part.program)
		check("%s of the version before is held: the next update waits" % name, await part.get_ready(_offer({}, {}, NEXT)) == SelfUpdate.IN_USE, part.error)
		check("%s: and says the same when pressed again" % name, await part.get_ready(_offer({}, {}, NEXT)) == SelfUpdate.IN_USE, part.error)
		app.said.clear()
		_part(part.program)
		await part.look_after()
		now = _seen(part.home())
		var fresh := _package(NEW)
		check("%s: the next start puts nothing old over the new one" % name, fresh.keys().all(func(k: String) -> bool: return now.get(k) == fresh[k])
			and app.said.all(func(s: String) -> bool: return not s.contains("didn't get to its end") and not s.contains("Not everything is back")), [app.said, now.keys()])
		held.close()
		opens = "really"
		check("%s: once it is free the update goes on" % name, await part.get_ready(_offer({}, {}, NEXT)) == "" and await part.swap(PackedStringArray()), part.error)
		ProjectSettings.set_setting("application/config/version", own)
	for next: Node in later:
		next.queue_free()
	later.clear()
	app.said.clear()
	# The word of an earlier one with the same version isn't this one's.
	before = _folder("one")
	_put(part.stage().path_join(SelfUpdate.HERE), NEW + "\n")
	opens = "ends"
	check("one that ends isn't taken for one that opened", await part.get_ready(_offer()) == "" and not await part.swap(PackedStringArray()) and _seen(part.home()) == before, part.error)
	if OS.get_name() == "Windows":
		_put(part.stage().path_join(SelfUpdate.HERE), NEW + "\n")
		var open := FileAccess.open(part.stage().path_join(SelfUpdate.HERE), FileAccess.READ)
		check("and where that word can't be taken away, nothing begins", (await part.get_ready(_offer())).contains("still in use") and started.size() == 2, [part.error, started.size()])
		open.close()


## The player presses the button while the launcher still looks after what an earlier update left.
func _quick_press() -> void:
	_folder("one")
	_put(part.stage().path_join(SelfUpdate.OLD).path_join("mine too.txt"), "mine")
	part.between = func(what: String) -> void:
		if what == "downloaded":
			part.look_after()
	check("pressed just before it looks: the update goes on", await part.get_ready(_offer()) == "" and part.step == "ready" and await part.swap(PackedStringArray()), part.error)
	# Cut off with everything but the program replaced; then pressed as soon as it has begun to put that back.
	var before := _folder("one")
	await part.get_ready(_offer())
	part.between = func(what: String) -> void:
		if what == "files there":
			Releases._delete_tree(dir.path_join("cut"))
			Releases._copy_folder(part.home(), dir.path_join("cut"))
	opens = "ends"
	await part.swap(PackedStringArray())
	_part(dir.path_join("cut").path_join(program))
	part.look_after()
	check("pressed while it puts files back: that is done first, then the update", await part.get_ready(_offer()) == "" and part.step == "ready"
		and before.keys().all(func(k: String) -> bool: return FileAccess.get_file_as_string(part.home().path_join(k)) == before[k]), part.error)
	app.said.clear()


## The new launcher isn't ended while the player has it before them.
func _slow_to_open() -> void:
	for how: String in ["at the last moment", "after the computer has slept"]:
		_folder("one")
		await part.get_ready(_offer())
		opens = "hangs"
		var rounds: Array = [0]
		part.alive = func(_pid: int) -> bool:
			rounds[0] += 1
			if how == "at the last moment" and rounds[0] == 6:  # of six: start_ms is 600
				create_timer(0.02).timeout.connect(_put.bind(part.stage().path_join(SelfUpdate.HERE), NEW + "\n"))
			elif how != "at the last moment" and rounds[0] == 2:
				OS.delay_msec(900)
			elif how != "at the last moment" and rounds[0] == 4:
				_put(part.stage().path_join(SelfUpdate.HERE), NEW + "\n")
			return runs
		check("it opens %s: it stays" % how, await part.swap(PackedStringArray()) and runs, [part.error, rounds])


## The PC goes off, or the launcher is ended, after any step: whatever is started then puts it right.
func _cut_off() -> void:
	var before := _folder("one")
	var kept: Array = []
	var keep := func(what: String) -> void:
		var to := dir.path_join("cut-%d" % kept.size())
		Releases._delete_tree(to)
		Releases._copy_folder(dir.path_join("one"), to)
		kept.append([what, to])
	part.between = keep
	await part.get_ready(_offer())
	opens = "ends"
	await part.swap(PackedStringArray(["--"]))
	var steps := kept.map(func(k: Array) -> String: return k[0])
	check("it is cut off after every step", ["prepared", "downloaded", "unpacked", "tried", "noted", "old file away", "files there", "program away", "program there", "started"].all(func(s: String) -> bool: return steps.has(s)), steps)
	var want := _after(before)
	for note: bool in [true, false]:  # and with what was written last lost, as a power cut can
		for k: Array in kept:
			var at := dir.path_join("cut")
			Releases._delete_tree(at)
			Releases._copy_folder(k[1], at)
			var named := "cut off after \"%s\"%s" % [k[0], "" if note else ", the note lost"]
			if not note:
				_put(at.path_join(SelfUpdate.STAGE).path_join(SelfUpdate.NOTE), "")
			app.said.clear()
			if not FileAccess.file_exists(at.path_join(program)):
				# Its place is empty: the player starts the one in the folder beside it.
				var old := at.path_join(SelfUpdate.STAGE).path_join(SelfUpdate.OLD).path_join(program)
				check(named + ": the old one is there to start", FileAccess.get_file_as_string(old) == "program " + own and SelfUpdate.is_old(old))
				_part(old)
				opens = "ends"
				check(named + ": it puts itself back and starts itself", part.back_to_place(PackedStringArray(["--"])) and started.size() == 1 and started[0][0] == at.path_join(program), started)
			_part(at.path_join(program))
			var is_new := FileAccess.get_file_as_string(at.path_join(program)) == "program " + NEW
			ProjectSettings.set_setting("application/config/version", NEW if is_new else own)
			await part.look_after()
			ProjectSettings.set_setting("application/config/version", own)
			var now := _seen(at)
			if not note and not is_new:
				now.erase("ADDED.txt")  # nobody knows any more whose it was: it stays
			check(named + (": the new one is whole" if is_new else ": the old one is whole"), now == (want if is_new else before), now.keys())
	# The new one was cut off while it cleared up.
	var last: String = kept[steps.rfind("started")][1]
	DirAccess.remove_absolute(last.path_join(SelfUpdate.STAGE).path_join(SelfUpdate.OLD).path_join(program))
	_part(last.path_join(program))
	ProjectSettings.set_setting("application/config/version", NEW)
	await part.look_after()
	check("clearing up goes on at the next start", _seen(last) == want, _seen(last).keys())
	ProjectSettings.set_setting("application/config/version", own)
	# The new one doesn't start, and the old launcher isn't there any more to put it right: the player starts the old one.
	last = kept[steps.rfind("program there")][1]
	_part(last.path_join(SelfUpdate.STAGE).path_join(SelfUpdate.OLD).path_join(program))
	opens = "ends"
	check("the old one takes the place of one that doesn't start", part.back_to_place(PackedStringArray()) and FileAccess.get_file_as_string(last.path_join(program)) == "program " + own)
	_part(last.path_join(program))
	await part.look_after()
	check("with all its files", _seen(last) == before, _seen(last).keys())


func _other_folders() -> void:
	# The program alone, in a folder of downloads: there is no list, so whose README.txt that is nobody knows.
	var alone := _folder("Downloads", {program: "program " + own, "README.txt": "of another program", "LICENSE.txt": "another licence"})
	check("the program alone is updated", await part.get_ready(_offer()) == "" and await part.swap(PackedStringArray()), part.error)
	await _finish()
	alone[program] = "program " + NEW
	check("and nothing else is touched or put there", _seen(part.home()) == alone, _seen(part.home()).keys())
	# The player gave it another name, wrote into one of its files, and threw another away.
	var files := _package(own)
	files["My launcher.exe"] = files[program]
	files.erase(program)
	files["README.txt"] = "my own words"
	files.erase("LICENSE.txt")
	var before := _folder("one", files)
	_part(part.home().path_join("My launcher.exe"))
	check("a program with another name is updated", await part.get_ready(_offer()) == "" and await part.swap(PackedStringArray()), part.error)
	await _finish()
	var want := _after(before)
	want.erase(program)
	want.merge({"My launcher.exe": "program " + NEW, "README.txt": "my own words"}, true)
	check("keeps its name, and the player's words stay", _seen(part.home()) == want, _seen(part.home()))
	# Something in the way that isn't a text.
	files = _package(NEW)
	files["helper.dll"] = "the new launcher's"
	files[SelfUpdate.LIST] = _list(files)
	var mine := _package(own)
	mine["helper.dll"] = "the player's"
	before = _folder("one", mine)
	await part.get_ready(_offer(files))
	check("a file of the player's where the new one has its own: refused", not await part.swap(PackedStringArray()) and part.error.contains("helper.dll") and _seen(part.home()) == before, part.error)
	# Something of the player's in the update's own folder keeps it.
	before = _folder("one")
	await part.get_ready(_offer())
	_put(part.stage().path_join("mine.txt"), "mine")
	_put(part.stage().path_join(SelfUpdate.OLD).path_join("mine too.txt"), "mine")
	await part.swap(PackedStringArray())
	await _finish()
	want = _after(before)
	check("a file of the player's in there stays", FileAccess.file_exists(part.stage().path_join("mine.txt")) and FileAccess.file_exists(part.stage().path_join(SelfUpdate.OLD).path_join("mine too.txt")), _seen(part.home()).keys())
	check("and the next update works all the same", await part.get_ready(_offer()) == "" and await part.swap(PackedStringArray()), part.error)
	# Links.
	var link := dir.path_join("by a link")
	if _link(dir.path_join("one"), link):
		before = _folder("one")
		_part(link.path_join(program))
		var why := await part.get_ready(_offer())
		check("a folder reached through a link: refused", why.contains("link") and _seen(dir.path_join("one")) == before, why)
		DirAccess.remove_absolute(link)
		_folder("one")
		DirAccess.make_dir_absolute(dir.path_join("elsewhere"))
		_put(dir.path_join("elsewhere/update.json"), "the player's")
		_link(dir.path_join("elsewhere"), part.stage())
		why = await part.get_ready(_offer())
		await part.look_after()
		check("its own folder is a link: refused, and nothing in there goes", why.contains("link") and FileAccess.get_file_as_string(dir.path_join("elsewhere/update.json")) == "the player's", why)
		DirAccess.remove_absolute(part.stage())
	else:
		check("links can be made here", false)


## As the new launcher does it at its start.
func _finish() -> void:
	_part(part.program)
	ProjectSettings.set_setting("application/config/version", NEW)
	await part.look_after()
	ProjectSettings.set_setting("application/config/version", own)


static func _link(to: String, at: String) -> bool:
	if OS.get_name() == "Windows":
		return OS.execute("cmd", ["/c", "mklink", "/J", at.replace("/", "\\"), to.replace("/", "\\")]) == 0
	return DirAccess.open(at.get_base_dir()).create_link(to, at) == OK


func _refused() -> void:
	_folder("one")
	var good := _offer()
	check("a newer one that can be checked is an update", part.problem(good) == "", part.problem(good))
	for version: String in [own, "0.0.1", "0.2.99"]:
		var older := good.duplicate(true)
		older["version"] = version
		check("never to %s" % version, part.problem(older) != "")
	check("nor without a checksum, or from the catalogue", part.problem({"version": NEW, "url": "x", "asset": {}}) != "" and part.problem({"version": NEW, "url": "x"}) != "")
	part.packed = false
	check("nor from the sources", part.problem(good) != "")


## The new launcher must find the port free, or it would call the old one forward and end.
func _one_window() -> void:
	_folder("one")
	var ports: Array = [OneWindow.new()]
	root.add_child(ports[0])
	check("the old one is the only one", ports[0].is_first(Paths.config_file()))
	await part.get_ready(_offer())
	opens = "ends"
	var free := [false]
	var plain := part.run
	part.run = func(exe: String, line: PackedStringArray) -> int:
		if exe == part.program:
			var next := OneWindow.new()
			root.add_child(next)
			free[0] = next.is_first(Paths.config_file())
			root.remove_child(next)
			next.free()
		return plain.call(exe, line)
	await part.swap(PackedStringArray(["--"]), func() -> void:
		root.remove_child(ports[0])
		ports[0].free(), func() -> void:
		ports[0] = OneWindow.new()
		root.add_child(ports[0])
		ports[0].is_first(Paths.config_file()))
	check("the new one isn't sent away by the old one", free[0])
	check("which is the only one again when it stays", OneWindow.call_other(OneWindow.port_of(Paths.config_file()), OneWindow.mark_of(Paths.config_file())))
	root.remove_child(ports[0])
	ports[0].free()


## What main.gd says without loading self_update.gd.
func _same_words() -> void:
	var main := FileAccess.get_file_as_string("res://scripts/main.gd")
	check("main.gd and self_update.gd have the same words", main.contains("\"%s\" + own_version()" % SelfUpdate.CHECKED) and main.contains("own.get_file() == \"%s\"" % SelfUpdate.OLD))
