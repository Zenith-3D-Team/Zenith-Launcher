extends RefCounted
## Which pack's model is used for each thing, and the player's own changes to that: Zenith's settings [model_packs]
## `choices`, `disabled`, `pbr_packs` and `pbr_models`, read and written exactly as its Model packs window does
## (client/scripts/world/model_packs.gd, model_library.gd and menu/model_packs_window.gd).
##
## A key: a model family's name ("inserter"), or "item:", "icon:", "tile:" or "decor:" and a name.

const Catalog := preload("res://scripts/core/model_catalog.gd")
const Names := preload("res://scripts/core/model_names.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Content := preload("res://scripts/core/content.gd")

const FACTORIO := "builtin:factorio"
const OWN := "builtin:placeholders"
const WUBE := "builtin:wube3dp"
const PREFIX := {"models": "", "items": "item:", "icons": "icon:", "tiles": "tile:", "decor": "decor:"}
## What Zenith has chosen while nothing is saved: from this version on, and before it (settings.gd
## DEFAULT_MODEL_CHOICES; the test compares the newest). A first change has to carry them on.
const SINCE := "0.3.4"
const DEFAULT_CHOICES := {"active-provider-chest": "builtin:placeholders", "beacon": "builtin:placeholders",
	"big-biter": "builtin:placeholders", "big-spitter": "builtin:placeholders", "biter-spawner": "builtin:placeholders", "electric-furnace": "builtin:fue5",
	"lab": "builtin:placeholders", "storage-chest": "builtin:placeholders"}
const ZENITH_LOOK := "cinematic-shaders/cinematic"  # shows 3D decoratives until the player says otherwise
const OLD_CHOICES := {"big-biter": "builtin:placeholders", "big-spitter": "builtin:placeholders", "biter-spawner": "builtin:placeholders",
	"lab": "builtin:fue5", "pumpjack": "builtin:fue5"}
## Zenith's own models that go before FUE5's and Wube's (a player's pack still goes before them), whatever the order.
const PREFERRED := ["assembling-machine-1", "assembling-machine-2", "assembling-machine-3", "active-provider-chest",
	"passive-provider-chest", "storage-chest", "buffer-chest", "requester-chest"]
const PREFERRED_SINCE := ["rocket-silo", "rocket-silo-rocket"]
const OVER_WUBE := ["wooden-chest", "iron-chest", "steel-chest", "small-electric-pole", "stone-furnace", "steel-furnace"]

var app: Object
var catalog: Catalog
var all: Array = []  # core/packs.gd's list
var choices := {}
var disabled := {}  # pack id -> {key: true}
var pbr_packs := {}
var pbr_models := {}
var tiles_on := true
var tiles_by_look := false  # nobody chose: only the look's own packs' ground, on while one has any
var decor_on := true
var decor_models := false
var _recent := true  # the version in use is SINCE or later
var _active: Array = []  # ids of the packs in use, top first
var _with_look: Array = []
var _own_look: Array = []  # the look's packs too while packs don't follow it


func _init(a: Object, c: Catalog) -> void:
	app = a
	catalog = c


## Reads the settings again. `list`: the packs as they are ordered and switched now.
func reload(list: Array) -> void:
	all = list
	_recent = Packs.is_recent(app)
	choices = {}
	var saved := _saved("choices")
	for k: Variant in saved:
		if str(saved[k]) != "":
			choices[str(k)] = Packs.canonical_id(str(saved[k]))
	disabled = {}
	var off := _saved("disabled")
	for id: Variant in off:
		var keys := {}
		for k: Variant in _list_of(off, str(id)):
			if str(k).strip_edges() != "":
				keys[str(k).strip_edges()] = true
		if not keys.is_empty():
			disabled[Packs.canonical_id(str(id))] = keys
	pbr_packs = {}
	var by_pack := _saved("pbr_packs")
	for id: Variant in by_pack:
		pbr_packs[Packs.canonical_id(str(id))] = bool(by_pack[id])
	pbr_models = {}
	var by_model := _saved("pbr_models")
	for k: Variant in by_model:
		var at := str(k).find("|")
		if at > 0:
			pbr_models[Packs.canonical_id(str(k).left(at)) + "|" + str(k).substr(at + 1).to_lower()] = bool(by_model[k])
	var zenith: Object = app.get("zenith")
	tiles_on = bool(zenith.call("get_value", "graphics", "pack_tiles", not _recent))
	decor_on = bool(zenith.call("get_value", "graphics", "pack_decoratives", true))
	var look := str(zenith.call("get_value", "graphics", "look", "factorio"))
	var paired := bool(zenith.call("get_value", "graphics", "look_packs", true))
	decor_models = bool(zenith.call("get_value", "graphics", "decor_models", _recent and paired and look == ZENITH_LOOK))
	_active = []
	_with_look = []
	_own_look = []
	for p: Dictionary in list:
		if bool(p["on"]) and str(p["problem"]) == "":
			_active.append(str(p["id"]))
			if str(p["look"]) != "" and str(p["look"]) == look:
				_own_look.append(str(p["id"]))
				if paired:
					_with_look.append(str(p["id"]))
	tiles_by_look = _recent and zenith.call("get_value", "graphics", "pack_tiles", null) == null
	if tiles_by_look:
		tiles_on = _own_look.any(func(id: String) -> bool: return not catalog.names_on(id, "tiles").is_empty())


## A saved table, or what Zenith has while none is saved.
func _saved(key: String) -> Dictionary:
	var start := {}
	if key == "choices":
		start = DEFAULT_CHOICES if _recent else OLD_CHOICES
	var v: Variant = app.get("zenith").call("get_value", "model_packs", key, start)
	return (v as Dictionary).duplicate(true) if v is Dictionary else {}


static func key_of(tab: String, name: String) -> String:
	if tab == "models":
		return name
	return str(PREFIX[tab]) + (name.get_file() if tab == "icons" else name).to_lower()


func active() -> Array:
	return _active


func is_active(id: String) -> bool:
	return _active.has(Packs.canonical_id(id))


func is_disabled(id: String, key: String) -> bool:
	return (disabled.get(Packs.canonical_id(id), {}) as Dictionary).has(key)


# --- what is in use ---------------------------------------------------------------------------------------------------

## The pack chosen for a key, "" for the order's; only one in use counts.
func chosen(tab: String, name: String) -> String:
	var key := key_of(tab, name)
	var id := str(choices.get(key, ""))
	if id == "" or not _active.has(id) or is_disabled(id, key):
		return ""
	if tab == "models" and id.begins_with("builtin:"):
		for pack: String in _with_look:  # the look's own pack goes before Zenith's defaults
			if not is_disabled(pack, name) and _models(pack).has(name):
				return ""
	return id


## The pack whose version is used, "" for none: Zenith's rule for that kind of thing.
func in_use(tab: String, name: String) -> String:
	match tab:
		"models":
			return _model_in_use(name)
		"tiles":
			if not tiles_on:
				return FACTORIO if _active.has(FACTORIO) else ""
		"decor":
			if not decor_on:
				return FACTORIO if _active.has(FACTORIO) else ""
	var key := key_of(tab, name)
	var id := chosen(tab, name)
	if id != "" and (id == FACTORIO or _gives(id, tab, name)):
		return id
	var past := ""  # a pack under Factorio's, for what Factorio has no picture of
	var reached := false
	for pack: String in _active:
		if is_disabled(pack, key):
			continue
		if pack == FACTORIO:
			if tab == "items" or tab == "icons" or catalog.decor.has(name):
				return FACTORIO
			reached = true
		elif tab == "tiles" and tiles_by_look and not _own_look.has(pack):
			continue
		elif _gives(pack, tab, name):
			if not reached:
				return pack
			past = pack
			break
	if reached and tab == "tiles" and catalog.has_tile(name):
		return FACTORIO
	return past if past != "" else (FACTORIO if reached else "")


func _gives(id: String, tab: String, name: String) -> bool:
	if tab == "icons":
		return icon_file(id, name) != ""
	var files := catalog.files_of(id, tab, name)
	if tab != "decor":
		return not files.is_empty()
	if (catalog.pack(id).get("decor", {}) as Dictionary).has(name) and files.is_empty():
		return true  # it hides it
	return files.any(func(f: String) -> bool: return decor_models or not f.get_extension().to_lower() in Catalog.MODEL_EXTS) \
		or hides(id, name)


## Whether a pack.json leaves a decorative out of the world.
func hides(id: String, name: String) -> bool:
	var rules: Dictionary = (catalog.pack(id).get("info", {}) as Dictionary).get("decoratives", {})
	for pattern: String in rules:
		if (pattern == name or (pattern.contains("*") and name.match(pattern))) and rules[pattern].get("hide") is bool:
			return bool(rules[pattern]["hide"])
	return false


## A pack's picture for an icon's key: "<kind>/<name>" first, then a plain "<name>".
func icon_file(id: String, key: String) -> String:
	var have: Dictionary = catalog.pack(id).get("icons", {})
	var kind := key.get_base_dir() if key.contains("/") else "item"
	for k: String in [kind + "/" + key.get_file(), key.get_file()]:
		var found := catalog.names.variants_in(have, k)
		if not found.is_empty():
			return str(have[found[0]])
	return ""


func _models(id: String) -> Dictionary:
	return catalog.pack(id).get("models", {}) if id != FACTORIO else {}


func _model_in_use(fam: String) -> String:
	if Names.ORES.has(fam):
		for id: String in ([chosen("models", fam)] if chosen("models", fam) != "" else _active):
			if not is_disabled(id, fam) and (catalog.names.provides(_models(id), fam) or (id == FACTORIO and _picture(fam))):
				return id
		return ""
	var name := catalog.main_model(fam)
	var tier: Array = Names.tier_base(name)
	var base := str(tier[0]) if not tier.is_empty() else str(Names.CREATURES.get(name, ""))
	if _picture_wins(name, fam, base):
		return FACTORIO
	var id := chosen("models", fam)
	if id != "" and (_models(id).has(name) or (base != "" and _models(id).has(base))):
		return id
	if Names.CREATURES.has(name):
		return _find(base)
	id = _find(name)
	return id if id != "" or base == "" else _find(base)


func _picture(name: String) -> bool:
	return catalog.pictures.has(name)


## Factorio's picture is drawn when it is chosen, or its pack is above every one that has the model.
func _picture_wins(name: String, fam: String, base: String) -> bool:
	if not _active.has(FACTORIO) or not (_picture(fam) or _picture(name)):
		return false
	var id := chosen("models", fam)
	if id != "":
		return id == FACTORIO
	for pack: String in _active:
		if is_disabled(pack, fam):
			continue
		if pack == FACTORIO:
			return true
		var have := _models(pack)
		if have.has(name) or have.has(fam) or (base != "" and have.has(base)):
			return false
	return false


func _find(name: String) -> String:
	var fam := catalog.names.family(name)
	var id := chosen("models", fam)
	if id != "" and _models(id).has(name):
		return id
	if (PREFERRED.has(name) or (_recent and PREFERRED_SINCE.has(name))) and _own_has(name, fam):
		for pack: String in _active:
			if not pack.begins_with("builtin:") and not is_disabled(pack, fam) and _models(pack).has(name):
				return pack
		return OWN
	for pack: String in _active:
		if is_disabled(pack, fam):
			continue
		if pack == WUBE and OVER_WUBE.has(name) and _own_has(name, fam):
			return OWN
		if _models(pack).has(name):
			return pack
	return ""


func _own_has(name: String, fam: String) -> bool:
	return _active.has(OWN) and _models(OWN).has(name) and not is_disabled(OWN, fam)


## The packs with a version of something, in their order, whether they are on or not.
func having(tab: String, name: String) -> Array:
	var out: Array = []
	var main := catalog.main_model(name) if tab == "models" else ""
	var tier: Array = Names.tier_base(main)
	for p: Dictionary in all:
		var id := str(p["id"])
		var has := false
		if id == FACTORIO:
			match tab:
				"models":
					has = _picture(name) or _picture(main) or catalog.families(id).has(name)
				"items":
					has = (catalog.icons.get("item", {}) as Dictionary).has(name)
				"icons":
					has = not catalog.icon_layers(name).is_empty()
				"tiles":
					has = catalog.has_tile(name)
				"decor":
					has = catalog.decor.has(name)
		elif tab == "models":
			has = _models(id).has(main) or catalog.names.provides(_models(id), name) or catalog.families(id).has(name) \
				or (not tier.is_empty() and _models(id).has(str(tier[0])))
		elif tab == "icons":
			has = icon_file(id, name) != ""
		elif tab == "decor":
			has = (catalog.pack(id).get("decor", {}) as Dictionary).has(name)
		else:
			has = not catalog.files_of(id, tab, name).is_empty()
		if has:
			out.append(p)
	return out


## The line under the viewer: how much is in use, and what isn't by the order alone.
func summary() -> String:
	var used := {}
	for id: String in _active:
		if id != FACTORIO:
			used.merge(_models(id))
	var out := "%d models in use from %d packs." % [used.size(), _active.size()]
	var words := {"items": "item", "icons": "icon", "tiles": "ground tile", "decor": "decorative"}
	var counts := {"models": 0}
	for k: String in choices:
		var tab := "models"
		for t: String in words:
			if k.begins_with(str(PREFIX[t])):
				tab = t
		if not k.begins_with("sound:"):
			counts[tab] = int(counts.get(tab, 0)) + 1
	for tab: String in counts:
		if int(counts[tab]) > 0:
			out += " %s from a chosen pack." % count_text(int(counts[tab]), str(words.get(tab, "model")))
	var off := 0
	for id: String in disabled:
		off += (disabled[id] as Dictionary).size()
	if off > 0:
		out += " %s switched off in packs." % count_text(off, "thing")
	if not pbr_packs.is_empty() or not pbr_models.is_empty():
		var bits := PackedStringArray()
		if not pbr_packs.is_empty():
			bits.append(count_text(pbr_packs.size(), "pack"))
		if not pbr_models.is_empty():
			bits.append(count_text(pbr_models.size(), "model"))
		out += " Shading of your own for %s." % " and ".join(bits)
	return out


static func count_text(n: int, word: String) -> String:
	return "%d %s%s" % [n, word, "" if n == 1 else "s"]


func nothing_set() -> bool:
	return choices.is_empty() and disabled.is_empty()


# --- shading ----------------------------------------------------------------------------------------------------------

func _info(id: String) -> Dictionary:
	return catalog.pack(id).get("info", {})


func default_pbr(id: String) -> bool:
	return id != FACTORIO and str(_info(id).get("shading", "")) == "pbr"


## One model's shading by its pack.json: "shading_models" over `base`.
func _default_model_pbr(id: String, name: String, is_item: bool, base: bool) -> bool:
	var rules: Dictionary = _info(id).get("shading_models", {})
	if rules.is_empty():
		return base
	for prefix: String in (["items/", ""] if is_item else [""]):
		var f := name.to_lower()
		while f != "":
			if rules.has(prefix + f):
				return str(rules[prefix + f]) == "pbr"
			for pattern: String in rules:
				if pattern.contains("*") and (prefix + f).match(pattern):
					return str(rules[pattern]) == "pbr"
			f = catalog.names.variant_base(f)
	return base


func model_pbr(id: String, name: String, is_item := false) -> bool:
	if id == FACTORIO:
		return false
	var f := name.to_lower()
	if is_item:
		while f != "":
			if pbr_models.has(id + "|item:" + f):
				return bool(pbr_models[id + "|item:" + f])
			f = catalog.names.variant_base(f)
	else:
		for k: String in [f, catalog.names.family(f)]:
			if pbr_models.has(id + "|" + k):
				return bool(pbr_models[id + "|" + k])
	return _default_model_pbr(id, name, is_item, bool(pbr_packs.get(id, default_pbr(id))))


## "on", "off" or "mixed" for a whole pack.
func pack_pbr(id: String) -> String:
	if id == FACTORIO:
		return "off"
	var base := bool(pbr_packs.get(id, default_pbr(id)))
	for k: String in pbr_models:
		if k.begins_with(id + "|") and bool(pbr_models[k]) != base:
			return "mixed"
	for v: Variant in (_info(id).get("shading_models", {}) as Dictionary).values():
		if (str(v) == "pbr") != base:
			return "mixed"
	return "on" if base else "off"


# --- changes ----------------------------------------------------------------------------------------------------------
# Each answers "" or why nothing was changed, and leaves what is saved as Zenith's window would.

func _write(values: Dictionary) -> String:
	var zenith: Object = app.get("zenith")
	if bool(zenith.get("locked")):
		return Content.RUNNING
	for key: String in values:
		if not bool(zenith.call("set_value", "model_packs", key, values[key])):
			return Content.BAD_SETTINGS
	reload(all)
	return ""


static func _list_of(map: Dictionary, id: String) -> Array:
	var raw: Variant = map.get(id)
	if raw is Array:
		return (raw as Array).map(func(v: Variant) -> String: return str(v))
	if raw is Dictionary:
		return (raw as Dictionary).keys().filter(func(k: Variant) -> bool: return bool(raw[k])).map(func(k: Variant) -> String: return str(k))
	return []


static func _put_list(map: Dictionary, id: String, list: Array) -> void:
	if list.is_empty():
		map.erase(id)
	else:
		map[id] = list


## Takes something from one pack whatever the order; `id` "" gives it back to the order.
func choose(tab: String, name: String, id: String) -> String:
	var key := key_of(tab, name)
	var map := _saved("choices")
	var out := {}
	if id == "":
		map.erase(key)
	else:
		map[key] = id
		var off := _saved("disabled")
		var pid := Packs.canonical_id(id)
		var list := _list_of(off, pid)
		if list.has(key):
			list.erase(key)
			_put_list(off, pid, list)
			out["disabled"] = off
	out["choices"] = map
	return _write(out)


## Switches things off in one pack, or on again; `and_use`: those switched on are taken from it as well (the game's
## Enable for several).
func set_disabled(id: String, tab: String, list: Array, off: bool, and_use := false) -> String:
	if id == "" or list.is_empty():
		return ""
	var map := _saved("choices")
	var bucket := _saved("disabled")
	var pid := Packs.canonical_id(id)
	var keys := _list_of(bucket, pid)
	for name: Variant in list:
		var key := key_of(tab, str(name))
		if off:
			if not keys.has(key):
				keys.append(key)
			if Packs.canonical_id(str(map.get(key, ""))) == pid:
				map.erase(key)
		else:
			keys.erase(key)
			if and_use and is_active(pid):
				map[key] = pid
	_put_list(bucket, pid, keys)
	return _write({"choices": map, "disabled": bucket})


## Several things back to the packs' order, and on again in this pack.
func reset_some(id: String, tab: String, list: Array) -> String:
	if id == "" or list.is_empty():
		return ""
	var map := _saved("choices")
	var bucket := _saved("disabled")
	var pid := Packs.canonical_id(id)
	var keys := _list_of(bucket, pid)
	for name: Variant in list:
		var key := key_of(tab, str(name))
		map.erase(key)
		keys.erase(key)
	_put_list(bucket, pid, keys)
	return _write({"choices": map, "disabled": bucket})


func reset_choices() -> String:
	if nothing_set() and _saved("choices").is_empty() and _saved("disabled").is_empty():
		return ""
	return _write({"choices": {}, "disabled": {}})


func set_pack_pbr(id: String, on: bool) -> String:
	var by_pack := _saved("pbr_packs")
	var pid := Packs.canonical_id(id)
	var mix := not (_info(pid).get("shading_models", {}) as Dictionary).is_empty()
	if (on and default_pbr(pid)) or (not mix and on == default_pbr(pid)):
		by_pack.erase(pid)
	else:
		by_pack[pid] = on
	return _write({"pbr_packs": by_pack, "pbr_models": _without(pid)})


## A pack's shading as its pack.json says again.
func reset_pack_pbr(id: String) -> String:
	var by_pack := _saved("pbr_packs")
	by_pack.erase(Packs.canonical_id(id))
	return _write({"pbr_packs": by_pack, "pbr_models": _without(Packs.canonical_id(id))})


func _without(pid: String) -> Dictionary:
	var out := _saved("pbr_models")
	for k: Variant in out.keys():
		if str(k).begins_with(pid + "|"):
			out.erase(k)
	return out


func has_own_pbr(id: String) -> bool:
	return pbr_packs.has(id) or pbr_models.keys().any(func(k: String) -> bool: return k.begins_with(id + "|"))


func set_model_pbr(id: String, name: String, on: bool, is_item := false) -> String:
	var pid := Packs.canonical_id(id)
	var fam := name.to_lower() if is_item else pbr_family(pid, name)
	var key := pid + "|" + ("item:" + fam if is_item else catalog.names.family(fam))
	var map := _saved("pbr_models")
	if _is_default_pbr(pid, fam, on, is_item):
		map.erase(key)
	else:
		map[key] = on
	return _write({"pbr_models": map})


## The family a pack draws this one with: its own, or the tier's or creature's it is recoloured from.
func pbr_family(id: String, fam: String) -> String:
	if catalog.names.provides(_models(id), fam):
		return fam
	var main := catalog.main_model(fam)
	var tier: Array = Names.tier_base(main)
	var base := str(tier[0]) if not tier.is_empty() else str(Names.CREATURES.get(main, ""))
	if base != "" and catalog.names.provides(_models(id), catalog.names.family(base)):
		return catalog.names.family(base)
	return fam


func _is_default_pbr(pid: String, fam: String, on: bool, is_item: bool) -> bool:
	if pbr_packs.has(pid) and not (bool(pbr_packs[pid]) and default_pbr(pid)):
		return on == bool(pbr_packs[pid])
	var list: Array = catalog.names.variants_in(catalog.pack(pid).get("items", {}), fam) if is_item else catalog.families(pid).get(fam, [])
	if list.is_empty():
		list = [fam]
	return list.all(func(n: String) -> bool: return _default_model_pbr(pid, n, is_item, default_pbr(pid)) == on)
