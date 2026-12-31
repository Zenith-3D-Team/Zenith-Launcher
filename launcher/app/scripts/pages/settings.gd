extends "res://scripts/ui/page.gd"
## Zenith's most used settings (data/settings.json) and the launcher's own. Each row shows what Zenith would use now:
## the player's choice, else what is set in Factorio (as Zenith does it), else Zenith's default.

const Dlss := preload("res://scripts/core/dlss.gd")
const DlssView := preload("res://scripts/ui/dlss_view.gd")
const Fields := preload("res://scripts/ui/fields.gd")
const Installs := preload("res://scripts/core/installs.gd")
const MenuEntry := preload("res://scripts/core/menu_entry.gd")
const Net := preload("res://scripts/core/net.gd")
const Picker := preload("res://scripts/ui/picker.gd")
const Versions := preload("res://scripts/pages/versions.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")
const DATA := "res://data/settings.json"
const CATALOG_KEY := "res://data/catalog_key.pub"
const LAUNCHER := "Launcher"
## Not a setting of Zenith's: NVIDIA's files in the version in use. Under Upscaling, on Windows.
const DLSS_ROW := {"section": "launcher", "key": "dlss", "launcher": true, "type": "dlss", "label": "Get DLSS", "words": "nvidia upscaler rtx nvngx streamline quality performance", "default": "",
	"help": "NVIDIA DLSS needs files that you download from NVIDIA yourself. The launcher checks them and puts them into the version you play."}
const OLD_NAMES := {"Saves": "Factorio and saves"}  # of a group, for whoever still opens it by that
const MARKED := 2.0  # seconds a row that was asked for stands out
const LATER := ["geometry_detail", "water", "ore_ground", "grass_blades"]  # in the presets since 0.3.4 or later: an older Zenith never writes them

var _groups: Array = []  # [title, its button, its box, [row, ...]]; a row: {entry, box, words, set: Callable, reset: Button}
var _presets := {}
var _entries := {}  # "section/key" -> its entry
var _rows := {}  # "section/key" -> its row
var _group := "Video"
var _search: LineEdit
var _lock_note: Control
var _nothing: Label
var _scroll: ScrollContainer
var _fields := Fields.new()
var _dragged := {}  # "section/key" -> where its slider is now, or what is about to be saved
var _unified := false  # Zenith has one "Render distance" instead of View distance and Distant horizon


