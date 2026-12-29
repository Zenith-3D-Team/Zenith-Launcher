extends SceneTree
## The Worlds page: which world each save is of, the list with its cards that open, what is known of a world, and that every
## action hits the one save that is chosen. In the real window, with small zips made here; no Zenith is started.
##   -s res://tests/worlds_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Bin := preload("res://scripts/core/bin.gd")
const Content := preload("res://scripts/core/content.gd")
const Installs := preload("res://scripts/core/installs.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const NetAddress := preload("res://scripts/core/net_address.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Saves := preload("res://scripts/core/saves.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const Worlds := preload("res://scripts/core/worlds.gd")
const Facts := preload("res://scripts/core/world_facts.gd")
const Side := preload("res://scripts/ui/world_side.gd")

const NEW := "0.3.4"  # plays Factorio's saves as they are
const OLD := "0.3.3"

## Makes zips as they are told in a list, and gives them their times, which Godot can't.
const MAKE := """import json,os,sys,time,zipfile
for s in json.load(open(sys.argv[1],encoding='utf-8')):
    p=s['path']; os.makedirs(os.path.dirname(p),exist_ok=True)
    with zipfile.ZipFile(p,'w',zipfile.ZIP_DEFLATED) as z:
        for n,t in s['files'].items(): z.writestr(n, open(t[1:],'rb').read() if t.startswith('@') else t)
        z.comment=s.get('comment','').encode()
    if 'cut' in s:
        b=open(p,'rb').read(); open(p,'wb').write(b[:int(len(b)*s['cut'])])
    os.utime(p,(time.time()-s['ago'],)*2)"""

var main: Control
var page: Control
var scratch := ""
var theirs := ""  # Factorio's saves
var mine := ""  # Zenith's
var picture := ""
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


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


func _file(path: String, text := "x") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## A save for _make(): `world` is what its level-init.dat holds, "" for none.
func _one(path: String, world: String, ago: int, with_picture := false, size := 400) -> Dictionary:
	var top := path.get_file().get_basename()
	var files := {top + "/level.dat0": "map of %s" % path + "-".repeat(size), top + "/level.dat1": "more", top + "/script.dat": "s", top + "/level.datmetadata": "m"}
	if world != "":
		files[top + "/level-init.dat"] = world
	if with_picture:
		files[top + "/preview.jpg"] = "@" + picture
	return {"path": path, "files": files, "ago": ago}


func _make(saves: Array) -> void:
	_file(scratch.path_join("make.json"), JSON.stringify(saves))
	var said: Array = []
	if OS.execute(Args.value("--python="), ["-c", MAKE, scratch.path_join("make.json")], said, true) != 0:
		check(false, "the saves are made", said)


func _zenith(version: String) -> String:
	return Paths.default_library_dir().path_join(version)


func _set_up() -> void:
	scratch = Args.value("--scratch=").replace("\\", "/").trim_suffix("/")
	OS.set_environment("APPDATA", scratch.path_join("appdata"))
	OS.set_environment("HOME", scratch.path_join("home"))
	theirs = scratch.path_join("appdata/Factorio/saves")
	mine = Paths.zenith_user_dir().path_join("saves")
	picture = scratch.path_join("preview.jpg")
	var image := Image.create(256, 256, false, Image.FORMAT_RGB8)
	image.fill(Color.ORANGE)
	image.save_jpg(picture)
	_file(scratch.path_join("factorio/bin/x64").path_join("factorio.exe" if OS.get_name() == "Windows" else "factorio"))
	_file(scratch.path_join("factorio/data/base/info.json"), JSON.stringify({"version": "2.1.30"}))
	var pack_icon := Image.create(120, 64, false, Image.FORMAT_RGBA8)
	pack_icon.fill(Color.RED)
	for pack: String in ["base/graphics/icons/automation-science-pack.png", "base/graphics/icons/logistic-science-pack.png", "space-age/graphics/icons/metallurgic-science-pack.png"]:
		DirAccess.make_dir_recursive_absolute(scratch.path_join("factorio/data").path_join(pack).get_base_dir())
		pack_icon.save_png(scratch.path_join("factorio/data").path_join(pack))
	DirAccess.make_dir_recursive_absolute(scratch.path_join("factorio/data/base/graphics/icons"))  # without it, it is the download for servers
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\n" % scratch.path_join("factorio"))
	for version: String in [OLD, NEW]:
		_file(_zenith(version).path_join(Paths.program_name()))
		_file(_zenith(version).path_join("BUILD.json"), JSON.stringify({"version": version, "channel": "public"}))
		_file(_zenith(version).path_join(Installs.MARKER))
	_file(_zenith(NEW).path_join("mod/factorio-3d-bridge/scripts/save_back.lua"))
	var pack := PCKPacker.new()  # says that it knows the option
	pack.pck_start(_zenith(NEW).path_join("Zenith.pck"))
	pack.add_file_from_buffer("res://data/launcher.json", JSON.stringify({"options": [InPlace.OPTION]}).to_utf8_buffer())
	pack.flush()
	Content.trash_to = scratch.path_join("bin")


func _run() -> void:
	_set_up()
	_reading()
	_make([
		_one(theirs.path_join("Alpha.zip"), "a", 500000, true), _one(theirs.path_join("_autosave1.zip"), "a", 400000), _one(theirs.path_join("2.0 menu spot.zip"), "a", 300000, true),
		_one(theirs.path_join("_autosave3.zip"), "a", 200000), _one(theirs.path_join("Beta.zip"), "b", 600000, true), _one(theirs.path_join("_autosave4.zip"), "c", 700000),
		_one(theirs.path_join("Old/_autosave5.zip"), "c", 700100), _one(theirs.path_join("Plain.zip"), "", 800000), _one(theirs.path_join("Plain 2.zip"), "", 810000),
		_one(theirs.path_join("Broken.zip"), "a", 900000).merged({"cut": 0.6}),
		_one(mine.path_join("_autosave1.zip"), "a", 250000), _one(mine.path_join("Delta.zip"), "d", 100000)])
	check(InPlace.on, "playing in place is on as it is delivered")
	InPlace.on = false
	main = await _launcher()
	main.installs.select(_zenith(NEW))  # whatever the version could do: switched off, saves are copied
	check(not main.game.in_place(), "switched off it isn't done")
	await _opens()
	await _groups()
	await _choosing()
	await _keyboard()
	await _searching()
	await _connecting()
	await _one_list()
	await _facts()
	await _science()
	await _custom()
	await _moved()
	await _written()
	await _overwritten()
	await _nothing_left()
	await _actions()
	await _backups()
	await _home()
	await _zeniths()
	await _hundreds()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


## Connect to address: a public address is asked about every time, and what Zenith is started with is the address checked. (No
## name is looked up: that would leave this computer.)
func _connecting() -> void:
	var twin := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path("res://").path_join("../../client/scripts/net/net_address.gd").simplify_path())
	check(not twin.is_empty() and twin == FileAccess.get_file_as_bytes(ProjectSettings.globalize_path("res://").path_join("scripts/core/net_address.gd")), "the game has the same rule for addresses, letter for letter")
	lines.clear()
	await _connect_to("192.168.1.20")
	check(not main.dialog_open() and _started() == "192.168.1.20:34200", "a home network's address starts Zenith at once", lines)
	for wrong: String in ["me@192.168.1.20", "2130706433", "0x7f.0.0.1", "0.0.0.0", "[fd00::7]:34200"]:
		await _connect_to(wrong)
		check(main.dialog_open() and _started() == "", "\"%s\" isn't taken" % wrong, lines)
		main.close_dialog()
		await _frames()
	for turn in 2:
		await _connect_to("192.0.2.1:35000")
		var said := _words(main._dialogs.get_child(-1))
		var go := _button("Connect", main._dialogs)
		check(said.contains("isn't encrypted") and said.contains("VPN") and _started() == "" and go.disabled, "a public one is asked about first (%d)" % turn, said)
		if turn == 1:
			main.close_dialog()
			await _frames()
			check(_started() == "", "Cancel: nothing starts", lines)
			break
		(main._dialogs.find_children("Understood", "CheckBox", true, false)[0] as CheckBox).button_pressed = true
		await _press(go)
		check(_started() == "192.0.2.1:35000", "ticked, Zenith starts with that address", lines)
	check(not main.game.join("192.0.2.1:35000") and not main.game.join("192.0.2.1", "192.0.2.1", "192.0.2.2") and not main.game.join("pc.example") and _started() == "", "and not without having asked, whoever calls", lines)


func _connect_to(address: String) -> void:
	page._forms.join()
	await _frames()
	(main._dialogs.get_child(-1).find_children("*", "LineEdit", true, false)[0] as LineEdit).text = address
	await _press(_button("Connect", main._dialogs))


## The address a Zenith was started with since the last look, "" for none.
func _started() -> String:
	var out := ""
	for line: Array in lines:
		for a: String in line:
			out = a.trim_prefix("--menu-connect=") if a.begins_with("--menu-connect=") else out
	lines.clear()
	main.game._pid = -1
	main.game.changed.emit()
	return out


func _launcher() -> Control:
	var m: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(m)
	root.size = Vector2i(1280, 800)
	await _frames()
	while m.dialog_open():
		m.close_dialog()
		await _frames()
	m.game.run = func(exe: String, line: PackedStringArray) -> int:
		lines.append([exe] + Array(line))
		return 999999
	(m.game.get_child(0) as Timer).stop()
	return m


# --- reading -----------------------------------------------------------------------------------------------------------

