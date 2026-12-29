extends SceneTree
## Add-ons' settings (core/addon_settings.gd, pages/addon_options.gd): the two lists read, a hostile one too, every value
## kept as Zenith's own _clean keeps it, and the view in the real window. Everything is written under --scratch=
## (launcher/tools/check.py gives the options).

const Args := preload("res://scripts/core/args.gd")
const AddonSettings := preload("res://scripts/core/addon_settings.gd")
const Paths := preload("res://scripts/core/paths.gd")

const CLIENT := "../../client/scripts/addons/addon_settings.gd"
const DEFS := [
	{"id": "count", "type": "number", "label": "Count", "section": "One", "note": "How many", "min": 1, "max": 40, "step": 1, "unit": "tiles", "max_label": "All", "integer": true, "default": 8},
	{"id": "blur", "type": "number", "label": "Blur", "section": "One", "note": "", "min": 0.05, "max": 1.0, "step": 0.3, "unit": "", "max_label": "", "integer": false, "default": 0.35},
	{"id": "free", "type": "number", "label": "Free", "section": "One", "note": "", "min": -2.0, "max": 2.0, "step": 0.0, "unit": "°", "max_label": "", "integer": false, "default": 0.0},
	{"id": "on", "type": "bool", "label": "On", "section": "", "note": "", "default": true},
	{"id": "size", "type": "choice", "label": "Size", "section": "Two", "note": "", "choices": [["Small", 0, "int"], ["Half", 0.5], ["Two", 2.0], ["Named", "x"]], "default": 0},
	{"id": "folder", "type": "text", "label": "Folder", "section": "Two", "note": "", "placeholder": "none", "default": ""},
]

var passed := 0
var failed := 0
var scratch := ""


func check(ok: bool, what: String, detail: Variant = "") -> void:
	passed += int(ok)
	failed += int(not ok)
	print("ok    " if ok else "FAIL  ", what, "" if ok else "  %s" % [detail])