func build() -> void:
	subtitle = "Zenith's most used settings"
	_fields.apply = _apply
	_fields.reset = _reset
	_fields.value_of = _value
	_fields.accept = _accept
	_fields.words = _words
	_fields.top = _top
	_fields.dragged = _on_drag
	_fields.version = func() -> String: return str((app.installs.current() as Dictionary).get("version", ""))
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	_presets = data["presets"]
	_search = LineEdit.new()
	_search.placeholder_text = "Search the settings"
	_search.accessibility_name = "Search the settings"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _show_group())
	add_child(_search)
	for entry: Dictionary in data["linked"]:
		_entries[_id(entry)] = entry
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 0)  # this and `narrow`: all fit on one line of the smallest window
	Ui.strip(tabs)
	add_child(tabs)
	_lock_note = Ui.note("Zenith is running and keeps its settings to itself meanwhile. Change them in Zenith, or close it first.")
	add_child(_lock_note)
	var parts := Ui.page_list(6)
	_scroll = parts[0]
	_scroll.follow_focus = true
	add_child(_scroll)
	var buttons := ButtonGroup.new()
	for g: Dictionary in (data["groups"] as Array) + [{"title": LAUNCHER, "settings": _launcher_entries()}]:
		var title_here := str(g["title"])
		var tab := Ui.button(title_here, _open_group.bind(title_here))
		tab.theme_type_variation = "Nav"
		tab.toggle_mode = true
		tab.button_group = buttons
		tabs.add_child(tab)
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var narrow := tab.get_theme_stylebox(state).duplicate() as StyleBox
			narrow.content_margin_left = 8.0
			narrow.content_margin_right = 8.0
			tab.add_theme_stylebox_override(state, narrow)
		var box := Ui.column([Ui.section(title_here)], 6)
		(parts[1] as VBoxContainer).add_child(box)
		var rows: Array = []
		for entry: Dictionary in g["settings"]:
			var id := _id(entry)
			_entries[id] = entry
			if entry.has("unified"):
				entry["apart"] = entry.duplicate()
			if id == "graphics/resolution":
				var screen := int(app.zenith.get_value("graphics", "screen", -1))
				entry["options"] = sizes(entry["options"], DisplayServer.screen_get_size(screen if screen >= 0 else DisplayServer.SCREEN_PRIMARY))
			if id == "graphics/upscaler" and Dlss.possible():  # else there is no such row
				entry["help"] = str(entry["help"]) + " NVIDIA DLSS is turned on under Get DLSS."
			var row := _row(entry)
			row["words"] = str(row["words"]) + " " + title_here.to_lower()
			_rows[id] = row
			rows.append(row)
			box.add_child(row["box"])
			if id == "graphics/upscaler" and Dlss.possible():
				var dlss := _fields.row(DLSS_ROW, _dlss())
				dlss["words"] = str(dlss["words"]) + " " + title_here.to_lower()
				_rows[_id(DLSS_ROW)] = dlss
				rows.append(dlss)
				box.add_child(dlss["box"])
		_groups.append([title_here, tab, box, rows])
	_nothing = Ui.empty("No setting here has those words. Zenith's own Settings has every setting there is.")
	(parts[1] as VBoxContainer).add_child(_nothing)
	app.game.changed.connect(_on_outside)
	app.zenith.changed.connect(func(_s: String, _k: String) -> void: _on_outside())
	app.config.changed.connect(func(_s: String, _k: String) -> void: _on_outside())


func header_actions() -> Array[Control]:
	var all := Ui.button("Open Zenith's settings", _open_in_zenith, "normal", "Starts Zenith with its Settings open: every setting there is")
	return [all]


## args: "group": the group to show; "key": also a setting in it, "section/key", which is scrolled to and marked.
func shown(args: Dictionary = {}) -> void:
	if args.has("group"):
		_search.text = ""
		_group = str(OLD_NAMES.get(args["group"], args["group"]))
	_read()
	_show_group()
	if _rows.has(str(args.get("key", ""))):
		_point_to(_rows[str(args["key"])])


func _point_to(row: Dictionary) -> void:
	var box := row["box"] as PanelContainer
	for i in 2:  # until the rows have their places
		await get_tree().process_frame
	if not box.is_visible_in_tree():
		return
	_scroll.ensure_control_visible(box)
	for c: Control in box.find_children("*", "Control", true, false):
		if (c is BaseButton or c is LineEdit or c is Slider) and c != row["reset"] and c.is_visible_in_tree() and c.focus_mode == Control.FOCUS_ALL:
			c.grab_focus()
			break
	box.theme_type_variation = "Panel_card_selected"
	await get_tree().create_timer(MARKED).timeout
	if is_instance_valid(box):
		box.theme_type_variation = "Panel_card"


func _open_in_zenith() -> void:
	app.game.start(["--menu=settings"])


func _on_outside() -> void:
	if is_visible_in_tree() and not _fields.filling:
		_read()


func _open_group(name: String) -> void:
	_group = name
	_search.text = ""
	_scroll.scroll_vertical = 0
	_show_group()


func _show_group() -> void:
	var words := _search.text.strip_edges()
	var any := false
	for g: Array in _groups:
		(g[1] as Button).set_pressed_no_signal(words == "" and str(g[0]) == _group)
		var shown_rows := 0
		for row: Dictionary in g[3]:
			var hit := Fields.has_words(str(row["words"]), words) if words != "" else str(g[0]) == _group
			hit = hit and not (_unified and bool(row["entry"].get("apart_only", false)))
			hit = hit and not Fields.too_new(["", "", row["entry"].get("since", "0")], str(_fields.version.call()))
			(row["box"] as Control).visible = hit
			shown_rows += int(hit)
		(g[2] as Control).visible = shown_rows > 0
		any = any or shown_rows > 0
	_nothing.visible = not any


