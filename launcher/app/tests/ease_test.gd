extends SceneTree
## Using the launcher: the keyboard, forms, what a screen reader is told, what is asked and what is greyed out, in the
## real window with a made-up Zenith and worlds. Drawn nowhere and offline.
##   -s res://tests/ease_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Net := preload("res://scripts/core/net.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Shelf := preload("res://scripts/ui/shelf.gd")

var _passed := 0
var _failed := 0
var _scratch := ""
var _view: SubViewport
var _app: Control


func check(ok: bool, what: String, more: Variant = "") -> void:
	_passed += int(ok)
	_failed += int(not ok)
	print("ok    " + what if ok else "FAIL  %s  %s" % [what, more])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_scratch = Args.value("--scratch=").replace("\\", "/")
	for path: String in [Paths.config_file(), Paths.zenith_user_dir(), Paths.cache_dir()]:
		if _scratch == "" or not path.replace("\\", "/").begins_with(_scratch):
			print("FAIL  give --scratch, and the other folders inside it: ", path)
			quit(1)
			return
	OS.set_environment("ZENITH_NO_FACTORIO", "1")
	_write(Paths.config_file(), "[network]\n\nmode=\"manual\"\n")
	_write(Paths.zenith_user_dir().path_join("settings.cfg"), "[meta]\n\naddons_off_by_default=true\n")
	_view = SubViewport.new()
	_view.size = Vector2i(960, 620)
	root.add_child(_view)
	_app = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_view.add_child(_app)
	await _frames(10)
	(_app.game.get_child(0) as Timer).stop()
	_scale()
	_first_version()
	await _start_focus()
	_make_versions()
	for name: String in ["First", "Second", "Third"]:
		_save(_app.saves.zenith_dir().path_join(name + ".zip"), name)
	await _worlds()
	await _backups()
	await _connecting()
	await _while_it_runs()
	await _versions()
	await _settings()
	await _viewer()
	await _names()
	await _sending_in()
	await _closing()
	print("%d passed, %d failed" % [_passed, _failed])
	_app.queue_free()
	await _frames(3)
	quit(1 if _failed > 0 else 0)


