extends SceneTree
## The Add-ons and Model packs pages as a player uses them, in the real window with a made-up Zenith 0.3.3 and 0.3.4: packs
## of add-ons that are off, versions and buttons on the cards, and the list beside an open entry. Drawn nowhere, offline.
##   -s res://tests/shelf_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Actions := preload("res://scripts/ui/entry_actions.gd")
const Content := preload("res://scripts/core/content.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")

const COZY := "zip:Cozy.zip"
const GRIM := "zip:GrimIndustrial.zip"
const MINE := "zip:Mine.zip"
const ZENITH := "zip:Zenith.zip"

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
	Content.trash_to = _scratch + "/bin"
	_write(Paths.config_file(), "[network]\n\nmode=\"manual\"\n")
	_write(Paths.zenith_user_dir().path_join("settings.cfg"), "[meta]\n\naddons_off_by_default=true\n\n[addons]\n\ncozy-shaders=false\ngrim-industrial=false\n\n" \
		+ "[model_packs]\n\norder=%s\noff=[]\n" % JSON.stringify([COZY, GRIM, MINE, ZENITH, "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio"]))
	_view = SubViewport.new()
	_view.size = Vector2i(1280, 800)
	root.add_child(_view)
	_app = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_view.add_child(_app)
	await _frames(10)
	(_app.game.get_child(0) as Timer).stop()
	_make_versions()
	await _packs_033()
	await _cards_033()
	await _list_and_entry()
	await _keyboard()
	await _others()
	await _small_window()
	await _zenith_034()
	await _mods_tab()
	await _new_ones()
	print("%d passed, %d failed" % [_passed, _failed])
	_app.queue_free()
	await _frames(3)
	quit(1 if _failed > 0 else 0)


# --- making things and looking at them ---------------------------------------------------------------------------------

static func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


static func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name: String in files:
		z.start_file(name)
		z.write_file(str(files[name]).to_utf8_buffer())
		z.close_file()
	z.close()


static func _addon(dir: String, id: String, name: String, version: String, more := {}, files := {}) -> void:
	var m := {"id": id, "name": name, "version": version, "api": 1.7, "entry": "main.gd", "author": "Zenith", "description": "One."}
	m.merge(more, true)
	var all := {"addon.json": JSON.stringify(m), "main.gd": "extends Node\n"}
	all.merge(files)
	_zip(dir.path_join("%s_%s.zip" % [id, version]), all)


static func _pack(path: String, name: String, look := "") -> void:
	_zip(path, {"pack.json": JSON.stringify({"name": name, "version": "1.0.0", "look": look} if look != "" else {"name": name}), "a.glb": "x"})


## The models for a mod, in the models folder.
func _mod_pack(id: String, name: String, version: String) -> void:
	_zip(str(_app.packs.folder()).path_join(id + ".zip"), {id + "/pack.json": JSON.stringify({"id": id, "name": name + " Models (placeholder)", "version": version}), id + "/a.glb": "x"})
	_app.packs.emit_signal("changed")


## 0.3.3 as its download was: the looks' add-ons, and their packs beside Zenith's. 0.3.4 has neither, and the player has
## installed Cozy, with its models in it; a GrimIndustrial.zip was left in its models folder.
func _make_versions() -> void:
	for v: String in ["0.3.3", "0.3.4"]:
		var dir := str(_app.config.library_dir()).path_join(v)
		_write(dir.path_join(Installs.MARKER), "x")
		_write(dir.path_join(Paths.program_name()), "")
		_write(dir.path_join("BUILD.json"), JSON.stringify({"version": v, "channel": "public"}))
		_write(dir.path_join("addons/bundled.json"), JSON.stringify({"cozy-shaders": true, "grim-industrial": true, "tooltips": false} if v == "0.3.3" else {"tooltips": false}))
		_addon(dir.path_join("addons"), "tooltips", "Tooltips", "0.1.0")
		_pack(dir.path_join("models/Zenith.zip"), "Zenith")
		_pack(dir.path_join("models/Mine.zip"), "Mine")
		_pack(dir.path_join("models/GrimIndustrial.zip"), "GrimIndustrial", "grim-industrial/grim-static")
	var old := str(_app.config.library_dir()).path_join("0.3.3")
	_addon(old.path_join("addons"), "cozy-shaders", "Cozy shaders", "0.7.0")
	_addon(old.path_join("addons"), "grim-industrial", "Grim Industrial", "0.1.0")
	_pack(old.path_join("models/Cozy.zip"), "Cozy", "cozy-shaders/cozy")
	_app.installs.rescan()
	_app.installs.select(old)


func _frames(n := 8) -> void:
	for i in n:
		await process_frame


func _key(k: Key, shift := false) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.shift_pressed = shift
		e.pressed = down
		_view.push_input(e)
	await _frames(5)


func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		e.position = at
		e.global_position = at
		e.pressed = down
		_view.push_input(e, true)
	await _frames()


func _focus() -> Control:
	return _view.gui_get_focus_owner()


func _focus_key() -> String:
	return str(_focus().get_meta("focus_key", "")) if _focus() != null else ""


func _page(id: String) -> Control:
	return _app.get("_pages")[id][0]


func _by_key(under: Node, key: String) -> Control:
	for c in under.find_children("*", "Control", true, false):
		if str(c.get_meta("focus_key", "")) == key and (c as Control).is_visible_in_tree():
			return c
	return null


func _words(under: Node) -> String:
	var out := PackedStringArray()
	for l in under.find_children("*", "Control", true, false) if under != null else []:
		if (l is Label or l is Button or l is LinkButton) and (l as Control).is_visible_in_tree() and str(l.get("text")) != "":
			out.append(str(l.get("text")))
	return "\n".join(out)


func _buttons(under: Node) -> Array:
	return [] if under == null else under.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.is_visible_in_tree() and not b is CheckButton and b.text != "").map(func(b: Button) -> String: return b.text)


## The card of an entry in the grid.
func _card(shelf: Control, id: String) -> Control:
	var whole := _by_key(shelf.get("_grid"), id + "/open")
	return whole.get_parent() if whole != null else null


func _answer(text: String) -> void:
	var dialog := (_app.get("_dialogs") as Node).get_child(-1) if _app.dialog_open() else null
	for b in dialog.find_children("*", "Button", true, false) if dialog != null else []:
		if (b as Button).text == text:
			(b as Button).pressed.emit()
			await _frames()
			return
	check(false, "a question can be answered with \"%s\"" % text)


## The packs the Installed list shows, and the numbers at them.
func _listed() -> Array:
	return (_page("packs").get("_list") as Node).get_children().filter(func(c: Node) -> bool: return c.has_meta("pack")).map(func(c: Node) -> String: return c.get_meta("pack"))


func _numbers() -> Array:
	return (_page("packs").get("_list") as Node).get_children().filter(func(c: Node) -> bool: return c.has_meta("pack")).map(func(c: Node) -> String:
		return (c.get_child(0).get_child(0) as Label).text).filter(func(t: String) -> bool: return t != "")


