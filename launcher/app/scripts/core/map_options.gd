extends RefCounted
## What a new world can be set to, as Factorio's own map generator has it, and the two files Factorio takes it in
## (`--map-gen-settings`, `--map-settings`). Which resources, terrain, enemies, planets, map types and presets there are comes from
## the player's Factorio with the chosen mods (`--dump-data`, `--dump-prototype-locale`); the settings every map has, with Factorio's
## words and limits, stand in ENTRIES.
##
## The settings are {"gen": {...}, "map": {...}}, and a value in them is named by its path: "gen/autoplace_controls/coal/size".

const Paths := preload("res://scripts/core/paths.gd")

## Factorio's steps for how often, how large and how rich: 17% to 600%; 0 is none.
const STEPS := [0.0, 1.0 / 6.0, 0.25, 1.0 / 3.0, 0.5, 0.70710678, 1.0, 1.41421356, 2.0, 3.0, 4.0, 6.0]
## Its words for some of them (MapGenSize in its documentation).
const SIZES := {"none": 0.0, "very-low": 0.5, "very-small": 0.5, "very-poor": 0.5, "low": 0.70710678, "small": 0.70710678, "poor": 0.70710678,
	"normal": 1.0, "medium": 1.0, "regular": 1.0, "high": 1.41421356, "big": 1.41421356, "good": 1.41421356, "very-high": 2.0, "very-big": 2.0, "very-good": 2.0}
const TABS := ["Resources", "Terrain", "Enemy", "Advanced"]
const CONTROLS := "gen/autoplace_controls/"
const NAMES := "gen/property_expression_names/"
const MAP_TYPE := "gen/property_expression_names/elevation"
const MOST_WIDE := 2000000

