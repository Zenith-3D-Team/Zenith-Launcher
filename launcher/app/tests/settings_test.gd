extends SceneTree
## The Settings page goes by the rules of Zenith's own settings window: the same names, ranges and choices (read from
## Zenith's scripts as text), what limits what, what is greyed out when, and one write for each change, in the real window
## with a made-up settings file. Drawn nowhere and offline (launcher/tools/check.py gives the folders).

const Args := preload("res://scripts/core/args.gd")
const Fields := preload("res://scripts/ui/fields.gd")
const Paths := preload("res://scripts/core/paths.gd")
const SettingsPage := preload("res://scripts/pages/settings.gd")
const Versions := preload("res://scripts/pages/versions.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")

const VIEW := "graphics/view_radius"
const ENTITY := "graphics/entity_radius"
const DECOR := "graphics/decorative_distance"
const HORIZON := "graphics/distant_horizon"
const MANUAL := "graphics/distant_horizon_manual"
const BELTS := "graphics/belt_distance"
const SMOKE := "graphics/smoke_distance"
## What ends at the view distance: the least that limit is, and the most.
const LIMITS := {ENTITY: [32.0, INF], BELTS: [32.0, INF], DECOR: [64.0, 320.0], SMOKE: [60.0, 320.0]}
## Named otherwise here on purpose: Zenith's "(full)" is about its second slider, and its "Master" stands under "Volume".
const OWN_NAMES := {VIEW: "View distance (full)", "sound/master": "Master", "factorio/executable": "Factorio (factorio.exe or its folder)"}


## Counts how often the file is written.
class Counted extends ZenithSettings:
	var writes := 0

	func _save(done: Array) -> bool:
		writes += 1
		return super(done)


## Zenith's settings for one save of the page: what they are, and what it changed.
class FakeZenith extends RefCounted:
	var values := {}
	var changed := {}

	func get_value(section: String, key: String, fallback: Variant = null) -> Variant:
		return values.get("%s/%s" % [section, key], fallback)

	func set_values(changes: Dictionary) -> bool:
		changed = changes
		return true


class FakeApp extends Control:
	var zenith := FakeZenith.new()


var _passed := 0
var _failed := 0
var _window := ""  # Zenith's settings_window.gd
var _settings := ""  # and settings.gd
var _view: SubViewport
var _app: Control
var _page: Control
var _zenith: Counted


func check(ok: bool, what: String, more: Variant = "") -> void:
	_passed += int(ok)
	_failed += int(not ok)
	print("ok    " + what if ok else "FAIL  %s  %s" % [what, more])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scratch := Args.value("--scratch=").replace("\\", "/")
	for path: String in [Paths.config_file(), Paths.zenith_user_dir(), Paths.cache_dir()]:
		if scratch == "" or not path.replace("\\", "/").begins_with(scratch):
			print("FAIL  give --scratch, and the other folders inside it: ", path)
			quit(1)
			return
	OS.set_environment("ZENITH_NO_FACTORIO", "1")
	_window = _client("scripts/menu/settings_window.gd")
	_settings = _client("scripts/menu/settings.gd")
	_ranges()
	_choices()
	_same_limits()
	DirAccess.make_dir_recursive_absolute(Paths.config_file().get_base_dir())
	FileAccess.open(Paths.config_file(), FileAccess.WRITE).store_string("[network]\n\nmode=\"manual\"\n")  # nothing is asked
	_view = SubViewport.new()
	_view.size = Vector2i(1280, 800)
	root.add_child(_view)
	_app = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_view.add_child(_app)
	await _frames()
	(_app.game.get_child(0) as Timer).stop()
	_zenith = Counted.new()
	_app.zenith = _zenith
	_app.open_page("settings", {"group": "Performance"})
	await _frames()
	_page = _app.get("_pages")["settings"][0]
	await _dragging()
	await _keyboard()
	await _typing()
	_resets()
	_presets()
	_later()
	_broken()
	_locked()
	await _own_folder()
	await _one_distance()
	_old_zenith()
	_greyed()
	_sizes()
	print("%d passed, %d failed" % [_passed, _failed])
	_app.queue_free()
	await _frames(3)
	quit(1 if _failed > 0 else 0)


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


# --- Zenith's scripts ----------------------------------------------------------------------------------------------

static func _client(path: String) -> String:
	return FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../../client").simplify_path().path_join(path)).replace("\r", "")


## The settings of the page; with `linked` also those that only follow one of them.
static func _entries(linked := false) -> Dictionary:
	var out := {}
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/settings.json"))
	for g: Dictionary in (data["groups"] as Array) + ([{"settings": data["linked"]}] if linked else []):
		for e: Dictionary in g["settings"]:
			out["%s/%s" % [e["section"], e["key"]]] = e
	return out


## What `text` has between the bracket at `from` and the one that closes it, as a value.
static func _list(text: String, from: int) -> Variant:
	var depth := 0
	for i in range(from, text.length()):
		depth += int(text[i] == "[") - int(text[i] == "]")
		if depth == 0:
			return str_to_var(RegEx.create_from_string(",\\s*\\]").sub(text.substr(from, i + 1 - from), "]", true))
	return null


