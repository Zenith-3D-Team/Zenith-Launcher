extends SceneTree
## Removing a version: what the dialog on the Versions page says about the player's worlds, and that it is true. In the real
## window, with made-up versions and worlds; what is removed goes to a folder of the test's own.
##   -s res://tests/removal_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Content := preload("res://scripts/core/content.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Removal := preload("res://scripts/core/removal.gd")
const Versions := preload("res://scripts/pages/versions.gd")

var main: Control
var page: Control
var library := ""
var mine := ""  # Zenith's worlds folder
var bin := ""
var passed := 0
var failed := 0


func _initialize() -> void:
	_as_packed()
	_run()


## From here on res:// is read as in the packed launcher, where it is a pack and knows nothing of the disk's links.
func _as_packed() -> void:
	var pack := Args.value("--scratch=").path_join("packed.pck")
	DirAccess.make_dir_recursive_absolute(pack.get_base_dir())
	var packer := PCKPacker.new()
	packer.pck_start(pack)
	packer.add_file_from_buffer("res://packed.txt", "packed".to_utf8_buffer())
	packer.flush()
	var res := DirAccess.open("res://") if ProjectSettings.load_resource_pack(pack, false) else null
	check(res != null and res.read_link(library_root()) == library_root(), "res:// is read as in the packed launcher")


## A folder of the disk's: only a pack gives its name back unchanged and unfollowed, the disk's own reader never with a slash at its end.
func library_root() -> String:
	return Args.value("--scratch=").trim_suffix("/") + "/"


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got)])


func _frames(n := 4) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	bin = Args.value("--scratch=").path_join("bin")
	Content.trash_to = bin
	library = Paths.default_library_dir()
	mine = Paths.zenith_user_dir().path_join("saves")
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames()
	while main.dialog_open():
		main.close_dialog()
		await _frames()
	_version("0.3.3")
	_version("0.3.2")
	main.open_page("versions")
	page = main._pages["versions"][0]
	await _safe()
	await _own_folder()
	await _old_version()
	await _names_taken()
	await _copy_fails()
	await _setting_inside()
	await _stops()
	_paths()
	await _twice()
	await _worlds_folder_inside()
	await _links()
	await _cant_look()
	await _not_known()
	await _nothing_starts()
	await _last_one()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


func _file(path: String, text := "") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	FileAccess.open(path, FileAccess.WRITE).store_string(text)


