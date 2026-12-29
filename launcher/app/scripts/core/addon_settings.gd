extends RefCounted
## What settings each add-on has. An add-on declares them in its code, which the launcher never runs, so they are read
## from what Zenith wrote down (addon-settings.json in its user folder, client/scripts/addons/addon_settings_file.gd),
## and for an add-on that isn't in there from the list the launcher came with (launcher/tools/addon_settings.py). The
## values are in Zenith's settings file, section "addon_<id>".
##
## The texts, names and numbers come from add-ons: read() lets through only what a setting can be.

const Content := preload("res://scripts/core/content.gd")
const Fields := preload("res://scripts/ui/fields.gd")
const Paths := preload("res://scripts/core/paths.gd")

const FILE := "addon-settings.json"
const SHIPPED := "res://data/addon-settings.json"
const FORMAT := 1
const MAX_BYTES := 2 * 1024 * 1024
const MAX_ADDONS := 200
const MAX_SETTINGS := 300
const MAX_CHOICES := 200
const MAX_NAME := 100  # letters of a label, a heading, a choice
const MAX_NOTE := 500
const MAX_TEXT := 4096
const MAX_NUMBER := 1.0e12

## Settings that make the add-on set others when they are changed while it runs. Changed here, only half of it would
## happen, so they are shown and not changeable. id -> their ids.
const IN_ZENITH := {"cozy_shaders": ["palette"], "grim_industrial": ["palette"]}
## Add-ons that up to this version put an older value back when a setting is at its default as they start: no Reset here.
const PUTS_BACK := {"cinematic_camera": "0.3.4"}

var _shipped := {}
var _players := {}
var _stamp := "?"
var _reading := false


## Reads what isn't read yet, on a worker. True when that changed something.
func update(node: Node) -> bool:
	var file := Paths.zenith_user_dir().path_join(FILE)
	var stamp := "%d|%d" % [FileAccess.get_modified_time(file), FileAccess.get_size(file)] if FileAccess.file_exists(file) else ""
	if _reading or stamp == _stamp:
		return false
	_reading = true
	var first := _shipped.is_empty()
	var got: Array = await Content.off_thread(node, func() -> Variant: return [read_file(SHIPPED) if first else {}, read_file(file)])
	if first:
		_shipped = got[0]
	_players = got[1]
	_stamp = stamp
	_reading = false
	return true


## Whether update() has been through once: before, nothing can be said about an add-on.
func ready() -> bool:
	return _stamp != "?"


## {version, settings: [...], more: it has options only Zenith shows, fits: they are of `version`'s, in_zenith: ids that can
## only be changed there, puts_back: see PUTS_BACK}; {} when nobody knows. `settings` are as read() makes them, none when
## the add-on has none. What Zenith wrote is of the version it last ran, so the list that came along can be the better one.
func of(id: String, version: String) -> Dictionary:
	var key := _key(id)
	var found: Dictionary = {}
	for list: Dictionary in [_players, _shipped]:
		if list.has(key) and (found.is_empty() or (str(list[key]["version"]) == version and str(found["version"]) != version)):
			found = list[key]
	if found.is_empty():
		return {}
	var out := found.duplicate()
	out["fits"] = str(found["version"]) == version
	out["in_zenith"] = IN_ZENITH.get(key, [])
	out["puts_back"] = PUTS_BACK.has(key) and Content.compare_versions(version, str(PUTS_BACK[key])) <= 0
	return out


static func section(id: String) -> String:
	return "addon_" + _key(id)


static func _key(id: String) -> String:
	return id.replace("-", "_")


# --- the file --------------------------------------------------------------------------------------------------------

static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path) or FileAccess.get_size(path) > MAX_BYTES:
		return {}
	return read(FileAccess.get_file_as_string(path))


## {id with _ for -: as of() gives it}. A setting that can't be one is left out, and so is an add-on that isn't one.
static func read(text: String) -> Dictionary:
	var out := {}
	var data := Content.parse(text)
	if not _number(data.get("format"), 0.0) == FORMAT or not data.get("addons") is Dictionary:
		return out
	for id: Variant in data["addons"]:
		var entry: Variant = data["addons"][id]
		if out.size() >= MAX_ADDONS:
			break
		if not Content.valid_id(str(id)) or not entry is Dictionary or not (entry as Dictionary).get("settings") is Array:
			continue
		var settings: Array = []
		var seen := {}
		for raw: Variant in entry["settings"]:
			if settings.size() >= MAX_SETTINGS:
				break
			var def := _setting(raw) if raw is Dictionary else {}
			if not def.is_empty() and not seen.has(def["id"]):
				seen[def["id"]] = true
				settings.append(def)
		out[_key(str(id))] = {"version": _line(entry.get("version"), 32), "settings": settings, "more": _is(entry.get("more_options"))}
	return out