## A number in Zenith's code, or one of its Settings' constants.
func _number(text: String) -> float:
	var m := RegEx.create_from_string("(?m)^const %s := ([0-9.]+)" % text.trim_prefix("Settings.")).search(_settings)
	return m.get_string(1).to_float() if m != null else (text.to_float() if text.is_valid_float() else NAN)


## Every row of the newer settings window for `id`: [its name, the rest of the call].
func _rows_of(kind: String, id: String) -> Array:
	var out: Array = []
	for m in RegEx.create_from_string("_card_%s\\([^\"\\n]*(?:\"\\w+\"\\], )?\"([^\"\\n]+)\", \"%s\", \"%s\", ?" % [kind, id.get_slice("/", 0), id.get_slice("/", 1)]).search_all(_window):
		var to := _window.find("_card_", m.get_end())
		out.append([m.get_string(1), _window.substr(m.get_end(), to - m.get_end())])
	return out


func _ranges() -> void:
	var wrong: Array = []
	var seen := 0
	var entries := _entries()
	for id: String in entries:
		var e: Dictionary = entries[id]
		if e["type"] in ["folder", "file", "preset"] or id.begins_with("factorio/use_"):
			if e["type"] != "preset" and not _window.contains("\"%s\"" % OWN_NAMES.get(id, e["label"])):
				wrong.append("%s: Zenith doesn't call it %s" % [id, e["label"]])
			continue
		var kind: String = {"toggle": "check", "choice": "dropdown", "slider": "slider"}[e["type"]]
		var rows := _rows_of(kind, id)
		var name := str(OWN_NAMES.get(id, e["label"]))
		if bool(e.get("volume", false)):
			if not (_list(_window, _window.find("[", _window.find("const SOUND := ") + 8)) as Array).any(func(s: Array) -> bool: return s[0] == name and "sound/" + str(s[1]) == id):
				wrong.append("%s isn't Zenith's %s" % [id, name])
			if [e["min"], e["max"], e["step"]] != [0.0, 1.0, 0.01] or not _window.contains("MenuKit.slider(0.0, 1.0, 0.01, float(FxSettings"):
				wrong.append(id + ": another range")
			seen += 1
			continue
		if rows.is_empty() or str(rows[0][0]) != name:
			wrong.append("%s: %s here, %s in Zenith" % [id, name, rows.map(func(r: Array) -> String: return r[0])])
			continue
		seen += 1
		if kind != "slider":
			continue
		if id == VIEW:
			check(rows.size() == 2 and rows[1][0] == e["unified"]["label"], "Zenith has a slider for each of its two ways to see far", rows)
			var one := e.duplicate()
			one.merge(e["unified"], true)
			wrong.append_array(_range(id + " (unified)", one, rows[1][1]))
		wrong.append_array(_range(id, e, rows[0][1]))
	check(wrong.is_empty() and seen > 35, "%d settings have Zenith's names, ranges and steps" % seen, "\n      ".join(wrong))


## The first arguments of a call, whatever commas they have in brackets of their own.
static func _arguments(call: String) -> PackedStringArray:
	var out := PackedStringArray([""])
	var depth := 0
	for ch in call:
		depth += int(ch in "([{") - int(ch in ")]}")
		if depth < 0:
			break
		if ch == "," and depth == 0:
			out.append("")
		else:
			out[-1] += ch
	return out


func _range(id: String, e: Dictionary, call: String) -> Array:
	var out: Array = []
	var parts := _arguments(call)
	var to := parts[1].strip_edges()
	if to.begins_with("Settings.distance_cap("):
		if not to.contains("\"%s\"" % e["key"]) or not _follows().has(id) or not e.has("cap"):  # (_same_limits compares how far)
			out.append(id + ": Zenith limits it by the view distance, with FOLLOWS_VIEW")
	elif to == "view_tiles":
		if e.get("cap", []) != [VIEW, 32.0] or e.has("max"):
			out.append(id + ": Zenith limits it by the view distance only")
	elif not is_equal_approx(_number(to), float(e.get("max", INF))):
		out.append("%s: goes to %s, in Zenith to %s" % [id, e.get("max", "no end"), to])
	if not is_equal_approx(_number(parts[0].strip_edges()), float(e["min"])) or not is_equal_approx(_number(parts[2].strip_edges()), float(e["step"])):
		out.append("%s: from %s by %s, in Zenith from %s by %s" % [id, e["min"], e["step"], parts[0], parts[2]])
	var typed := RegEx.create_from_string("1\\.0, false, (Settings\\.\\w+)").search(call)
	if (typed != null) != e.has("typed") or (typed != null and _number(typed.get_string(1)) != float(e["typed"])):
		out.append("%s: %s can be typed, in Zenith %s" % [id, e.get("typed", "nothing"), typed.get_string(1) if typed != null else "nothing"])
	var tint := RegEx.create_from_string("(\\w+_tint)").search(call)
	if (tint != null) != e.has("costly"):
		out.append(id + ": red in only one of them")
	elif tint != null:
		var over := RegEx.create_from_string("func %s\\(v: float\\) -> Color:\\n\\tif v > (Settings\\.\\w+):" % tint.get_string(1)).search(_window)
		if over == null or _number(over.get_string(1)) != float(e["costly"]):
			out.append("%s: red above %s" % [id, e["costly"]])
	return out