func _saved(section: String, key: String) -> Variant:
	var c := ConfigFile.new()
	c.load(Paths.zenith_settings_file())
	return c.get_value(section, key, null)


# --- packs of add-ons that are off -------------------------------------------------------------------------------------

func _packs_033() -> void:
	var before := FileAccess.get_file_as_string(Paths.zenith_settings_file())
	_app.open_page("packs")
	await _frames()
	var rest := [MINE, ZENITH, "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio"]
	check(_listed() == rest, "0.3.3, both looks off: their packs aren't listed, the others are in their order", _listed())
	check(_numbers() == ["1", "2", "3", "4", "5", "6"], "and the numbers have no gap", _numbers())
	check(FileAccess.get_file_as_string(Paths.zenith_settings_file()) == before, "Zenith's settings are as they were")
	var words := _words(_page("packs").get("_list"))
	check(words.count("Cozy") == 1 and words.contains("Not listed: Cozy, GrimIndustrial."), "one line says where they are", words)
	_app.addons.set_on("cozy-shaders", true)
	await _frames(3)
	check(_listed() == [COZY] + rest and _numbers().size() == 7, "its add-on switched on: the pack is there at once, at its place", _listed())
	_app.addons.set_on("cozy-shaders", false)
	await _frames(3)
	check(_listed() == rest, "and off: gone at once", _listed())
	_app.zenith.set_value("graphics", "look_packs", false)
	_app.packs.emit_signal("changed")
	await _frames(3)
	check(_listed() == [COZY, GRIM] + rest, "\"Model packs follow look\" is off: 0.3.3 uses the two all the same, so they are listed", _listed())
	_app.packs.set_on(COZY, false)
	await _frames(3)
	check(_listed() == [GRIM] + rest, "until one is switched off", _listed())
	_app.packs.set_on(COZY, true)
	_app.zenith.set_value("graphics", "look_packs", true)
	_app.packs.emit_signal("changed")
	await _frames(3)
	check(_listed() == rest, "and it is on again: Zenith switches them itself", _listed())
	_app.packs.move(MINE, 1)
	await _frames(3)
	var order: Array = _saved("model_packs", "order")
	check(_listed().slice(0, 2) == [ZENITH, MINE] and order.slice(0, 2) == [COZY, GRIM] and _saved("model_packs", "off") == [], "the others moved meanwhile: the hidden ones keep their place and switch", [order, _saved("model_packs", "off")])
	_app.packs.move(MINE, -1)
	_app.addons.set_on("grim-industrial", true)
	await _frames(3)
	check(_listed().has(GRIM), "the other look", _listed())
	_app.addons.uninstall("grim-industrial")
	await _frames(3)
	check(not _listed().has(GRIM) and FileAccess.file_exists(str(_app.packs.folder()).path_join("GrimIndustrial.zip")), "its add-on uninstalled: gone from the list, and the file is still there", _listed())


# --- the cards ---------------------------------------------------------------------------------------------------------

## The version of Cozy Look that the shipped catalogue offers, so that a new one doesn't make this test wrong.
func _cozy_newest() -> String:
	return str(_app.catalog.entry("addon", "cozy-shaders")["latest"]["version"])


func _official() -> Control:
	return _page("addons").get("_official")


func _cards_033() -> void:
	_app.open_page("addons", {"tab": "official"})
	await _frames()
	var shelf := _official()
	var cozy := _card(shelf, "cozy-shaders")
	check(_words(cozy).contains("Version 0.7.0 · came with Zenith") and _words(cozy).contains(_cozy_newest() + " is newer") and _words(cozy).contains("Off"), "a card says the version there is, the newer one, and that it is off", _words(cozy))
	check(_buttons(cozy) == ["Update", "Uninstall"], "with Update and Uninstall", _buttons(cozy))
	var tips := _card(shelf, "tooltips")
	check(_words(tips).contains("Version 0.1.0 · came with Zenith") and not _words(tips).contains("newer") and _buttons(tips) == ["Uninstall"], "the newest one has only Uninstall", _words(tips))
	var none := _card(shelf, "cinematic-camera")
	check(_words(none).contains("Version 0.3.4 · 66 KB") and _words(none).contains("Not installed") and _buttons(none) == ["Install"], "one that isn't there: what Install brings", _words(none))
	var bare := (shelf.get("_grid") as Node).get_children().filter(func(c: Node) -> bool: return _buttons(c).is_empty())
	check(bare.is_empty(), "no card is without a button", bare.size())
	var on := _by_key(cozy, "cozy-shaders/on") as CheckButton
	await _click(on.get_global_rect().get_center())
	check(bool(_app.addons.item("cozy-shaders")["on"]) and str(shelf.get("_open")) == "" and _words(_card(shelf, "cozy-shaders")).contains("On"), "the switch on the card switches, and opens nothing", _words(_card(shelf, "cozy-shaders")))
	await _click((_by_key(_card(shelf, "tooltips"), "tooltips/uninstall")).get_global_rect().get_center())
	check(_app.dialog_open() and str(shelf.get("_open")) == "", "Uninstall asks first")
	await _answer("Uninstall")
	tips = _card(shelf, "tooltips")
	check(_app.addons.item("tooltips").is_empty() and _buttons(tips) == ["Install"] and _words(tips).contains("Not installed"), "then it is gone, and can be installed", _words(tips))
	_app.zenith.locked = true
	_app.addons.emit_signal("changed")
	await _frames()
	var held := _card(shelf, "cozy-shaders").find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text != "" or b is CheckButton)
	check(held.size() == 3 and held.all(func(b: Button) -> bool: return b.disabled and b.tooltip_text.contains("Zenith is running")), "nothing to press while Zenith runs, and why", held.size())
	_app.zenith.locked = false
	_app.addons.emit_signal("changed")
	await _frames()


# --- the list beside an entry ------------------------------------------------------------------------------------------

func _chosen(shelf: Control) -> Array:
	return (shelf.get("_items") as Array).filter(func(b: Button) -> bool: return b.button_pressed).map(func(b: Button) -> String: return str(b.get_meta("entry")))


func _inside(shelf: Control) -> Array:
	var room := _view.get_visible_rect()
	return shelf.find_children("*", "Control", true, false).filter(func(c: Control) -> bool:
		return c.is_visible_in_tree() and c.get_global_rect().end.x > room.end.x + 0.5).map(func(c: Control) -> String: return str(shelf.get_path_to(c)))