func _reading() -> void:
	var dir := scratch.path_join("reading")
	var bomb := {"path": dir.path_join("bomb.zip"), "ago": 100, "files": {"w/level-init.dat": "a", "w/level.dat0": "0".repeat(400000)}}
	var many := {"path": dir.path_join("many.zip"), "ago": 100, "files": {"w/level-init.dat": "a"}}
	for i in Worlds.MOST_FILES:
		many["files"]["w/%d" % i] = ""
	_make([_one(dir.path_join("a1.zip"), "a", 100, true), _one(dir.path_join("a2.zip"), "a", 100), _one(dir.path_join("b.zip"), "b", 100), _one(dir.path_join("none.zip"), "", 100),
		_one(dir.path_join("empty.zip"), "", 100).merged({"files": {"w/level-init.dat": "", "w/level.dat0": "x"}}, true), bomb, many,
		_one(dir.path_join("comment.zip"), "a", 100).merged({"comment": "PK words ".repeat(3000)}), _one(dir.path_join("half.zip"), "a", 100).merged({"cut": 0.5}),
		_one(dir.path_join("letters.zip"), "a", 100).merged({"files": {"w/\u4e16\u754c.txt": "x", "w/level-init.dat": "a", "level.dat": "abc"}}, true)])
	var of := func(name: String) -> Array: return Worlds.look_into(dir.path_join(name + ".zip"))
	var a: Array = of.call("a1")
	check(str(a[0]).length() == 8 and a[0] == of.call("a2")[0] and a[0] != of.call("b")[0], "saves of one world have its mark, another world another one", a)
	check(a[0] == "e8b7be43", "it is the checksum of level-init.dat as Zenith writes it", a[0])
	check(a[1] and not of.call("a2")[1], "and it is known whether there is a picture")
	check(of.call("none") == ["", false, true] and of.call("empty")[0] == "", "without level-init.dat, or with nothing in it, there is no mark", [of.call("none"), of.call("empty")])
	check(of.call("comment")[0] == a[0], "a zip with a long comment is read")
	check(of.call("letters") == [a[0], false, true], "names in any letters are passed over", of.call("letters"))
	check(of.call("bomb") == [a[0], false, true], "well packed is no lie", of.call("bomb"))
	check(of.call("many") == ["", false, false], "a list with too many files isn't read", of.call("many"))
	check(of.call("half") == ["", false, false], "nor a file that was cut off", of.call("half"))
	check(Worlds.look_into(dir.path_join("not there.zip")) == ["", false, false], "nor one that isn't there")
	var good := FileAccess.get_file_as_bytes(dir.path_join("a1.zip"))
	var end := good.size() - 22
	var list := good.decode_u32(end + 16)
	for lie: Array in [["more files than there are", end + 10, 60000, 2, ""], ["a list of 4 GB", end + 12, 0xfffffff0, 4, ""], ["a list behind the end", end + 16, good.size() - 5, 4, ""],
			["a name of 65000 letters", list + 28, 65000, 2, ""], ["other bytes where the list is", end + 16, 0, 4, ""], ["a list with a kind of zip nobody reads", end + 10, 0xffff, 2, ""]]:
		var bad := good.duplicate()
		if lie[3] == 2:
			bad.encode_u16(lie[1], lie[2])
		else:
			bad.encode_u32(lie[1], lie[2])
		var f := FileAccess.open(dir.path_join("lie.zip"), FileAccess.WRITE)
		f.store_buffer(bad)
		f.close()
		var got: Array = of.call("lie")
		check(got == [lie[4], false, false], "a zip that says it has %s" % lie[0], got)
	for bytes: PackedByteArray in [PackedByteArray(), "PK".to_ascii_buffer(), "P".repeat(70000).to_ascii_buffer(), "PK\u0005\u0006".repeat(30000).to_utf8_buffer()]:
		var f := FileAccess.open(dir.path_join("junk.zip"), FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
		var at := Time.get_ticks_msec()
		check(of.call("junk") == ["", false, false] and Time.get_ticks_msec() - at < 1000, "junk of %d bytes" % bytes.size(), Time.get_ticks_msec() - at)
	check(Worlds._given("Base") and not Worlds._given("_autosave3"),
		"which names a player gave")
	check(Worlds.short_place({"source": "factorio", "under": "a/A folder with quite a long name"}) == "in \"A folder wi…\"", "a long folder's name is shortened where there is little room", Worlds.short_place({"source": "factorio", "under": "a/A folder with quite a long name"}))
	check(Side.as_of(1000000000) == "As last played on " + Ui.when_text(1000000000) and Side.as_of(int(Time.get_unix_time_from_system())).begins_with("As last played today "), "when Zenith's facts are from", Side.as_of(1000000000))


# --- the page ----------------------------------------------------------------------------------------------------------

## The list as text: "Name | what is under it", a save of an open world with "  " before it, a heading with "# ".
func _list() -> Array:
	return page._rows.entries.map(func(e: Dictionary) -> String:
		return {"heading": "# ", "world": "", "save": "  "}[e["kind"]] + str(e["title"]))


func _entry(title: String) -> Dictionary:
	for e: Dictionary in page._rows.entries:
		if e["title"] == title and e["kind"] != "heading":
			return e
	check(false, "%s is in the list" % title, _list())
	return {}


func _chosen() -> String:
	return str(page._chosen.get("path", "")).trim_prefix(theirs).trim_prefix(mine).trim_prefix("/")


func _words(node: Node) -> String:
	var out: Array = []
	for c in node.find_children("*", "Control", true, false):
		if (c is Label or c is Button) and (c as Control).is_visible_in_tree():
			out.append(str(c.get("text")))
	return "\n".join(out)


func _button(text: String, under: Node) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


func _press(b: Button) -> void:
	if b == null or b.disabled:
		check(false, "there is something to press")
		return
	b.pressed.emit()
	await _frames()


func _card(title: String) -> Button:
	var i: int = page._rows.entries.find(_entry(title))
	page._rows._to_sight(i)
	page._rows._show_cards()
	return page._rows._cards.get(i)


func _key(k: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		root.push_input(e)
	await _frames()


func _focus() -> String:
	var c := root.gui_get_focus_owner()
	var i: int = page._rows._number_of(c) if c != null else -1
	return str(page._rows.entries[i]["title"]) if i >= 0 else str(c)


## Waits until everything is read.
func _until_read() -> void:
	var until := Time.get_ticks_msec() + 20000
	await _frames()
	while (main.worlds._reading or not page._drawn) and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()


func _again() -> void:
	main.saves.changed.emit()
	await _until_read()


func _opens() -> void:
	main.open_page("worlds")
	page = main._pages["worlds"][0]
	check(page._rows.entries.is_empty(), "nothing is known yet, and the list waits a moment for it")
	await _until_read()
	check(page._drawn and main.worlds.knows(main.saves.list()), "then it is there")
	check(root.gui_get_focus_owner() == page._rows.card_of(page._chosen["path"]) and not root.gui_get_focus_owner().has_focus(true), "and the keyboard is on the chosen world, with no ring", _focus())
	check(page._rows.cards()[1].button_pressed and _chosen() == "Delta.zip", "which is the newest", _chosen())
	# The same on a disk that takes its time: every save is there at once, and the grouping changes nothing under the player.
	main.worlds._known = {}
	main.worlds._reading = true
	page._drawn = false
	page._all = []
	page._rows.fill([], "")
	page._reload()
	await create_timer(page.MOMENT + 0.1).timeout
	check(_list().size() == 14 and _list().has("Autosave 3") and page.subtitle == "2 saves in Zenith, 10 in Factorio", "when reading takes longer, each save has a card", [_list(), page.subtitle])
	_card("Autosave 1").pressed.emit()
	page._rows.scroll_vertical = 100
	await _frames()
	var alpha := _card("Alpha")
	page._choose(_entry("Alpha")["save"])
	alpha.grab_focus()
	await _frames()
	var y := alpha.global_position.y
	main.worlds._reading = false
	page._reload()
	await _until_read()
	check(_chosen() == "Alpha.zip" and _list().has("  Alpha"), "grouped: the chosen save is the same, and its world is open", [_chosen(), _list()])
	check(_focus() == "Alpha" and root.gui_get_focus_owner().button_pressed, "the keyboard is still on it", _focus())
	check(absf(root.gui_get_focus_owner().global_position.y - y) < 2.0 or page._rows.scroll_vertical + page._rows.size.y >= page._rows._room.size.y - 1.0, "at the same place on the screen", [y, root.gui_get_focus_owner().global_position.y, page._rows.scroll_vertical, page._rows.size, page._rows._room.size, page._rows._room.custom_minimum_size, page._rows._at, page._rows._high])
	page._turn(_entry("2.0 menu spot"), false)
	page._choose(_entry("Delta")["save"])


## Zenith 0.3.3: the two folders are two groups.
func _groups() -> void:
	await _again()
	check(_list() == ["# Zenith's saves", "Delta", "Autosave 1 of 2.0 menu spot", "# Factorio's saves (loaded as a copy)", "2.0 menu spot", "Beta", "Autosave 4", "Plain", "Plain 2", "Broken"],
		"a card for each world, newest first, named by its newest save that a player named", _list())
	check(page.subtitle == "2 worlds in Zenith, 6 in Factorio", "the worlds are counted", page.subtitle)
	var a := _entry("2.0 menu spot")
	var newest := Ui.when_text(FileAccess.get_modified_time(theirs.path_join("_autosave3.zip")))
	check(a["about"] == "4 saves, %s, %s" % [newest, Ui.size_text(FileAccess.get_size(theirs.path_join("_autosave3.zip")))], "with the number of its saves, and the date and size of the newest", a["about"])
	check(_entry("Beta")["about"].count(",") == 1, "one with a single save is as before", _entry("Beta")["about"])
	check(_card("2.0 menu spot").accessibility_name == "2.0 menu spot, 4 saves, closed, %s" % newest, "a screen reader hears that it can be opened", _card("2.0 menu spot").accessibility_name)
	check(_card("2.0 menu spot")._mark != null and _card("Beta")._mark == null, "and only such a card has the mark")
	var until := Time.get_ticks_msec() + 5000
	while _card("2.0 menu spot")._picture.texture == null and Time.get_ticks_msec() < until:
		await process_frame
	check(_card("2.0 menu spot")._picture.texture != null, "a newest save without a picture shows that of another one of its world")
	check(_card("Broken")._picture.texture == null and _card("Broken")._instead.visible, "a world without any has the mark of a world")
	check(DirAccess.get_files_at(Paths.cache_dir().path_join("worlds")).has("worlds.json"), "what was read is kept")


func _choosing() -> void:
	await _press(_card("2.0 menu spot"))
	check(_chosen() == "_autosave3.zip" and not _list().has("  Alpha"), "a closed card means its newest save", _chosen())
	var side := _words(page._side)
	check(side.contains("Autosave 3 of 2.0 menu spot") and _button("Play a copy of Autosave 3", page._side) != null, "the side names the save, and so does Play", side)
	var first := Ui.when_text(FileAccess.get_modified_time(theirs.path_join("Alpha.zip")))
	check(side.contains("This world") and side.contains("Saves\n4\nFirst save here\n%s" % first), "and says how many there are, and since when", side)
	check(not side.contains("As last played") and not side.contains("Time played") and not side.contains("Played from here"), "but nothing that nobody knows")
	await _press(_card("2.0 menu spot"))
	check(page._rows._high["save"] < page._rows._high["world"] - 15.0, "a save's row is lower than a world's card", page._rows._high)
	check(_list().slice(4, 9) == ["2.0 menu spot", "  Autosave 3", "  2.0 menu spot", "  Autosave 1", "  Alpha"], "pressed again it opens, newest first", _list())
	check(_card("2.0 menu spot").accessibility_name.contains("4 saves, open") and _card("  Autosave 3".strip_edges()).button_pressed, "the newest is the chosen one", _chosen())
	page._choose(_entry("Alpha")["save"])
	await _frames()
	check(_chosen() == "Alpha.zip" and _card("Alpha").button_pressed and _button("Play a copy of Alpha", page._side) != null, "a save in it is chosen", _words(page._side))
	await _again()
	check(_chosen() == "Alpha.zip" and _list().has("  Alpha"), "and stays so when the page looks again")
	main.open_page("play")
	await _frames()
	main.open_page("worlds")
	await _until_read()
	check(_list().has("  Alpha"), "an opened world stays open while the page lives")
	page._rows.turned.emit(_entry("2.0 menu spot"), false)
	await _frames()
	check(not _list().has("  Alpha") and _chosen() == "_autosave3.zip" and _card("2.0 menu spot").button_pressed, "closed, it means its newest save again", _chosen())
	page._show_save(theirs.path_join("Alpha.zip"))
	await _frames()
	check(_chosen() == "Alpha.zip" and _list().has("  Alpha"), "asked for by name, a save in a closed world opens it", _chosen())
	page._rows.turned.emit(_entry("2.0 menu spot"), false)
	await _press(_card("Autosave 1 of 2.0 menu spot"))
	check(_chosen() == "_autosave1.zip" and str(page._chosen["source"]) == "zenith" and _button("Play", page._side) != null, "a world with one save just says Play", _words(page._side))
	await _press(_card("Autosave 4"))
	check(_entry("Autosave 4")["about"].begins_with("2 saves") and not _words(page._side).contains("Autosave 4 of"), "autosaves of a world that nobody named", _words(page._side))


func _keyboard() -> void:
	_card("Beta").grab_focus()
	await _key(KEY_UP)
	check(_focus() == "2.0 menu spot" and _chosen() == "_autosave4.zip", "the arrows go through the worlds, and choose nothing", [_focus(), _chosen()])
	await _key(KEY_RIGHT)
	check(_list().has("  Alpha") and _focus() == "2.0 menu spot" and _chosen() == "_autosave4.zip", "Right opens one", [_focus(), _chosen()])
	for i in 4:
		await _key(KEY_DOWN)
	check(_focus() == "Alpha", "its saves are next", _focus())
	await _key(KEY_ENTER)
	check(_chosen() == "Alpha.zip" and _focus() == "Alpha", "Enter chooses one", _chosen())
	await _key(KEY_LEFT)
	check(_focus() == "2.0 menu spot" and page._rows.entries[page._rows._number_of(root.gui_get_focus_owner())]["kind"] == "world" and _chosen() == "Alpha.zip", "Left goes to its world", _focus())
	await _key(KEY_LEFT)
	check(not _list().has("  Alpha") and _focus() == "2.0 menu spot" and _chosen() == "_autosave3.zip", "and closes it", [_list(), _chosen()])
	await _key(KEY_ENTER)
	check(_list().has("  Alpha"), "Enter on the chosen world opens it")
	await _key(KEY_ENTER)
	check(not _list().has("  Alpha") and root.gui_get_focus_owner().has_focus(true), "and closes it, and the ring stays")
	await _key(KEY_END)
	check(_focus() == "Broken", "End", _focus())
	await _key(KEY_HOME)
	check(_focus() == "Delta" and page._rows.scroll_vertical == 0, "Home, with the heading over it", [_focus(), page._rows.scroll_vertical])
	await _key(KEY_PAGEDOWN)
	check(_focus() != "Delta", "Page Down", _focus())


func _search(text: String) -> void:
	page._search.text = text
	page._search.text_changed.emit(text)
	await _frames()


func _searching() -> void:
	page._choose(_entry("Delta")["save"])
	await _search("alph")
	check(_list() == ["# Factorio's saves (loaded as a copy)", "2.0 menu spot", "  Alpha"] and _chosen() == "Alpha.zip", "a save's name opens its world, and it is the chosen one", [_list(), _chosen()])
	page._rows.turned.emit(_entry("2.0 menu spot"), false)
	await _frames()
	check(_list() == ["# Factorio's saves (loaded as a copy)", "2.0 menu spot"] and _chosen() == "_autosave3.zip", "it can still be closed", [_list(), _chosen()])
	await _search("MENU")
	check(_list() == ["# Zenith's saves", "Autosave 1 of 2.0 menu spot", "# Factorio's saves (loaded as a copy)", "2.0 menu spot"], "a world's own name finds it closed", _list())
	await _search("no such")
	check(page._none.visible and _words(page._none).contains("No world has that in its name") and page._side._save.is_empty(), "nothing found")
	await _search("")
	check(_list().size() == 10 and not page._none.visible, "and all are back", _list())
	page._set_filter("zenith")
	check(_list() == ["Delta", "Autosave 1 of 2.0 menu spot"], "one folder alone", _list())
	page._set_filter("")


## A Zenith that plays Factorio's saves as they are: one list, and a world is one card wherever its saves lie.
func _one_list() -> void:
	page._show_save(theirs.path_join("Alpha.zip"))
	InPlace.on = true
	main.installs.select(_zenith(OLD))
	await _again()
	check(page.subtitle.contains("in Zenith"), "with the switch on, an older version still has two groups", page.subtitle)
	main.open_page("versions")
	main.installs.select(_zenith(NEW))
	main.open_page("worlds")
	await _until_read()
	check(_chosen() == "Alpha.zip", "with another version the chosen save stays", _chosen())
	check(_list() == ["Delta", "2.0 menu spot", "  Autosave 3", "  Autosave 1", "  2.0 menu spot", "  Autosave 1", "  Alpha", "Beta", "Autosave 4", "Plain", "Plain 2", "Broken"], "one list, and a mixed world is one card", _list())
	check(page.subtitle == "7 worlds", "counted once", page.subtitle)
	var about: Array = page._rows.entries.filter(func(e: Dictionary) -> bool: return e["kind"] == "save").map(func(e: Dictionary) -> String: return e["place"])
	check(about == ["in Factorio's folder", "in Zenith's folder", "in Factorio's folder", "in Factorio's folder", "in Factorio's folder"], "each of its saves says where it lies", about)
	check(_words(page._side).contains("In Factorio's folder") and _button("Play Alpha", page._side) != null, "and so does the side", _words(page._side))
	await _press(_card("Beta"))
	check(not _words(page._side).contains("folder\n") or not _words(page._side).contains("In Factorio's"), "a world in one place doesn't", _words(page._side))
	check(main.saves.list().all(func(s: Dictionary) -> bool: return s["in_place"] == (s["source"] == "factorio" and InPlace.plays(main, s["path"], main.installs.current()))), "the list says of each save what in_place.gd says")
	var size := root.size
	root.size = main.SMALLEST
	await _frames(12)
	for c: Control in page._rows.cards():
		if page._rows.entries[page._rows._number_of(c)]["kind"] == "save":
			var under: Label = c.under
			check(under.get_theme_font("font").get_string_size(under.text, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x <= under.size.x + 1.0 and page._rows._high["placed"] < 66.0 and under.get_global_rect().end.x <= c.get_global_rect().end.x and under.get_global_rect().end.y <= c.get_global_rect().end.y, "where it lies is whole in the smallest window", [under.text, under.get_line_count(), c.size])
	root.size = size
	await _frames(12)
	for line: String in ["Yesterday 23:59, 104.5 MB, in Factorio's folder", "Yesterday 23:59, 104.5 MB, " + Worlds.short_place({"source": "factorio", "under": "Quite ordinary saves"})]:
		var wide: float = page.get_theme_default_font().get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x
		check(wide <= 290.0, "the longest place there is has room there: %s" % line, wide)
	page._set_filter("zenith")
	check(_list() == ["Delta", "Autosave 1 of 2.0 menu spot"], "the filter goes by where a save lies: of the mixed world only what is there", _list())
	page._set_filter("factorio")
	check(_list()[0] == "2.0 menu spot" and _entry("2.0 menu spot")["about"].begins_with("4 saves"), "under both", _list())
	page._set_filter("")
	page._show_save(mine.path_join("_autosave1.zip"))
	main.installs.select(_zenith(OLD))
	await _again()
	check(_chosen() == "_autosave1.zip" and page._chosen["source"] == "zenith" and page.subtitle == "2 worlds in Zenith, 6 in Factorio", "and back, with the same save", [_chosen(), page.subtitle])
	main.installs.select(_zenith(NEW))
	await _again()
	check(_chosen() == "_autosave1.zip" and page._chosen["source"] == "zenith", "again", _chosen())
	# Zenith's own folder is a link to Factorio's: each file is there once, and is Factorio's.
	check(main.saves.list().size() == 12, "each file is one save", main.saves.list().size())
	DirAccess.rename_absolute(mine, mine + " aside")
	if OS.get_name() == "Windows":
		OS.execute("cmd.exe", ["/c", "mklink", "/J", mine.replace("/", "\\"), theirs.replace("/", "\\")])
	else:
		DirAccess.open(mine.get_base_dir()).create_link(theirs, mine)
	check(FileAccess.file_exists(mine.path_join("Alpha.zip")), "(the link is there)")
	var once: Array = main.saves.list()
	check(once.size() == 10 and once.all(func(s: Dictionary) -> bool: return s["source"] == "factorio"), "also when one folder has two names", once.size())
	DirAccess.remove_absolute(mine)  # only the link
	DirAccess.rename_absolute(mine + " aside", mine)
	check(DirAccess.get_files_at(theirs).size() == 9 and main.saves.list().size() == 12, "(and all is as before)")


## Until Zenith's file was looked at.
func _noted() -> void:
	var until := Time.get_ticks_msec() + 5000
	await _frames()
	while page._side._asking and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()


func _facts() -> void:
	var id := str(Worlds.look_into(theirs.path_join("Alpha.zip"))[0])
	page._show_save(theirs.path_join("Alpha.zip"))
	_file(Facts.file_of(id), JSON.stringify({"format": 1, "id": id, "ticks": 60 * 3600 * 41, "planets": ["nauvis", "[b]vulcanus[/b]"], "rockets": 12, "written": 1790000000,
		"mods": [{"name": "flib", "version": "0.16.2"}]}))
	page._reload()
	await _noted()
	var side := _words(page._side)
	check(side.contains("This world") and side.contains("As last played on 21 Sep 2026") and side.contains("Time played\n41 h") and side.contains("Rockets launched\n12"), "what Zenith noted of the world, and when", side)
	check(side.contains("Nauvis, [b]vulcanus[/b]") and page._side.find_children("*", "RichTextLabel", true, false).is_empty(), "names as plain text")
	check(page._side.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.tooltip_text == "flib 0.16.2"), "and the mods under the mouse")
	await _press(_card("Autosave 3"))
	check(_words(page._side).contains("41 h"), "they are the world's, whichever save is chosen")
	await _press(_card("Beta"))
	side = _words(page._side)
	check(not side.contains("As last played") and not side.contains("This world"), "a world nothing is noted of has no such part, and no hint of it", side)
	page._show_save(theirs.path_join("Alpha.zip"))
	await _noted()
	for written: Variant in [null, 0, "x", 1000, Time.get_unix_time_from_system() + 86400.0 * 400]:
		_file(Facts.file_of(id), JSON.stringify({"format": 1, "id": id, "ticks": 60 * 3600 * 50, "written": written}))
		page._reload()
		await _noted()
		side = _words(page._side)
		check(side.contains("50 h") and side.contains("As last played in Zenith, date unknown") and not side.contains("As last played on") and not side.contains("As last played today"), "read again each time the page looks; written %s is no date" % written, side)
	page._show_side()
	check(_words(page._side).contains("50 h"), "what is known is there at once")
	var before := root.size
	root.size = main.SMALLEST
	_file(Facts.file_of(id), JSON.stringify({"format": 1, "id": id, "ticks": 60 * 3600 * 50, "zenith_seconds": 9000, "planets": ["nauvis", "vulcanus", "gleba", "fulgora", "aquilo"], "platforms": 4,
		"rockets": 1200, "research": {"done": 142, "total": 197}, "mods": [], "written": 1790000000}))
	page._reload()
	await _noted()
	await _frames(12)
	var last := page._side.find_children("*", "Button", true, false)[-1] as Control
	var in_it: Rect2 = page._side.get_global_rect()
	check(in_it.end.y <= main._body.get_global_rect().end.y + 0.5 and last.get_global_rect().end.y <= in_it.end.y + 0.5 and page._side._scroll.size.y >= page._side.PICTURE_LOW, "with all of it the buttons are whole in the smallest window", [last.get_global_rect(), in_it])
	root.size = before
	DirAccess.remove_absolute(Facts.file_of(id))
	await _frames()


func _settled() -> void:
	var until := Time.get_ticks_msec() + 5000
	await _frames()
	while page._progress._looking and Time.get_ticks_msec() < until:
		await process_frame
	await _noted()


## How far a world is, on its card and beside it.
func _science() -> void:
	var id := str(Worlds.look_into(theirs.path_join("Beta.zip"))[0])
	_file(Facts.file_of(id), JSON.stringify({"format": 1, "id": id, "ticks": 60 * 3600 * 41, "written": 1790000000, "science": {
		"done": ["automation-science-pack", "metallurgic-science-pack", "a-mods-pack"],
		"all": ["automation-science-pack", "logistic-science-pack", "metallurgic-science-pack", "a-mods-pack", "../../info"]}}))
	page._show_save(theirs.path_join("Beta.zip"))
	page._reload()
	await _settled()
	var card := _card("Beta")
	check(card._packs != null and card._packs._packs.map(func(p: Dictionary) -> String: return p["name"]) == ["Automation science pack", "Metallurgic science pack"], "a card shows the science packs its world has got to", card._packs)
	check(_entry("Beta")["about"].ends_with(", 41 h played"), "and how long it was played", _entry("Beta")["about"])
	check(_card("Alpha") == null or _card("Alpha")._packs == null, "a world nothing is noted of shows none")
	var rows: Array = page._side.find_children("*", "Control", true, false).filter(func(c: Node) -> bool: return c.get_script() == Side.PackRow)
	check(rows.size() == 1 and rows[0]._packs.map(func(p: Dictionary) -> bool: return p["done"]) == [true, false, true], "beside it are all that have a picture", rows)
	check(rows[0]._get_tooltip(Vector2(25, 5)) == "Logistic science pack, not used yet", "each with its name", rows[0]._get_tooltip(Vector2(25, 5)))
	check(_words(page._side).contains("Science packs\n3 of 5"), "and they are counted, a mod's too", _words(page._side))
	var before := root.size
	root.size = main.SMALLEST
	await _frames(12)
	card = _card("Beta")
	check(not card._packs.visible or card._packs.position.x >= card._words.position.x + card.WORDS - 1.0, "in the smallest window the name keeps its room", [card.size, card._packs.position])
	root.size = before
	DirAccess.remove_absolute(Facts.file_of(id))
	await _frames()
	page._reload()
	await _settled()
	check(_card("Beta")._packs == null and not _entry("Beta")["about"].contains("played"), "without Zenith's note it is as before")


## Folders the player added: only read, played as a copy, and the tab is there only with one.
func _custom() -> void:
	var dir := scratch.path_join("elsewhere/My saves")
	var tab: Button = page._filters["custom"]
	check(not tab.visible, "without a folder there is no Custom tab")
	_make([_one(dir.path_join("Friend.zip"), "friend", 90000), _one(dir.path_join("Deep/Old friend.zip"), "friend", 95000), _one(dir.path_join("No save.zip"), "", 1000)])
	for bad: Array in [[dir + " gone", "isn't there"], [theirs, "already"], [mine, "already"], ["C:/" if OS.get_name() == "Windows" else "/", "whole drive"]]:
		check(main.saves.add_folder(bad[0]).contains(bad[1]), "%s can't be added" % bad[0], main.saves.add_folder(bad[0]))
	var was := _state(dir)
	page._forms.add_folder(dir)
	await _until_read()
	await _settled()
	check(tab.visible and tab.button_pressed and _list().has("Friend"), "with one it is, and shows its saves", _list())
	check(not _list().any(func(t: String) -> bool: return t.contains("No save")), "a zip that is no save isn't there", _list())
	check(main.saves.add_folder(dir.path_join("Deep")).contains("already"), "a folder in it is there too")
	page._show_save(dir.path_join("Friend.zip"))
	await _settled()
	check(_words(page._side).contains("Zenith plays a copy") and _button("Delete", page._side) == null and _button("Rename", page._side) == null, "it is played as a copy and not changed", _words(page._side))
	for no: String in [await main.saves.rename(dir.path_join("Friend.zip"), "X"), main.saves.trash(dir.path_join("Friend.zip")), await main.saves.duplicate(dir.path_join("Friend.zip"))]:
		check(no.contains("folder you added"), "nor by anything else", no)
	check(main.saves.latest().get("source") != "custom", "Continue never takes one")
	var copy: String = await main.saves.bring_in(dir.path_join("Friend.zip"))
	check(Installs.is_under(copy, mine) and _state(dir) == was, "the copy is among Zenith's, and the folder is as it was", copy)
	DirAccess.remove_absolute(copy)
	DirAccess.rename_absolute(dir, dir + " aside")
	await _again()
	check(tab.visible and not _all_paths().any(func(p: String) -> bool: return p.begins_with(dir)), "on a drive that is away it stays on the list")
	DirAccess.rename_absolute(dir + " aside", dir)
	page._set_filter("custom")
	main.saves.forget_folder(dir)
	await _again()
	await _settled()
	check(not tab.visible and page._filter == "" and not _list().has("Friend") and _state(dir) == was, "taken off the list the tab goes, and the saves stay", _list())


func _all_paths() -> Array:
	return page._all.map(func(s: Dictionary) -> String: return s["path"])


## Zenith moves saves while the page is open.
func _moved() -> void:
	page._show_save(mine.path_join("Delta.zip"))
	check(_list().count("Delta") == 1, "(one Delta)")
	var to := theirs.path_join("Zenith/Delta.zip")
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	DirAccess.copy_absolute(mine.path_join("Delta.zip"), to)  # both are there for a moment
	OS.execute(Args.value("--python="), ["-c", "import os,sys; s=os.stat(sys.argv[1]); os.utime(sys.argv[2],(s.st_atime,s.st_mtime))", mine.path_join("Delta.zip"), to])
	var seen: Array = []
	main.saves.changed.emit()
	for i in 60:
		seen.append(_list().count("Delta"))
		await process_frame
	check(seen.max() == 1 and _entry("Delta")["about"].begins_with("2 saves"), "a world that is being moved is never there twice", seen)
	DirAccess.remove_absolute(mine.path_join("Delta.zip"))
	main.saves.changed.emit()
	for i in 30:
		seen.append(_list().count("Delta"))
		await process_frame
	check(seen.max() == 1 and seen.min() == 1 and _entry("Delta")["save"]["path"] == to, "nor gone", seen)
	check(_chosen() == "Zenith/Delta.zip", "and the chosen save is chosen where it is now", _chosen())
	# Moved, and nobody has said so yet.
	DirAccess.rename_absolute(to, theirs.path_join("Delta.zip"))
	lines.clear()
	for what: String in ["play", "back up", "duplicate", "rename", "delete", "backups"]:
		page._chosen = page._chosen.merged({"path": to}, true)
		page._all = [page._chosen]
		page._do(what)
		await _until_read()
		check(not main.dialog_open() and lines.is_empty() and _words(main._toasts).contains("isn't there any more"), "%s for a save that is gone: a plain sentence" % what, _words(main._toasts))
		check(_chosen() == "Delta.zip", "and a fresh list", _chosen())
		for t in main._toasts.get_children():
			t.free()
	var old := _entry("Beta")
	DirAccess.rename_absolute(theirs.path_join("Beta.zip"), theirs.path_join("Beta 2.zip"))
	page._press(old)
	await _until_read()
	check(_list().has("Beta 2") and not _list().has("Beta"), "one that is gone when it is chosen", _list())
	DirAccess.rename_absolute(theirs.path_join("Beta 2.zip"), theirs.path_join("Beta.zip"))
	await _again()


func _written() -> void:
	var size := _list().size()
	_make([_one(theirs.path_join("Growing.zip"), "g", 0).merged({"cut": 0.7})])
	await _again()
	check(_list().size() == size and not _list().has("Growing"), "a save that is being written isn't shown", _list())
	_make([_one(theirs.path_join("Growing.zip"), "g", 0)])
	var until := Time.get_ticks_msec() + 8000
	while not _list().has("Growing") and Time.get_ticks_msec() < until:
		await process_frame
	check(_list().has("Growing") and _entry("Growing")["save"]["mark"] != "", "until it is whole: then it comes by itself", _list())
	DirAccess.remove_absolute(theirs.path_join("Growing.zip"))
	await _again()


## Factorio writes over its autosave, now of another world, while the page is open.
func _overwritten() -> void:
	var path := theirs.path_join("_autosave3.zip")
	var kept := FileAccess.get_file_as_bytes(path)
	var world := str(_entry("2.0 menu spot")["save"]["world"])
	for what: String in ["play", "back up"]:
		_make([_one(path, "a", 200000)])
		await _again()
		page._show_save(path)
		await _frames()
		lines.clear()
		var backups := _state(main.saves.backups_dir())
		_make([_one(path, "another world", 100, false, 900)])
		page._do(what)
		await _until_read()
		check(lines.is_empty() and not main.game.preparing and _state(main.saves.backups_dir()) == backups, "%s: another world has the name by now, so nothing is done" % what, lines)
		check(_words(main._toasts).contains("has changed since"), "and it says so", _words(main._toasts))
		check(_chosen() == "_autosave3.zip" and str(page._chosen["world"]) != world, "the list is new, with the same save chosen, of the world it is of now", [_chosen(), _list()])
		for t in main._toasts.get_children():
			t.free()
	# Changed while a question is open: one of Zenith's own.
	var own := mine.path_join("Asked.zip")
	for what: String in ["rename", "delete", "duplicate"]:
		_make([_one(own, "asked", 90000)])
		await _again()
		page._show_save(own)
		await _frames()
		if what == "duplicate":
			_make([_one(own, "asked", 50, false, 700)])
		page._do(what)
		await _frames()
		if what != "duplicate":
			check(main.dialog_open(), "(%s asks)" % what)
			_make([_one(own, "asked", 50, false, 700)])
			if what == "rename":
				(_dialog().find_children("*", "LineEdit", true, false)[0] as LineEdit).text = "Other name"
			_button("Rename" if what == "rename" else "Delete", _dialog()).pressed.emit()
		var before := _state(mine)
		await _until_read()
		check(before == _state(mine) and before.has("Asked.zip") and not before.has("Other name.zip") and not before.has("Asked copy.zip") and _words(main._toasts).contains("has changed since"), "%s: changed meanwhile, so it is left alone" % what, before.keys())
		for t in main._toasts.get_children():
			t.free()
	DirAccess.remove_absolute(own)
	# The world was chosen, not the save: the world stays chosen, and the window's return is enough to notice.
	_make([_one(path, "a", 200000)])
	await _again()
	await _press(_card("Beta"))
	await _press(_card("2.0 menu spot"))
	check(_chosen() == "_autosave3.zip", "(the world means its newest save)", _chosen())
	_make([_one(path, "another world", 100, false, 900)])
	root.focus_entered.emit()
	await _until_read()
	check(str(page._chosen["world"]) == world and _chosen() != "_autosave3.zip", "back in the window the page has looked again, and the chosen world is still that one", _chosen())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(kept)
	f.close()
	_make([_one(path, "a", 200000)])
	await _again()
	# A search that nothing has.
	await _press(_card("Beta"))
	for text: String in ["2", "2.", "2.x", "2.xy"]:
		await _search(text)
	check(page._chosen.is_empty(), "(nothing is found)")
	await _search("")
	check(_chosen() == "Beta.zip", "a search without a hit doesn't cost the choice", _chosen())


## The last save goes while the keyboard is on it.
func _nothing_left() -> void:
	DirAccess.rename_absolute(theirs, theirs + " aside")
	DirAccess.rename_absolute(mine, mine + " aside")
	_make([_one(mine.path_join("Only.zip"), "o", 5000)])
	for on: String in ["its card", "a button beside it"]:
		_make([_one(mine.path_join("Only.zip"), "o", 5000)])
		await _again()
		(_card("Only") if on == "its card" else _button("Back up", page._side)).grab_focus()
		DirAccess.remove_absolute(mine.path_join("Only.zip"))
		await _again()
		var to := root.gui_get_focus_owner()
		check(page._none.visible and to != null and to.is_visible_in_tree() and to in [page._new, page._search], "the last save goes with the keyboard on %s: it has a place" % on, to)
	DirAccess.remove_absolute(mine)
	DirAccess.rename_absolute(mine + " aside", mine)
	DirAccess.rename_absolute(theirs + " aside", theirs)
	await _again()


# --- every action means one save ---------------------------------------------------------------------------------------

func _state(dir: String) -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray():
		out[f] = FileAccess.get_md5(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray():
		for f: String in _state(dir.path_join(d)):
			out[d.path_join(f)] = _state(dir.path_join(d))[f]
	return out


func _dialog() -> Node:
	return (main._dialogs as Node).get_child(-1) if main.dialog_open() else null


func _actions() -> void:
	_make([_one(mine.path_join("Gamma.zip"), "x", 9000), _one(mine.path_join("Gamma old.zip"), "x", 9100), _one(mine.path_join("_autosave2.zip"), "x", 8000), _one(mine.path_join("_autosave3.zip"), "x", 9200)])
	await _again()
	var before := _state(theirs)
	var all := _state(mine)
	page._show_save(mine.path_join("_autosave3.zip"))
	await _frames()
	lines.clear()
	await _press(_button("Play Autosave 3", page._side))
	main.game._pid = -1
	main.game.changed.emit()
	await _until_read()
	check(lines.size() == 1 and (lines[0] as Array).has("--menu-launch=" + mine.path_join("_autosave3.zip")), "Play starts the chosen save", lines)
	check(_words(page._side).contains("Played from here\nToday"), "and when it was started from here is said then", _words(page._side))
	await _press(_button("Back up", page._side))
	var until := Time.get_ticks_msec() + 5000
	while page._copying and Time.get_ticks_msec() < until:
		await process_frame
	var backups := _state(main.saves.backups_dir())
	check(backups.size() == 1 and backups.values()[0] == all["_autosave3.zip"], "Back up copies that one", backups)
	await _press(_button("Backups", page._side))
	check(_words(_dialog()).contains("Backups of Autosave 3 of Gamma") and _words(_dialog()).contains("Of this save"), "its backups are named after it", _words(_dialog()))
	main.close_dialog()
	await _frames()
	page._copied = -10000
	await _press(_button("Duplicate", page._side))
	while page._copying and Time.get_ticks_msec() < until + 5000:
		await process_frame
	await _until_read()
	var made: Array = _state(mine).keys().filter(func(f: String) -> bool: return not all.has(f))
	check(made.size() == 1 and _state(mine)[made[0]] == all["_autosave3.zip"] and _chosen() == "_autosave3.zip", "Duplicate copies that one, and it stays chosen", [made, _chosen()])
	check(_entry("Gamma" if _list().has("Gamma") else str(made[0]).get_basename())["about"].begins_with("5 saves"), "the copy is in the same world", _list())
	DirAccess.remove_absolute(mine.path_join(made[0]))
	await _again()
	page._show_save(mine.path_join("Gamma old.zip"))
	await _frames()
	_button("Rename", page._side).pressed.emit()
	await _frames()
	check(_words(_dialog()).contains("Rename Gamma old") and not _words(_dialog()).contains("world"), "renaming names the save", _words(_dialog()))
	(_dialog().find_children("*", "LineEdit", true, false)[0] as LineEdit).text = "Gamma new"
	_button("Rename", _dialog()).pressed.emit()
	await process_frame
	check(_chosen() == "Gamma new.zip" and not main.worlds._reading, "a renamed save is there at once: it needn't be read again", _chosen())
	await _until_read()
	var now := _state(mine)
	check(now.has("Gamma new.zip") and not now.has("Gamma old.zip") and now["Gamma new.zip"] == all["Gamma old.zip"] and now.size() == all.size(), "and renames that one", now.keys())
	check(_chosen() == "Gamma new.zip", "which stays chosen", _chosen())
	page._show_save(mine.path_join("Gamma.zip"))
	await _frames()
	var index: int = page._index
	_button("Delete", page._side).pressed.emit()
	await _frames()
	var says := _words(_dialog())
	check(says.contains("Delete Gamma?") and (says.contains("This one save, from today") or says.contains("This one save, from yesterday")), "deleting names the save and its date", says)
	check(says.contains("The other 3 saves of this world stay."), "and says that the others stay", says)
	_button("Delete", _dialog()).pressed.emit()
	await _until_read()
	now = _state(mine)
	check(not now.has("Gamma.zip") and now.size() == all.size() - 1, "and that one is gone, no other", now.keys())
	check(str(page._chosen["world"]) == str(_entry("Gamma new")["save"]["world"]) and page._index == index, "the next of its world is the chosen one", _chosen())
	# Another folder has the same world: the next one is still one of this folder.
	page._show_save(mine.path_join("_autosave1.zip"))
	DirAccess.rename_absolute(mine.path_join("_autosave1.zip"), scratch.path_join("aside.zip"))
	await _again()
	check(str(page._chosen["world"]) == str(_entry("2.0 menu spot")["save"]["world"]) and page._chosen["source"] == "factorio", "the last of its world in one folder: the world goes on in the other", _chosen())
	DirAccess.rename_absolute(scratch.path_join("aside.zip"), mine.path_join("_autosave1.zip"))
	# One of Factorio's, in both forms.
	page._show_save(theirs.path_join("Alpha.zip"))
	await _again()
	lines.clear()
	await _press(_button("Play Alpha", page._side))
	main.game._pid = -1
	check(lines.size() == 1 and (lines[0] as Array).has(InPlace.play_options(theirs.path_join("Alpha.zip"))[0]) and not (lines[0] as Array).any(func(a: String) -> bool: return a.begins_with("--menu-launch=")), "one of Factorio's is played itself", lines)
	InPlace.on = false
	await _again()
	check(_chosen() == "Alpha.zip" and _button("Delete", page._side) == null and _button("Rename", page._side) == null and _button("Duplicate", page._side) == null, "where copies are played nothing that would change it is offered", _words(page._side))
	lines.clear()
	var gone := _state(mine)
	await _press(_button("Play a copy of Alpha", page._side))
	until = Time.get_ticks_msec() + 5000
	while lines.is_empty() and Time.get_ticks_msec() < until:
		await process_frame
	main.game._pid = -1
	main.game.changed.emit()
	await _until_read()
	check(lines.size() == 1 and (lines[0] as Array).has("--menu-launch=" + mine.path_join("Alpha.zip")) and _state(mine).get("Alpha.zip") == before["Alpha.zip"] and _state(mine).size() == gone.size() + 1, "and a copy of the very save that was chosen is played", lines)
	check(_chosen() == "Alpha.zip" and page._chosen["source"] == "factorio" and _list().count("2.0 menu spot") == 1, "which stays chosen, and the copy is among Zenith's", _list())
	DirAccess.remove_absolute(mine.path_join("Alpha.zip"))
	InPlace.on = true
	await _again()
	check(_state(theirs) == before, "and nothing of Factorio's changed")


## The home page has different worlds, not three saves of one.
func _waiting(done: Callable) -> void:
	var until := Time.get_ticks_msec() + 30000  # (only so that a hang ends)
	while not done.call() and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()


## Backups are removed one by one, or the older ones by a limit: only those known to be the launcher's or Zenith's, and never
## the copy from before Zenith first wrote to a save.
func _backups() -> void:
	var saves: Object = main.saves
	var dir: String = saves.backups_dir()
	var aside := dir + " aside"
	DirAccess.rename_absolute(dir, aside)
	var names := func() -> Array:
		var out := Array(DirAccess.get_files_at(dir)).filter(func(f: String) -> bool: return f.ends_with(".zip"))
		out.sort()
		return out
	var some: Array = []
	for d in range(1, 7):
		some.append(_one(dir.path_join("Base 2026-01-0%d 10-00.zip" % d), "base", 900000 - d * 1000))
	some += [_one(dir.path_join("_autosave1 2026-01-01 10-00.zip"), "base", 1000), _one(dir.path_join("_autosave1 2026-01-02 10-00.zip"), "another", 900),
		_one(dir.path_join("Base 2025-12-30 10-00.zip"), "base", 950000), _one(dir.path_join("Base 2025-12-31 10-00.zip"), "base", 940000), _one(dir.path_join("Mine alone.zip"), "base", 5)]
	_make(some)
	var all: Array = names.call()
	var noted := {}
	for f: String in all:
		if not f.contains("2025-12-30") and not f.contains("2026-01-01 10-00") or f.begins_with("_auto"):
			noted[f] = {"is": Saves._stamp(dir.path_join(f)), "of": Saves._key(mine.path_join("_autosave1.zip" if f.begins_with("_auto") else "Base.zip")), "at": 0}
	main.config.set_value("worlds", "backups", noted)
	# Zenith's: the first one, from before it wrote to the save; "2025-12-30" is one that nobody knows (a save it rescued).
	_file(dir.path_join("zenith-backups.json"), JSON.stringify({"made": {"Base 2026-01-01 10-00.zip": {"first": true, "size": FileAccess.get_size(dir.path_join("Base 2026-01-01 10-00.zip"))}}}))
	check(saves.keep_backups() == 0 and await saves.thin_backups() == 0 and names.call() == all, "without a limit all are kept")
	var over: Array = (await saves.over_limit(3)).map(func(p: String) -> String: return p.get_file())
	check(over == ["Base 2026-01-03 10-00.zip", "Base 2026-01-02 10-00.zip", "Base 2025-12-31 10-00.zip"], "over three: the older ones, without Zenith's first, one that nobody knows, and other worlds' of that name", over)
	_file(dir.path_join("zenith-backups.json"), "{")
	check((await saves.over_limit(3)).is_empty(), "when Zenith's notes can't be read nothing is too many")
	_file(dir.path_join("zenith-backups.json"), JSON.stringify({"made": {"Base 2026-01-01 10-00.zip": {"first": true}}}))
	# In the window.
	_make([_one(mine.path_join("Base.zip"), "base", 50)])
	await _again()
	page._forms.show_backups({"path": mine.path_join("Base.zip"), "title": "Base"})  # (the save they are noted of)
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Backups of Base"))
	check(_words(_dialog()).contains("All of them together take"), "the room they take is said", _words(_dialog()))
	check(_words(_dialog()).contains("Autosave 1") and not _words(_dialog()).contains("_autosave"), "an autosave's backup has the name the list of worlds gives it", _words(_dialog()))
	check(_words(_dialog()).contains("Autosave 1 of Base") and _words(_dialog()).count("Autosave 1 of") == 1, "with the world it is of, where that one is in the list", _words(_dialog()))
	var first := _dialog().find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.accessibility_name.begins_with("Remove the backup of Base from"))
	check(first.size() == 8, "each can be removed", first.size())
	(first[0] as Button).pressed.emit()
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Remove this backup?"))
	main.close_dialog()
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Backups of Base"))
	check(names.call() == all, "not without a yes")
	((_dialog().find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.accessibility_name.begins_with("Remove the backup of Base from")))[0] as Button).pressed.emit()
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Remove this backup?"))
	_button("Remove", _dialog()).pressed.emit()
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Backups of Base"))
	all.erase("Base 2026-01-06 10-00.zip")
	check(names.call() == all, "with it that one goes", names.call())
	var keep := _dialog().find_children("*", "OptionButton", true, false)[0] as OptionButton
	keep.item_selected.emit(keep.get_item_index(3))
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("2 older backups go"))
	check(saves.keep_backups() == 0 and names.call() == all, "a limit asks first, and says how many", _words(_dialog()))
	_button("Keep 3", _dialog()).pressed.emit()
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Backups of Base"))
	for f: String in ["Base 2026-01-02 10-00.zip", "Base 2025-12-31 10-00.zip"]:
		all.erase(f)
	check(saves.keep_backups() == 3 and names.call() == all, "then they go", names.call())
	check((_dialog().find_children("*", "OptionButton", true, false)[0] as OptionButton).get_selected_id() == 3, "and the list shows the limit")
	main.close_dialog()
	await _frames()
	page._forms.show_backups({"path": "x/Base.zip", "title": "A base with a name that goes on and on ".repeat(5)})
	await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("A base with a name"))
	var box := _dialog().get_child(0).get_child(0) as Control
	check(box.size.x <= 720.0, "a long name goes on in the next line and doesn't widen the question", box.size)
	main.close_dialog()
	await _frames()
	# By itself: after a new backup, and when Zenith has closed, not while it runs.
	_make([_one(mine.path_join("Base.zip"), "base", 50)])
	check(await saves.backup(mine.path_join("Base.zip")) == "" and names.call().size() == all.size() and not names.call().has("Base 2026-01-03 10-00.zip"), "a new backup takes the place of the oldest", names.call())
	saves.set_keep_backups(1)
	main.game._pid = OS.get_process_id()
	check(await saves.thin_backups() == 0 and (await saves.remove_backup(dir.path_join(names.call()[0]))).contains("Close Zenith"), "nothing goes while Zenith runs")
	main.game._pid = -1
	main.game.ended.emit(0)
	await _waiting(func() -> bool: return not names.call().has("Base 2026-01-05 10-00.zip"))
	check(not names.call().has("Base 2026-01-05 10-00.zip") and names.call().has("Base 2026-01-01 10-00.zip") and names.call().has("Base 2025-12-30 10-00.zip") and names.call().has("Mine alone.zip"), "once it has closed they do, the first and the unknown stay", names.call())
	check(await saves.remove_backup(dir.path_join("Mine alone.zip")) != "" and FileAccess.file_exists(dir.path_join("Mine alone.zip")), "what isn't in the list isn't removed")
	await _backups_in_order(dir, names)
	await _without_a_bin(dir, names)
	saves.set_keep_backups(0)
	DirAccess.remove_absolute(mine.path_join("Base.zip"))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	DirAccess.rename_absolute(aside, dir)
	await _again()