func _choices() -> void:
	var entries := _entries()
	var wrong: Array = []
	var seen := 0
	for id: String in entries:
		var e: Dictionary = entries[id]
		if not e["type"] in ["choice", "preset"]:
			continue
		var theirs: Variant = null
		match id:
			"graphics/resolution":
				theirs = [["%s × %s (default)" % ["width", "height"].map(func(side: String) -> String: return _client("project.godot").get_slice("window/size/viewport_%s=" % side, 1).get_slice("\n", 0)), ""]]
				for r: String in _list(_settings, _settings.find("[", _settings.find("const RESOLUTIONS := "))):
					theirs.append([r.replace("x", " × "), r])
			"graphics/color_filter":
				var filters := _client("scripts/menu/color_filter.gd")
				theirs = (_list(filters, filters.find("[", filters.find("const FILTERS := "))) as Array).map(func(f: Array) -> Array: return [f[1], f[0]])
			"factorio/autosave_interval":
				theirs = [["Never", 0]] + (_list(_window, _window.find("[", _window.find("for m in [1,"))) as Array).map(func(m: int) -> Array: return ["%d min" % m, m])
			_:
				var call := "PRESET_ITEMS," if e["type"] == "preset" else str(_rows_of("dropdown", id)[0][1]).strip_edges()
				var name := call.get_slice(",", 0)
				theirs = _list(call, 0) if call.begins_with("[") else _list(_window, _window.find("[", _window.find("%s := " % name)))
		theirs = (theirs as Array).filter(func(o: Array) -> bool: return not str(o[1]) in ["dlss", "custom"])
		var ours: Array = (e["options"] as Array).map(func(o: Array) -> Array: return [o[0], Fields.typed(e, o[1])])
		seen += 1
		if ours != theirs:
			wrong.append("%s: %s here, %s in Zenith" % [id, ours, theirs])
	check(wrong.is_empty() and seen > 12, "%d settings have Zenith's choices, in its order" % seen, "\n      ".join(wrong))
	var upscalers := _client("scripts/menu/upscalers.gd")
	var smooth: Array = _list(upscalers, upscalers.find("[", upscalers.find("const TEMPORAL := ")))
	var rest: Array = entries["graphics/upscaler"]["options"].map(func(o: Array) -> String: return o[1]).filter(func(o: String) -> bool: return not smooth.has(o) and o != "auto")
	check([["graphics/upscaler"] + rest, ["graphics/render_scale", ">", 1.001]] == entries["graphics/antialiasing"]["needs"] and _settings.contains("has(upscaler_in_effect()) and scale_3d <= 1.001"),
		"anti-aliasing is off with the upscalers that smooth edges themselves", rest)


## The part of one of Zenith's scripts from `start` to `end`, "" when it isn't there.
static func _piece(text: String, start: String, end := "\n\n\n") -> String:
	var from := text.find(start)
	return text.substr(from, text.find(end, from) - from) if from >= 0 else ""


## Zenith's FOLLOWS_VIEW like LIMITS, {} where it has none (up to 0.3.3).
func _follows() -> Dictionary:
	var out := {}
	for m in RegEx.create_from_string("\"(\\w+)\": \\[([0-9.]+), ([0-9.]+|INF)\\]").search_all(_piece(_settings, "const FOLLOWS_VIEW := ", "\n")):
		out["graphics/" + m.get_string(1)] = [m.get_string(2).to_float(), INF if m.get_string(3) == "INF" else m.get_string(3).to_float()]
	return out


## What Zenith's rule needs of the rest of Zenith, made up. Its Settings comes last: distance_cap is put into it.
const AROUND := """extends RefCounted


class BeltLaneLayer:
	static func is_view_radius() -> bool:
		return true


static func kept() -> Dictionary:
	return Settings.kept


class Settings:
	static var kept := {}

	static func get_value(_section: String, key: String) -> Variant:
		return kept[key]

	static func set_value(_section: String, key: String, value: Variant) -> void:
		kept[key] = value

"""