static func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## A small save. What isn't a whole zip is left out for a while: it may be being written.
static func _save(path: String, holds: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	z.start_file("world/level.dat0")
	z.write_file(holds.to_utf8_buffer())
	z.close_file()
	z.close()


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


func _key(k: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		_view.push_input(e)
	await _frames(8)


func _focus() -> Control:
	return _view.gui_get_focus_owner()


## Where the keyboard is, for a check that fails.
func _where() -> String:
	return "%s \"%s\" %s" % [_app.get_path_to(_focus()), _focus().get("text"), _focus_key()] if _focus() != null else "nowhere"


func _focus_key() -> String:
	return str(_focus().get_meta("focus_key", "")) if _focus() != null else ""


func _ring() -> bool:
	return _focus() != null and _focus().has_focus(true)


func _button(text: String, under: Node) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


func _press(text: String, under: Node) -> void:
	var b := _button(text, under) if under != null else null
	if b == null or b.disabled:
		check(false, "the button \"%s\" can be pressed" % text)
		return
	b.grab_focus()
	b.pressed.emit()
	await _frames(8)


func _dialog() -> Node:
	return (_app.get("_dialogs") as Node).get_child(-1) if _app.dialog_open() else null


func _words(under: Node) -> String:
	var out := PackedStringArray()
	for l in under.find_children("*", "Label", true, false) if under != null else []:
		if (l as Label).is_visible_in_tree():
			out.append((l as Label).text)
	return "\n".join(out)


func _page(id: String) -> Control:
	return _app.get("_pages")[id][0]


func _run_zenith(on: bool) -> void:
	_app.game.set("_other", 4242 if on else -1)
	_app.game.emit_signal("changed")
	await _frames()


# -------------------------------------------------------------------------------------------------------------------

func _scale() -> void:
	var smallest: Vector2 = _app.SMALLEST
	for c: Array in [[1.75, Vector2(1920, 1032)], [3.0, Vector2(1366, 728)], [1.0, Vector2(900, 600)]]:
		var room: Vector2 = c[1]
		var s: float = _app.scale_for(c[0], room)
		check(s > 0.0 and smallest.x * s <= room.x + 0.01 and smallest.y * s <= room.y + 0.01 and s <= float(c[0]), "at %s the smallest window fits on %s" % c, s)
	check(_app.scale_for(2.0, Vector2(3840, 2080)) == 2.0 and _app.scale_for(1.5, Vector2.ZERO) == 1.5, "a screen with room keeps its scale")


static func _release(version: String, prerelease := false) -> Dictionary:
	return {"version": version, "title": "Zenith " + version, "notes": "Notes", "published": 1000, "url": "", "prerelease": prerelease,
		"asset": {"name": "z.zip", "url": "https://example.org/z.zip", "size": 1000, "sha256": "0".repeat(64)}}


## Nothing is installed: which version to take is plain.
func _first_version() -> void:
	_app.releases.set("_list", [_release("0.4.0-rc1", true), _release("0.3.4"), _release("0.3.1")])
	_app.open_page("versions")
	var cards := (_page("versions").get("_offered") as Node).get_children()
	var kinds := cards.map(func(c: Node) -> String:
		var b := _button("Install", c)
		return str(b.theme_type_variation) if b != null else "none")
	check(kinds == ["", "Button_go", ""], "with nothing installed, the newest finished version is the green one", kinds)
	if cards.size() == 3:
		check(_words(cards[1]).contains("Newest") and not _words(cards[0]).contains("Newest") and _words(cards[0]).contains("test version"), "and says that it is the newest", _words(cards[0]))
		check(_words(cards[2]).contains("Safe start") and not _words(cards[1]).contains("Safe start"), "one from before 0.3.2 says what doesn't work with it")


func _start_focus() -> void:
	for id: String in ["play", "worlds", "news", "settings", "versions", "packs"]:
		if _focus() != null:
			_focus().release_focus()
		_app.open_page(id)
		check(_focus() != null and _focus().is_visible_in_tree() and not _ring(), "%s opens with a place for the keyboard, and no ring" % id, _where())
		await _frames()
	var nav: Control = _app.get("_nav")["worlds"]
	nav.grab_focus()
	_app.open_page("worlds")
	check(_focus() == nav, "the page list keeps it")


func _make_versions() -> void:
	for v: String in ["0.3.3", "0.3.1"]:
		var dir := str(_app.config.library_dir()).path_join(v)
		_write(dir.path_join(Installs.MARKER), "x")
		_write(dir.path_join(Paths.program_name()), "")
		_write(dir.path_join("BUILD.json"), JSON.stringify({"version": v, "channel": "public"}))
	_write(str(_app.config.library_dir()).path_join("0.3.1/models/Mine/thing.glb"), "x")
	_app.installs.rescan()
	_app.installs.select(str(_app.config.library_dir()).path_join("0.3.3"))


func _worlds() -> void:
	_app.open_page("worlds")
	await _frames(30)
	var page := _page("worlds")
	var row := (page.get("_rows").cards() as Array).filter(func(n: Node) -> bool: return n is Button)[1] as Button
	var on := str(row.get_meta("focus_key", ""))
	check(on != "" and row.accessibility_name.begins_with(on.get_file().get_basename() + ", "), "a world's row has a name for a screen reader", row.accessibility_name)
	row.grab_focus()
	page.call("_fill")
	await _frames()
	check(_focus() != row and _focus_key() == on and _ring(), "the keyboard stays on its world when the list is made again", _where())
	await _press("Rename", page)
	var edit := _focus() as LineEdit
	check(edit != null and edit.has_selection() and edit.is_editing(), "a form starts in its text field, with the text selected", _where())
	if edit != null:
		edit.text = "Renamed"
	await _key(KEY_ENTER)
	check(not _app.dialog_open() and FileAccess.file_exists(_app.saves.zenith_dir().path_join("Renamed.zip")), "Enter there is the yes button")


func _backups() -> void:
	var page := _page("worlds")
	var path := str(page.get("_chosen")["path"])
	await _app.saves.backup(path)
	_write(_app.saves.backups_dir().path_join("Gone world 2026-01-02 03-04.zip"), "gone")
	await _press("Backups", page)
	var words := _words(_dialog())
	check(words.contains("Of this save") and words.contains("Gone world"), "its backups are listed, and a deleted world's", words)
	var count := DirAccess.get_files_at(_app.saves.zenith_dir()).size()
	await _press("Restore as a new save", _dialog())
	await _frames(30)
	var now := str(page.get("_chosen")["path"])
	check(not _app.dialog_open() and DirAccess.get_files_at(_app.saves.zenith_dir()).size() == count + 1, "one is brought back as another save")
	check(now != path and FileAccess.get_md5(now) == FileAccess.get_md5(path), "which is the chosen one now", now)


func _connecting() -> void:
	_app.open_page("worlds", {"do": "join"})
	await _frames(8)
	var words := _words(_dialog())
	check(words.contains("relay") and words.contains("A friend who hosts from Zenith is joined from Factorio"), "the form says who it is for", words)
	if _focus() is LineEdit:
		(_focus() as LineEdit).text = "friend.example:34197"
	await _key(KEY_ENTER)
	check(_app.dialog_open() and _words(_dialog()).contains("34197 is the port") and not _app.game.running(), "the port of a game in Factorio is answered, not tried", _words(_dialog()))
	await _press("How to play with friends", _dialog())
	check(not _app.dialog_open() and _app.current_page == "guide", "and the guide says how", _app.current_page)
	var guide := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../docs/USER-GUIDE.md"))
	check(guide.replace("\r", "").contains("\n## Play with friends\n"), "which has that part")


func _while_it_runs() -> void:
	_app.open_page("worlds")
	await _run_zenith(true)
	for text: String in ["New world", "Connect to address"]:
		var b := _button(text, _app)
		check(b != null and b.disabled and b.tooltip_text.contains("Zenith is running"), "\"%s\" is greyed out while Zenith runs, and says why" % text)
	await _run_zenith(false)
	check(not _button("New world", _app).disabled, "and back when it closed")


func _versions() -> void:
	_app.open_page("versions")
	await _frames()
	var page := _page("versions")
	var dir := str(_app.config.library_dir()).path_join("0.3.1")
	_button("Use", page).grab_focus()
	var key := _focus_key()
	page.call("_refresh")
	check(key.ends_with("/use") and _focus_key() == key and _ring(), "the keyboard stays on its button when the page is drawn again", _where())
	await _press("Use", page)
	check(_focus_key() == key.trim_suffix("use") + "folder", "and on that version when its button is gone", _where())
	check(not _app.game.safe_start() and not _app.game.running() and _words(_app.get("_toasts")).contains("0.3.1 can't leave its add-ons out"), "Safe start is refused for a Zenith that would start with everything on", _words(_app.get("_toasts")))
	_app.installs.select(str(_app.config.library_dir()).path_join("0.3.3"))
	check(_app.game.safe_problem() == "", "and not for a newer one")
	page.call("_remove", dir, "Zenith 0.3.1")
	var until := Time.get_ticks_msec() + 20000
	while not _app.dialog_open() and Time.get_ticks_msec() < until:  # it looks for worlds in there first
		await process_frame
	var words := _words(_dialog())
	check(words.contains("yourself goes too") and words.contains("the add-ons you installed carry over") and words.contains("Mine"), "removing a version says what goes with it", words)
	await _key(KEY_ESCAPE)


func _settings() -> void:
	_app.open_page("settings", {"group": "Saves", "key": "factorio/executable"})
	await _frames(8)
	var page := _page("settings")
	var rows: Dictionary = page.get("_rows")
	var row: Dictionary = rows["factorio/executable"]
	var box := row["box"] as Control
	var first := box.get_parent().get_children().filter(func(c: Node) -> bool: return c is PanelContainer)[0] as Control
	check(str(page.get("_group")) == "Factorio and saves" and box.is_visible_in_tree() and first == box, "the group's old name opens it, with Factorio first", [page.get("_group"), first])
	check(_focus() != null and box.is_ancestor_of(_focus()) and _focus() != row["reset"] and box.theme_type_variation == &"Panel_card_selected", "the setting asked for has the keyboard and stands out", _where())
	var search: LineEdit = page.get("_search")
	for c: Array in [["fullscreen", "graphics/window_mode"], ["graphics preset", "graphics/preset"], ["FPS", "graphics/fps_cap"], ["sound", "sound/master"],
			["controller", "factorio/use_factorio_keys"], ["mouse", "camera/look_sensitivity"], ["folder saves", "factorio/saves"]]:
		search.text = str(c[0])
		page.call("_show_group")
		check(rows.has(c[1]) and (rows[c[1]]["box"] as Control).visible, "the search \"%s\" finds %s" % c)
	search.text = "no such thing"
	page.call("_show_group")
	check(not rows.values().any(func(r: Dictionary) -> bool: return (r["box"] as Control).visible), "and one for nothing finds nothing")
	search.text = ""
	page.call("_show_group")


func _viewer() -> void:
	_app.open_page("packs")
	await _frames(8)
	var page := _page("packs")
	var view := page.find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return str(b.get_meta("focus_key", "")).ends_with("/view"))
	check(not view.is_empty(), "a pack can be viewed")
	if view.is_empty():
		return
	var key := str((view[0] as Node).get_meta("focus_key"))
	(view[0] as Button).grab_focus()
	(view[0] as Button).pressed.emit()
	for i in 600:  # it is loaded beside the window
		if page.get("_viewer") != null:
			break
		await process_frame
	var viewer: Variant = page.get("_viewer")
	check(viewer != null and _focus() != null and (viewer as Node).is_ancestor_of(_focus()), "the model viewer has the keyboard", _where())
	await _names_on("the model viewer")
	await _key(KEY_ESCAPE)
	check(page.get("_viewer") == null and _focus_key() == key, "Escape closes it, back to the pack it was opened from", _where())


## Every control somebody can get to has words for a screen reader: its own text, or a name.
func _names() -> void:
	for id: String in ["worlds", "news", "versions", "packs"]:
		_app.open_page(id)
		await _names_on(id)
	_app.open_page("settings")
	for g: Array in _page("settings").get("_groups"):
		(g[1] as Button).pressed.emit()
		await _names_on("Settings, " + str((g[1] as Button).text))
	var icons: Array = _app.find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return (b as Button).accessibility_name in ["Discord", "GitHub", "YouTube"])
	check(icons.size() == 3, "the icons at the bottom left have names", icons)
	var row: Dictionary = _page("settings").get("_rows")["graphics/vsync"]
	var on := (row["box"] as Node).find_children("*", "CheckButton", true, false)[0] as Control
	check(on.accessibility_name == "Wait for VSync" and on.accessibility_description.contains("tear"), "a switch says its setting and what it does", on.accessibility_name)