# --- values --------------------------------------------------------------------------------------------------------

static func _id(entry: Dictionary) -> String:
	return "%s/%s" % [entry["section"], entry["key"]]


func _is_launcher(entry: Dictionary) -> bool:
	return bool(entry.get("launcher", false))


## What the setting is when the player hasn't chosen: Factorio's when Zenith follows it, else the default.
func _default(entry: Dictionary) -> Variant:
	if str(entry["type"]) == "preset":
		return "high"
	var own: Variant = Fields.typed(entry, entry["default"])
	var id := _id(entry)
	if _is_launcher(entry) or id == "factorio/use_factorio_settings" or not bool(app.zenith.get_value("factorio", "use_factorio_settings", true)):
		return own
	return (app.factorio.game_settings() as Dictionary).get(id, own)


func _value(entry: Dictionary) -> Variant:
	if str(entry["type"]) == "preset":
		return preset_now()
	if str(entry["key"]) == "menu_entry":
		return MenuEntry.there()
	if str(entry["key"]) == "text_size":
		return app.text_size()
	if str(entry["type"]) == "dlss":
		return ""
	if _is_launcher(entry):
		var kept: Variant = app.config.get_value(str(entry["section"]), str(entry["key"]))
		return "manual" if str(entry["key"]) == "mode" and str(kept) == "ask" else kept  # not answered yet: nothing is asked
	return _held(entry, _kept(entry))


## What is in the file, else the default: it may be over the setting's limit.
func _kept(entry: Dictionary) -> Variant:
	return app.zenith.get_value(str(entry["section"]), str(entry["key"]), _default(entry))


## How far a setting goes now. With "cap" that is what another one allows, as the view distance does in Zenith
## (settings_window.gd _sync_distance_caps), but never less than its lowest.
func _top(entry: Dictionary) -> float:
	var to := float(entry.get("max", INF))
	if entry.has("cap"):
		var id := str(entry["cap"][0])
		to = minf(to, float(_dragged[id] if _dragged.has(id) else _value(_entries[id])) * float(entry["cap"][1]))
	return maxf(to, float(entry["min"]))


## A value, or the setting's limit when it is over that. Without "cap" Zenith's own values stay as they are.
func _held(entry: Dictionary, value: Variant) -> Variant:
	return Fields.typed(entry, _top(entry)) if entry.has("cap") and float(value) > _top(entry) else value


## Whether one of the entry's "needs" is met: [a setting, the values it may have...] or [a setting, ">", a number].
func _allowed(entry: Dictionary) -> bool:
	return not entry.has("needs") or (entry["needs"] as Array).any(func(need: Array) -> bool:
		var now: Variant = _value(_entries[str(need[0])])
		if str(need[1]) == ">":
			return float(now) > float(need[2])
		return need.slice(1).any(func(v: Variant) -> bool: return Fields.same(now, v)))


## Whether Zenith has its one "Render distance" (client render_distance.gd is_manual_split).
func _is_unified() -> bool:
	var one := not bool(app.zenith.get_value("graphics", "distant_horizon_manual", true))
	for said: String in app.game.extra_values("--render-distance-split="):
		if said in ["unified", "manual"]:
			one = said == "unified"
	return one


## The window sizes that fit on the monitor, and the monitor's own, as in Zenith (settings.gd resolution_choices).
static func sizes(options: Array, monitor: Vector2i) -> Array:
	if monitor.x <= 0 or monitor.y <= 0:
		return options
	var own := "%dx%d" % [monitor.x, monitor.y]
	var out := options.filter(func(o: Array) -> bool:
		return str(o[1]) == "" or (int(str(o[1]).get_slice("x", 0)) <= monitor.x and int(str(o[1]).get_slice("x", 1)) <= monitor.y))
	if not out.any(func(o: Array) -> bool: return str(o[1]) == own):
		out.append(["%d × %d" % [monitor.x, monitor.y], own])
	return out