func _initialize() -> void:
	scratch = Args.value("--scratch=").replace("\\", "/")
	if scratch == "" or not Paths.zenith_user_dir().begins_with(scratch) or not Paths.config_file().begins_with(scratch):
		print("FAIL  give --scratch, and --zenith-user-dir and --config inside it")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	_values()
	_shipped()
	_versions()
	_hostile()
	await _window()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _write(file: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	FileAccess.open(file, FileAccess.WRITE).store_string(text)


func _file(addons: Dictionary) -> String:
	return JSON.stringify({"format": 1, "addons": addons})


## Zenith's _clean and _same out of its source, to run them here, with the scripts they use.
func _zeniths() -> GDScript:
	var client := ProjectSettings.globalize_path("res://").path_join(CLIENT).simplify_path()
	var text := FileAccess.get_file_as_string(client).replace("\r", "")
	var from := text.find("static func _clean(")
	var to := text.find("\n\n\nfunc ", from)
	if from < 0 or to < from:
		return null
	var piece := text.substr(from, to - from) + "\n"
	var uses := {}  # name: the script. (Its res:// is the game's, not the launcher's: read as text, set below.)
	var line := RegEx.create_from_string("(?m)^const (\\w+) := preload\\(\"res://(.+?)\"\\)")
	for m in line.search_all(text.substr(0, from)):
		if RegEx.create_from_string("\\b%s\\b" % m.get_string(1)).search(piece) != null:
			var used := GDScript.new()
			used.source_code = FileAccess.get_file_as_string(client.get_slice("/scripts/", 0).path_join(m.get_string(2)))
			if used.source_code == "" or used.reload() != OK:
				return null
			uses[m.get_string(1)] = used
	var out := GDScript.new()
	out.source_code = "extends RefCounted\n\n" + "".join(uses.keys().map(func(n: String) -> String: return "static var %s: GDScript\n" % n)) + "\n\n" + piece
	if out.reload() != OK:
		return null
	for n: String in uses:
		out.set(n, uses[n])
	return out


func _values() -> void:
	var zenith := _zeniths()
	check(zenith != null, "Zenith's own _clean can be run")
	if zenith == null:
		return
	var read := AddonSettings.read(_file({"a-b": {"version": "1", "settings": DEFS}}))
	var mine: Array = (read.get("a_b", {}) as Dictionary).get("settings", [])
	check(mine.size() == DEFS.size(), "every type is read", mine)
	var wrong: Array = []
	for i in mine.size():
		var theirs: Dictionary = (DEFS[i] as Dictionary).duplicate(true)
		if theirs["type"] == "choice":
			theirs["choices"] = [["Small", 0], ["Half", 0.5], ["Two", 2.0], ["Named", "x"]]
		if typeof(mine[i]["default"]) != typeof(theirs["default"]) and theirs["type"] != "number" or mine[i]["default"] != theirs["default"] and theirs["id"] != "blur":
			wrong.append([theirs["id"], "default", mine[i]["default"]])
		for v: Variant in [true, false, 0, 1, 2, 3, 7.4, 7.6, 0.0, 0.33, 0.5, 0.349, 0.99, -5, 1.0e9, 39.9, "x", "y", "", " 12 ", "3", "0.5", "C:/a b/ü", null]:
			var a: Variant = zenith.call("_clean", theirs, v)
			var b: Variant = AddonSettings.clean(mine[i], v)
			if typeof(a) != typeof(b) or a != b:
				wrong.append([theirs["id"], v, a, b])
	check(wrong.is_empty(), "every value is what Zenith would keep, in its type", wrong)
	var said: Array = [[0, 8.0, "8 tiles"], [0, 40.0, "All"], [1, 0.6, "0.6"], [2, 0.351, "0.351°"], [2, 1.5, "1.5°"], [2, -0.0001, "0°"]].filter(
		func(c: Array) -> bool: return AddonSettings.number_text(mine[c[0]], c[1]) != c[2])
	check(said.is_empty(), "numbers are said as Zenith says them", said)


func _shipped() -> void:
	var at := Time.get_ticks_usec()
	var list := AddonSettings.read_file(AddonSettings.SHIPPED)
	print("      the shipped list is read in %d us (on a worker in the launcher)" % (Time.get_ticks_usec() - at))
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AddonSettings.SHIPPED))["addons"]
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog.json"))
	var wrong: Array = []
	for e: Dictionary in catalog["addons"]:
		if e.has("made_for"):
			continue  # only models
		var id := str(e["id"])
		var have: Dictionary = list.get(id.replace("-", "_"), {})
		if have.is_empty() or have["version"] != e["versions"][0]["version"]:
			wrong.append("%s: not of version %s; run launcher/tools/addon_settings.py" % [id, e["versions"][0]["version"]])
		elif (have["settings"] as Array).size() != (raw[id]["settings"] as Array).size():
			wrong.append("%s: some of its settings were left out" % id)
	check(wrong.is_empty(), "the shipped list has the catalogue's add-ons, whole", wrong)

	for id: String in AddonSettings.IN_ZENITH:
		var ids: Array = (list[id]["settings"] as Array).map(func(d: Dictionary) -> String: return d["id"])
		check((AddonSettings.IN_ZENITH[id] as Array).all(func(k: String) -> bool: return ids.has(k)), "%s still has the settings only Zenith can change" % id)


## Which list counts, for the version that is installed.
func _versions() -> void:
	var s: RefCounted = AddonSettings.new()
	s.set("_players", AddonSettings.read(_file({"a-b": {"version": "1.0", "settings": DEFS}, "own": {"version": "3", "settings": []}, "cinematic-camera": {"version": "0.3.4", "settings": []}})))
	s.set("_shipped", AddonSettings.read(_file({"a-b": {"version": "1.1", "settings": DEFS.slice(1)}, "cozy-shaders": {"version": "2", "settings": DEFS}})))
	var got := func(id: String, version: String) -> Array:
		var o: Dictionary = s.call("of", id, version)
		return [o.get("version"), o.get("fits")]
	check(got.call("a-b", "1.0") == ["1.0", true] and got.call("a-b", "1.1") == ["1.1", true], "the list of the installed version, whoever has it")
	check(got.call("a-b", "1.2") == ["1.0", false], "else what Zenith wrote, and that it is another version's")
	check(got.call("own", "3") == ["3", true] and (s.call("of", "nobody", "1") as Dictionary).is_empty(), "one that only Zenith knows, and one nobody does")
	check(s.call("of", "cozy-shaders", "2")["in_zenith"] == ["palette"] and s.call("of", "own", "3")["in_zenith"] == [], "what only Zenith can change")
	check(s.call("of", "cinematic-camera", "0.3.4")["puts_back"] == true and s.call("of", "cinematic-camera", "0.3.5")["puts_back"] == false, "the camera add-on's fault ends with its version")