## Zenith's own _sync_distance_caps, run with a made-up window, against what the launcher saves. Up to 0.3.3 it took the
## rows of the entity and belt distances; since then it takes all that FOLLOWS_VIEW in Zenith's settings.gd names.
func _same_limits() -> void:
	var entries := _entries(true)
	var ours := {}
	for id: String in entries:
		var e: Dictionary = entries[id]
		if e.has("cap"):
			ours[id] = [float(e["min"]), float(e.get("max", INF))]
			check(e["cap"] == [VIEW, 32.0], "%s ends at the view distance, 32 tiles a chunk" % id, e["cap"])
	check(ours == LIMITS, "what ends at the view distance, with its least and its most", ours)
	if ours != LIMITS:
		return
	var rule := _piece(_window, "static func _sync_distance_caps(")
	var newer := rule.begins_with("static func _sync_distance_caps(vr: float, rows: Dictionary)")
	var older := rule.begins_with("static func _sync_distance_caps(vr: float, entity_ed: Dictionary, belt_ed: Dictionary)")
	var limits := _piece(_settings, "const FOLLOWS_VIEW := ", "\n")
	var reach := _piece(_settings, "static func distance_cap(")
	var known := older or (newer and limits != "" and reach != "")
	var theirs := GDScript.new()
	theirs.source_code = AROUND.replace("\r", "") + ((limits + "\n\n" + reach).indent("\t") if newer else "") + "\n\n\n" + rule + "\n"
	if not known or theirs.reload() != OK:
		check(false, "Zenith's rule for what the view distance limits (_sync_distance_caps in client/scripts/menu/settings_window.gd, FOLLOWS_VIEW and distance_cap in settings.gd) is neither of the two forms this test knows: see what it does now, bring data/settings.json in line and teach the test the new form")
		return
	if newer:
		check(_follows() == LIMITS, "Zenith's FOLLOWS_VIEW has the same ones", _follows())
	var ids := LIMITS.keys() if newer else [ENTITY, BELTS]
	var app := FakeApp.new()
	app.zenith.values["factorio/use_factorio_settings"] = false
	var page: Control = SettingsPage.new()
	page.set("app", app)
	page.set("_entries", entries)
	var kept: Dictionary = theirs.call("kept")
	var wrong: Array = []
	for camera: bool in [true, false]:
		app.zenith.values["graphics/belt_camera"] = camera
		for view: int in [1, 2, 3, 4, 10, 14, 50, 512]:
			for value: int in [0, 32, 64, 128, 320, 448, 1600]:
				kept["belt_camera"] = camera
				var tops := {}
				var rows := {}
				for id: String in ids:
					var key := id.get_slice("/", 1)
					kept[key] = value
					app.zenith.values[id] = value
					rows[key] = {"slider": page, "get_value": func() -> float: return value, "set_value": func(_v: float) -> void: pass,
						"set_max": func(most: float, _typed: float) -> void: tops[id] = most}
				if newer:
					theirs.call("_sync_distance_caps", float(view), rows)
				else:
					theirs.call("_sync_distance_caps", float(view), rows["entity_radius"], rows["belt_distance"])
				page.set("_dragged", {})
				page.call("_save", {VIEW: view})
				for id: String in ids:
					var want := [float(tops[id]), int(kept[id.get_slice("/", 1)])]
					var saved: Variant = app.zenith.changed.get(id, value)
					var have := [float(page.call("_top", entries[id])), int(saved if saved != null else entries[id]["default"])]
					if have != want:
						wrong.append([id, camera, view, value, have, want])
	page.free()
	app.free()
	check(wrong.is_empty(), "what the view distance limits, and how far, is what Zenith's own rule (%s) gives" % ("FOLLOWS_VIEW" if newer else "0.3.3's"), wrong)


# --- the page ------------------------------------------------------------------------------------------------------

func _slider(id: String) -> HSlider:
	return (_page.get("_rows")[id]["box"] as Node).find_children("*", "HSlider", true, false)[0]


func _text(id: String) -> String:
	return str(_slider(id).get_parent().get_child(1).get("text"))


func _has_reset(id: String) -> bool:
	return (_page.get("_rows")[id]["reset"] as Button).visible


## [the value, the slider's end, the words beside it]
func _seen(id: String) -> Array:
	return [int(_slider(id).value), int(_slider(id).max_value), _text(id)]


func _file() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(Paths.zenith_settings_file())
	return cfg


func _in_file(id: String) -> Variant:
	return _of(_file(), id.get_slice("/", 0), id.get_slice("/", 1))


static func _of(cfg: ConfigFile, section: String, key: String) -> Variant:
	return cfg.get_value(section, key) if cfg.has_section_key(section, key) else null


func _bytes() -> String:
	return FileAccess.get_file_as_string(Paths.zenith_settings_file())