## The preset all its settings match now, or "custom" (client settings.gd preset_now). Both sides within their limits:
## High's decorative distance is over its own view distance. LATER ones that the file says nothing of don't count.
func preset_now() -> String:
	for preset: String in _presets:
		var all_same := true
		for key: String in _presets[preset]:
			if key in LATER and not app.zenith.has_value("graphics", key):
				continue
			var want: Variant = _presets[preset][key]
			if _entries.has("graphics/" + key):
				want = _held(_entries["graphics/" + key], want)
			var now: Variant = _value(_entries["graphics/" + key]) if _entries.has("graphics/" + key) else app.zenith.get_value("graphics", key, _presets["high"][key])
			all_same = all_same and Fields.same(now, want)
		if all_same:
			return preset
	return "custom"


## `moved`: the player chose the value; not for Reset.
func _apply(entry: Dictionary, value: Variant, moved := true) -> void:
	if _fields.filling or Fields.same(value, _value(entry)):
		return
	_fields.filling = true
	var ok := true
	var section := str(entry["section"])
	var key := str(entry["key"])
	if str(entry["type"]) == "preset":
		var all := {}
		for k: String in _presets.get(str(value), {}):
			all["graphics/" + k] = Fields.typed(_entries.get("graphics/" + k, {}), _presets[str(value)][k])
		ok = app.zenith.set_values(all)  # as they are, also over their limits, and nothing else is lowered: as Zenith does it
	elif _is_launcher(entry) and key == "dir":
		Versions.choose_library(str(value), app)
	elif key == "menu_entry":
		var why := MenuEntry.set_on(bool(value))
		if why != "":
			app.toast(why, "bad")
	elif _is_launcher(entry):
		app.config.set_value(section, key, value)
	else:
		var changes := {_id(entry): null if Fields.same(value, _default(entry)) else value}
		if moved and bool(entry.get("volume", false)):
			changes[_id(entry) + "_on"] = null  # moving a muted slider is meant to be heard
		if key == "window_mode" and str(value) == "windowed":
			# In full screen Zenith keeps the monitor's size as the window size and the window's own beside it: that one
			# again, as when Zenith itself goes back to a window (client settings.gd _apply_window_mode).
			var was := str(app.zenith.get_value("meta", "windowed_resolution", ""))
			changes["graphics/resolution"] = was if was != "" else null
			changes["meta/windowed_resolution"] = null
		ok = _save(changes)
	_fields.filling = false
	if not ok:
		app.toast(ZenithSettings.not_saved(app.zenith), "bad")
	_read()


## Writes `changes` ("section/key" -> the value, null for the default) in one go, and with them every setting they leave
## over its limit, lowered to it, unless the switch in its "cap_unless" is on (Automatic belt distance).
func _save(changes: Dictionary) -> bool:
	for id: String in changes:
		if _entries.has(id):
			_dragged[id] = changes[id] if changes[id] != null else _default(_entries[id])
	for id: String in _entries:
		var entry: Dictionary = _entries[id]
		if entry.has("cap") and changes.has(str(entry["cap"][0])):
			if entry.has("cap_unless") and bool(app.zenith.get_value("graphics", str(entry["cap_unless"][0]), entry["cap_unless"][1])):
				continue
			var now: Variant = _kept(entry)
			var held: Variant = _held(entry, now)
			if not Fields.same(held, now):
				changes[id] = null if Fields.same(held, _default(entry)) else held
	return app.zenith.set_values(changes)


## A slider is being dragged: the settings it limits go with it, and are saved with it when it is let go.
func _on_drag(entry: Dictionary, v: float) -> void:
	_dragged[_id(entry)] = v
	_fields.filling = true
	for row: Dictionary in _rows.values():
		if row["entry"].has("cap") and str(row["entry"]["cap"][0]) == _id(entry):
			_fill(row)
	_fields.filling = false