## [tab, section, label, path, kind, what it is, ...]: "check"; "number" from, to, step, times (the setting times this is shown),
## unit; "over" is a number shown as 1 / the setting. The planets' own (CONTROLS) come before them in each tab.
const ENTRIES := [
	["Terrain", "", "Starting area size", "gen/starting_area", "steps", "The size of the area without enemy bases around the player."],
	["Terrain", "Climate on Nauvis", "Moisture scale", NAMES + "control:moisture:frequency", "over", "Controls the distribution of grass versus desert.", 0.17, 6.0, 0.01, 1.0, "x"],
	["Terrain", "Climate on Nauvis", "Moisture bias", NAMES + "control:moisture:bias", "number", "A higher bias generates more grass.", -0.5, 0.5, 0.05, 1.0, ""],
	["Terrain", "Climate on Nauvis", "Terrain type scale", NAMES + "control:aux:frequency", "over", "Controls the distribution of red desert versus sand.", 0.17, 6.0, 0.01, 1.0, "x"],
	["Terrain", "Climate on Nauvis", "Terrain type bias", NAMES + "control:aux:bias", "number", "A higher bias generates more red desert.", -0.5, 0.5, 0.05, 1.0, ""],
	["Enemy", "", "Peaceful mode", "gen/peaceful_mode", "check", "The enemies don't attack or expand on their own. They still defend themselves."],
	["Enemy", "", "No enemies", "gen/no_enemies_mode", "check", "No enemy units come out of spawners. Inactive spawners still stand on the map."],
	["Enemy", "Enemy expansion", "Enabled", "map/enemy_expansion/enabled", "check", "Whether enemies found new bases."],
	["Enemy", "Enemy expansion", "Minimum expansion distance", "map/enemy_expansion/min_expansion_distance", "number", "How far from other bases a new one is at least.", 1, 20, 1, 1.0, "chunks"],
	["Enemy", "Enemy expansion", "Maximum expansion distance", "map/enemy_expansion/max_expansion_distance", "number", "How far from other bases a new one is at most.", 2, 20, 1, 1.0, "chunks"],
	["Enemy", "Enemy expansion", "Evolution group size factor", "map/enemy_expansion/evolution_group_size_factor", "number", "How much evolution makes the groups larger that found a base.", 1, 20, 0.5, 1.0, ""],
	["Enemy", "Enemy expansion", "Minimum cooldown", "map/enemy_expansion/min_expansion_cooldown", "number", "The shortest time between two expansions.", 1, 60, 1, 1.0 / 3600.0, "min"],
	["Enemy", "Enemy expansion", "Maximum cooldown", "map/enemy_expansion/max_expansion_cooldown", "number", "The longest time between two expansions.", 5, 180, 1, 1.0 / 3600.0, "min"],
	["Enemy", "Evolution", "Enabled", "map/enemy_evolution/enabled", "check", "Whether enemies get stronger."],
	["Enemy", "Evolution", "Time factor", "map/enemy_evolution/time_factor", "number", "How fast enemies evolve as time goes by.", 0, 1000, 1, 1e7, "x 10^-7"],
	["Enemy", "Evolution", "Destroy factor", "map/enemy_evolution/destroy_factor", "number", "How much enemies evolve for each spawner that is destroyed.", 0, 1000, 1, 1e5, "x 10^-5"],
	["Enemy", "Evolution", "Pollution factor", "map/enemy_evolution/pollution_factor", "number", "How much enemies evolve from the pollution you make.", 0, 1000, 1, 1e7, "x 10^-7"],
	["Advanced", "Map", "Width", "gen/width", "number", "How wide Nauvis is. 0: without an end.", 0, MOST_WIDE, 1, 1.0, "tiles"],
	["Advanced", "Map", "Height", "gen/height", "number", "How high Nauvis is. 0: without an end.", 0, MOST_WIDE, 1, 1.0, "tiles"],
	["Advanced", "Difficulty", "Technology price multiplier", "map/difficulty_settings/technology_price_multiplier", "number", "How many times the usual number of science packs a technology needs.", 0.25, 1000, 0.25, 1.0, "x"],
	["Advanced", "Difficulty", "Spoiling rate", "map/difficulty_settings/spoil_time_modifier", "over", "How fast things spoil. Only in Space Age and with mods that have it.", 0.01, 100, 0.01, 1.0, "x"],
	["Advanced", "Difficulty", "Asteroids spawning rate", "map/asteroids/spawning_rate", "number", "How many asteroids there are in space. Only in Space Age.", 0, 10, 0.1, 1.0, "x"],
	["Advanced", "Pollution", "Enabled", "map/pollution/enabled", "check", "Whether machines pollute."],
	["Advanced", "Pollution", "Diffusion ratio", "map/pollution/diffusion_ratio", "number", "How much of it goes to the neighbouring chunks each second.", 0, 25, 0.1, 100.0, "%"],
	["Advanced", "Pollution", "Absorption modifier", "map/pollution/ageing", "number", "How much of it trees and the ground take in.", 10, 400, 1, 100.0, "%"],
	["Advanced", "Pollution", "Attack cost modifier", "map/pollution/enemy_attack_pollution_consumption_modifier", "number", "How much of it a biter costs that is sent to attack.", 10, 400, 1, 100.0, "%"],
	["Advanced", "Pollution", "Minimum to damage trees", "map/pollution/min_pollution_to_damage_trees", "number", "Pollution above this damages trees.", 0, 9999, 1, 1.0, ""],
	["Advanced", "Pollution", "Absorbed per damaged tree", "map/pollution/pollution_restored_per_tree_damage", "number", "How much a tree takes in each time it is damaged.", 0, 9999, 1, 1.0, ""],
]

## The planets' own settings by their category: tab, section, and what their columns are.
const GROUPS := {
	"resource": ["Resources", "", ["frequency", "size", "richness"], ["Frequency", "Size", "Richness"]],
	"terrain": ["Terrain", "", ["frequency", "size"], ["Scale", "Coverage"]],
	"cliff": ["Terrain", "Cliffs", ["frequency", "size"], ["Frequency", "Continuity"]],
	"enemy": ["Enemy", "Enemy bases", ["frequency", "size"], ["Frequency", "Size"]],
}

const WANTED := ["autoplace-control", "map-gen-presets", "map-settings", "planet", "noise-expression"]
const PART := 8 * 1024 * 1024
const LARGEST := 1024 * 1024 * 1024  # bytes of a dump


# --- what Factorio says ------------------------------------------------------------------------------------------------