func _clear(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	main.config.set_value("worlds", "backups", {})


## Notes of the launcher for these backups: {file: [the save it is of, when]}.
func _note_backups(dir: String, of: Dictionary) -> void:
	var out := {}
	for f: String in of:
		out[f] = {"is": Saves._stamp(dir.path_join(f)), "of": Saves._key(of[f][0]), "at": of[f][1]}
	main.config.set_value("worlds", "backups", out)


func _backups_in_order(dir: String, names: Callable) -> void:
	var saves: Object = main.saves
	var base := mine.path_join("Base.zip")
	saves.set_keep_backups(0)
	_clear(dir)
	# The clock was set back: what is there is from next year.
	var next := "Base %d-01-01 10-00.zip" % (int(Time.get_date_dict_from_system()["year"]) + 1)
	var last := "Base %d-01-02 10-00.zip" % (int(Time.get_date_dict_from_system()["year"]) + 1)
	_make([_one(dir.path_join(next), "base", 50), _one(dir.path_join(last), "base", 40)])
	_note_backups(dir, {next: [base, 0], last: [base, 0]})
	saves.set_keep_backups(1)
	check(await saves.backup(base) == "" and names.call().size() == 3, "with the clock set back a new backup isn't the oldest, and none goes", names.call())
	# The one made just now is never the one to go, whatever the notes say.
	_clear(dir)
	var one := "Base 2026-01-01 10-00.zip"
	var two := "Base 2026-01-02 10-00.zip"
	_make([_one(dir.path_join(one), "base", 50), _one(dir.path_join(two), "base", 40)])
	_note_backups(dir, {one: [base, 0], two: [base, 0]})
	check((await saves.over_limit(1)) == [dir.path_join(one)] and (await saves.over_limit(1, dir.path_join(one))).is_empty(), "the one that was just made is spared")
	# Several in one minute: the higher number is the newer one, also over nine.
	_clear(dir)
	var minute: Array = ["Base 2026-01-01 10-00.zip"] + range(2, 12).map(func(n: int) -> String: return "Base 2026-01-01 10-00 (%d).zip" % n)
	_make(minute.map(func(f: String) -> Dictionary: return _one(dir.path_join(f), "base", 50)))
	var of := {}
	for f: String in minute:
		of[f] = [base, 0]
	_note_backups(dir, of)
	var rest: Array = (await saves.over_limit(2)).map(func(p: String) -> String: return p.get_file())
	check(rest.size() == 9 and not rest.has(minute[-1]) and not rest.has(minute[-2]) and rest[-1] == minute[0], "in one minute the first is the oldest", rest)
	# The same name and world in two folders.
	_clear(dir)
	var twice: Array = range(1, 5).map(func(d: int) -> String: return "Base 2026-01-0%d 10-00.zip" % d)
	_make(twice.map(func(f: String) -> Dictionary: return _one(dir.path_join(f), "base", 50)))
	_note_backups(dir, {twice[0]: [base, 0], twice[1]: [base, 0], twice[2]: [theirs.path_join("Base.zip"), 0]})
	_file(dir.path_join("zenith-backups.json"), JSON.stringify({"made": {twice[3]: {"first": false, "size": FileAccess.get_size(dir.path_join(twice[3])), "world": theirs.path_join("Base.zip") + "|x"}}}))
	check((await saves.over_limit(2)).is_empty(), "two saves of one name in two folders have a count each")
	rest = (await saves.over_limit(1)).map(func(p: String) -> String: return p.get_file())
	rest.sort()
	check(rest == [twice[0], twice[2]], "and Zenith's backups of a save count with the launcher's", rest)


## A drive without a recycle bin: nothing is deleted for good unless the player says so to that question.
func _without_a_bin(dir: String, names: Callable) -> void:
	if OS.get_name() != "Windows":
		return
	var saves: Object = main.saves
	var base := mine.path_join("Base.zip")
	_clear(dir)
	var all: Array = ["Base 2026-01-01 10-00.zip", "Base 2026-01-02 10-00.zip"]
	_make(all.map(func(f: String) -> Dictionary: return _one(dir.path_join(f), "base", 50)))
	_note_backups(dir, {all[0]: [base, 0], all[1]: [base, 0]})
	var was := _state(dir)
	Bin.none = true
	saves.set_keep_backups(1)
	check(await saves.thin_backups() == 0 and _state(dir) == was and saves.no_bin, "without a recycle bin none goes, byte for byte", names.call())
	check(await saves.remove_backup(dir.path_join(all[0])) == Bin.NONE and _state(dir) == was, "nor when it is removed by hand")
	for yes: bool in [false, true]:
		page._forms._remove_backup(saves.backups()[1])
		await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Remove this backup?"))
		_button("Remove", _dialog()).pressed.emit()
		await _waiting(func() -> bool: return main.dialog_open() and _words(_dialog()).contains("Delete it for good?"))
		check(_words(_dialog()).contains("can't be brought back") and _state(dir) == was, "it is said before it is done", _words(_dialog()))
		if yes:
			_button("Delete for good", _dialog()).pressed.emit()
			await _waiting(func() -> bool: return names.call().size() == 1)
		else:
			main.close_dialog()
			await _frames()
			check(_state(dir) == was, "without a yes it stays")
	check(names.call() == [all[1]], "with it that one is gone", names.call())
	Bin.none = false
	# Stopped between the two steps.
	var file := dir.path_join(all[1])
	var left := file + Bin.STANDS_BY + "123"
	DirAccess.rename_absolute(file, left)
	check((saves.backups() as Array).size() == 1 and names.call() == [all[1]], "a copy that stood by has its name again")
	DirAccess.copy_absolute(file, left)
	check((saves.backups() as Array).size() == 1 and not FileAccess.file_exists(left) and FileAccess.file_exists(file), "with the file there the copy goes")
	# Somebody has it open: no name back, and no end of trying.
	DirAccess.rename_absolute(file, left)
	var held := FileAccess.open(left, FileAccess.READ)
	check((saves.backups() as Array).is_empty() and FileAccess.file_exists(left), "a copy that is open can't be renamed, and the list is there all the same")
	held.close()
	check((saves.backups() as Array).size() == 1 and FileAccess.file_exists(file), "it has its name once it is closed")
	await _two_launchers(dir, file)


## Another program lists the backups at both moments in which this one needs its copy.
func _two_launchers(dir: String, file: String) -> void:
	var look := scratch.path_join("second.gd")
	_file(look, """extends SceneTree
const Bin := preload("res://scripts/core/bin.gd")
func _initialize() -> void:
	print("second: ", Bin.rescue(OS.get_cmdline_user_args()[0]))
	quit()
""")
	var bytes := FileAccess.get_file_as_bytes(file)
	var said: Array = []
	var seen: Array = []
	Bin.none = true
	Bin.between = func() -> void:
		OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"), "--log-file", scratch.path_join("second.log"), "-s", look, "--", file], said, true)
		seen.append(Array(DirAccess.get_files_at(dir)).filter(func(f: String) -> bool: return Bin.of(f) != "").size())
	var why := Bin.put(file)
	Bin.between = Callable()
	Bin.none = false
	check(said.size() == 2 and said.all(func(s: String) -> bool: return s.contains("second: false")) and seen == [1, 1], "a second launcher can't take away the copy that stands by", [said, seen])
	check(why == Bin.NONE and FileAccess.get_file_as_bytes(file) == bytes, "and on a drive without a bin the backup is still there, byte for byte", why)


func _home() -> void:
	main.saves._note("played", theirs.path_join("Alpha.zip"), 0)  # the last one was another
	main.open_page("play")
	var home: Control = main._pages["play"][0]
	var until := Time.get_ticks_msec() + 5000
	while (home._worlds_of == null or main.worlds._reading) and Time.get_ticks_msec() < until:
		await process_frame
	await _frames(10)
	var worlds: Array = [home._last["world"]] + home._others.map(func(s: Dictionary) -> String: return s["world"])
	var single := {}
	for w: String in worlds:
		single[w] = true
	check(worlds.size() >= 2 and single.size() == worlds.size(), "the home page has each world once", worlds)
	check(str(home._last["title"]) == "Autosave 3 of Gamma new", "and says which world the last autosave is of", home._last["title"])
	check(home._last["path"] == mine.path_join("_autosave3.zip"), "the one played last", home._last["path"])


# --- worlds that Zenith makes in Factorio's folder ---------------------------------------------------------------------

## What Zenith notes: the save it played last, and the worlds it made or played ({path: made}).
func _notes(last: String, worlds: Dictionary, ago: int) -> void:
	var file := Paths.zenith_user_dir().path_join("save-choices.json")
	var its := {}
	for path: String in worlds:
		its[path + "|x"] = {"path": path, "name": path.get_file().get_basename(), "made": worlds[path]}
	_file(file, JSON.stringify({"last": last, "worlds": its}))
	OS.execute(Args.value("--python="), ["-c", "import os,sys,time; os.utime(sys.argv[1],(time.time()-int(sys.argv[2]),)*2)", file, str(ago)])


## The home page after it has looked at everything.
func _stage() -> String:
	main.open_page("play")
	var home: Control = main._pages["play"][0]
	main.saves.changed.emit()
	var until := Time.get_ticks_msec() + 5000
	await _frames()
	while (home._worlds_of == null or main.worlds._reading) and Time.get_ticks_msec() < until:
		await process_frame
	await _frames(10)
	return _words(home._stage)


func _zeniths() -> void:
	DirAccess.rename_absolute(theirs, theirs + " aside")
	DirAccess.rename_absolute(mine, mine + " aside")
	main.config.set_value("worlds", "played", {})
	var made := theirs.path_join("Factory.zip")
	var copy := mine.path_join("Factory.zip")
	var copies := InPlace.copy_words
	_make([_one(made, "w1", 5000), _one(theirs.path_join("Own.zip"), "w2", 100)])
	var home: Control = main._pages["play"][0]
	for version: String in [NEW, OLD]:
		main.installs.select(_zenith(version))
		for notes: Array in [[made, {}], [made, {made: true}], ["", {made: true}], [theirs.path_join("Gone.zip"), {made: false}]]:
			_notes(notes[0], notes[1], 50)
			var says: String = await _stage()
			check(not says.contains("Your first world") and home._last.get("path") == made, "%s, Zenith notes %s: that world is gone on with" % [version, notes], [says, home._last.get("path")])
			check(home._others.is_empty(), "and Factorio's own isn't Zenith's", home._others)
			if version == NEW:
				check(_button("Continue", home) != null and not says.contains("a copy"), "it is played itself", says)
			else:
				check(_button("Play a copy", home) != null and _button("Continue", home) == null and says.contains(copies.call(main, made)), "%s plays a copy, and says so on the button and beside it" % version, says)
	_notes("", {}, 50)
	check((await _stage() as String).contains("Your first world"), "without a note of one it is the first world")

	# On the Worlds page, in the same words.
	_notes(made, {made: true}, 50)
	main.open_page("worlds")
	await _until_read()
	page._show_save(made)
	await _until_read()
	var words := _words(page._side)
	check(_button("Play a copy", page._side) != null and words.contains(copies.call(main, made)) and str(copies.call(main, made)).contains("separately"), "%s: the Worlds page says it in the same words" % OLD, words)
	var size := root.size
	root.size = main.SMALLEST
	await _frames(12)
	var name: Label = page._side._facts.find_children("*", "Label", true, false)[0]
	var seen: Rect2 = page._side._scroll.get_global_rect()
	check(name.text == "Factory" and seen.encloses(name.get_global_rect()) and _button("Back up", page._side).get_global_rect().end.y <= main._body.get_global_rect().end.y, "with all those words the save's name is still in sight in the smallest window", [name.text, name.get_global_rect(), seen])
	root.size = size
	await _frames(12)
	page._show_save(theirs.path_join("Own.zip"))
	await _until_read()
	check(not _words(page._side).contains("separately") and _button("Duplicate", page._side) == null, "and not of one of Factorio's own", _words(page._side))

	# What can be done with it.
	for version: String in [OLD, NEW]:
		main.installs.select(_zenith(version))
		page._show_save(made)
		await _again()
		words = _words(page._side)
		check(_button("Back up", page._side) != null and _button("Duplicate", page._side) != null and _button("Rename", page._side) == null and _button("Delete", page._side) == null and words.contains(Side.LEFT_OUT),
			"%s: a world made in Zenith can be backed up and duplicated where it lies, and what is left out is said" % version, words)
	page._show_save(theirs.path_join("Own.zip"))
	await _until_read()
	check(_button("Back up", page._side) != null and _button("Duplicate", page._side) == null and not _words(page._side).contains(Side.LEFT_OUT), "one of Factorio's own only backed up", _words(page._side))
	page._show_save(made)
	await _until_read()
	var before := _state(theirs)
	page._copied = -10000
	await _press(_button("Duplicate", page._side))
	var until := Time.get_ticks_msec() + 5000
	while page._copying and Time.get_ticks_msec() < until:
		await process_frame
	await _until_read()
	check(_state(theirs) == before and _state(mine) == {"Factory copy.zip": before["Factory.zip"]}, "the second save is among Zenith's, and Factorio's folder is as it was", _state(mine).keys())
	main.game._pid = OS.get_process_id()
	main.game.changed.emit()
	await _until_read()
	check(_button("Duplicate", page._side) != null and _button("Duplicate", page._side).disabled and str(await main.worlds.duplicate(page._chosen)) != "", "not while Zenith runs")
	main.game._pid = -1
	main.game.changed.emit()
	await _until_read()
	DirAccess.remove_absolute(mine.path_join("Factory copy.zip"))
	await _again()
	var play := _button("Play", page._side)
	root.focus_entered.emit()
	await _until_read()
	check(play != null and is_instance_valid(play) and play.is_inside_tree(), "back in the window with nothing new, the button that may be clicked just then is still the same")

	# Two worlds, and with the switch off two saves of one.
	_make([_one(mine.path_join("A later one.zip"), "w9", 100), _one(mine.path_join("Z earlier.zip"), "w9", 4000)])
	for notes: Array in [[2000, "A later one"], [5, "Factory"]]:
		_notes(made, {made: true}, notes[0])
		await _stage()
		check(home._last.get("name") == notes[1] and home._others.size() == 1, "the world that was played last, by what Zenith noted and what is saved", [home._last.get("name"), home._others.size()])
	InPlace.on = false
	_notes(made, {made: true}, 2000)
	await _stage()
	check(home._last.get("name") == "A later one" and home._others.size() == 1, "the same where copies are played", home._last.get("name"))
	InPlace.on = true
	for f: String in ["A later one.zip", "Z earlier.zip"]:
		DirAccess.remove_absolute(mine.path_join(f))

	# Two states of one world: what was played last counts, whatever it is called and wherever it lies.
	_make([_one(copy, "w1", 3000)])
	_notes(made, {made: true}, 50)
	await _stage()
	check(home._last.get("path") == made and home._others.is_empty(), "a copy played before is no other world, and isn't offered", [home._last.get("path"), home._others])
	_make([_one(copy, "w1", 20)])
	_notes(made, {made: true}, 2000)
	await _stage()
	check(home._last.get("path") == copy, "played on after that, it is the one", home._last.get("path"))
	_make([_one(theirs.path_join("Another name.zip"), "w1", 10)])
	var says: String = await _stage()
	check(home._last.get("path") == theirs.path_join("Another name.zip") and says.contains("Another name"), "and a state that is newer still has another name", says)
	# Pressed before anybody knows which world each is of.
	_make([_one(theirs.path_join("Newest.zip"), "w1", 2)])
	main.worlds._known = {}
	home._refresh()
	lines.clear()
	home._go_on(copy)
	until = Time.get_ticks_msec() + 5000
	while home._asked and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()
	check(lines.is_empty() and home._last.get("path") == theirs.path_join("Newest.zip") and _words(main._toasts).contains("newer save of this world"), "a press while that isn't known waits for it, and never plays the older one", [lines, home._last.get("path")])
	for t in main._toasts.get_children():
		t.free()
	main.worlds._reading = true  # it is known, but still written down, and the page doesn't show it yet
	home._go_on(copy)
	await _frames()
	var early := lines.size()
	main.worlds._reading = false
	await _frames()
	check(early == 0 and lines.is_empty() and _words(main._toasts).contains("newer save of this world"), "nor does one in the moment before the page is drawn with it", [early, lines])
	for t in main._toasts.get_children():
		t.free()

	# Zenith runs and makes a world; when it closes the page has it, from either folder.
	for dir: String in [theirs, mine]:
		for old: String in [theirs, mine]:
			for f in DirAccess.get_files_at(old):
				DirAccess.remove_absolute(old.path_join(f))
		main.config.set_value("worlds", "played", {})
		_notes("", {}, 50)
		main.game._pid = OS.get_process_id()
		main.game.changed.emit()
		says = await _stage()
		check(says.contains("The worlds you make in it are here when you close it."), "while it runs", says)
		var fresh := dir.path_join("Fresh.zip")
		_make([_one(fresh, "w3", 1)])
		_notes(fresh, {fresh: true}, 0)
		main.game._pid = -1
		main.game.changed.emit()
		until = Time.get_ticks_msec() + 5000
		while home._last.get("path") != fresh and Time.get_ticks_msec() < until:
			await process_frame
		check(home._last.get("path") == fresh and _button("Continue", home) != null, "closed: the world made in it is there", home._last)
	DirAccess.remove_absolute(Paths.zenith_user_dir().path_join("save-choices.json"))
	for dir: String in [theirs, mine]:
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)
		DirAccess.rename_absolute(dir + " aside", dir)
	main.saves.changed.emit()
	await _frames()