## Back to the default. Where the limit is lower that one is shown, and the default again once the limit allows it.
func _reset(entry: Dictionary) -> void:
	_apply(entry, _default(entry), false)


## Every control as the files say.
func _read() -> void:
	if _fields.filling:
		return
	_dragged = {}
	_fields.filling = true
	_lock_note.visible = app.zenith.locked
	if _is_unified() != _unified:
		_unified = not _unified
		for row: Dictionary in _rows.values():
			if row["entry"].has("unified"):
				(row["entry"] as Dictionary).merge(row["entry"]["unified" if _unified else "apart"], true)
				(row["say"] as Callable).call()
	_show_group()  # another Zenith may be in use, with other settings
	for row: Dictionary in _rows.values():
		_fill(row)
	_fields.filling = false


func _fill(row: Dictionary) -> void:
	var entry: Dictionary = row["entry"]
	var value: Variant = _value(entry)
	var off := (bool(app.zenith.locked) and not _is_launcher(entry)) or not _allowed(entry)
	(row["set"] as Callable).call(value, off)
	(row["reset"] as Button).visible = not Fields.same(value, _held(entry, _default(entry))) and not off


# --- rows ----------------------------------------------------------------------------------------------------------

func _row(entry: Dictionary) -> Dictionary:
	return _fields.row(entry, _path(entry) if str(entry["type"]) in ["folder", "file"] else [])


func _words(entry: Dictionary, v: float, kept: bool) -> String:
	if kept and bool(entry.get("volume", false)) and not bool(app.zenith.get_value(str(entry["section"]), str(entry["key"]) + "_on", true)):
		return "Muted"
	return Fields.value_text(entry, v)


func _accept(entry: Dictionary, text: String) -> bool:
	if text != "" and bool(entry.get("address", false)) and not Net.url_ok(text):
		app.toast("The address has to begin with https://.", "bad")
		return false
	return true


## A folder or a file: what is used now, and Choose.
func _path(entry: Dictionary) -> Array:
	var l := Ui.label("", Ui.SMALL, Ui.MUTED)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	var choose := Ui.button("Choose", _choose_path.bind(entry))
	var set_value := func(value: Variant, off: bool) -> void:
		l.text = str(value) if str(value) != "" else "Automatic"
		l.tooltip_text = str(value) if str(value) != "" else _automatic(entry)
		choose.disabled = off
	return [Ui.row([l, choose]), set_value]


## What the version in use has of it, and the button.
func _dlss() -> Array:
	var l := Ui.label("", Ui.SMALL, Ui.MUTED, true)
	l.custom_minimum_size.x = 170
	var b := Ui.button("Get DLSS", _open_dlss)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var set_value := func(_value: Variant, _off: bool) -> void: _show_dlss(l, b)
	return [Ui.row([l, b]), set_value]


func _show_dlss(l: Label, b: Button) -> void:
	var now: Dictionary = app.installs.current()
	b.disabled = now.is_empty()
	if now.is_empty():
		l.text = "Install a version of Zenith first"
		return
	var state := await Dlss.state(str(now["dir"]))
	var others := await Dlss.others(app.installs.list(), str(now["dir"]))
	if not Installs.same_path(str((app.installs.current() as Dictionary).get("dir", "")), str(now["dir"])):
		return
	var says := DlssView.short(state, others, Dlss.is_on(app), Dlss.by_automatic(app))
	l.text = says["text"]
	l.add_theme_color_override("font_color", says["color"])
	b.text = says["button"]
	b.accessibility_name = "%s, NVIDIA DLSS" % b.text


func _open_dlss() -> void:
	await DlssView.open(app, app.installs.current())
	_read()


func _automatic(entry: Dictionary) -> String:
	match str(entry["key"]):
		"saves":
			return str(app.saves.zenith_dir())
		"executable":
			return str(app.factorio.exe()) if str(app.factorio.exe()) != "" else "Not found"
	return str(app.config.library_dir())