func _list_and_entry() -> void:
	var shelf := _official()
	var grid: ScrollContainer = shelf.get("_list")
	_view.size = Vector2i(1280, 560)
	await _frames()
	grid.scroll_vertical = 150
	await _frames()
	var place := grid.scroll_vertical
	var card := _card(shelf, "grim-industrial")
	for c: Node in (shelf.get("_grid") as Node).get_children():
		if (c as Control).get_global_rect().get_center().y > grid.global_position.y + 90.0:
			card = c
			break
	var id := str((card.get_child(0) as Node).get_meta("focus_key")).get_base_dir()
	check(place > 0, "the grid is scrolled", place)
	await _click(card.global_position + Vector2(4, card.size.y - 5.0))  # its very edge
	var side: Control = shelf.get("_side")
	var detail: Control = shelf.get("_detail")
	check(str(shelf.get("_open")) == id and detail.is_visible_in_tree(), "a press at a card's edge opens it", [shelf.get("_open"), id])
	check(side.is_visible_in_tree() and not grid.visible and side.get_global_rect().end.x <= detail.global_position.x and side.size.x < detail.size.x / 2.0, "the list is a narrow column at the left of it", [side.get_global_rect(), detail.get_global_rect()])
	check((shelf.get("_items") as Array).size() == (shelf.get("_grid") as Node).get_child_count(), "with everything in it")
	check(_chosen(shelf) == [id], "the open one is marked, alone", _chosen(shelf))
	check(_inside(shelf).is_empty(), "nothing is wider than the window", _inside(shelf))
	var next := (shelf.get("_items") as Array)[0] as Button
	(shelf.get("_side_scroll") as ScrollContainer).scroll_vertical = 0
	await _frames(3)
	await _click(next.get_global_rect().get_center())
	check(str(shelf.get("_open")) == str(next.get_meta("entry")) and _chosen(shelf) == [shelf.get("_open")] and side.is_visible_in_tree(), "a press on another in the list opens that one", [shelf.get("_open"), _chosen(shelf)])
	shelf.call("show_entry", id)
	await _frames()
	await _click((shelf.get("_close") as Button).get_global_rect().get_center())
	check(str(shelf.get("_open")) == "" and grid.is_visible_in_tree() and not detail.is_visible_in_tree() and grid.scroll_vertical == place, "Close brings the grid back, at the same place", [place, grid.scroll_vertical])
	_view.size = Vector2i(1280, 800)
	await _frames()

	shelf.call("show_entry", "cozy-shaders")
	await _frames()
	var words := _words(detail)
	check(words.contains("Version 0.7.0 · came with Zenith") and words.contains(_cozy_newest() + " is newer") and _buttons(detail).has("Update") and _buttons(detail).has("Uninstall"), "the entry has the versions and the buttons too", words)
	var line := (shelf.get("_items") as Array).filter(func(b: Button) -> bool: return str(b.get_meta("entry")) == "cozy-shaders")[0] as Button
	check(_words(line).contains("Version 0.7.0") and _words(line).contains("On") and _words(line).contains("Update"), "and the list what matters of it", _words(line))
	_app.addons.set_on("cozy-shaders", false)
	await _frames()
	check(_words(detail).contains("\nOff") and str(shelf.get("_open")) == "cozy-shaders", "a switch elsewhere shows at once", _words(detail))

	var find: LineEdit = shelf.get("_find")
	var sort: OptionButton = shelf.get("_sort")
	var tag: OptionButton = shelf.get("_tag")
	check(find.is_visible_in_tree() and sort.is_visible_in_tree(), "search and order stay over it")
	sort.select(1)
	sort.item_selected.emit(1)
	var look := range(tag.item_count).filter(func(i: int) -> bool: return tag.get_item_text(i) == "Look")[0] as int
	tag.select(look)
	tag.item_selected.emit(look)
	find.text = "shaders"
	find.text_changed.emit("shaders")
	await _frames()
	var names := (shelf.get("_items") as Array).map(func(b: Button) -> String: return str(b.get_meta("entry")))
	check(names == ["cell-shaded-shaders", "cinematic-shaders"], "both work on the list", names)
	shelf.call("show_entry", "cinematic-shaders")
	shelf.call("close_entry")
	await _frames()
	var cards := (shelf.get("_cards") as Array).map(func(b: Button) -> String: return str(b.get_meta("focus_key")).get_base_dir())
	check(find.text == "shaders" and tag.selected == look and sort.selected == 1 and cards == names, "and are as they were in the grid", [find.text, tag.selected, sort.selected, cards])
	find.text = "nothing has this"
	shelf.call("show_entry", "cozy-shaders")
	await _frames()
	check(_words(shelf.get("_names")).contains("Nothing matches") and (shelf.get("_detail") as Control).is_visible_in_tree(), "a search that finds nothing keeps the open one")
	shelf.call("_on_clear")
	sort.select(0)
	sort.item_selected.emit(0)
	shelf.call("close_entry")
	await _frames()


## Tab from one control to the next until it comes round: what it doesn't reach of the page.
func _unreached(shelf: Control) -> Array:
	var seen := {}
	var dark := []
	for i in 200:
		await _key(KEY_TAB)
		if _focus() == null or seen.has(_focus()):
			break
		seen[_focus()] = true
		if not _focus().has_focus(true):
			dark.append(_focus_key())
		var s: ScrollContainer = null
		for name: String in ["_list", "_side_scroll", "_detail_scroll"]:
			if (shelf.get(name) as Node).is_ancestor_of(_focus()):
				s = shelf.get(name)
		if s != null and not s.get_global_rect().grow(1.0).intersects(_focus().get_global_rect()):
			dark.append("out of sight: " + _focus_key())
	var left := shelf.find_children("*", "Control", true, false).filter(func(c: Control) -> bool:
		return c.is_visible_in_tree() and c.focus_mode == Control.FOCUS_ALL and not seen.has(c) and not (c is BaseButton and (c as BaseButton).disabled)).map(func(c: Control) -> String: return "%s %s" % [c, c.get_meta("focus_key", "")])
	return left + dark


func _keyboard() -> void:
	var shelf := _official()
	var cards: Array = shelf.get("_cards")
	(cards[0] as Control).grab_focus()
	await _key(KEY_RIGHT)
	check(_focus() == cards[1], "in the grid: right goes to the next card", _focus_key())
	await _key(KEY_DOWN)
	check(_focus() == cards[1 + (shelf.get("_grid") as GridContainer).columns], "down to the one under it", _focus_key())
	var missed: Array = await _unreached(shelf)
	check(missed.is_empty(), "Tab reaches everything on the cards, in sight and with its ring", missed)
	_view.size = Vector2i(1280, 480)
	await _frames()
	cards = shelf.get("_cards")
	(cards[-1] as Control).grab_focus()
	await _frames()
	var place := (shelf.get("_list") as ScrollContainer).scroll_vertical
	check(place > 0, "what the keyboard comes to is scrolled into sight", place)
	await _key(KEY_ENTER)
	var items: Array = shelf.get("_items")
	check(_focus() == items[-1] and _focus().has_focus(true) and str(shelf.get("_open")) == str(items[-1].get_meta("entry")), "Enter opens it, and the keyboard is on it in the list", _focus_key())
	await _key(KEY_UP)
	check(_focus() == items[-2] and str(shelf.get("_open")) == str(items[-2].get_meta("entry")) and _chosen(shelf) == [shelf.get("_open")], "up opens the one over it", [_focus_key(), shelf.get("_open")])
	await _key(KEY_DOWN)
	check(str(shelf.get("_open")) == str(items[-1].get_meta("entry")), "down the one under it", shelf.get("_open"))
	missed = await _unreached(shelf)
	check(missed.is_empty(), "Tab reaches everything of the list and the entry", missed)
	await _key(KEY_ESCAPE)
	if str(shelf.get("_open")) != "":  # the first one leaves the search field
		await _key(KEY_ESCAPE)
	check(str(shelf.get("_open")) == "" and _focus() == (shelf.get("_cards") as Array)[-1] and (shelf.get("_list") as ScrollContainer).scroll_vertical == place, "Esc goes back to its card, at the same place", [_focus_key(), place, (shelf.get("_list") as ScrollContainer).scroll_vertical])
	_view.size = Vector2i(1280, 800)
	await _frames()