func _names_on(where: String) -> void:
	await _frames(8)
	var nameless: Array = []
	for c: Control in _app.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or c.focus_mode == Control.FOCUS_NONE or not (c is BaseButton or c is LineEdit or c is Slider or c is ItemList):
			continue
		var own := str(c.get("text")) if (c is Button and not c is OptionButton) or c is LinkButton else ""
		if c.accessibility_name == "" and own == "":
			nameless.append("%s %s" % [_app.get_path_to(c), c.tooltip_text])
	check(nameless.is_empty(), "everything on %s has a name for a screen reader" % where, nameless)


## No button leads to a page that isn't there yet, and the words don't invite to it.
func _sending_in() -> void:
	var open := Shelf.SUBMITTING != ""
	check(not open or Shelf.SUBMITTING.begins_with("https://"), "the page about sending in has an address, or none yet", Shelf.SUBMITTING)
	for id: String in ["packs", "addons"]:
		_app.open_page(id, {"tab": "community"})
		await _frames()
		var there := _app.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree() and b.text.begins_with("Send in your"))
		check(open or there.is_empty(), "%s: no button to a page that isn't public" % id, there.size())
	check(Shelf.invitation().contains("isn't open yet") != open, "and it says so", Shelf.invitation())
	check(FileAccess.get_file_as_string("res://data/launcher-guide.md").contains("isn't open yet") != open, "the launcher's guide says the same")