func _choose_path(entry: Dictionary) -> void:
	var start := _automatic(entry) if str(_value(entry)) == "" else str(_value(entry))
	if str(entry["key"]) == "executable":
		app.factorio.choose(self)
	elif str(entry["key"]) == "dir":
		Picker.pick(self, "Choose where new versions are installed", start, Versions.choose_library.bind(app))
	else:
		Picker.pick(self, "Choose the folder for Zenith's worlds", start, _on_path.bind(entry))


func _on_path(path: String, entry: Dictionary) -> void:
	path = path.replace("\\", "/")
	if str(entry["key"]) == "saves" and Installs.in_launcher(path) != "":
		app.toast(Installs.in_launcher(path), "bad")
		return
	if str(entry["key"]) == "saves" and app.saves.is_factorios(path):
		app.toast("That folder is Factorio's, and its saves are among your worlds already. Choose another one for Zenith's own.", "bad")
		return
	_apply(entry, path)


# --- the launcher's own --------------------------------------------------------------------------------------------

func _launcher_entries() -> Array:
	var out: Array = [
		{"launcher": true, "section": "network", "key": "mode", "label": "Check for updates", "words": "look automatic network internet privacy offline", "type": "choice", "default": "manual",
			"help": "Automatically: the launcher asks for new versions, add-ons, model packs and news when it opens. It also fetches the document you open, the pictures of an entry you open, and Zenith's videos from YouTube when you open News. Nothing about you is sent.",
			"options": [["Automatically", "auto"], ["Only when I ask", "manual"]]},
		{"launcher": true, "section": "game", "key": "keep_open", "label": "Keep the launcher open", "type": "toggle", "default": true,
			"help": "Off: it closes once Zenith has started, and can't tell you when Zenith crashed."},
		{"launcher": true, "section": "game", "key": "extra_args", "label": "Extra start options", "words": "arguments command line switches parameters", "type": "text", "default": "", "empty": "None",
			"help": "Added every time Zenith starts. Put quotes round one with spaces in it."},
		{"launcher": true, "section": "look", "key": "reduce_motion", "label": "Reduce motion", "words": "animation animations accessibility", "type": "choice", "default": "auto",
			"help": "On: pages, cards and gears in the launcher stand still. " + ("Automatic goes by your system's own setting for animations."
				if OS.get_name() == "Windows" else "The launcher can't see your system's own setting for animations here, so Automatic is the same as Off."),
			"options": [["Automatic", "auto"], ["On", "on"], ["Off", "off"]]},
		{"launcher": true, "section": "look", "key": "text_size", "label": "Text size", "words": "font scale zoom bigger larger smaller plus minus accessibility", "type": "choice", "default": 100,
			"help": "The + and - keys change it too, on every page, and Ctrl+0 brings back 100%. Everything in the window goes with it, and the window gets larger when it has to.",
			"options": (app.text_sizes() as Array).map(func(p: int) -> Array: return ["%d%%" % p, p])},
		{"launcher": true, "section": "library", "key": "dir", "label": "Library folder", "words": "versions install directory disk", "type": "folder", "default": "",
			"help": "Where new versions of Zenith are installed."},
		{"launcher": true, "section": "network", "key": "catalog_url", "label": "Catalogue address", "type": "text", "default": "", "empty": "Zenith's own", "address": true,
			"help": "Where add-ons and model packs are listed. The launcher only takes a catalogue signed with Zenith's key."},
	]
	if not FileAccess.file_exists(CATALOG_KEY):  # without a key no catalogue from an address is taken
		out.pop_back()
	if MenuEntry.possible():
		out.append({"launcher": true, "section": "system", "key": "menu_entry", "label": "Show in the applications menu", "words": "desktop shortcut start menu icon", "type": "toggle",
			"default": false, "help": "Puts an entry for the launcher into your desktop's menu. Switch it off before you delete the launcher, and on again after you moved its folder."})
	return out