# --- Community and Mods ------------------------------------------------------------------------------------------------

func _others() -> void:
	var data: Dictionary = _app.catalog.get("_data")
	var before := data.duplicate(true)
	var version := {"version": "2.0.0", "url": "https://example.org/x.zip", "sha256": "0".repeat(64), "size": 5000000, "released": "2030-01-01", "zenith_min": "0.3.0", "changes": "x"}
	for id: String in ["night-lamps", "far-lamps"]:
		(data["addons"] as Array).append({"id": id, "kind": "addon", "name": id.capitalize(), "author": "a player", "team": false, "summary": "Lamps.", "description": "Text.", "licence": "GPL-3.0", "versions": [version]})
	(data["packs"] as Array).append({"id": "mine", "kind": "pack", "name": "Mine", "author": "a player", "summary": "A pack.", "description": "Text.", "licence": "GPL-3.0", "versions": [version]})
	(data["packs"] as Array).append({"id": "rusty", "kind": "pack", "name": "Rusty", "author": "a player", "summary": "A pack.", "description": "Text.", "licence": "GPL-3.0", "versions": [version]})
	_addon(Paths.user_addons_dir(), "night-lamps", "Night lamps", "1.0.0", {"author": "a player"})
	_app.addons.emit_signal("changed")
	_app.open_page("addons", {"tab": "community"})
	await _frames()
	var shelf: Control = _page("addons").get("_shelf")
	var card := _card(shelf, "night-lamps")
	check(_words(card).contains("Version 1.0.0 · added by you") and _words(card).contains("2.0.0 is newer") and _buttons(card) == ["Update", "Uninstall"], "Community: the same on its cards", _words(card))
	await _click((_by_key(card, "night-lamps/on")).get_global_rect().get_center())
	check(_app.dialog_open() and not bool(_app.addons.item("night-lamps")["on"]), "somebody else's program is asked about before it is switched on")
	await _answer("Switch on")
	check(bool(_app.addons.item("night-lamps")["on"]) and _words(_card(shelf, "night-lamps")).contains("On"), "and is on then")
	await _opens(shelf, "far-lamps", "Community")

	_app.open_page("packs", {"tab": "community"})
	await _frames()
	shelf = _page("packs").get("_shelf")
	card = _card(shelf, "mine")
	check(_buttons(card) == ["Update", "Uninstall"] and _by_key(card, "mine/on") != null and _buttons(_card(shelf, "rusty")) == ["Install"], "packs too", [_words(card), _words(_card(shelf, "rusty"))])
	await _click((_by_key(card, "mine/on")).get_global_rect().get_center())
	check((_saved("model_packs", "off") as Array).has(MINE) and _words(_card(shelf, "mine")).contains("Off"), "a pack's switch is the one of the Installed list", _saved("model_packs", "off"))
	_app.packs.set_on(MINE, true)
	await _opens(shelf, "rusty", "Community packs")
	await _without_a_version(shelf)
	await _pack_that_waits(shelf)
	await _long_text()

	_models_out({"ks-power-models": _models_version("0.2.0")})
	_app.open_page("packs", {"tab": "mods"})
	await _frames(20)
	shelf = _page("packs").get("_mods")
	card = _card(shelf, "ks-power-models")
	check(_words(card).contains("Version 0.2.0 · 5.6 MB") and _words(card).contains("Needs Zenith 0.3.4 or newer; you have 0.3.3.") and _buttons(card).is_empty(), "Mods, with 0.3.3: what is out, and what it needs", _words(card))
	_bar_on_every_card(shelf)
	await _why_in_sight(shelf)
	await _too_old_for_models()
	_app.addons.uninstall("night-lamps")
	for key: String in before:
		data[key] = before[key]
	_app.catalog.emit_signal("changed")
	await _frames()


## A pack whose pack.json has no version: where it is from, in the words a version has beside it.
func _without_a_version(shelf: Control) -> void:
	check(_words(_card(shelf, "mine")).split("\n").has("Added by you"), "a pack without a version: where it is from", _words(_card(shelf, "mine")))
	var acts := Actions.new(_app, _app.packs, true)
	check(acts.version({}, {"version": "", "removable": false}) == "Came with Zenith", "and only the first letter is a capital", acts.version({}, {"version": "", "removable": false}))
	shelf.call("show_entry", "mine")
	await _frames()
	var line := (shelf.get("_items") as Array).filter(func(b: Button) -> bool: return str(b.get_meta("entry")) == "mine")[0] as Button
	check(_words(line).split("\n").has("Added by you") and not _words(line).contains("Version"), "the same in the list beside it", _words(line))
	shelf.call("close_entry")
	await _frames()


## A community pack that goes with an add-on's look, while that add-on is off: it is there, and Zenith doesn't use it.
func _pack_that_waits(shelf: Control) -> void:
	var file := str(_app.packs.folder()).path_join("rusty.zip")
	_pack(file, "Rusty", "night-lamps/rust")
	_app.packs.emit_signal("changed")
	await _frames()
	check(_words(_card(shelf, "rusty")).contains("\nOn") and _buttons(_card(shelf, "rusty")) == ["Update", "Uninstall"], "a pack of an add-on that is on", _words(_card(shelf, "rusty")))
	_app.addons.set_on("night-lamps", false)
	await _frames()
	var card := _card(shelf, "rusty")
	check(_words(card).contains("Installed, waits for its add-on") and _words(card).contains("Version 1.0.0 · added by you") and _buttons(card) == ["Update", "Uninstall"] and _by_key(card, "rusty/on") == null,
		"switched off: the pack is still installed and waits, with Uninstall and without a switch", [_words(card), _buttons(card)])
	shelf.call("show_entry", "rusty")
	await _frames()
	var line := (shelf.get("_items") as Array).filter(func(b: Button) -> bool: return str(b.get_meta("entry")) == "rusty")[0] as Button
	check(_words(shelf.get("_detail")).contains("Night lamps") and _words(line).contains("Waits"), "in full: which add-on that is", [_words(shelf.get("_detail")).left(300), _words(line)])
	_app.addons.uninstall("night-lamps")
	await _frames()
	check(_words(shelf.get("_detail")).contains("Night Lamps"), "also when that isn't installed: its name in the catalogue", _words(shelf.get("_detail")).left(300))
	_addon(Paths.user_addons_dir(), "night-lamps", "Night lamps", "1.0.0", {"author": "a player"})
	_by_key(shelf.get("_detail"), "rusty/uninstall").emit_signal("pressed")
	await _frames()
	await _answer("Uninstall")
	check(not FileAccess.file_exists(file) and _buttons(shelf.get("_detail")).has("Install"), "and it can be uninstalled", _buttons(shelf.get("_detail")))
	shelf.call("close_entry")
	await _frames()