## A download that goes on until it is told to end.
class SlowNet extends Net:
	var job: Net.Job

	func download(_url: String, path: String, _size: int, _sha256: String, _title: String) -> Net.Job:
		job = Net.Job.new()
		job.path = path
		return job


## An add-on and a model pack ask as a version does, and nothing half there counts as installed.
func _closing_while_installing() -> void:
	var net: Net = _app.net
	var slow := SlowNet.new()
	_app.net = slow
	for c: Array in [[_app.addons, "An add-on is still being installed", Paths.user_addons_dir()], [_app.packs, "A model pack is still being installed", str(_app.packs.folder())]]:
		var part: Node = c[0]
		var entry := {"id": "half", "name": "Half", "latest": {"version": "1.0.0", "url": "https://example.org/half.zip", "size": 9, "sha256": "0".repeat(64)}}
		part.install(entry)
		await _frames(2)
		check(slow.job != null and bool(part.busy("half")) and str(_app.under_way()).contains(str(c[1])), "closing would cut it short: %s" % c[1], _app.under_way())
		if _app.under_way() != "":  # else closing would end this test, as if all had passed
			_app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
			await _frames(8)
			check(_app.dialog_open() and _words(_dialog()).contains(str(c[1])), "so it asks first")
			await _key(KEY_ESCAPE)
		# What a launcher that ended just then would leave behind.
		_write(str(c[2]).path_join("half_1.0.0.zip.part"), "half")
		check(part.item("half").is_empty() and not part.list().any(func(m: Dictionary) -> bool: return str(m["path"]).contains("half")), "and half of one isn't installed")
		DirAccess.remove_absolute(str(c[2]).path_join("half_1.0.0.zip.part"))
		slow.job.state = "cancelled"
		slow.job.finished.emit(slow.job)
		await _frames()
		check(not bool(part.busy("half")) and _app.under_way() == "", "once it is over nothing is asked", _app.under_way())
		slow.job = null
	_app.net = net
	slow.free()


func _closing() -> void:
	check(not auto_accept_quit and _app.under_way() == "", "closing goes through the launcher, which has nothing to ask now")
	for c: Array in [["Downloading", "goes on from there"], ["Unpacking", "starts over"]]:
		_app.releases.set("step", c[0])
		check(str(_app.under_way()).contains(c[1]), "%s: %s" % [c[0], _app.under_way()])
	_app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _frames(8)
	check(_app.dialog_open() and _words(_dialog()).contains("still being installed"), "closing asks while something is installed", _words(_dialog()))
	_app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _frames()
	check((_app.get("_dialogs") as Node).get_child_count() == 1, "once")
	await _key(KEY_ESCAPE)
	check(not _app.dialog_open(), "and stays open for Escape")
	_app.releases.set("step", "")
	await _closing_while_installing()