func _zip(path: String, inside: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var zip := ZIPPacker.new()
	zip.open(path)
	zip.start_file(inside)
	zip.write_file(PackedByteArray([1, 2, 3]))
	zip.close_file()
	zip.close()


## A junction, on Linux a symbolic link. Taken away again with DirAccess.remove_absolute(), which leaves what it leads to.
func _link(at: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	if OS.get_name() == "Windows":
		OS.execute("cmd.exe", ["/c", "mklink", "/J", at.replace("/", "\\"), to.replace("/", "\\")])
	else:
		DirAccess.open(at.get_base_dir()).create_link(to, at)


## Whether this user may list the folder.
func _allow(path: String, yes: bool) -> void:
	if OS.get_name() == "Windows":
		OS.execute("icacls.exe", [path.replace("/", "\\")] + (["/remove:d", "*S-1-1-0"] if yes else ["/deny", "*S-1-1-0:(RD)"]))
	else:
		OS.execute("chmod", ["755" if yes else "000", path])


func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "(not there)"


func _version(name: String, ours := true) -> String:
	var dir := library.path_join(name)
	_file(dir.path_join(Paths.program_name()))
	_file(dir.path_join("BUILD.json"), JSON.stringify({"version": Installs.version_in(name)}))
	if ours:
		_file(dir.path_join(Installs.MARKER))
	main.installs.rescan()
	return dir


func _there(dir: String) -> bool:
	return FileAccess.file_exists(dir.path_join(Paths.program_name()))


## Presses Remove for the version in `dir` and waits for the dialog: every line in it, the heading first.
func _press(dir: String) -> Array:
	page._remove(dir, "Zenith " + dir.get_file())
	var until := Time.get_ticks_msec() + 20000
	while not main.dialog_open() and Time.get_ticks_msec() < until:
		await process_frame
	return _dialog("Label")


func _dialog(kind: String) -> Array:
	return main._dialogs.get_child(-1).find_children("*", kind, true, false).map(func(c: Node) -> String: return str(c.get("text"))) if main.dialog_open() else []


## Answers with the button `text` and waits until the page is done.
func _answer(text: String) -> void:
	for b in main._dialogs.get_child(-1).find_children("*", "Button", true, false) if main.dialog_open() else []:
		if (b as Button).text == text:
			(b as Button).pressed.emit()
	var until := Time.get_ticks_msec() + 20000
	while page._removing and Time.get_ticks_msec() < until:
		await process_frame


func _toast() -> String:
	var all: Array = main._toasts.find_children("*", "Label", true, false)
	return str(all[-1].text) if not all.is_empty() else ""


func _safe() -> void:
	var dir := library.path_join("0.3.2")
	while int(page._sizes.get(dir, 0)) == 0:  # the page is still counting
		await process_frame
	for t: Array in [[0, "You have no worlds in Zenith yet, so none are lost.", "Worlds are kept in a folder of their own, not in this version."],
			[1, "Your world is safe.", "It is kept in a folder of its own, not in this version."],
			[2, "Both of your worlds are safe.", "They are kept in a folder of their own, not in this version."],
			[3, "All 3 of your worlds are safe.", "They are kept in a folder of their own, not in this version."]]:
		if int(t[0]) > 0:
			_file(mine.path_join("World %d.zip" % t[0]), "world %d" % t[0])
		page._sizes[dir] = 1159641170
		var said: Array = await _press(dir)
		check(said.slice(0, 2) == ["Remove Zenith 0.3.2?", t[1]] and str(said[2]).begins_with(str(t[2])), "%d worlds: the good news comes first" % t[0], said)
		check(str(said[2]).ends_with("Your settings and the add-ons you installed carry over to the next version.") and said[3] == "This version (1.08 GB) goes to the recycle bin.", "then the settings, and what goes", said)
		check(str(said[4]).begins_with(dir) and said.size() == 5, "the path is the small print", said)
		check(_dialog("Button") == ["Cancel", "Remove"], "Cancel or Remove", _dialog("Button"))
		await _answer("Cancel")
	check(_there(dir), "Cancel leaves it")
	main.config.set_value("game", "extra_args", "--saves-dir=\"%s\"" % library.get_base_dir().path_join("elsewhere"))
	check((await _press(dir))[1] == "Your worlds are safe.", "no number when a start option names another worlds folder", _dialog("Label"))
	await _answer("Cancel")
	main.config.set_value("game", "extra_args", "")
	_file(dir.path_join("addons/bundled.json"), JSON.stringify({"weather": true}))
	_zip(dir.path_join("addons/weather_1.0.zip"), "weather/addon.json")
	_zip(dir.path_join("addons/mine_2.0.zip"), "mine/addon.json")
	var said: Array = await _press(dir)
	check(not str(said[2]).contains("add-ons") and str(said[4]).contains("Add-ons that go with it: mine_2.0.\n"), "an add-on in the folder itself isn't said to stay", said)
	await _answer("Remove")
	check(not _there(dir) and _toast() == "Removed." and DirAccess.get_files_at(mine).size() == 3, "removed, and the worlds are all there", _toast())


func _own_folder() -> void:
	var dir := _version("Zenith-0.3.1-mine", false)
	page._refresh()
	var buttons: Array = page._here.find_children("*", "Button", true, false).map(func(b: Button) -> String: return b.accessibility_name)
	check(buttons.has("Take off the list, Zenith 0.3.1") and not buttons.has("Remove, Zenith 0.3.1"), "a folder of the player's own has no Remove", buttons)
	check(await main.installs.remove(dir, true) != "" and _there(dir), "and isn't removed")


func _old_version() -> void:
	var dir := _version("0.1.3")
	for i in 7:
		_file(dir.path_join("server/saves/Old %d.zip" % i), "old %d" % i)
	_file(dir.path_join("server/saves/deep/Old 0.zip"), "deep")
	_file(dir.path_join("server/data/saves/_autosave1.zip"), "auto")
	_zip(dir.path_join("server/data/mods/a-mod_1.0.0.zip"), "a-mod/info.json")
	_zip(dir.path_join("kept/Put here.zip"), "Put here/level.dat0")
	var said: Array = await _press(dir)
	check(said[1] == "10 worlds are in this folder and would be removed with it.", "an old version with worlds of its own: that comes first", said)
	check(str(said[2]).ends_with(" and 6 more.") and str(said[2]).count(",") == 3, "with a few of their names", said[2])
	check(_dialog("Button") == ["Cancel", "Copy them and remove"], "the button says that they are copied", _dialog("Button"))
	await _answer("Cancel")
	check(_there(dir) and not FileAccess.file_exists(mine.path_join("Old 0.zip")), "Cancel copies nothing")
	check(await main.installs.remove(dir) != "" and _there(dir), "without the copying it isn't removed")
	await _press(dir)
	await _answer("Copy them and remove")
	check(not _there(dir) and _toast() == "Removed. The 10 worlds in it are with your others now.", "copied, then removed", _toast())
	check(range(7).all(func(i: int) -> bool: return _text(mine.path_join("Old %d.zip" % i)) == "old %d" % i) and _text(mine.path_join("deep/Old 0.zip")) == "deep"
		and FileAccess.file_exists(mine.path_join("Put here.zip")), "every world is in Zenith's folder", DirAccess.get_files_at(mine))
	check(_text(mine.path_join("Autosave 1.zip")) == "auto" and not FileAccess.file_exists(mine.path_join("_autosave1.zip")), "an autosave under a name that Zenith doesn't write over")
	check(not FileAccess.file_exists(mine.path_join("a-mod_1.0.0.zip")), "a mod isn't a world")


func _names_taken() -> void:
	var dir := _version("0.1.2")
	_file(dir.path_join("server/saves/World 1.zip"), "another")
	_file(dir.path_join("server/saves/World 2.zip"), "world 2")
	await _press(dir)
	await _answer("Copy them and remove")
	check(_text(mine.path_join("World 1.zip")) == "world 1" and _text(mine.path_join("World 1 (2).zip")) == "another", "a name that is there already: the copy gets a new one")
	check(not FileAccess.file_exists(mine.path_join("World 2 (2).zip")) and not _there(dir), "the same world isn't copied twice")


func _copy_fails() -> void:
	var dir := _version("0.1.1")
	_file(dir.path_join("server/saves/Fragile.zip"), "fragile")
	var good: Callable = Removal.copier
	for t: Array in [[func(_from: String, _to: String) -> bool: return false, "a copy that fails"],
			[func(_from: String, to: String) -> bool:
				_file(to, "fragilE")
				return true, "a copy that isn't whole"]]:
		Removal.copier = t[0]
		var said: Array = await _press(dir)
		check(said[1] == "1 world is in this folder and would be removed with it." and _dialog("Button")[1] == "Copy it and remove", "one world", said)
		await _answer("Copy it and remove")
		check(_there(dir) and _text(dir.path_join("server/saves/Fragile.zip")) == "fragile", "%s: nothing is removed" % t[1])
		check(_toast().begins_with("Fragile couldn't be copied to ") and not FileAccess.file_exists(mine.path_join("Fragile.zip")), "it says so, and leaves no half copy", _toast())
	Removal.copier = func(from: String, to: String) -> bool:
		_file(dir.path_join("server/saves/Late.zip"), "late")
		OS.delay_msec(300)
		return good.call(from, to)
	await _press(dir)
	for b in main._dialogs.get_child(-1).find_children("*", "Button", true, false):
		if (b as Button).text == "Copy it and remove":
			(b as Button).pressed.emit()
	await create_timer(0.15).timeout
	check(str(main.under_way()).contains("still being copied"), "closing the launcher meanwhile asks first", main.under_way())
	await _answer("")
	check(_there(dir) and _toast().contains("changed meanwhile"), "a world that comes while they are copied isn't lost", _toast())
	Removal.copier = good


func _setting_inside() -> void:
	var dir := library.path_join("0.3.3")
	for said_in: String in ["worlds here", dir.path_join("worlds here").to_upper() if OS.get_name() == "Windows" else dir.path_join("worlds here")]:
		_version("0.3.3")
		main.installs.select(dir)
		main.zenith.set_value("factorio", "saves", said_in)
		_file(dir.path_join("worlds here/Inside.zip"), "inside " + said_in)
		check(Installs.same_path(main.saves.zenith_dir(), dir.path_join("worlds here")), "Zenith's worlds folder is in the version", main.saves.zenith_dir())
		var said: Array = await _press(dir)
		check(said[1] == "1 world is in this folder and would be removed with it." and said.any(func(s: String) -> bool: return s.contains("the usual one again")), "the saves setting points into the version: it says so", said)
		var in_the_way := Paths.zenith_settings_file() + ".launcher"  # where it is written first
		DirAccess.make_dir_absolute(in_the_way)
		await _answer("Copy it and remove")
		check(_there(dir) and main.zenith.has_value("factorio", "saves"), "a setting that can't be changed: nothing is removed", _toast())
		DirAccess.remove_absolute(in_the_way)
		await _press(dir)
		await _answer("Copy it and remove")
		check(not _there(dir) and not main.zenith.has_value("factorio", "saves") and Installs.same_path(main.saves.zenith_dir(), mine), "Zenith looks in its usual folder afterwards", main.saves.zenith_dir())
		check(DirAccess.get_files_at(mine).has("Inside.zip") and main.saves.list().any(func(s: Dictionary) -> bool: return str(s["name"]).begins_with("Inside")), "where the world is")


func _stops() -> void:
	var dir := _version("0.3.0")
	DirAccess.make_dir_recursive_absolute(dir.path_join("own"))
	_file(dir.path_join("own.cfg"))
	for t: Array in [["--saves-dir=own", "worlds"], ["\"--server-data=%s\"" % dir.path_join("own"), "server"], ["--settings-file=own.cfg", "settings"]]:
		main.config.set_value("game", "extra_args", t[0])
		var said: Array = await _press(dir)
		check(said[0] == "Zenith 0.3.0 can't be removed now" and str(said[1]).contains("start option") and str(said[1]).contains(str(t[1])) and _dialog("Button") == ["Close"], "a start option that points into it: %s" % t[1], said)
		await _answer("Close")
	main.config.set_value("game", "extra_args", "")
	check(_there(dir), "it is still there")


func _paths() -> void:
	check(Removal.below("C:/v/0.3.3-old/server/saves", "C:/v/0.3.3") == Removal.OUT and Removal.below("C:/v/0.3.3/a", "C:/v/0.3.3/") == "a"
		and Removal.below("C:\\v\\x\\..\\0.3.3", "C:/v/0.3.3") == "", "0.3.3-old isn't in 0.3.3")
	if OS.get_name() == "Windows":
		check(Removal.below("c:/V/0.3.3/a", "C:/v/0.3.3") == "a", "Windows doesn't tell large letters from small ones")
	var to := library.path_join("0.3.0/own")
	var link := Args.value("--scratch=").path_join("link")
	if OS.get_name() == "Windows":
		OS.execute("cmd.exe", ["/c", "mklink", "/J", link.replace("/", "\\"), to.replace("/", "\\")])
	else:
		DirAccess.open(link.get_base_dir()).create_link(to, link)
	check(Removal.below(link.path_join("not yet"), library.path_join("0.3.0")).to_lower() == "own/not yet", "a link into the version is known", Installs.real_path(link.path_join("not yet")))
	DirAccess.remove_absolute(link)
	check(DirAccess.dir_exists_absolute(to), "the link alone is gone")


## The setting points into a folder whose name only begins like the version's.
func _twice() -> void:
	var dir := library.path_join("0.3.0")
	var old := _version("0.3.0-old")
	_file(old.path_join("worlds/Other.zip"), "other")
	main.zenith.set_value("factorio", "saves", old.path_join("worlds"))
	page._remove(dir, "Zenith 0.3.0")
	page._remove(dir, "Zenith 0.3.0")
	await _frames(30)
	check(main._dialogs.get_child_count() == 1, "a second press opens no second dialog", main._dialogs.get_child_count())
	check(_dialog("Label")[1] == "Your world is safe.", "a folder with nearly the same name isn't this one", _dialog("Label"))
	await _answer("Remove")
	check(not _there(dir) and _text(old.path_join("worlds/Other.zip")) == "other" and main.zenith.has_value("factorio", "saves"), "it stays, and so does the setting")
	main.zenith.reset_value("factorio", "saves")


## Zenith's worlds folder, or a folder in it, is a link into the version that goes: a world would be its own copy.
func _worlds_folder_inside() -> void:
	var dir := _version("0.1.0")
	var world := dir.path_join("server/saves/Only.zip")
	_file(world, "only")
	DirAccess.rename_absolute(mine, mine + "-aside")
	_link(mine, dir.path_join("server/saves"))
	var said: Array = await _press(dir)
	check(said[0] == "Zenith 0.1.0 can't be removed now" and str(said[1]).begins_with(mine + " leads into this version's folder"), "the worlds folder leads into the version: it isn't removed", said)
	await _answer("Close")
	var why := str(await Removal.take_in(main, [{"path": world, "name": "Only", "title": "Only", "under": "", "size": 4}], mine, dir))
	check(why.contains("leads into") and _text(world) == "only", "and a world isn't taken for its own copy", why)
	_file(dir.path_join("kept/Else.zip"), "else")
	why = str(await Removal.take_in(main, [{"path": dir.path_join("kept/Else.zip"), "name": "Else", "title": "Else", "under": "", "size": 4}], mine, dir))
	check(why.contains("leads into") and not FileAccess.file_exists(dir.path_join("server/saves/Else.zip")), "nor copied to where it goes too", why)
	DirAccess.remove_absolute(dir.path_join("kept/Else.zip"))
	DirAccess.remove_absolute(mine)
	DirAccess.rename_absolute(mine + "-aside", mine)
	var away := Args.value("--scratch=").path_join("away")
	_link(away, dir.path_join("server/saves"))
	var sees: Dictionary = await Installs.on_worker(Removal._look.bind(dir, [], [], [away, away, away], true))
	DirAccess.remove_absolute(away)
	check(str(sees["problem"]).contains("leads into"), "nor is the usual folder believed to be another one", sees)
	_file(dir.path_join("server/saves/below/Deeper.zip"), "deeper")
	_link(mine.path_join("below"), dir.path_join("server/saves/below"))
	await _press(dir)
	await _answer("Copy them and remove")
	check(_there(dir) and _text(dir.path_join("server/saves/below/Deeper.zip")) == "deeper" and _toast().contains("leads into"), "a folder in it that leads there: nothing is removed", _toast())
	DirAccess.remove_absolute(mine.path_join("below"))
	var data := Paths.zenith_user_dir().path_join("server-data")
	_link(data, dir.path_join("server/data"))
	said = await _press(dir)
	check(str(said[1]).begins_with(data + " leads into"), "the server's files lead there", said)
	await _answer("Close")
	DirAccess.remove_absolute(data)
	Content.trash(dir)
	main.installs.rescan()


func _links() -> void:
	var scratch := Args.value("--scratch=")
	# The worlds are on another drive, through a junction.
	DirAccess.rename_absolute(mine, scratch.path_join("other drive"))
	_link(mine, scratch.path_join("other drive"))
	var dir := _version("0.0.9")
	_file(dir.path_join("server/saves/Travels.zip"), "travels")
	await _press(dir)
	await _answer("Copy it and remove")
	check(not _there(dir) and _text(scratch.path_join("other drive/Travels.zip")) == "travels", "the worlds folder is a link to another place: the copy is there", _toast())
	DirAccess.remove_absolute(mine)
	DirAccess.rename_absolute(scratch.path_join("other drive"), mine)
	# The library is reached through a link, and the saves setting has the folder's other name.
	dir = _version("0.0.8")
	_file(dir.path_join("w/Linked.zip"), "linked")
	_link(scratch.path_join("library link"), library)
	main.config.set_value("library", "dir", scratch.path_join("library link"))
	main.zenith.set_value("factorio", "saves", dir.path_join("w"))
	var other := scratch.path_join("library link/0.0.8")
	var said: Array = await _press(other)
	check(said[1] == "1 world is in this folder and would be removed with it.", "the version's folder has two names: the world is found", said)
	await _answer("Copy it and remove")
	check(not _there(dir) and _text(mine.path_join("Linked.zip")) == "linked" and not main.zenith.has_value("factorio", "saves"), "and copied", _toast())
	main.config.set_value("library", "dir", "")
	DirAccess.remove_absolute(scratch.path_join("library link"))
	# Two versions are one folder.
	dir = _version("0.0.7")
	_link(scratch.path_join("the same"), dir)
	main.config.set_value("library", "added", [scratch.path_join("the same")])
	main.installs.rescan()
	said = await _press(dir)
	check(str(said[1]).contains("in your list is in this version's folder too"), "two versions in the list are one folder: it isn't removed", said)
	await _answer("Close")
	main.config.set_value("library", "added", [])
	DirAccess.remove_absolute(scratch.path_join("the same"))
	_link(library.path_join("0.0.6"), dir)
	main.installs.rescan()
	said = await _press(library.path_join("0.0.6"))
	check(str(said[1]) == Removal.LINK, "a version whose folder is a link isn't removed", said)
	await _answer("Close")
	DirAccess.remove_absolute(library.path_join("0.0.6"))
	main.installs.rescan()
	check(_there(dir), "the folder it led to is still there")
	if OS.get_name() == "Windows":
		var back := "\\"
		check(Removal.below(back + back + "?" + back + dir.path_join("a").replace("/", back), dir) == "a", "a long path as Windows writes it", Installs.real_path(back + back + "?" + back + dir.replace("/", back)))
		check(Removal.below(back + back + "?" + back + "0:" + back + "v" + back + "a", "0:/v") == "a", "also of a folder that isn't there")
		var told: Array = []
		OS.execute("cmd.exe", ["/c", "for %I in (\"" + library.path_join("0.3.0-old").replace("/", back) + "\") do @echo %~sI"], told)
		var short := str(told[0]).strip_edges().replace(back, "/")
		check(short.to_lower().ends_with("0.3.0-old") or Removal.below(short.path_join("a"), library.path_join("0.3.0-old")) == "a", "a short name", short)


func _cant_look() -> void:
	var dir := library.path_join("0.0.7")
	_file(dir.path_join("closed/World.zip"), "w")
	_allow(dir.path_join("closed"), false)
	var said: Array = await _press(dir)
	check(str(said[1]) == Removal.CLOSED % dir.path_join("closed"), "a folder that can't be read: it isn't removed", said)
	await _answer("Close")
	_allow(dir.path_join("closed"), true)
	DirAccess.remove_absolute(dir.path_join("closed/World.zip"))
	_file(dir.path_join("found/Broken.zip"), "no zip")
	said = await _press(dir)
	check(str(said[1]) == Removal.DAMAGED % dir.path_join("found/Broken.zip"), "nor with a zip that can't be read", said)
	await _answer("Close")
	DirAccess.remove_absolute(dir.path_join("found/Broken.zip"))
	_file(dir.path_join("server/saves/Caught.zip.zenith-old"), "all there is")
	said = await _press(dir)
	check(str(said[1]) == Removal.CAUGHT % dir.path_join("server/saves/Caught.zip.zenith-old"), "nor with a world that Zenith was stopped in the middle of saving", said)
	await _answer("Close")
	DirAccess.remove_absolute(dir.path_join("server/saves/Caught.zip.zenith-old"))
	check(await main.installs.remove(dir) == "" and not _there(dir), "without them it is")


## The number of worlds isn't known: it isn't said.
func _not_known() -> void:
	var dir := _version("0.0.5")
	var safe := "Your worlds are safe."
	main.zenith.set_value("factorio", "saves", Args.value("--scratch=").path_join("not there/saves"))
	var said: Array = await _press(dir)
	check(said[1] == safe, "the worlds folder isn't there", said)
	await _answer("Cancel")
	main.zenith.reset_value("factorio", "saves")
	_allow(mine, false)
	said = await _press(dir)
	_allow(mine, true)
	check(said[1] == safe, "the worlds folder can't be read", said)
	await _answer("Cancel")
	var file := Paths.zenith_settings_file()
	var before := _text(file)
	_file(file, "[factorio\nsaves=")
	main.zenith._stamp = -1
	said = await _press(dir)
	check(said[1] == safe, "Zenith's settings are damaged", said)
	await _answer("Cancel")
	_file(file, before)
	main.zenith._stamp = -1
	main.zenith.reload()


func _nothing_starts() -> void:
	var dir := library.path_join("0.0.5")
	_file(dir.path_join("server/saves/Slow.zip"), "slow")
	var good := Removal.copier
	Removal.copier = func(from: String, to: String) -> bool:
		OS.delay_msec(500)
		return good.call(from, to)
	await _press(dir)
	for b in main._dialogs.get_child(-1).find_children("*", "Button", true, false):
		if (b as Button).text == "Copy it and remove":
			(b as Button).pressed.emit()
	await create_timer(0.2).timeout
	var game: Object = main.game
	check(main.installs.removing() and str(game.busy_problem()) == Installs.REMOVING and main._play.disabled, "while a version is removed no world can be started")
	check(not game.start() and not await game.play_save(mine.path_join("World 1.zip")) and not game.running(), "nor Zenith")
	check(str(main.under_way()).contains("still being removed"), "and closing the launcher asks first", main.under_way())
	check(await main.installs.remove(dir) == Installs.REMOVING and await main.releases.install({"version": "9.9.9"}) == Installs.REMOVING, "no second one goes, and none is installed")
	main.releases.forget_error()
	await _answer("")
	Removal.copier = good
	check(not _there(dir) and not main.installs.removing() and str(game.busy_problem()) == "" and not main._play.disabled, "afterwards it can be started again", _toast())
	await main.installs.remove(dir)
	check(not main.installs.removing(), "also when nothing was removed")


func _last_one() -> void:
	for i: Dictionary in main.installs.list().duplicate():
		if not Installs.same_path(str(i["dir"]), library.path_join("0.1.1")):
			Content.trash(str(i["dir"]))
	main.installs.rescan()
	var said: Array = await _press(library.path_join("0.1.1"))
	check(said.any(func(s: String) -> bool: return s.ends_with("To play again, install a version here.")), "the only version: how to play again", said)
	await _answer("Cancel")
	check(Versions.some(["a", "b", "c", "d", "e"]) == "a, b, c, d, e." and Versions.some(["a", "b", "c", "d", "e", "f"]) == "a, b, c, d and 2 more.", "a few names")