## A description so long that it takes some frames until all of it is there keeps its place when something changes.
func _long_text() -> void:
	for e: Dictionary in _app.catalog.get("_data")["addons"]:
		if str(e["id"]) == "far-lamps":
			e["description"] = "Lamps that light the way, and a few words more so that it takes a line or two of the page.\n\n".repeat(400)
	_app.catalog.emit_signal("changed")
	_app.open_page("addons", {"tab": "community", "entry": "far-lamps"})
	var shelf: Control = _page("addons").get("_shelf")
	var scroll: ScrollContainer = shelf.get("_detail_scroll")
	await _until_long(scroll)
	scroll.scroll_vertical = 9000
	await _frames()
	_app.addons.emit_signal("changed")
	await _frames(1)
	_app.addons.emit_signal("changed")  # and once more, while it isn't all there yet
	await _until_long(scroll)
	await _frames()
	check(scroll.scroll_vertical == 9000, "a very long description keeps its place when something changes", scroll.scroll_vertical)
	_app.addons.emit_signal("changed")
	shelf.call("show_entry", "night-lamps")
	await _frames(20)
	check(scroll.scroll_vertical == 0, "and another one begins at its top", scroll.scroll_vertical)
	shelf.call("close_entry")
	await _frames()


func _until_long(scroll: ScrollContainer) -> void:
	var until := Time.get_ticks_msec() + 20000
	while scroll.get_v_scroll_bar().max_value < 12000.0 and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()


## Nobody shall take our models for the mod author's: PLACEHOLDER stands above the picture, and only the bar's empty sides are cut.
func _bar_on_every_card(shelf: Control) -> void:
	var pictures := (shelf.get("_grid") as Node).find_children("*", "TextureRect", true, false).filter(func(n: Node) -> bool: return n.has_meta("mod_picture"))
	var without := pictures.filter(func(p: TextureRect) -> bool:
		var bar := p.get_parent().get_child(0) as TextureRect
		return bar == p or bar.texture == null or not bar.is_visible_in_tree() or bar.get_global_rect().end.y > p.get_global_rect().position.y \
			or bar.size.x > bar.size.y * bar.texture.get_width() / bar.texture.get_height())
	check(pictures.size() >= 8 and without.is_empty(), "every mod's card has the PLACEHOLDER bar, whole, above its picture", [pictures.size(), without.map(func(p: Node) -> String: return p.get_meta("mod_picture"))])


## A pack this Zenith is too old for has no Install: the reason comes before the mods and pictures, which fill the page, and
## the list beside it has it short enough to be read.
func _why_in_sight(shelf: Control) -> void:
	shelf.call("show_entry", "ks-power-models")
	await _frames(20)
	var said := _words(shelf.get("_detail"))
	var why := said.find("Needs Zenith 0.3.4 or newer; you have 0.3.3.")
	check(why >= 0 and why < said.find("Made for the") and not _buttons(shelf.get("_detail_head")).has("Install"), "an open pack says first why it can't be installed", said.left(300).replace("\n", " / "))
	var cut: Array = []
	for b: Button in shelf.get("_items"):
		var under: Label = b.get("under")
		if under.get_theme_font("font").get_string_size(under.text, HORIZONTAL_ALIGNMENT_LEFT, -1, under.get_theme_font_size("font_size")).x > under.size.x:
			cut.append(under.text)
	var line := (shelf.get("_items") as Array).filter(func(b: Button) -> bool: return str(b.get_meta("entry")) == "ks-power-models")[0] as Button
	check(cut.is_empty() and _words(line).contains("Needs Zenith 0.3.4 or newer"), "and nothing in the list beside it is cut off", [cut, _words(line)])
	shelf.call("close_entry")
	await _frames()


## 0.3.3 doesn't take add-ons that are only models: the reason is said, not only that something is wrong.
func _too_old_for_models() -> void:
	_app.open_page("addons", {"tab": "community"})
	await _frames()
	var shelf: Control = _page("addons").get("_shelf")
	shelf.call("close_entry")
	_addon(Paths.user_addons_dir(), "far-lamps", "Far lamps", "2.0.0", {"entry": "", "model_pack": "models", "api": 1.91}, {"models/a.glb": "x"})
	_app.addons.emit_signal("changed")
	await _frames()
	var card := _card(shelf, "far-lamps")
	check(_words(card).contains("Installed, but needs Zenith 0.3.4 or newer") and not _words(card).contains("broken") and _buttons(card).has("Uninstall"), "installed by hand with 0.3.3: it isn't broken, it needs a newer Zenith", _words(card))
	shelf.call("show_entry", "far-lamps")
	await _frames()
	var said := _words(shelf.get("_detail"))
	check(said.contains("Zenith can't use it: it needs Zenith 0.3.4 or newer."), "in full too", said.left(400))
	_app.addons.uninstall("far-lamps")
	_addon(Paths.user_addons_dir(), "far-lamps", "Far lamps", "2.0.0", {"entry": "", "model_pack": "models", "api": 1.91})
	_app.addons.emit_signal("changed")
	await _frames()
	card = (shelf.get("_items") as Array).filter(func(b: Button) -> bool: return str(b.get_meta("entry")) == "far-lamps")[0]
	said = _words(shelf.get("_detail"))
	check(said.contains("Installed, but broken") and said.contains("Zenith can't use it: its model pack folder is missing from the zip.") and _words(card).contains("Broken"), "one that is broken: what is wrong with it", [said.left(400), _words(card)])
	_app.addons.uninstall("far-lamps")
	shelf.call("close_entry")
	await _frames()


## A press on a card where nothing else is, brought into sight first as a player would.
func _press_card(shelf: Control, id: String) -> void:
	(shelf.get("_list") as ScrollContainer).ensure_control_visible(_card(shelf, id))
	await _frames(3)
	await _click(_card(shelf, id).global_position + Vector2(8, 60))


func _opens(shelf: Control, id: String, what: String) -> void:
	await _press_card(shelf, id)
	check(str(shelf.get("_open")) == id and (shelf.get("_side") as Control).is_visible_in_tree() and _chosen(shelf) == [id] and _inside(shelf).is_empty(), "%s: a card opens beside its list" % what, [shelf.get("_open"), _inside(shelf)])
	await _key(KEY_ESCAPE)
	check(str(shelf.get("_open")) == "" and (shelf.get("_list") as Control).is_visible_in_tree(), "%s: Esc goes back" % what)