## The page as somebody opens it with these settings.
func _with(values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	for mark: String in ZenithSettings.FRESH_META:
		cfg.set_value("meta", mark, true)
	cfg.set_value("controls", "jump", "Space,")
	for id: String in values:
		cfg.set_value(id.get_slice("/", 0), id.get_slice("/", 1), values[id])
	DirAccess.make_dir_recursive_absolute(Paths.zenith_user_dir())
	cfg.save(Paths.zenith_settings_file())
	_zenith.set("_stamp", -1)
	_zenith.reload()
	_zenith.writes = 0
	_page.call("shown", {"group": "Performance"})


## Nothing changed in the file but these.
func _only(before: ConfigFile, ids: Array) -> bool:
	var now := _file()
	for cfg: ConfigFile in [before, now]:
		for section in cfg.get_sections():
			for key in cfg.get_section_keys(section):
				if _of(before, section, key) != _of(now, section, key) and not ids.has("%s/%s" % [section, key]):
					return false
	return true


func _mouse(slider: HSlider, value: float, press: Variant = null) -> void:
	var r := slider.get_global_rect()
	var at := Vector2(lerpf(r.position.x + 8.0, r.end.x - 8.0, inverse_lerp(slider.min_value, slider.max_value, value)), r.get_center().y)
	if press == null:
		var move := InputEventMouseMotion.new()
		move.position = at
		move.global_position = at
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		_view.push_input(move, true)
	else:
		var click := InputEventMouseButton.new()
		click.position = at
		click.global_position = at
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = bool(press)
		_view.push_input(click, true)
	await process_frame


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		_view.push_input(event, true)
	await process_frame


func _dragging() -> void:
	_with({VIEW: 10, ENTITY: 320, DECOR: 320, BELTS: 640, SMOKE: 300})
	await _frames()
	check([_seen(VIEW), _seen(ENTITY), _seen(DECOR)] == [[10, 10, "10 chunks"], [320, 320, "320 tiles"], [320, 320, "320 tiles"]], "ten chunks are 320 tiles for the others", [_seen(VIEW), _seen(ENTITY), _seen(DECOR)])
	var before := _file()
	var view := _slider(VIEW)
	(_page.get("_scroll") as ScrollContainer).ensure_control_visible(view)
	await _frames()
	await _mouse(view, 10, true)
	await _mouse(view, 6)
	check([_seen(ENTITY), _seen(DECOR)] == [[192, 192, "192 tiles"], [192, 192, "192 tiles"]] and _zenith.writes == 0, "they follow while the view distance is dragged, and nothing is saved yet", [view.value, _seen(ENTITY), _seen(DECOR), _zenith.writes])
	await _mouse(view, 2)
	check([_seen(ENTITY), _seen(DECOR)] == [[64, 64, "64 tiles"], [64, 64, "64 tiles"]], "down to the lowest", [_seen(ENTITY), _seen(DECOR)])
	await _mouse(view, 5)
	await _mouse(view, 5, false)
	check([_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR)] == [5, 160, 160] and _zenith.writes == 1, "let go, all three are saved in one go", [_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR), _zenith.writes])
	check(_in_file(ENTITY) is int and _in_file(VIEW) is int, "as whole numbers, like Zenith's")
	check(_in_file(SMOKE) == 160 and _in_file(SMOKE) is int, "the smoke distance, which the page doesn't show, with them", _in_file(SMOKE))
	check(_only(before, [VIEW, ENTITY, DECOR, SMOKE]) and _in_file(BELTS) == 640, "and nothing else: the belt item distance isn't lowered while it is automatic")
	await _mouse(view, 5, true)
	await _mouse(view, 9)
	await _mouse(view, 9, false)
	check([_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR)] == [9, 160, 160] and _zenith.writes == 2 and [_seen(ENTITY), _seen(DECOR)] == [[160, 288, "160 tiles"], [160, 288, "160 tiles"]],
		"farther out only the limit goes up", [_in_file(VIEW), _seen(ENTITY), _seen(DECOR)])
	await _mouse(view, 9, true)
	await _mouse(view, 3)
	await _mouse(view, 9)
	await _mouse(view, 9, false)
	check(_zenith.writes == 2 and _seen(ENTITY) == [160, 288, "160 tiles"], "there and back in one drag loses nothing", [_zenith.writes, _seen(ENTITY)])
	_slider(ENTITY).value = 288
	check(_in_file(ENTITY) == 288 and _in_file(DECOR) == 160 and _in_file(VIEW) == 9 and _zenith.writes == 3, "the entity distance alone moves nothing else", [_in_file(ENTITY), _in_file(DECOR), _zenith.writes])


func _keyboard() -> void:
	_with({VIEW: 4, ENTITY: 128, DECOR: 128})
	_slider(VIEW).grab_focus()
	await _frames(2)
	await _key(KEY_LEFT)
	check([_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR)] == [3, 96, 96] and _zenith.writes == 1, "an arrow key does the same, in one go", [_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR), _zenith.writes])
	await _key(KEY_RIGHT)
	check([_in_file(VIEW), _seen(ENTITY)] == [null, [96, 128, "96 tiles"]] and _zenith.writes == 2, "and back", [_in_file(VIEW), _seen(ENTITY)])


func _typing() -> void:
	_with({VIEW: 4, ENTITY: 128, DECOR: 128})
	var number := _slider(VIEW).get_parent().get_child(1) as LineEdit
	var give := func(text: String, enter := true) -> void:
		number.grab_focus()
		number.text = text
		number.text_changed.emit(text)
		if enter:
			number.text_submitted.emit(text)
	give.call("30")
	check([_in_file(VIEW), _text(VIEW)] == [30, "30 chunks"] and _in_file(VIEW) is int and _seen(ENTITY)[1] == 960 and _seen(DECOR)[1] == 320, "more than the slider has can be typed", [_in_file(VIEW), _seen(VIEW), _seen(ENTITY), _seen(DECOR)])
	check(number.get_theme_color("font_color") == Fields.Ui.BAD, "and is red, as in Zenith")
	give.call("900 chunks")
	check(_in_file(VIEW) == 50, "up to Zenith's most", _in_file(VIEW))
	for text: String in ["1,024", "1 024", "1 024 chunks"]:
		give.call("3")
		give.call(text)
		check(_in_file(VIEW) == 50, "a thousand written as %s is more than fifty" % text, _in_file(VIEW))
	give.call("far")
	check(_in_file(VIEW) == 50 and number.text == "50 chunks", "words put the old number back", number.text)
	give.call("3", false)
	await _key(KEY_ESCAPE)
	check(_in_file(VIEW) == 50 and number.text == "50 chunks", "and so does Escape", number.text)
	give.call("3", false)
	_slider(VIEW).grab_focus()
	check(_in_file(VIEW) == 3 and _in_file(ENTITY) == 96 and number.get_theme_color("font_color") == Fields.Ui.TEXT, "leaving the field keeps what was typed", [_in_file(VIEW), _in_file(ENTITY)])