## One declaration with everything addon_settings.gd's add() gives it, or {}.
static func _setting(raw: Dictionary) -> Dictionary:
	var id: Variant = raw.get("id")
	if not id is String or not _valid_key(id):
		return {}
	var def := {"id": id, "type": str(raw.get("type")), "label": _line(raw.get("label"), MAX_NAME), "section": _line(raw.get("section"), MAX_NAME),
		"note": _line(raw.get("note"), MAX_NOTE)}
	if str(def["label"]) == "":
		def["label"] = str(id)
	var own: Variant = raw.get("default")
	match str(def["type"]):
		"bool":
			def["default"] = _is(own)
		"number":
			def["min"] = _number(raw.get("min"), 0.0)
			def["max"] = maxf(_number(raw.get("max"), 100.0), float(def["min"]))
			def["step"] = maxf(_number(raw.get("step"), 1.0), 0.0)
			def["unit"] = _line(raw.get("unit"), 16)
			def["max_label"] = _line(raw.get("max_label"), MAX_NAME)
			def["integer"] = _is(raw.get("integer")) and float(def["step"]) >= 1.0 and float(def["step"]) == floorf(float(def["step"]))
			def["default"] = _number(own, float(def["min"]))
			def["default"] = clean(def, def["default"])
		"choice":
			var choices: Array = []
			var list: Variant = raw.get("choices")
			for c: Variant in list if list is Array else []:
				if choices.size() >= MAX_CHOICES:
					break
				if c is Array and (c as Array).size() >= 2 and _plain(c[1]):
					var whole: bool = c[1] is float and (c as Array).size() > 2 and str(c[2]) == "int"
					choices.append([_line(c[0], MAX_NAME), int(c[1]) if whole else c[1]])
			if choices.is_empty():
				return {}
			def["choices"] = choices
			def["default"] = own if _plain(own) else choices[0][1]
			def["default"] = clean(def, own)
		"text":
			def["placeholder"] = _line(raw.get("placeholder"), MAX_NAME)
			def["default"] = str(own).left(MAX_TEXT) if own is String else ""
		_:
			return {}
	return def


static func _is(v: Variant) -> bool:
	return v is bool and bool(v)


static func _number(v: Variant, fallback: float) -> float:
	return float(v) if (v is float or v is int) and is_finite(float(v)) and absf(float(v)) <= MAX_NUMBER else fallback


## A value a choice can have.
static func _plain(v: Variant) -> bool:
	return v is bool or (v is String and (v as String).length() <= MAX_TEXT) or (v is float and is_finite(v) and absf(v) <= MAX_NUMBER)


## Text for one label: a single line, no control characters.
static func _line(v: Variant, longest: int) -> String:
	if not v is String:
		return ""
	var out := (v as String).left(longest + 1).replace("\n", " ").replace("\t", " ").strip_escapes().strip_edges()
	return out if out.length() <= longest else out.left(longest - 1) + "…"


## A key Zenith's settings file can hold as it is.
static func _valid_key(id: String) -> bool:
	if id == "" or id.length() > 64 or id != id.strip_edges():
		return false
	for c in id:
		if c.unicode_at(0) < 32 or c in "\"\\[]=;":
			return false
	return true


# --- values ----------------------------------------------------------------------------------------------------------

## A value as Zenith would keep it (client/scripts/addons/addon_settings.gd _clean; tests/ compares the two).
static func clean(def: Dictionary, v: Variant) -> Variant:
	match str(def["type"]):
		"bool":
			return bool(v) if (v is bool or v is int or v is float) else bool(def["default"])
		"number":
			var f := float(v) if (v is int or v is float or (v is String and (v as String).is_valid_float())) else float(def["default"])
			var low := float(def["min"])
			var high := float(def["max"])
			f = clampf(f, low, high)
			if float(def["step"]) > 0.0:
				f = clampf(low + snappedf(f - low, float(def["step"])), low, high)
			return int(roundf(f)) if bool(def["integer"]) else f
		"choice":
			for c: Array in def["choices"]:
				if Fields.same(c[1], v):
					return c[1]
			return def["default"]
	return str(v)


## A number in Zenith's words (client settings_window.gd addon_number_text).
static func number_text(def: Dictionary, v: float) -> String:
	var step := float(def["step"])
	var top := float(def["max"])
	if str(def["max_label"]) != "" and v >= top - maxf(step * 0.25, 0.0005):
		return str(def["max_label"])
	var unit := str(def["unit"])
	if unit == "%" and top <= 1.0 and step < 1.0:
		return "%d%%" % roundi(v * 100.0)
	var decimals := 3 if step <= 0.0 else 0
	while step > 0.0 and decimals < 4 and absf(step * pow(10.0, decimals) - roundf(step * pow(10.0, decimals))) > 0.001:
		decimals += 1
	var text := String.num(snappedf(v, maxf(step, 0.001)), decimals)
	if text.contains("."):
		text = text.rstrip("0").rstrip(".")
	if text == "-0":
		text = "0"
	return text if unit == "" else text + ("" if unit[0] in "°×%" else " ") + unit


## The setting as ui/fields.gd shows it.
static func entry(def: Dictionary, in_zenith := false) -> Dictionary:
	var help := str(def["note"])
	if in_zenith:
		help = (help + "\n" if help != "" else "") + "Change this one in Zenith: it sets others along with it."
	var out := {"def": def, "label": def["label"], "help": help, "raw": true, "float": true, "off": in_zenith}
	match str(def["type"]):
		"bool":
			out["type"] = "toggle"
		"number":
			out.merge({"type": "slider", "min": def["min"], "max": def["max"], "step": def["step"] if float(def["step"]) > 0.0 else 0.001, "text_width": 96})
		"choice":
			out.merge({"type": "choice", "options": (def["choices"] as Array).map(func(c: Array) -> Array: return c.slice(0, 2))})
		"text":
			out.merge({"type": "text", "empty": def["placeholder"]})
	return out