## The options out of what Factorio wrote into `out` (its script-output), and the example files beside its data; for a worker.
## {why, controls: [{name, label, category, richness, none, planet, order}], planets: [{name, label}], types: [{name, label}], presets:
## [{name, label, about, gen, map}], gen, map}
static func read(out: String, data: String) -> Dictionary:
	var parts := sections(out.path_join("data-raw-dump.json"))
	for need: String in ["autoplace-control", "map-gen-presets", "planet"]:
		if not parts.has(need):
			return {"why": "Factorio's list of the map's settings couldn't be read."}
	var labels: Dictionary = _object(out.path_join("autoplace-control-locale.json")).get("names", {})
	var places: Dictionary = _object(out.path_join("space-location-locale.json")).get("names", {})
	var planets: Array = []
	var on := {}  # a control -> the first planet that has it
	for name: String in _in_order(parts["planet"]):
		planets.append({"name": name, "label": label_of(str(places.get(name, "")), name)})
		var its: Variant = parts["planet"][name].get("map_gen_settings", {})
		for control: Variant in its.get("autoplace_controls", {}) if its is Dictionary and its.get("autoplace_controls") is Dictionary else {}:
			if not on.has(str(control)):
				on[str(control)] = name
	var controls: Array = []
	for name: String in _in_order(parts["autoplace-control"]):
		var c: Dictionary = parts["autoplace-control"][name]
		if c.get("hidden") is bool and c["hidden"]:
			continue
		controls.append({"name": name, "label": label_of(str(labels.get(name, "")), name), "category": str(c.get("category", "resource")), "richness": c.get("richness") is bool and c["richness"],
			"none": not c.get("can_be_disabled") is bool or bool(c["can_be_disabled"]), "planet": str(on.get(name, ""))})
	var types: Array = []
	for name: String in parts.get("noise-expression", {}):
		if str(parts["noise-expression"][name].get("intended_property", "")) == "elevation":
			types.append({"name": "" if name == "elevation" else name, "label": "Normal" if name == "elevation" else pretty(name.trim_prefix("elevation_").trim_prefix("elevation-"))})
	var gen := without_comments(_object(data.path_join("map-gen-settings.example.json")))
	gen.erase("seed")
	gen["no_enemies_mode"] = false
	if not gen.get("property_expression_names") is Dictionary:
		gen["property_expression_names"] = {}
	gen["autoplace_controls"] = {}
	for c: Dictionary in controls:
		gen["autoplace_controls"][c["name"]] = {"frequency": 1.0, "size": 1.0, "richness": 1.0} if c["richness"] else {"frequency": 1.0, "size": 1.0}
	var map := without_comments(_object(data.path_join("map-settings.example.json")))
	_take_over(map, parts.get("map-settings", {}).get("map-settings", {}))  # a mod may have changed them
	return {"why": "", "controls": controls, "planets": planets, "types": types, "presets": _presets(parts["map-gen-presets"], words(data)), "gen": gen, "map": map}


## Top parts of a dump as dictionaries. It is far too large to be read whole (30 MB without a mod), and Factorio writes it in lines:
## what is on the top has two spaces before it.
static func sections(file: String) -> Dictionary:
	var out := {}
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or f.get_length() > LARGEST:
		return out
	var head := RegEx.create_from_string("(?m)^  \"(%s)\": *\\r?$" % "|".join(PackedStringArray(WANTED)))
	var end := RegEx.create_from_string("(?m)^  [}\\]],?\\r?$")
	var open := ""  # the part we are in
	var text := PackedStringArray()
	var rest := PackedByteArray()
	while f.get_position() < f.get_length():
		var bytes := rest + f.get_buffer(PART)
		var cut := bytes.rfind(10) + 1 if f.get_position() < f.get_length() else bytes.size()
		rest = bytes.slice(cut)
		var now := bytes.slice(0, cut).get_string_from_utf8()
		var at := 0
		while at < now.length():
			if open == "":
				var m := head.search(now, at)
				if m == null:
					break
				open = m.get_string(1)
				at = m.get_end()
				text.clear()
			var e := end.search(now, at)
			text.append(now.substr(at, (e.get_end() - at) if e != null else -1))
			if e == null:
				break
			at = e.get_end()
			var json := JSON.new()
			if json.parse("".join(text).strip_edges().trim_suffix(",")) == OK and json.data is Dictionary:
				out[open] = _objects(json.data) if open != "map-gen-presets" else json.data
			open = ""
	return out