# --- the smallest window -----------------------------------------------------------------------------------------------

func _small_window() -> void:
	_view.size = Vector2i(_app.SMALLEST)
	_app.open_page("addons", {"tab": "official"})
	await _frames()
	var shelf := _official()
	check(_inside(shelf).is_empty(), "the smallest window: the cards fit", _inside(shelf))
	for c: Control in (shelf.get("_grid") as Node).get_children():
		for b in c.find_children("*", "Button", true, false):
			if not c.get_global_rect().grow(0.5).encloses((b as Control).get_global_rect()):
				check(false, "a button stays on its card", [b.get_meta("focus_key", ""), c.get_global_rect(), (b as Control).get_global_rect()])
	var grid: ScrollContainer = shelf.get("_list")
	grid.scroll_vertical = 100
	await _frames(3)
	await _click(_card(shelf, "tooltips").get_global_rect().get_center())
	var detail: Control = shelf.get("_detail")
	check(str(shelf.get("_open")) != "" and not (shelf.get("_side") as Control).is_visible_in_tree() and detail.size.x >= shelf.size.x - 1.0 and _inside(shelf).is_empty(), "an entry has the whole width", [detail.size, shelf.size, _inside(shelf)])
	check((shelf.get("_detail_scroll") as Control).size.y >= 200.0, "and room to read", (shelf.get("_detail_scroll") as Control).size)
	var back: Button = shelf.get("_close")
	check(back.text == "Back to the list" and _focus() == back, "with a way back, where the keyboard is", [back.text, _focus_key()])
	_view.size = Vector2i(1280, 800)
	await _frames()
	check((shelf.get("_side") as Control).is_visible_in_tree() and (shelf.get("_close") as Button).text == "Close" and (shelf.get("_items") as Array).size() > 5, "made wider, the list comes beside it")
	_view.size = Vector2i(_app.SMALLEST)
	await _frames()
	await _click((shelf.get("_close") as Button).get_global_rect().get_center())
	check(str(shelf.get("_open")) == "" and grid.is_visible_in_tree() and grid.scroll_vertical == 100, "and back at the same place", grid.scroll_vertical)
	_view.size = Vector2i(1280, 800)
	await _frames()


# --- 0.3.4: the looks are add-ons of the player's, Cozy with its models in it --------------------------------------------

func _zenith_034() -> void:
	_addon(Paths.user_addons_dir(), "cozy-shaders", "Cozy shaders", _cozy_newest(), {"model_pack": "models", "api": 1.91}, {"models/pack.json": '{"name": "Cozy", "look": "cozy-shaders/cozy"}', "models/a.glb": "x"})
	_app.zenith.set_value("addons", "cozy-shaders", false)
	_app.installs.select(str(_app.config.library_dir()).path_join("0.3.4"))
	_app.open_page("packs", {"tab": "installed"})
	_page("packs").call("open_tab", 0)
	await _frames()
	var looks := func() -> Array: return _listed().filter(func(id: String) -> bool: return id in ["addon:cozy-shaders", COZY, GRIM])
	check(looks.call() == [], "0.3.4, Cozy off and Grim Industrial not installed: neither pack is listed", _listed())
	check(_words(_page("packs").get("_list")).contains("Not listed: GrimIndustrial, Cozy Look."), "the line names both, an installed newest Cozy shaders as the catalogue does", _words(_page("packs").get("_list")))
	_app.zenith.set_value("graphics", "look_packs", false)
	_app.packs.emit_signal("changed")
	await _frames(3)
	check(looks.call() == [], "also with \"Model packs follow look\" off: 0.3.4 doesn't use them then", _listed())
	_app.zenith.set_value("graphics", "look_packs", true)
	_app.addons.set_on("cozy-shaders", true)
	await _frames(3)
	check(looks.call() == ["addon:cozy-shaders"], "Cozy switched on: its models are a pack", _listed())
	var numbers := _numbers()
	check(numbers == range(1, numbers.size() + 1).map(func(i: int) -> String: return str(i)), "without a gap in the numbers", numbers)
	_app.open_page("addons", {"tab": "official"})
	await _frames()
	var card := _card(_official(), "cozy-shaders")
	check(_words(card).contains("Version %s · added by you" % _cozy_newest()) and _buttons(card) == ["Uninstall"], "its card: the newest version, and Uninstall", _words(card))
	card = _card(_official(), "grim-industrial")
	check(_words(card).contains("Not installed") and _buttons(card) == ["Install"], "the other's: Install", _words(card))
	_app.addons.set_on("cozy-shaders", false)
	_app.open_page("packs")
	await _frames()
	check(looks.call() == [], "and off again: gone", _listed())
	_app.addons.set_on("cozy-shaders", true)
	_app.addons.uninstall("cozy-shaders")
	await _frames()
	check(looks.call() == [], "uninstalled while it is on: gone", _listed())


# --- the models for Factorio's mods: the same as Official ----------------------------------------------------------------

func _models_version(version: String, needs := "0.3.4") -> Dictionary:
	return {"version": version, "url": "http://127.0.0.1:9/x.zip", "sha256": "0".repeat(64), "size": 5900000, "released": "2030-01-01", "zenith_min": needs, "changes": ""}


## As if GitHub had answered with these packs (mod_models_test.gd has the rest).
func _models_out(packs: Dictionary) -> void:
	var models: RefCounted = _app.catalog.mod_models
	models._packs = {}
	for id: String in packs:
		models._packs[id.replace("-", "_")] = packs[id]
	models._known = true


## An update that is being downloaded: neither it nor Uninstall can be pressed, on the card and in full.
func _while_it_downloads(shelf: Control) -> void:
	var held := func(under: Node) -> Array:
		return ["install", "uninstall"].map(func(what: String) -> Array:
			var b := _by_key(under, "flare-stack-models/" + what) as Button
			return [b.text, b.disabled] if b != null else [])
	check(held.call(_card(shelf, "flare-stack-models")) == [["Update", false], ["Uninstall", false]], "before an update both can be pressed", held.call(_card(shelf, "flare-stack-models")))
	await _click(_by_key(_card(shelf, "flare-stack-models"), "flare-stack-models/install").get_global_rect().get_center())
	var card: Array = held.call(_card(shelf, "flare-stack-models"))
	shelf.call("show_entry", "flare-stack-models")
	await _frames()
	check(_app.packs.busy("flare-stack-models") and card == [["Installing…", true], ["Uninstall", true]] and held.call(shelf.get("_detail")) == card, "while it is downloaded neither can, on the card and in full", [card, held.call(shelf.get("_detail"))])
	for b: Button in (_app.get("_jobs") as Node).find_children("*", "Button", true, false):
		b.pressed.emit()  # Cancel
	var until := Time.get_ticks_msec() + 15000
	while _app.packs.busy("flare-stack-models") and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()
	check(held.call(shelf.get("_detail")) == [["Update", false], ["Uninstall", false]], "and after it both can again", held.call(shelf.get("_detail")))
	shelf.call("close_entry")
	await _frames()