func _resets() -> void:
	_with({VIEW: 10, ENTITY: 320, DECOR: 320})
	check(_has_reset(VIEW) and _has_reset(ENTITY), "what isn't the default can be put back")
	(_page.get("_rows")[VIEW]["reset"] as Button).pressed.emit()
	check(_in_file(VIEW) == null and _seen(VIEW)[0] == 4 and _in_file(ENTITY) == null and _seen(ENTITY) == [128, 128, "128 tiles"] and _in_file(DECOR) == 128 and _zenith.writes == 1,
		"Reset of the view distance takes the others with it, in one go", [_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR), _zenith.writes])
	_with({VIEW: 10, ENTITY: 64, DECOR: 64})
	for id: String in [ENTITY, DECOR]:
		(_page.get("_rows")[id]["reset"] as Button).pressed.emit()
	check(_in_file(ENTITY) == null and _in_file(DECOR) == null and _seen(ENTITY)[0] == 128 and _seen(DECOR)[0] == 192 and not _has_reset(DECOR), "Reset gives the default", [_seen(ENTITY), _seen(DECOR)])
	_with({VIEW: 3, ENTITY: 64, DECOR: 64})
	for id: String in [ENTITY, DECOR]:
		(_page.get("_rows")[id]["reset"] as Button).pressed.emit()
	check(_in_file(ENTITY) == null and _in_file(DECOR) == null and _seen(ENTITY) == [96, 96, "96 tiles"] and _seen(DECOR) == [96, 96, "96 tiles"] and not _has_reset(ENTITY) and not _has_reset(DECOR),
		"where the limit is lower it is shown, and still the default is what is kept", [_in_file(ENTITY), _in_file(DECOR), _seen(ENTITY), _seen(DECOR)])
	_zenith.set_value("graphics", "view_radius", 10)
	check(_seen(ENTITY)[0] == 128 and _seen(DECOR)[0] == 192, "so it holds again once the limit allows it", [_seen(ENTITY), _seen(DECOR)])


func _preset(name: String) -> void:
	_page.call("_apply", _page.get("_entries")["graphics/preset"], name)


## A setting the Zenith in use hasn't got isn't listed.
func _later() -> void:
	var fields: Object = _page.get("_fields")
	var before: Callable = fields.get("version")
	(_page.get("_search") as LineEdit).text = "lakes"
	var seen: Array = []
	for version: String in ["0.3.4", "0.3.4.27", "0.3.5"]:
		fields.set("version", func() -> String: return version)
		_page.call("_read")
		seen.append((_page.get("_rows")["graphics/water"]["box"] as Control).visible)
	check(seen == [false, true, true], "Water is listed for a Zenith newer than 0.3.4 only", seen)
	fields.set("version", before)
	(_page.get("_search") as LineEdit).text = ""
	_page.call("_read")


func _presets() -> void:
	_with({VIEW: 10, ENTITY: 320, DECOR: 320})
	var before := _file()
	var presets: Dictionary = _page.get("_presets")
	var ids: Array = presets["high"].keys().map(func(k: String) -> String: return "graphics/" + k)
	var wrong: Array = []
	for name: String in presets:
		_zenith.writes = 0
		_preset(name)
		var tiles := int(presets[name]["view_radius"]) * 32
		var other := (presets[name] as Dictionary).keys().filter(func(k: String) -> bool: return not Fields.same(_in_file("graphics/" + k), presets[name][k]))
		if _zenith.writes != 1 or not other.is_empty() or _seen(DECOR)[0] != mini(int(presets[name]["decorative_distance"]), tiles):
			wrong.append([name, _zenith.writes, other, _seen(DECOR)])
		if _page.call("preset_now") != name or _seen(VIEW)[0] != int(presets[name]["view_radius"]):
			wrong.append([name, _page.call("preset_now"), _seen(VIEW)])
	check(wrong.is_empty(), "a preset is saved in one go with its own values, shown within its view distance, and as itself", wrong)
	check(_only(before, ids), "and changes nothing else")
	for name: String in presets:
		var old := {}
		for k: String in presets[name]:
			if not k in ["water", "ore_ground", "grass_blades"]:
				old["graphics/" + k] = presets[name][k]
		_with(old)
		check(_page.call("preset_now") == name, "a file of Zenith 0.3.4, which hasn't got the later settings, is still its preset: " + name, _page.call("preset_now"))
	_with({VIEW: 10, ENTITY: 320, DECOR: 320})
	_preset("high")
	_slider(ENTITY).value = 64
	check(_page.call("preset_now") == "custom", "then one of its settings changed is Custom")
	_preset("high")
	_zenith.set_value("graphics", "belt_distance", 640)
	var names := [_page.call("preset_now")]
	_zenith.set_value("graphics", "belt_camera", false)
	names.append(_page.call("preset_now"))
	_zenith.set_value("graphics", "belt_distance", 0)
	names.append(_page.call("preset_now"))
	check(names == ["high", "high", "custom"], "the belt item distance counts within its limit too, automatic or not, and off is another one", names)
	_with({VIEW: 10, BELTS: 320, "graphics/belt_camera": false})
	_slider(VIEW).value = 5
	check(_in_file(BELTS) == 160 and _zenith.writes == 1, "and is lowered with the view distance", [_in_file(BELTS), _zenith.writes])
	_with({VIEW: 10, BELTS: 0, SMOKE: 60, "graphics/belt_camera": false})
	_slider(VIEW).value = 2
	check(_in_file(BELTS) == 0 and _in_file(SMOKE) == 60, "belt items that are off stay off, and the least smoke distance stays", [_in_file(BELTS), _in_file(SMOKE)])
	_with({VIEW: 10, SMOKE: 300})
	_slider(VIEW).value = 2
	check(_in_file(SMOKE) == 64 and _zenith.writes == 1, "more smoke is lowered to the view distance", _in_file(SMOKE))
	_page.call("_save", {VIEW: 1})
	check(_in_file(SMOKE) == 60, "but never below its least", _in_file(SMOKE))