static func _objects(d: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in d:
		if d[key] is Dictionary:
			out[str(key)] = d[key]
	return out


static func _in_order(d: Dictionary) -> Array:
	var names := d.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		var x := str(d[a].get("order", ""))
		var y := str(d[b].get("order", ""))
		return x < y if x != y else a < b)
	return names


static func _presets(all: Dictionary, texts: Dictionary) -> Array:
	var some: Dictionary = _objects(all["default"]) if all.get("default") is Dictionary else {}
	var out: Array = []
	for name: String in _in_order(some):
		var p: Dictionary = some[name]
		var gen: Dictionary = (p["basic_settings"] as Dictionary).duplicate(true) if p.get("basic_settings") is Dictionary else {}
		for key: String in ["autoplace_controls", "property_expression_names"]:
			if gen.has(key) and not gen[key] is Dictionary:  # an empty Lua table
				gen.erase(key)
		for c: Variant in gen.get("autoplace_controls", {}):
			for part: Variant in gen["autoplace_controls"][c] if gen["autoplace_controls"][c] is Dictionary else {}:
				gen["autoplace_controls"][c][part] = _size(gen["autoplace_controls"][c][part])
		if gen.has("starting_area"):
			gen["starting_area"] = _size(gen["starting_area"])
		out.append({"name": name, "label": texts.get("name", {}).get(name, pretty(name)), "about": texts.get("description", {}).get(name, ""),
			"gen": gen, "map": p["advanced_settings"] if p.get("advanced_settings") is Dictionary else {}})
	return out


static func _size(v: Variant) -> Variant:
	return SIZES.get(v, v) if v is String else v


## The presets' names and what they say of themselves, out of the install's own English texts: {name: {preset: text}, description: ...}
static func words(data: String) -> Dictionary:
	var out := {"name": {}, "description": {}}
	for part in ["base", "space-age"]:
		var dir := data.path_join(part).path_join("locale/en")
		for file in DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray():
			if not file.ends_with(".cfg"):
				continue
			var section := ""
			for raw in FileAccess.get_file_as_string(dir.path_join(file)).split("\n"):
				var line := raw.strip_edges()
				if line.begins_with("["):
					section = line.trim_prefix("[map-gen-preset-").trim_suffix("]") if line.begins_with("[map-gen-preset-") else ""
				elif out.has(section) and line.contains("="):
					out[section][line.get_slice("=", 0)] = line.substr(line.find("=") + 1).replace("\\n", " ")
	return out


static func _object(file: String) -> Dictionary:
	var json := JSON.new()
	return json.data if FileAccess.file_exists(file) and json.parse(FileAccess.get_file_as_string(file)) == OK and json.data is Dictionary else {}