## Models that aren't released, which the player has put there: their version and switch, and no note that they aren't out.
func _by_hand(shelf: Control) -> void:
	_mod_pack("cargo-ships-models", "Cargo Ships", "0.1.0")
	shelf.call("show_entry", "cargo-ships-models")
	await _frames()
	var detail: Control = shelf.get("_detail")
	check(_words(detail).contains("Version 0.1.0 · added by you") and not _words(detail).contains("Not released yet."), "put there by hand: nothing says that it isn't released", _words(detail).left(400))
	_by_key(detail, "cargo-ships-models/uninstall").emit_signal("pressed")
	await _frames()
	check(_words(_app.get("_dialogs")).contains("It can't be installed again from the launcher yet."), "Uninstall says that there is no way back yet", _words(_app.get("_dialogs")))
	await _answer("Uninstall")
	check(_words(detail).contains("Not released yet.") and _app.packs.item("cargo-ships-models").is_empty(), "then the note is there again", _words(detail).left(400))
	shelf.call("show_entry", "flare-stack-models")
	await _frames()
	_by_key(detail, "flare-stack-models/uninstall").emit_signal("pressed")
	await _frames()
	check(not _words(_app.get("_dialogs")).contains("again"), "and nothing of that for one that is out", _words(_app.get("_dialogs")))
	await _answer("Cancel")
	shelf.call("close_entry")
	await _frames()


## With 0.3.4: one installed and older than what is out, one that isn't there, and the others not released yet.
func _mods_tab() -> void:
	_models_out({"flare-stack-models": _models_version("0.2.0"), "ks-power-models": _models_version("0.2.0")})
	_mod_pack("flare-stack-models", "Flare Stack", "0.1.0")
	_view.size = Vector2i(1280, 800)
	_app.open_page("packs", {"tab": "mods"})
	await _frames(20)
	var shelf: Control = _page("packs").get("_mods")
	(shelf.get("_find") as LineEdit).text = ""
	shelf.call("fill")
	await _frames()

	var card := _card(shelf, "flare-stack-models")
	check(_words(card).contains("Version 0.1.0 · added by you") and _words(card).contains("0.2.0 is newer") and _words(card).contains("\nOn") and _buttons(card) == ["Update", "Uninstall"], "Mods: the version there is, the newer one, on or off, Update and Uninstall", _words(card))
	card = _card(shelf, "ks-power-models")
	check(_words(card).contains("Version 0.2.0 · 5.6 MB") and _words(card).contains("Not installed") and _buttons(card) == ["Install"], "one that is out: Install, with its version and size", _words(card))
	var waits := _card(shelf, "cargo-ships-models")
	check(_words(waits).contains("Not released yet.") and _buttons(waits).is_empty(), "one that isn't out says so", _words(waits))
	var at := func(c: Control, text: String) -> float:
		var l := c.find_children("*", "Label", true, false).filter(func(x: Label) -> bool: return x.text == text)[0] as Label
		return snappedf(c.get_global_rect().end.y - l.get_global_rect().end.y, 1.0)
	check(absf(at.call(waits, "Not released yet.") - at.call(card, "Not installed")) <= 10.0, "at the same place, at the foot of its card", [at.call(waits, "Not released yet."), at.call(card, "Not installed")])
	for id: String in ["flare-stack-models", "ks-power-models", "cargo-ships-models"]:
		var words := _words(_card(shelf, id))
		check(words.contains("Unofficial placeholder, not made or endorsed by the mod's author.") and words.contains("For the mod") and words.contains("by ") and _by_key(_card(shelf, id), id + "/mod0") is LinkButton,
			"%s: the mod, its author, its link and the mark" % id, words)

	await _click(_by_key(_card(shelf, "flare-stack-models"), "flare-stack-models/on").get_global_rect().get_center())
	check(not bool(_app.packs.item("flare-stack-models")["on"]) and str(shelf.get("_open")) == "" and not _app.dialog_open(), "its switch switches, asks nothing and opens nothing")
	await _click(_by_key(_card(shelf, "ks-power-models"), "ks-power-models/install").get_global_rect().get_center())
	check(str(shelf.get("_open")) == "" and _app.packs.busy("ks-power-models") and _buttons(_card(shelf, "ks-power-models")) == ["Installing…"], "Install installs, says so on the card and opens nothing", _buttons(_card(shelf, "ks-power-models")))
	for b: Button in (_app.get("_jobs") as Node).find_children("*", "Button", true, false):
		b.pressed.emit()  # Cancel: nobody answers at that address
	var until := Time.get_ticks_msec() + 15000
	while _app.packs.busy("ks-power-models") and Time.get_ticks_msec() < until:
		await process_frame
	await _frames()
	check(_buttons(_card(shelf, "ks-power-models")) == ["Install"], "cancelled: it can be pressed again", _buttons(_card(shelf, "ks-power-models")))

	await _while_it_downloads(shelf)
	await _by_hand(shelf)
	await _opens(shelf, "cargo-ships-models", "Mods")
	shelf.call("show_entry", "flare-stack-models")
	await _frames()
	var detail: Control = shelf.get("_detail")
	var said := _words(detail)
	check(said.contains("Version 0.1.0 · added by you") and said.contains("0.2.0 is newer") and _buttons(detail).has("Update") and _buttons(detail).has("Uninstall") and _buttons(detail).has("View models"), "in full: versions and buttons", said)
	check(said.contains("Unofficial placeholder") and said.contains("by GotLag") and said.contains("Made for the mod") and _by_key(detail, "flare-stack-models/mod0") is LinkButton, "with the mod's author, its link and the mark", said)
	await _click(_by_key(detail, "flare-stack-models/uninstall").get_global_rect().get_center())
	check(_app.dialog_open() and _words(_app.get("_dialogs")).contains("The pack goes to the recycle bin.") and not _words(_app.get("_dialogs")).contains("again"), "Uninstall asks first", _words(_app.get("_dialogs")))
	await _answer("Uninstall")
	check(_app.packs.item("flare-stack-models").is_empty() and _buttons(detail).has("Install") and str(shelf.get("_open")) == "flare-stack-models", "then it can be installed again", _words(detail))
	shelf.call("close_entry")
	await _frames()

	_view.size = Vector2i(_app.SMALLEST)
	await _frames()
	check(_inside(shelf).is_empty(), "the smallest window: the cards fit", _inside(shelf))
	await _press_card(shelf, "ks-power-models")
	check(str(shelf.get("_open")) == "ks-power-models" and not (shelf.get("_side") as Control).is_visible_in_tree() and (shelf.get("_close") as Button).text == "Back to the list" and _inside(shelf).is_empty(), "and an entry has the page for itself", _inside(shelf))
	await _key(KEY_ESCAPE)
	_view.size = Vector2i(1280, 800)
	await _frames()
	_models_out({"ks-power-models": _models_version("0.3.0", "0.9.0")})
	_mod_pack("ks-power-models", "KS Power", "0.2.0")
	await _frames()
	card = _card(shelf, "ks-power-models")
	check(_words(card).contains("0.3.0 is newer, for Zenith 0.9.0 and newer") and _buttons(card) == ["Uninstall"], "a newer one that this Zenith can't use is named, without Update", _words(card))