func _broken() -> void:
	_with({VIEW: 3, ENTITY: 500, DECOR: 320, HORIZON: 400, "graphics/render_scale": 3.0})
	var before := _bytes()
	check([_seen(ENTITY), _seen(DECOR)] == [[96, 96, "96 tiles"], [96, 96, "96 tiles"]] and not _has_reset(ENTITY), "values over the limit are shown as the limit", [_seen(ENTITY), _seen(DECOR)])
	check(_text(HORIZON) == "400 chunks" and _text("graphics/render_scale") == "300%", "others that Zenith's file has are shown as they are", [_text(HORIZON), _text("graphics/render_scale")])
	check(_bytes() == before and _zenith.writes == 0, "and looking changes nothing")
	_page.call("_apply", _page.get("_entries")["graphics/vsync"], false)
	check(_in_file(ENTITY) == 500 and _in_file(DECOR) == 320 and _in_file("graphics/vsync") == false, "nor does another setting")
	_slider(VIEW).value = 2
	check([_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR)] == [2, 64, 64] and _in_file(HORIZON) == 400, "the view distance puts them right", [_in_file(ENTITY), _in_file(DECOR)])
	_with({})
	check(_seen(DECOR) == [128, 128, "128 tiles"] and not _has_reset(DECOR) and _page.call("preset_now") == "high" and _zenith.writes == 0, "a new player sees the High preset, with nothing to reset", [_seen(DECOR), _page.call("preset_now")])
	_with({VIEW: 14})
	check(_seen(VIEW) == [14, 14, "14 chunks"] and _in_file(VIEW) == 14, "a view distance past the slider stays", _seen(VIEW))


## The guide says to delete the old launcher's folder after an update: nothing of the player's may be put in it.
func _own_folder() -> void:
	_with({})
	var own := OS.get_executable_path().get_base_dir()
	var said := func() -> String:
		var all: Array = _app._toasts.find_children("*", "Label", true, false)
		return str(all[-1].text) if not all.is_empty() else ""
	for dir: String in [own, own.path_join("versions"), own.replace("/", "\\") + "\\worlds" if OS.get_name() == "Windows" else own + "/./worlds"]:
		_page.call("_on_path", dir, _page.get("_entries")["factorio/saves"])
		check(not _zenith.has_value("factorio", "saves") and said.call().contains("the launcher's own folder"), "worlds don't go into the launcher's folder", [dir, said.call()])
		Versions.choose_library(dir, _app)
		check(str(_app.config.get_value("library", "dir")) == "" and said.call().contains("the launcher's own folder"), "nor do versions", [dir, said.call()])
		for t: Node in _app._toasts.get_children():
			t.free()
	_page.call("_on_path", own + " 2/worlds", _page.get("_entries")["factorio/saves"])
	check(_zenith.has_value("factorio", "saves"), "a folder beside it is fine", said.call())
	_app.toast("said")
	var message: Control = _app._toasts.get_child(-1)
	check(([message] + message.find_children("*", "Control", true, false)).all(func(c: Control) -> bool: return c.mouse_filter == Control.MOUSE_FILTER_IGNORE), "a message lets clicks through to what is under it")
	Versions.choose_library(own + " 2/versions", _app)
	check(str(_app.config.get_value("library", "dir")) != "", "for versions too", said.call())
	_app.config.set_value("library", "dir", "")
	_with({})
	await _frames()


func _locked() -> void:
	_with({VIEW: 10, ENTITY: 320, DECOR: 320})
	var before := _bytes()
	_zenith.locked = true
	_page.call("_read")
	check([VIEW, ENTITY, DECOR].all(func(id: String) -> bool: return not _slider(id).editable and not _has_reset(id)) and not (_slider(VIEW).get_parent().get_child(1) as LineEdit).editable, "while Zenith runs nothing can be moved")
	_page.call("_apply", _page.get("_entries")[VIEW], 2)
	check(_bytes() == before and _seen(VIEW)[0] == 10 and _seen(ENTITY) == [320, 320, "320 tiles"], "a change that still comes is refused, and all of it is shown as it was", [_seen(VIEW), _seen(ENTITY)])
	_zenith.locked = false
	_page.call("_read")


func _label(id: String) -> String:
	return str(((_page.get("_rows")[id]["box"] as Node).find_children("*", "Label", true, false)[0] as Label).text)