func _hostile() -> void:
	for text: String in ["", "{", "[]", "3", "{\"format\": 2, \"addons\": {}}", "{\"format\": \"1\"}", "{\"format\": 1, \"addons\": []}"]:
		check(AddonSettings.read(text).is_empty(), "not a list: %s" % text)
	var settings: Array = [
		3, "x", null, [], {}, {"id": 3, "type": "bool"}, {"id": "", "type": "bool"}, {"id": "a]\nb=1", "type": "bool"}, {"id": "a\"b", "type": "bool"},
		{"id": "x".repeat(65), "type": "bool"}, {"id": "code", "type": "script", "label": "x"}, {"id": "none", "type": "choice", "choices": []},
		{"id": "lists", "type": "choice", "choices": [["a", {}], ["b", [1]], 5, ["c"]]}, {"id": "nochoices", "type": "choice"},
		{"id": "ok", "type": "bool", "label": "x".repeat(9999), "note": "[b]bold[/b]\nline\t\u0007two", "default": "yes", "section": 7},
		{"id": "ok", "type": "bool", "label": "again"},
		{"id": "num", "type": "number", "min": 5, "max": -5, "step": -1, "integer": true, "default": "much", "unit": {}},
		{"id": "huge", "type": "number", "min": -1e300, "max": 1e300, "step": 1e-300, "default": 1e300, "integer": true},
		{"id": "text", "type": "text", "default": 5, "placeholder": []},
	]
	for i in 1000:
		settings.append({"id": "more_%d" % i, "type": "bool", "label": "More"})
	var many := {"../up": {"settings": settings}, "UP": {"settings": []}, "flat": 3, "nolist": {"settings": {}}, "good-one": {"version": [], "settings": settings, "more_options": 1}}
	for i in 500:
		many["id-%d" % i] = {"settings": []}
	var out := AddonSettings.read(_file(many))
	check(out.size() == AddonSettings.MAX_ADDONS and out.keys().all(func(k: String) -> bool: return k == "good_one" or k.begins_with("id_")), "only so many add-ons, with ids that are ones", out.keys().slice(0, 5))
	var good: Dictionary = out.get("good_one", {"settings": []})
	var got: Array = good["settings"]
	check(got.size() == AddonSettings.MAX_SETTINGS and got.slice(0, 5).map(func(d: Dictionary) -> String: return d["id"]) == ["ok", "num", "huge", "text", "more_0"],
		"only so many settings, and only what can be one", got.slice(0, 6))
	check(good.get("version") == "" and good.get("more") == false, "a version that isn't text is none")
	if got.size() < 4:
		return
	check(str(got[0]["label"]).length() <= AddonSettings.MAX_NAME and got[0]["note"] == "[b]bold[/b] line two" and got[0]["default"] == false and got[0]["section"] == "", "texts are short single lines", got[0])
	check(got[1]["min"] == 5.0 and got[1]["max"] == 5.0 and got[1]["step"] == 0.0 and got[1]["integer"] == false and got[1]["default"] == 5.0, "a range that isn't one", got[1])
	check(got[2]["min"] == 0.0 and got[2]["max"] == 100.0 and is_finite(float(got[2]["default"])), "nor numbers out of this world", got[2])


# --- the view, in the launcher's window ------------------------------------------------------------------------------

func _frames(n := 4) -> void:
	for i in n:
		await process_frame


## Until update()'s worker is done and the list was filled with it.
func _settled(page: Control) -> void:
	for i in 300:
		await process_frame
		if page.app.addons.settings().ready() and not page._due:
			break
	await _frames(8)