func _dot() -> bool:
	return (_page("packs").get("_new") as Control).is_visible_in_tree()


func _news_of(page: Control) -> Array:
	return page.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == "New" and l.is_visible_in_tree())


## Models that came out: a dot at Model packs and at its Mods tab, "New" on their cards, and a card on the first page that leads
## there. Shown once, they are new no longer. Nothing is asked for.
func _new_ones() -> void:
	var nav: Object = _app.get("_pages_list")
	var marked := func() -> bool: return (nav.get("_news") as Dictionary).has(_app.get("_nav")["packs"])
	var home := func() -> String: return _words(_app.get("_pages")["play"][0].get("_notes"))
	var asked: int = _app.catalog.mod_models._asked_at
	_app.open_page("play")
	_app.config.set_value("packs", "seen", [])
	_models_out({})
	_app.catalog.changed.emit()
	await _frames()
	check(not marked.call() and not home.call().contains("New model pack"), "no models are out: nothing is new", home.call())
	_models_out({"ks-power-models": _models_version("0.2.0")})
	_app.catalog.changed.emit()
	await _frames()
	check(not marked.call(), "one that is there already isn't new")
	_models_out({"helicopter-models": _models_version("0.2.0", "0.9.0")})
	_app.catalog.changed.emit()
	await _frames()
	check(not marked.call(), "nor one this Zenith can't use")
	_models_out({"helicopter-models": _models_version("0.2.0"), "aircraft-models": _models_version("0.2.0")})
	await _app.call("_look_for_packs")  # as at the start, with what was kept
	await _frames()
	check(marked.call() and (_app.get("_nav")["packs"] as Button).accessibility_description != "", "two came out: Model packs is marked")
	check(home.call().contains("New model packs: 3D models for the mods Aircraft and HelicopterRevival."), "and the first page says which", home.call())
	_app.open_page("packs")
	_page("packs").call("open_tab", 0)
	await _frames()
	check(marked.call() and _dot() and _news_of(_page("packs")).is_empty(), "Installed: the dot is at the Mods tab, and stays", _news_of(_page("packs")).size())
	var shelf: Control = _page("packs").get("_mods")
	shelf.call("show_entry", "cargo-ships-models")
	(shelf.get("_find") as LineEdit).text = "cargo"
	_app.open_page("play")
	await _frames()
	for b: Button in (_app.get("_pages")["play"][0].get("_notes") as Node).find_children("*", "Button", true, false):
		if b.text == "See the models":
			await _click(b.get_global_rect().get_center())
	await _frames()
	check(_app.current_page == "packs" and shelf.is_visible_in_tree() and str(shelf.get("_open")) == "" and (shelf.get("_cards") as Array).size() == 8, "its button opens the whole list of mods, whatever was open or searched for", [_app.current_page, shelf.get("_open")])
	check(_news_of(_card(shelf, "aircraft-models")).size() == 1 and _news_of(_card(shelf, "helicopter-models")).size() == 1 and _news_of(_page("packs")).size() == 2 and not _dot(), "New on their cards and no others, and no dot at the tab", _news_of(_page("packs")).size())
	check(not marked.call() and _saved_seen() == ["aircraft-models", "helicopter-models"], "seen: the mark at Model packs goes, and it is kept", _saved_seen())
	shelf.call("fill")
	await _frames()
	check(_news_of(_page("packs")).size() == 2, "the cards keep it while the list is open")
	shelf.call("show_entry", "aircraft-models")
	await _frames()
	check(_news_of(shelf.get("_names")).size() == 2, "the list beside an open one has it too")
	shelf.call("close_entry")
	_app.open_page("play")
	await _frames()
	check(not home.call().contains("New model pack"), "the first page says it no more", home.call())
	_app.open_page("packs", {"tab": "mods"})
	await _frames()
	check(_news_of(_page("packs")).is_empty(), "and the cards have lost it", _news_of(_page("packs")).size())
	_models_out({"helicopter-models": _models_version("0.3.0"), "mining-drones-models": _models_version("0.2.0")})
	_app.open_page("play")
	_app.catalog.changed.emit()
	await _frames()
	check(home.call().contains("New model pack: 3D models for the mod Mining Drones."), "later one more: only that one, not a newer version", home.call())
	for b: Button in (_app.get("_pages")["play"][0].get("_notes") as Node).find_children("*", "Button", true, false):
		if b.text == "Not now":
			await _click(b.get_global_rect().get_center())
	await _frames()
	check(not marked.call() and not home.call().contains("New model pack"), "Not now: gone, with the mark", home.call())
	_models_out({})
	_app.config.set_value("packs", "seen", [])
	_app.config.set_value("packs", "looked", false)  # a launcher that was just downloaded, or updated from 1.0.0
	_app.catalog.changed.emit()
	await _frames()
	check(marked.call() and home.call().contains("Have a look at them under Model packs, Mods."), "never looked: the dot and the card, with nothing known from GitHub", home.call())
	_app.open_page("packs")
	_page("packs").call("open_tab", 0)
	await _frames()
	check(marked.call() and _dot(), "Installed isn't it: both dots stay")
	_page("packs").call("open_tab", 2)
	await _frames()
	check(not marked.call() and not _dot() and bool(_app.config.get_value("packs", "looked")), "the Mods tab is: gone, and kept")
	_models_out({"helicopter-models": _models_version("0.2.0")})
	_app.open_page("play")
	_app.catalog.changed.emit()
	await _frames()
	check(not marked.call() and not home.call().contains("Mods"), "GitHub's answer after the first look brings nothing back", home.call())
	_app.config.set_value("packs", "looked", false)
	_app.catalog.changed.emit()
	await _frames()
	for b: Button in (_app.get("_pages")["play"][0].get("_notes") as Node).find_children("*", "Button", true, false):
		if b.text == "Not now":
			await _click(b.get_global_rect().get_center())
	await _frames()
	check(not marked.call() and not home.call().contains("Have a look"), "Not now does for the first look too", home.call())
	check(_app.catalog.mod_models._asked_at == asked, "nothing of it asked the internet")


func _saved_seen() -> Array:
	var kept := ConfigFile.new()
	kept.load(Paths.config_file())
	var ids: Array = (kept.get_value("packs", "seen", []) as Array).duplicate()
	ids.sort()
	return ids