# --- hundreds ----------------------------------------------------------------------------------------------------------

func _hundreds() -> void:
	InPlace.on = false  # two groups, which take the longer
	var some: Array = []
	for i in 500:
		some.append(_one(theirs.path_join("Many/%s.zip" % ("_autosave%d" % i if i % 3 else "World %d of %d" % [i % 36, i])), "many %d" % (i % 36), 1000000 + i * 100, i % 2 == 0))
	_make(some)
	main.queue_free()
	await _frames()
	for round_of: String in ["first", "later", "one changed"]:
		if round_of == "one changed":
			_make([_one(theirs.path_join("Many/World 0 of 0.zip"), "many 1", 5000)])
		main = await _launcher()
		main.installs.select(_zenith(NEW))
		await _frames()
		var at := Time.get_ticks_usec()
		main.open_page("worlds")
		page = main._pages["worlds"][0]
		var opened := (Time.get_ticks_usec() - at) / 1000.0
		var worst := 0.0
		var listed := opened if page._drawn else 0.0
		while not (page._drawn and main.worlds.knows(page._raw) and not main.worlds._reading):
			var frame := Time.get_ticks_usec()
			await process_frame
			worst = maxf(worst, (Time.get_ticks_usec() - frame) / 1000.0)
			if listed == 0.0 and page._drawn:
				listed = (Time.get_ticks_usec() - at) / 1000.0
		await process_frame
		var took := (Time.get_ticks_usec() - at) / 1000.0
		print("      %s opening with %d saves: the page after %.0f ms, a list after %.0f ms, the worlds after %.0f ms, the longest frame meanwhile %.0f ms" % [round_of, page._raw.size(), opened, listed, took, worst])
		check(page._rows.entries.size() < 60 and page._rows.entries.size() >= 40, "500 saves are a few dozen cards", page._rows.entries.size())
		check(took < 15000 and worst < 500, "and the window isn't held up", [took, worst])
		if round_of != "first":
			check(page._drawn and listed < 1500, "what is known isn't read again", listed)
		if round_of == "one changed":
			check(_entry("World 0 of 0")["about"].begins_with("15 saves") or _entry("World 0 of 0")["about"].begins_with("14 saves"), "a save that changed is in its new world", _entry("World 0 of 0")["about"])
		if round_of != "one changed":
			main.queue_free()
			await _frames()
	# All of them open: only what is in sight is there.
	for w: Dictionary in page._worlds:
		page._open[w["id"]] = true
	page._fill()
	await _frames()
	var far: String = page._worlds[-2]["saves"][-1]["path"]
	page._show_save(far)
	await _frames()
	check(page._rows.card_of(far) != null and page._rows.get_global_rect().encloses(page._rows.card_of(far).get_global_rect()), "a save that is asked for is brought into sight")
	page._rows.scroll_vertical = 0
	await _frames()
	check(page._rows.entries.size() > 500 and page._rows.cards().size() < 40, "with every world open only the rows in sight are there", [page._rows.entries.size(), page._rows.cards().size()])
	var worst := 0.0
	for i in 60:
		page._rows.scroll_vertical = i * 400
		var frame := Time.get_ticks_usec()
		await process_frame
		worst = maxf(worst, (Time.get_ticks_usec() - frame) / 1000.0)
	print("      scrolling through %d rows: the longest frame %.0f ms" % [page._rows.entries.size(), worst])
	check(worst < 200, "and scrolling is smooth", worst)
	check(main.worlds._asked.size() <= Worlds.ASKED and main.worlds._pictures.size() <= Worlds.PICTURES, "pictures only for what is in sight, and not too many are kept")
	# What is gone is let go.
	for f in DirAccess.get_files_at(theirs.path_join("Many")):
		DirAccess.remove_absolute(theirs.path_join("Many").path_join(f))
	_make([_one(theirs.path_join("Last.zip"), "l", 50)])
	await _again()
	var kept: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Paths.cache_dir().path_join("worlds/worlds.json")))
	check((kept["saves"] as Dictionary).size() < 30 and (kept["saves"] as Dictionary).has(theirs.path_join("Last.zip")), "deleted saves are forgotten", (kept["saves"] as Dictionary).size())
	for bad: String in ["", "{", "[]", "{\"like\": 1, \"saves\": [1]}", "{\"like\": 1, \"saves\": {\"a\": [1, 2], \"b\": 5, \"c\": [1, 2, 3, 4, 5]}}", "{\"like\": \"x\"}"]:
		_file(Paths.cache_dir().path_join("worlds/worlds.json"), bad)
		check(Worlds._kept().is_empty(), "a damaged note is passed over: %s" % bad)