func _one_distance() -> void:
	_with({MANUAL: false, VIEW: 300, ENTITY: 896, DECOR: 320})
	var before := _bytes()
	check(_label(VIEW) == "Render distance" and _slider(VIEW).accessibility_name == "Render distance" and _seen(VIEW) == [300, 512, "300 chunks"], "with Zenith's one Render distance it is that one, up to 512", [_label(VIEW), _seen(VIEW)])
	check(not (_page.get("_rows")[HORIZON]["box"] as Control).visible, "and Distant horizon isn't there, as in Zenith")
	check(_seen(ENTITY) == [896, 9600, "896 tiles"] and _seen(DECOR) == [320, 320, "320 tiles"] and _bytes() == before, "nothing is lowered", [_seen(ENTITY), _seen(DECOR)])
	_page.call("_apply", _page.get("_entries")[VIEW], 20)
	check([_in_file(VIEW), _in_file(ENTITY), _in_file(DECOR), _in_file(MANUAL)] == [20, 640, 320, false], "only what is over the whole distance is, as in Zenith", [_in_file(ENTITY), _in_file(DECOR)])
	_app.config.set_value("game", "extra_args", "--render-distance-split=manual")
	await _frames(2)
	check(_label(VIEW) == "View distance" and (_page.get("_rows")[HORIZON]["box"] as Control).visible and _slider(VIEW).max_value == 20.0, "the start option for it counts more", _label(VIEW))
	_with({})
	_app.config.set_value("game", "extra_args", "--render-distance-split=unified --render-distance-split=manual")
	await _frames(2)
	check(_label(VIEW) == "View distance", "of two such options the last one counts, as in Zenith", _label(VIEW))
	_app.config.set_value("game", "extra_args", "--render-distance-split=manual --render-distance-split=unified")
	await _frames(2)
	check(_label(VIEW) == "Render distance", "both ways", _label(VIEW))
	_app.config.set_value("game", "extra_args", "")
	await _frames(2)
	check(_label(VIEW) == "View distance" and _seen(VIEW) == [4, 10, "4 chunks"], "and without it there are two again", _seen(VIEW))


func _old_zenith() -> void:
	_with({VIEW: 8, ENTITY: 224})
	check(_in_file(MANUAL) == null and _label(VIEW) == "View distance" and _seen(DECOR) == [192, 256, "192 tiles"], "a file without the newer keys", _seen(DECOR))
	_slider(VIEW).value = 6
	check([_in_file(ENTITY), _in_file(DECOR), _in_file(MANUAL)] == [192, null, null] and _zenith.writes == 1, "gets none that nothing changed", [_in_file(ENTITY), _in_file(DECOR), _in_file(MANUAL)])


func _off(id: String) -> bool:
	var c := (_page.get("_rows")[id]["box"] as Node).find_children("*", "OptionButton", true, false)[0] as OptionButton
	return c.disabled


func _greyed() -> void:
	var seen: Array = []
	for c: Array in [["fsr2", 0.8], ["fsr3", 1.0], ["fsr4", 0.5], ["dlss", 0.5], ["auto", 0.8], ["fsr2", 1.2], ["fsr1", 0.8], ["bilinear", 1.0]]:
		_with({"graphics/upscaler": c[0], "graphics/render_scale": c[1], "graphics/antialiasing": "taa"})
		seen.append(_off("graphics/antialiasing"))
	check(seen == [true, true, true, true, true, false, false, false], "anti-aliasing is greyed out as in Zenith", seen)
	_with({"graphics/upscaler": "dlss", "factorio/autosave_interval": 7})
	var words := ["graphics/upscaler", "factorio/autosave_interval"].map(func(id: String) -> String: return ((_page.get("_rows")[id]["box"] as Node).find_children("*", "OptionButton", true, false)[0] as OptionButton).text)
	check(words == ["NVIDIA DLSS", "7 min"], "a choice that isn't offered here has its name", words)
	_with({"graphics/window_mode": "borderless", "graphics/resolution": "2560x1440", "meta/windowed_resolution": "1280x720"})
	check(_off("graphics/resolution"), "the resolution is the monitor's in full screen")
	_page.call("_apply", _page.get("_entries")["graphics/window_mode"], "windowed")
	check([_in_file("graphics/window_mode"), _in_file("graphics/resolution"), _in_file("meta/windowed_resolution"), _zenith.writes] == ["windowed", "1280x720", null, 1] and not _off("graphics/resolution"), "back in a window it is the window's again, in one go", _bytes())
	_with({"sound/master": 0.5, "sound/master_on": false})
	(_page.get("_rows")["sound/master"]["reset"] as Button).pressed.emit()
	check(_in_file("sound/master") == null and _in_file("sound/master_on") == false, "Reset leaves a muted volume muted")
	_slider("sound/master").value = 0.4
	check(_in_file("sound/master") == 0.4 and _in_file("sound/master_on") == null, "moving it is heard")


func _sizes() -> void:
	var all: Array = _entries()["graphics/resolution"]["options"]
	var values := func(monitor: Vector2i) -> Array: return SettingsPage.sizes(all, monitor).map(func(o: Array) -> String: return o[1])
	check(values.call(Vector2i(1920, 1080)) == ["", "1280x720", "1600x900", "1920x1080"], "window sizes end at the monitor's", values.call(Vector2i(1920, 1080)))
	check(values.call(Vector2i(3440, 1440)) == ["", "1280x720", "1600x900", "1920x1080", "2560x1440", "3440x1440"] and values.call(Vector2i.ZERO).size() == all.size(), "with its own among them", values.call(Vector2i(3440, 1440)))