func _button(under: Node, key: String) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if str(b.get_meta("focus_key", "")) == key:
			return b
	return null


func _window() -> void:
	var user := Paths.zenith_user_dir()
	for id in ["tooltips", "night-lamps", "stranger"]:
		_write(user + "/addons/%s/addon.json" % id, JSON.stringify({"id": id, "name": id.capitalize(), "version": "1.0.0", "api": 1.1, "entry": "main.gd", "author": "a player"}))
	_write(user + "/settings.cfg", "[meta]\n\naddons_off_by_default=true\n\n[addon_night_lamps]\n\ncount=99\nkept_by_it=5\nsize=2.0\n\n[other]\n\nx=1\n")
	_write(Paths.config_file(), "[network]\n\nmode=\"manual\"\n")
	_write(user + "/" + AddonSettings.FILE, _file({"night-lamps": {"version": "1.0.0", "settings": DEFS, "more_options": true}}))
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	check(main.addons.get("_settings") == null and not main.get("_pages").has("addons"), "nothing of it is loaded at the start")
	main.call("open_page", "addons")
	var page: Control = main.get("_pages")["addons"][0]
	await _settled(page)
	check(_button(page._list, "tooltips/settings") != null and _button(page._list, "night-lamps/settings") != null, "Settings from the shipped list and from the player's")
	check(_button(page._list, "stranger/settings") == null and page._list.find_children("*", "Label", true, false).any(
		func(l: Label) -> bool: return l.text.contains("once Zenith has run")), "one nobody knows says when its settings show")

	_button(page._list, "night-lamps/settings").pressed.emit()
	await _frames()
	var view: Control = page._options
	check(view.visible and not page._installed.visible and view._rows.size() == DEFS.size() and view._whole, "it opens in the list's place")
	var zenith: Object = main.zenith
	var entry := func(i: int) -> Dictionary: return view._rows[i]["entry"]
	check(view._value(entry.call(0)) == 40 and (view._rows[0]["reset"] as Button).visible and not (view._rows[3]["reset"] as Button).visible, "a stored value is shown as Zenith would take it")
	check(view.get_combined_minimum_size().x <= 700.0, "it fits the smallest window", view.get_combined_minimum_size())

	# Each control as the player uses it.
	var slider: HSlider = (view._rows[0]["box"] as Node).find_children("*", "HSlider", true, false)[0]
	slider.value = 12
	var toggle: CheckButton = (view._rows[3]["box"] as Node).find_children("*", "CheckButton", true, false)[0]
	toggle.button_pressed = false
	var options: OptionButton = (view._rows[4]["box"] as Node).find_children("*", "OptionButton", true, false)[0]
	options.select(0)
	options.item_selected.emit(0)
	var text: LineEdit = (view._rows[5]["box"] as Node).find_children("*", "LineEdit", true, false)[0]
	text.text = " C:/a b "
	text.text_submitted.emit(text.text)
	var blur: HSlider = (view._rows[1]["box"] as Node).find_children("*", "HSlider", true, false)[0]
	blur.value = 1.0
	var cfg := ConfigFile.new()
	cfg.load(user + "/settings.cfg")
	var s := "addon_night_lamps"
	check([cfg.get_value(s, "count"), cfg.get_value(s, "on"), cfg.get_value(s, "size"), cfg.get_value(s, "folder"), cfg.get_value(s, "blur")] == [12, false, 0, " C:/a b ", 0.95]
		and cfg.get_value(s, "count") is int and cfg.get_value(s, "size") is int, "each kind of control writes what Zenith would", cfg.encode_to_text())
	check(cfg.get_value(s, "kept_by_it") == 5 and cfg.get_value("other", "x") == 1, "the rest of the file stays")

	(view._rows[0]["reset"] as Button).pressed.emit()
	check(not zenith.has_value(s, "count") and slider.value == 8.0 and not (view._rows[0]["reset"] as Button).visible, "Reset removes the key")

	main.game.set("_settling", true)  # as while Zenith runs
	main.game.emit_signal("changed")
	await _frames()
	check(view._lock_note.visible and not slider.editable and toggle.disabled and options.disabled and not text.editable and view._reset_all.disabled, "while Zenith runs it is shown, not changeable")
	view._apply(entry.call(3), true)
	check(zenith.get_value(s, "on") == false, "and nothing is written")
	main.game.set("_settling", false)
	main.game.emit_signal("changed")
	await _frames()
	check(not view._lock_note.visible and slider.editable, "until it closes")
	check(not view._about.visible and view._reset_all.visible, "nothing special is said about ordinary settings")

	# Zenith changed values while it ran, and the text field has the keyboard.
	text.grab_focus()
	main.game.set("_settling", true)
	main.game.emit_signal("changed")
	cfg = ConfigFile.new()
	cfg.load(user + "/settings.cfg")
	cfg.set_value(s, "count", 33)
	cfg.set_value(s, "folder", "D:/new")
	cfg.save(user + "/settings.cfg")
	zenith.set("_stamp", 1)  # written within the same second here
	main.game.set("_settling", false)
	main.game.emit_signal("changed")
	await _frames()
	check(slider.value == 33.0 and text.text == "D:/new", "what Zenith changed is shown once it closes", [slider.value, text.text])
	text.release_focus()
	cfg.load(user + "/settings.cfg")
	check(cfg.get_value(s, "folder") == "D:/new", "a text field that was only looked at writes nothing")
	text.grab_focus()
	text.text = "E:/typed"
	text.text_changed.emit(text.text)
	text.release_focus()
	cfg.load(user + "/settings.cfg")
	check(cfg.get_value(s, "folder") == "E:/typed", "one that was typed in does when it is left")

	view._on_reset_all()
	await _frames()
	for b in main.find_children("*", "Button", true, false):
		if (b as Button).text == "Reset all" and b != view._reset_all:
			(b as Button).pressed.emit()
	await _frames(12)
	cfg = ConfigFile.new()
	cfg.load(user + "/settings.cfg")
	check(cfg.get_section_keys(s) == PackedStringArray(["kept_by_it"]) and toggle.button_pressed and view._reset_all.disabled, "Reset all removes every one of them, and no other key", cfg.encode_to_text())

	# Zenith wrote the list again while the view is open: another setting, and many.
	var more: Array = DEFS.slice(0, 1)
	for i in 299:
		more.append({"id": "n%d" % i, "type": "number", "label": "Setting %d" % i, "section": "", "note": "A note", "min": 0, "max": 9, "step": 1, "integer": true, "default": 1})
	_write(user + "/" + AddonSettings.FILE, _file({"night-lamps": {"version": "1.0.1", "settings": more}}))
	main.game.emit_signal("changed")
	var longest := 0
	for i in 600:
		var at := Time.get_ticks_usec()
		await process_frame
		longest = maxi(longest, Time.get_ticks_usec() - at)
		if view._rows.size() == 300 and view._whole:
			break
	check(view._rows.size() == 300 and view._whole, "a new list is taken in: %d rows" % view._rows.size())
	print("      300 rows: the longest frame took %.1f ms" % (longest / 1000.0))

	view.closed.emit()
	check(page._installed.visible and not view.visible and page._tabs.visible, "Back shows the list")
	DirAccess.remove_absolute(user + "/" + AddonSettings.FILE)
	main.call("open_page", "play")
	main.call("open_page", "addons")
	await _settled(page)
	check(_button(page._list, "night-lamps/settings") == null and _button(page._list, "tooltips/settings") != null, "without the player's list the shipped one is left")

	# Zenith's own window can take an add-on out too.
	_button(page._list, "tooltips/settings").pressed.emit()
	await _frames()
	check(view.visible and view.id == "tooltips", "another one's settings")
	check(view._about.visible and view._about.text.contains("not of the one you have"), "it says when they are another version's", view._about.text)
	DirAccess.remove_absolute(user + "/addons/tooltips/addon.json")
	DirAccess.remove_absolute(user + "/addons/tooltips")
	main.game.emit_signal("changed")
	await _settled(page)
	check(not view.visible and page._installed.visible and _button(page._list, "tooltips/settings") == null, "they close when the add-on is gone")
	main.queue_free()
	await _frames()