## The example files explain themselves in keys that begin with "_".
static func without_comments(d: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in d:
		if not str(key).begins_with("_"):
			out[key] = without_comments(d[key]) if d[key] is Dictionary else d[key]
	return out


static func _take_over(to: Dictionary, from: Dictionary) -> void:
	for key: Variant in to:
		if to[key] is Dictionary and from.get(key) is Dictionary:
			_take_over(to[key], from[key])
		elif from.has(key) and typeof(from[key]) == typeof(to[key]):
			to[key] = from[key]


## "[entity=iron-ore] Iron ore" -> "Iron ore"; without a text the name itself, readable.
static func label_of(text: String, name: String) -> String:
	var clean := RegEx.create_from_string("\\[/?[a-z-]+(=[^\\]]*)?\\]").sub(text, "", true).strip_edges()
	return clean if clean != "" and not clean.begins_with("Unknown key") else pretty(name)


static func pretty(name: String) -> String:
	var clean := name.replace("-", " ").replace("_", " ").strip_edges()
	return clean.left(1).to_upper() + clean.substr(1)


# --- the settings ------------------------------------------------------------------------------------------------------

static func preset(options: Dictionary, name: String) -> Dictionary:
	var gen: Dictionary = options["gen"]
	var map: Dictionary = options["map"]
	for p: Dictionary in options["presets"]:
		if p["name"] == name:
			return {"gen": _merged(gen, p["gen"]), "map": _merged(map, p["map"])}
	return {"gen": gen.duplicate(true), "map": map.duplicate(true)}


static func _merged(base: Dictionary, over: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	for key: Variant in over:
		out[key] = _merged(out[key], over[key]) if over[key] is Dictionary and out.get(key) is Dictionary else over[key]
	return out


static func value(settings: Dictionary, path: String, fallback: Variant = null) -> Variant:
	var at: Variant = settings
	for part in path.split("/"):
		if not at is Dictionary or not (at as Dictionary).has(part):
			return fallback
		at = at[part]
	return at


static func put(settings: Dictionary, path: String, to: Variant) -> void:
	var parts := path.split("/")
	var at := settings
	for part in parts.slice(0, -1):
		if not at.get(part) is Dictionary:
			at[part] = {}
		at = at[part]
	if path == MAP_TYPE and str(to) == "":
		at.erase(parts[-1])
	else:
		at[parts[-1]] = str(to) if path.begins_with(NAMES) else to  # those are expressions, and Factorio wants them as text


## The paths of all that differs from `base`.
static func changed(settings: Dictionary, base: Dictionary, under := "") -> PackedStringArray:
	var out := PackedStringArray()
	for key: Variant in settings.merged(base):
		var a: Variant = settings.get(key)
		var b: Variant = base.get(key)
		if a is Dictionary and b is Dictionary:
			out.append_array(changed(a, b, under + str(key) + "/"))
		elif not same(a, b):
			out.append(under + str(key))
	return out


static func same(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	if (a is float or a is int or str(a).is_valid_float()) and (b is float or b is int or str(b).is_valid_float()):
		return absf(float(str(a)) - float(str(b))) < 1e-9
	return typeof(a) == typeof(b) and a == b


## The player's changes to a preset, made again to what it is with other mods; a resource that is gone takes its with it.
static func carried(settings: Dictionary, was: Dictionary, now: Dictionary) -> Dictionary:
	var out := now.duplicate(true)
	for path in changed(settings, was):
		if value(now, path) != null or (path.begins_with(NAMES) and value(settings, path) != null):
			put(out, path, value(settings, path))
		elif path == MAP_TYPE:
			put(out, path, "")
	return out


static func percent(v: float) -> String:
	return "None" if v <= 0.0 else "%d%%" % roundi(v * 100.0)


## Where on a slider of STEPS this is.
static func step_of(v: float) -> int:
	var best := 6
	for i in STEPS.size():
		if absf(STEPS[i] - v) < absf(STEPS[best] - v):
			best = i
	return best


## A setting as its row shows it, and back.
static func shown(entry: Array, v: Variant) -> float:
	var number := float(str(v)) if v != null else 0.0
	if entry[4] == "over":
		return 1.0 / number if number > 0.0 else 1.0
	return number * float(entry[9])


static func meant(entry: Array, v: float) -> Variant:
	if entry[4] == "over":
		return snappedf(1.0 / v, 0.0001) if v > 0.0 else 1.0
	var out := v / float(entry[9])
	return roundi(out) if float(entry[9]) <= 1.0 and is_equal_approx(out, roundf(out)) else out


## Why these can't be used, or "".
static func problem(settings: Dictionary) -> String:
	var expansion: Dictionary = settings["map"].get("enemy_expansion", {})
	if float(expansion.get("min_expansion_cooldown", 0)) > float(expansion.get("max_expansion_cooldown", 1e9)):
		return "Enemy expansion: the minimum cooldown is longer than the maximum."
	if float(expansion.get("min_expansion_distance", 0)) > float(expansion.get("max_expansion_distance", 1e9)):
		return "Enemy expansion: the minimum distance is larger than the maximum."
	return ""


## The exchange string without what a copy brings along, "" when it isn't one. Factorio itself says whether it is right.
static func exchange(text: String) -> String:
	var clean := RegEx.create_from_string("\\s+").sub(text, "", true)
	return clean if clean.begins_with(">>>") and clean.ends_with("<<<") and clean.length() > 10 else ""


static func write(file: String, what: Dictionary) -> bool:
	return Paths.write_file(file, JSON.stringify(what, "  ").to_utf8_buffer())
