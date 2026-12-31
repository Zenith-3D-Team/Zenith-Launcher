extends Node
## Zenith's model packs, as Zenith finds and orders them (client/scripts/world/model_packs.gd): the built-in ones and
## the current version's models/ folder (zips, folders, loose files). The order and what is off are in Zenith's settings
## file, [model_packs] `order` and `off`, by the same ids: "zip:<file>", "dir:<folder>", "loose", "builtin:<name>", and
## "addon:<id>" for the models of an add-on that is on.
##
## The models folder is the version's own, so a pack installed here is there for that version; a newer one that is
## installed takes it over (releases.gd carry_over()).

const Content := preload("res://scripts/core/content.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Work := preload("res://scripts/core/work.gd")

const INFO := "pack.json"
## Zenith's own, in their usual order under the folder's packs.
const BUILTIN := [
	["builtin:fue5", "FUE5 (Adapted)", "Textured models from FUE5, a fan remake of Factorio in Unreal Engine\u00a05.", "Hurricane and Nuke", "CC BY-NC-SA 3.0"],
	["builtin:wube3dp", "Wube3DP (Adapted)", "Wube's official 3D-printable Factorio models.", "Wube Software", "CC BY-NC"],
	["builtin:placeholders", "Placeholders", "Zenith's own models: one for every building and creature.", "Zenith contributors", "GPL-3.0"],
	["builtin:factorio", "Factorio", "Factorio's own pictures, read from your installed game and stood up in the world.", "", ""],
]
## What Zenith has off while nothing is saved (settings.gd DEFAULT_OFF_PACKS; the test compares them). They go with an
## add-on's look, which switches them on. GrimIndustrial.zip came with 0.3.2 and 0.3.3 only, and is still in their
## models folders: this list and the two below keep it for those versions.
const DEFAULT_OFF := ["zip:Cozy.zip", "zip:GrimIndustrial.zip"]
## The order while none is saved (settings.gd DEFAULT_PACK_ORDER; the test compares them).
const DEFAULT_ORDER := ["zip:Zenith.zip", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio"]
## Before this version Zenith had no order of its own: by name, then the built-in ones.
const ORDER_SINCE := "0.3.4"
## Where the packs that come with Zenith are from, for those whose pack.json has no `homepage` (all of 0.3.3's).
const HOMEPAGES := {
	"builtin:fue5": "https://github.com/FUE5BASE/FUE5",
	"builtin:wube3dp": "https://www.printables.com/@WubeSoftware/models",
	"builtin:placeholders": "https://github.com/Zenith-3D-Team/Zenith",
	"builtin:factorio": "https://www.factorio.com/",
	"zip:Zenith.zip": "https://www.patreon.com/cw/Vasillo",
	"zip:Cozy.zip": "https://github.com/Zenith-3D-Team/Zenith-Cozy-Shaders",
	"zip:GrimIndustrial.zip": "https://github.com/Zenith-3D-Team/Zenith-Grim-Industrial",
}
const ADDRESS := "^https://[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?([/?#][!-~]*)?\\z"  # Zenith's own rule (client/scripts/world/model_packs.gd)
const SITES := {"patreon.com": "Patreon", "github.com": "GitHub", "printables.com": "Printables", "factorio.com": "Factorio", "ko-fi.com": "Ko-fi",
	"youtube.com": "YouTube", "discord.gg": "Discord"}
const DOWNLOAD_PACKS := ["zenith.zip", "default.zip", "cozy.zip", "grimindustrial.zip"]
const BUNDLED_ID := "zip:Zenith.zip"
const FACTORIO_ID := "builtin:factorio"
const ADDON_PREFIX := "addon:"
const MODEL_EXTS := ["glb", "gltf"]
const OWN_DIRS := ["icons", "items", "sounds", "tiles", "decoratives"]
const MAX_DEPTH := 12
## What the models for a Factorio mod may hold, whose zips no signed list vouches for: models, pictures, sounds and text.
## Anything else could be a program.
const MODEL_FILES := ["glb", "gltf", "bin", "png", "jpg", "jpeg", "webp", "ogg", "json", "md", "txt"]
const MODEL_NAMES := ["LICENSE", "COPYING", "NOTICE"]
const MOST_UNPACKED := 1024 * 1024 * 1024
const ZIP_LISTS := "res://scripts/core/model_catalog.gd"  # read when it is needed: it would hold up the start

signal changed

var app: Object
var _read := {}  # path|modified|size -> what was read of a zip
var _busy := {}
var _hidden := {}  # the packs list() left out, by id: kept in the saved order


func setup(a: Object) -> void:
	app = a


## The current version's models folder, "" without one.
func folder() -> String:
	var installs: Object = app.get("installs")
	var now: Dictionary = installs.call("current") if installs != null else {}
	return str(now["dir"]).path_join("models") if not now.is_empty() else ""


## The packs, top first, as Zenith uses them. Each {id, name, version, author, licence, description, look (it goes with
## that look and Zenith switches it), homepage (its link or ""), own_id (the id in its pack.json, or ""), kind: "builtin" | "zip" | "folder" | "loose" | "addon", path, on, problem, removable, update}. An
## add-on's has `store` ("zip" or "folder": what its path is), `under` (its folder in the zip) and `addon` (its name) as well.
## Empty when no Zenith is installed.
func list() -> Array:
	_hidden = {}
	if folder() == "":
		return []
	var out := arranged(_shown(scan(folder()) + _from_addons() + _builtin()), saved_order(), saved_off())
	var catalog: Object = app.get("catalog")
	for p: Dictionary in out:
		p["update"] = {}
		if str(p["kind"]) != "zip" or catalog == null or not bool(p["removable"]):
			continue
		var e: Dictionary = catalog.call("entry", "pack", str(p["path"]).get_file().get_basename())
		if e.is_empty() and _is_release_of(p, str(p["own_id"])):
			e = catalog.call("entry", "pack", str(p["own_id"]))
		if not e.is_empty() and not (e["latest"] as Dictionary).is_empty() \
				and Content.compare_versions(str(e["latest"]["version"]), str(p["version"])) > 0:
			p["update"] = e
	return out


## `found` without the packs of an add-on's look (pack.json "look": "<add-on id>/<look>") while that add-on is off or
## not installed, as Zenith lists them (model_packs.gd _shown()). A version before 0.3.4 lists them all itself; here they
## are left out for it too: its download brought Cozy and GrimIndustrial, which are nothing without their add-ons. But with
## its "Model packs follow look" off it goes on using one that is on: that one is listed, so that it can be switched off.
func _shown(found: Array) -> Array:
	var addons: Object = app.get("addons")
	if addons == null:
		return found
	var on := {}
	var names := {}
	for m: Dictionary in addons.call("list"):
		names[str(m["id"]).to_lower()] = str(m["name"])
		if _runs(m):
			on[str(m["id"]).to_lower()] = true
	var alone: bool = not is_recent(app) and not bool(app.get("zenith").call("get_value", "graphics", "look_packs", true))
	var off := saved_off().map(func(id: Variant) -> String: return canonical_id(str(id))) if alone else []
	var out: Array = []
	for p: Dictionary in found:
		var look := str(p["look"]).to_lower()
		var needs := look.get_slice("/", 0) if look.contains("/") else ""
		if str(p["kind"]) == "builtin" or needs == "" or on.has(needs) or alone and not off.has(str(p["id"])):
			out.append(p)
		else:
			p["waits_for"] = names[needs] if names.has(needs) else _catalogue_name(needs)
			_hidden[str(p["id"])] = p
	return out


## An add-on's name in the catalogue, else its id.
func _catalogue_name(id: String) -> String:
	var catalog: Object = app.get("catalog")
	var e: Dictionary = catalog.call("entry", "addon", id) if catalog != null else {}
	return str(e["name"]) if not e.is_empty() else id


## list(), and after it the packs that are there but left out: each with `waits_for`, the name of the add-on it goes with.
func everything() -> Array:
	return list() + _hidden.values()


## The names of what list() left out because its add-on is off or not there: packs of the models folder, and add-ons that
## have their models in them. (Not those that are only models: the Mods tab has them.)
func waiting() -> Array:
	var out: Array = _hidden.values().map(func(p: Dictionary) -> String: return str(p["name"]))
	var addons: Object = app.get("addons")
	if addons != null and is_recent(app) and folder() != "":
		for m: Dictionary in addons.call("list"):
			if str(m["model_pack"]) != "" and not bool(m["models_only"]) and not _runs(m):
				out.append(str(m["name"]))
	return out


## An add-on that is on and can start.
static func _runs(m: Dictionary) -> bool:
	return bool(m["on"]) and str(m["problem"]) == "" \
		and (m["missing"] as Array).all(func(need: Dictionary) -> bool: return str(need["state"]) == "mod")


## The installed pack of a catalogue entry, or {}.
func item(entry_id: String) -> Dictionary:
	return find(everything(), entry_id)


## <id>.zip, else the newest <id>_<version>.zip: one put there by hand has the name it was downloaded with.
static func find(all: Array, entry_id: String) -> Dictionary:
	var out := {}
	for p: Dictionary in all:
		if str(p["id"]).to_lower() == "zip:%s.zip" % entry_id:
			return p
		if _is_release_of(p, entry_id) and (out.is_empty() or Content.compare_versions(str(p["version"]), str(out["version"])) > 0):
			out = p
	return out


static func _is_release_of(p: Dictionary, entry_id: String) -> bool:
	return str(p["kind"]) == "zip" and bool(p["removable"]) and str(p["own_id"]) != "" and Content.same_id(str(p["own_id"]), entry_id) \
		and Content.is_release_file(str(p["path"]).get_file(), entry_id)


func saved_order() -> Array:
	var start: Array = DEFAULT_ORDER if is_recent(app) else []
	var v: Variant = app.get("zenith").call("get_value", "model_packs", "order", start)
	return v if v is Array else start


## Whether the version in use is `since` or newer; without another, whether it has Zenith's newer defaults for its packs.
static func is_recent(a: Object, since := ORDER_SINCE) -> bool:
	var installs: Object = a.get("installs")
	var version := str((installs.call("current") as Dictionary).get("version", "")) if installs != null else ""
	return version == "" or Content.compare_versions(version, since) >= 0


## Zenith's default when nothing is saved: a change made from here has to carry it on.
func saved_off() -> Array:
	var v: Variant = app.get("zenith").call("get_value", "model_packs", "off", DEFAULT_OFF)
	return (v as Array).duplicate() if v is Array else DEFAULT_OFF.duplicate()


static func canonical_id(id: String) -> String:
	return BUNDLED_ID if id.to_lower() == "zip:default.zip" else id


## Zenith's order (model_packs.gd ordered()): a pack of the folder's that isn't saved yet on top, by name; the saved
## ones; then built-in ones not saved. `on`: not in `off`.
static func ordered(found: Array, order: Array, off: Array) -> Array:
	var by_id := {}
	for p: Dictionary in found:
		by_id[str(p["id"])] = p
	var listed := {}
	for id: Variant in order:
		listed[canonical_id(str(id))] = true
	var out: Array = []
	var last: Array = []
	for p: Dictionary in found:
		if not listed.has(str(p["id"])):
			(last if str(p["kind"]) == "builtin" else out).append(p)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	for id: Variant in order:
		var key := canonical_id(str(id))
		if by_id.has(key) and listed.has(key):
			out.append(by_id[key])
			listed.erase(key)
	out.append_array(last)
	var off_ids := {}
	for id: Variant in off:
		off_ids[canonical_id(str(id))] = true
	for p: Dictionary in out:
		p["on"] = not off_ids.has(str(p["id"]))
	return out



## ordered(), with an add-on's pack that isn't saved yet just above Factorio's pictures: under the player's packs
## (model_packs.gd arranged()).
static func arranged(found: Array, order: Array, off: Array) -> Array:
	var out := ordered(found, order, off)
	var fresh := out.filter(func(p: Dictionary) -> bool: return str(p["kind"]) == "addon" and not order.has(str(p["id"])))
	for p: Dictionary in fresh:
		out.erase(p)
	var at := out.find_custom(func(p: Dictionary) -> bool: return str(p["id"]) == FACTORIO_ID)
	for i in fresh.size():
		out.insert((at if at >= 0 else out.size() - i) + i, fresh[i])
	return out


## `now` (ids to save) with the add-on packs of `saved` that aren't there, as their add-on is off, and those in `hidden`,
## after what was before them: they get their place back (model_packs.gd keep_absent_addons()).
static func keep_absent(now: Array, saved: Array, hidden := {}) -> Array:
	var out := now.duplicate()
	for i in saved.size():
		var id := str(saved[i])
		if not (id.begins_with(ADDON_PREFIX) or hidden.has(canonical_id(id))) or out.has(id):
			continue
		var at := 0
		for j in range(i - 1, -1, -1):
			var before := out.find(str(saved[j]))
			if before >= 0:
				at = before + 1
				break
		out.insert(at, id)
	return out


## The models of the add-ons that are on and can start, as packs.
func _from_addons() -> Array:
	var out: Array = []
	var addons: Object = app.get("addons")
	if addons == null or not is_recent(app):
		return out
	for m: Dictionary in addons.call("list"):
		if str(m["model_pack"]) != "" and _runs(m):
			out.append(_addon_pack(m))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
	return out


func _addon_pack(m: Dictionary) -> Dictionary:
	var zipped := str(m["under"]) != ""
	var p := _pack(ADDON_PREFIX + str(m["id"]), "addon", str(m["name"]), str(m["path"]) if zipped else str(m["path"]).path_join(str(m["model_pack"])))
	p.merge({"store": "zip" if zipped else "folder", "under": str(m["under"]), "addon": str(m["name"]), "removable": false}, true)
	if not zipped:
		_take_info(p, _folder_info(str(p["path"])))
		return p
	var stamp := "%s|%d|%d|%s" % [p["path"], FileAccess.get_modified_time(str(p["path"])), FileAccess.get_size(str(p["path"])), p["under"]]
	if not _read.has(stamp):
		_read[stamp] = Content.zip_json(str(p["path"]), str(p["under"]) + INFO)
	_take_info(p, _read[stamp])
	return p


static func _pack(id: String, kind: String, name: String, path: String) -> Dictionary:
	return {"id": id, "kind": kind, "name": name, "path": path, "version": "", "author": "", "licence": "", "description": "",
		"homepage": str(HOMEPAGES.get(id, "")), "look": "", "own_id": "", "for_mods": false, "on": true, "problem": "", "removable": kind in ["zip", "folder"]}


static func _builtin() -> Array:
	var out: Array = []
	for b: Array in BUILTIN:
		var p := _pack(str(b[0]), "builtin", str(b[1]), "")
		p["description"] = str(b[2])
		p["author"] = str(b[3])
		p["licence"] = str(b[4])
		out.append(p)
	return out


## The packs in a models folder, in the order Zenith finds them.
func scan(dir: String) -> Array:
	var out: Array = []
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return out
	var subs := Array(DirAccess.get_directories_at(dir))
	subs.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	var files := Array(DirAccess.get_files_at(dir))
	files.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	var loose := files.any(func(f: String) -> bool: return f.get_extension().to_lower() in MODEL_EXTS) \
		or subs.any(func(s: String) -> bool: return s.to_lower() in OWN_DIRS and _has_content(dir.path_join(s), 1))
	if loose:
		var p := _pack("loose", "loose", "Loose models", dir)
		p["description"] = "The model files lying in the models folder itself."
		_take_info(p, Content.parse(_text(dir.path_join(INFO))))
		out.append(p)
	for sub: String in subs:
		if sub.begins_with(".") or sub == "__MACOSX" or sub.to_lower() in OWN_DIRS or not _has_content(dir.path_join(sub), 0):
			continue
		var p := _pack("dir:" + sub, "folder", sub, dir.path_join(sub))
		_take_info(p, _folder_info(dir.path_join(sub)))
		out.append(p)
	var has_zenith := files.any(func(f: String) -> bool: return f.to_lower() == "zenith.zip")
	for f: String in files:
		if f.get_extension().to_lower() == "zip" and not (has_zenith and f.to_lower() == "default.zip"):
			out.append(_zip_pack(dir.path_join(f)).duplicate())
	return out


func _zip_pack(path: String) -> Dictionary:
	var stamp := "%s|%d|%d" % [path, FileAccess.get_modified_time(path), FileAccess.get_size(path)]
	if _read.has(stamp):
		return _read[stamp]
	var name := path.get_file()
	var p := _pack(canonical_id("zip:" + name), "zip", name.get_basename(), path)
	var z := Content.read_zip(path, INFO, true)
	if str(z["problem"]) != "":
		p["problem"] = str(z["problem"])
	elif not has_pack_files(z["files"]):
		p["problem"] = "it has no models, icons, sounds, ground textures or decoratives in it"
	_take_info(p, z["manifest"])
	if name.to_lower() == "default.zip":
		p["name"] = "Zenith"
	p["removable"] = not name.to_lower() in DOWNLOAD_PACKS  # those came with the version: they switch off
	_read[stamp] = p
	return p


static func has_pack_files(files: PackedStringArray) -> bool:
	for f in files:
		if f.get_extension().to_lower() in MODEL_EXTS:
			return true
		var parts := f.to_lower().split("/")
		for i in mini(2, parts.size() - 1):
			if parts[i] in OWN_DIRS and parts[parts.size() - 1] != "":
				return true
	return false


static func _has_content(dir: String, depth: int) -> bool:
	var in_own := dir.get_file().to_lower() in OWN_DIRS and depth <= 2
	for f in DirAccess.get_files_at(dir):
		if in_own or f.get_extension().to_lower() in MODEL_EXTS:
			return true
	if depth < MAX_DEPTH:
		for sub in DirAccess.get_directories_at(dir):
			if _has_content(dir.path_join(sub), depth + 1):
				return true
	return false


static func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


static func _folder_info(root: String) -> Dictionary:
	if FileAccess.file_exists(root.path_join(INFO)):
		return Content.parse(_text(root.path_join(INFO)))
	var subs := DirAccess.get_directories_at(root)
	subs.sort()
	for sub in subs:
		if FileAccess.file_exists(root.path_join(sub).path_join(INFO)):
			return Content.parse(_text(root.path_join(sub).path_join(INFO)))
	return {}


## A pack.json's `homepage` when it is one to open: https and nothing that isn't in an address; else "".
static func web_link(value: Variant) -> String:
	if not value is String or str(value).length() > 2048:
		return ""
	return str(value) if RegEx.create_from_string(ADDRESS).search(str(value)) != null else ""


## Whose page an address is, without "www.": what comes before the first slash, past any "name@" put there to mislead.
static func link_host(link: String) -> String:
	var host := link.trim_prefix("https://")
	for end: String in ["/", "?", "#", "\\"]:
		host = host.get_slice(end, 0)
	return host.substr(host.rfind("@") + 1).to_lower().trim_prefix("www.")


## What a link's button says: the site's name, or its host (a long one's end: who it belongs to is there).
static func link_name(link: String) -> String:
	var host := link_host(link)
	return str(SITES.get(host, host if host.length() <= 30 else "\u2026" + host.right(29)))


static func _take_info(p: Dictionary, info: Dictionary) -> void:
	p["for_mods"] = info.get("for_mods") is Array and not (info["for_mods"] as Array).is_empty()
	if web_link(info.get("homepage")) != "":
		p["homepage"] = str(info["homepage"])
	if info.get("id") is String and Content.valid_id(str(info["id"])):
		p["own_id"] = str(info["id"])
	if info.get("license") is String:  # Zenith reads both spellings
		p["licence"] = str(info["license"]).strip_edges()
	for key: String in ["name", "version", "author", "licence", "description", "look"]:
		if info.get(key) is String and str(info[key]).strip_edges() != "":
			p[key] = str(info[key]).strip_edges()


# --- changes ---------------------------------------------------------------------------------------------------------

func _write(key: String, value: Array) -> String:
	var zenith: Object = app.get("zenith")
	if bool(zenith.get("locked")):
		return Content.RUNNING
	if not bool(zenith.call("set_value", "model_packs", key, value)):
		return Content.BAD_SETTINGS
	return ""


## The packs' ids, top first. "" or why nothing was changed. One that isn't named goes to the bottom.
func set_order(ids: Array) -> String:
	var out: Array = []
	var there := list().map(func(p: Dictionary) -> String: return str(p["id"]))
	for id: Variant in ids + there:
		var key := canonical_id(str(id))
		if there.has(key) and not out.has(key):
			out.append(key)
	var why := _write("order", keep_absent(out, saved_order(), _hidden))
	if why == "":
		changed.emit()
	return why


func set_on(id: String, on: bool) -> String:
	var off := saved_off().map(func(o: Variant) -> String: return canonical_id(str(o)))
	off.erase(id)
	if not on:
		off.append(id)
	var why := _write("off", off)
	if why == "":
		changed.emit()
	return why


## Whether Zenith uses a pack of list(): on, and nothing wrong with it (its window's Selected).
static func in_use(p: Dictionary) -> bool:
	return bool(p["on"]) and str(p["problem"]) == ""


## Takes a pack into use or out of it, as Zenith's window does: into use it goes on top of the others, out of use its
## place is kept. A pack with something wrong can't be taken into use. "" or why nothing was changed.
func set_used(id: String, on: bool) -> String:
	if not on:
		return set_on(id, false)
	for p: Dictionary in list():
		if str(p["id"]) == id and str(p["problem"]) == "" and not bool(p["on"]):
			var why := set_order([id])  # the others keep their order under it
			return why if why != "" else set_on(id, true)
	return ""


## `used` (the ids in use, top first) with pack `id` one row up (-1) or down (1) while the page's "Mods" row is
## closed, as Zenith's window does it (model_packs_window.gd step_past_mods): the packs of `mods` count as one row, at
## the first one's place, and `id` goes just above whatever is then the row under it.
static func step_past_mods(used: Array, mods: Array, id: String, by: int) -> Array:
	var steps: Array = []
	var grouped := false
	for u: Variant in used:
		if not mods.has(u):
			steps.append(u)
		elif not grouped:
			grouped = true
			steps.append(u)
	var at := steps.find(id)
	var to := at + by
	if at < 0 or to < 0 or to >= steps.size():
		return used
	steps.remove_at(at)
	steps.insert(to, id)
	var out := used.duplicate()
	out.erase(id)
	if to + 1 < steps.size():
		out.insert(out.find(steps[to + 1]), id)
	else:
		out.append(id)
	return out


## Moves a pack in use one place up (-1) or down (1) among those in use: it changes places with the next of them, past
## those that aren't. With `folded` (the page's "Mods" row closed) a pack that isn't a mod's steps over them all.
## "" or why nothing was changed.
func move(id: String, by: int, folded := false) -> String:
	var all := list()
	var ids: Array = all.map(func(p: Dictionary) -> String: return str(p["id"]))
	var used: Array = all.filter(in_use).map(func(p: Dictionary) -> String: return str(p["id"]))
	var at := used.find(id)
	var mods: Array = all.filter(func(p: Dictionary) -> bool: return bool(p["for_mods"])).map(func(p: Dictionary) -> String: return str(p["id"]))
	if folded and at >= 0 and not mods.has(id):
		var moved := step_past_mods(used, mods, id, by)
		if moved == used:
			return ""
		var next := 0
		for k in ids.size():
			if used.has(ids[k]):
				ids[k] = moved[next]
				next += 1
		return set_order(ids)
	if at < 0 or at + by < 0 or at + by >= used.size():
		return ""
	var i := ids.find(id)
	var j := ids.find(used[at + by])
	ids[i] = ids[j]
	ids[j] = id
	return set_order(ids)


func busy(id: String) -> bool:
	return _busy.has(id)


## What closing the launcher now would cut short, as a sentence for the player, or "".
func under_way() -> String:
	return "A model pack is still being installed. It won't be there if you close now; installing it again goes on from what was downloaded." if not _busy.is_empty() else ""


## Installs or updates a pack from a catalogue entry as <id>.zip: always the same name, so its place in the order and
## its switch stay through an update. What was there of it under another name goes to the recycle bin: a zip put there by
## hand, and the add-on that some packs were before. "" or what went wrong.
func install(entry: Dictionary) -> String:
	var id := str(entry.get("id", ""))
	if folder() == "":
		return "Install Zenith first: a model pack goes into its folder."
	if not Content.valid_id(id) or "%s.zip" % id in DOWNLOAD_PACKS:
		return "This pack can't be installed: its name is one Zenith uses itself."
	if bool(app.get("zenith").get("locked")):
		return Content.RUNNING
	if _busy.has(id):
		return "%s is being installed already." % str(entry["name"])
	_busy[id] = true
	var why: String = await _install(entry, id)
	_busy.erase(id)
	changed.emit()
	return why


func _install(entry: Dictionary, id: String) -> String:
	var target := folder().path_join(id + ".zip")  # the version in use when the button was pressed
	var got: Array = await Content.fetch(app.get("net"), entry)
	if str(got[0]) != "":
		return str(got[0])
	var file := str(got[1])
	var version := str(entry["latest"]["version"])
	var factorio: Object = app.get("factorio")
	var data := str(factorio.call("data_dir")) if factorio != null else ""
	var lists: GDScript = null
	if entry.get("made_for") is Array and not (entry["made_for"] as Array).is_empty():
		lists = await Work.script(ZIP_LISTS)
	var problem := str(await Content.off_thread(self, func() -> Variant:
		var why := check_zip(file, version, data)
		return why if why != "" or lists == null else models_problem(file, id, lists.call("zip_sizes", file))))
	if problem != "":
		DirAccess.remove_absolute(file)
		return "%s wasn't installed: %s." % [str(entry["name"]), problem]
	if bool(app.get("zenith").get("locked")):
		return Content.RUNNING
	# Removed meanwhile: putting the pack would make its folder again, and installing that version again would find it in the way.
	if not DirAccess.dir_exists_absolute(target.get_base_dir().get_base_dir()):
		return "%s wasn't installed: the version of Zenith it was for has been removed meanwhile." % str(entry["name"])
	var why := Content.put(file, target)
	_read = {}  # an update can have the size of the one before, and the same second
	return why if why != "" else _replace(entry, id, target)


## Takes out what else there is of a pack that was just installed as `target`; it gets the first one's place in the order
## and its switch. "" or what is still there.
func _replace(entry: Dictionary, id: String, target: String) -> String:
	var ids: Array = []
	var problem := ""
	for p: Dictionary in scan(target.get_base_dir()):
		if str(p["path"]).to_lower() != target.to_lower() and _is_release_of(p, id):
			var why := Content.trash(str(p["path"]))
			if why == "":
				ids.append(str(p["id"]))
			else:
				problem = "%s %s is installed, but the older one is still there: %s" % [str(entry["name"]), str(entry["latest"]["version"]), why]
	var addons: Object = app.get("addons")
	var left := str(addons.call("take_out_models", id)) if addons != null else ""
	if left == "" and (addons == null or (addons.call("item", id) as Dictionary).is_empty()):
		ids.append(ADDON_PREFIX + id)
	elif left != "":
		problem = "%s %s is installed, but %s" % [str(entry["name"]), str(entry["latest"]["version"]), left]
	_rename(ids, "zip:%s.zip" % id)
	return problem


## The packs `was` are `now` in the saved order and among those switched off. An add-on's own switch is apart from its pack's.
func _rename(was: Array, now: String) -> void:
	for key: String in ["order", "off"]:
		var saved := (saved_order() if key == "order" else saved_off()).duplicate()
		var at := saved.find_custom(func(id: Variant) -> bool: return was.has(str(id)))
		if at < 0:
			continue
		if not saved.has(now):
			saved[at] = now
		_write(key, saved.filter(func(id: Variant) -> bool: return not was.has(str(id))))


## Why a checked zip isn't the pack `id` or isn't only models, or "". `sizes`: its files and what each takes unpacked. On a
## worker.
static func models_problem(path: String, id: String, sizes: Dictionary) -> String:
	var z := Content.read_zip(path, INFO, true)
	var said := str((z["manifest"] as Dictionary).get("id", ""))
	if not Content.same_id(said, id):
		return "the zip holds the pack \"%s\", not \"%s\"" % [said.left(64), id]
	var files := Array(z["files"]).filter(func(f: String) -> bool: return not f.ends_with("/"))
	if sizes.size() != files.size():
		return "the zip's list of files can't be read"
	var total := 0
	for f: String in files:
		if not f.get_extension().to_lower() in MODEL_FILES and not f.get_file() in MODEL_NAMES:
			return "it holds a file that isn't a model, a picture or a text (%s)" % f.left(80)
		total += int(sizes.get(f, MOST_UNPACKED + 1))
	return "it takes far too much room unpacked" if total > MOST_UNPACKED else ""


## Why a zip isn't the pack the catalogue says, or one Zenith would refuse; "" when it is fine. On a worker. Without a
## Factorio install (`data` "") there is nothing to compare with; Zenith looks again itself before it uses a pack.
static func check_zip(path: String, version: String, data: String) -> String:
	var z := Content.read_zip(path, INFO, true)
	if str(z["problem"]) != "":
		return str(z["problem"])
	var names := Content.names_problem(z["files"])
	if names != "":
		return names
	if str((z["manifest"] as Dictionary).get("version", "")) != version:
		return "its pack.json isn't for version %s" % version
	if not has_pack_files(z["files"]):
		return "there are no models, icons, sounds, ground textures or decoratives in it"
	var copies := Content.find_copies(path, data)
	if not copies.is_empty():
		return "it holds copies of Factorio's own files (%s), which Zenith never uses from a pack" % copies[0]
	return ""


## Moves a pack to the recycle bin and forgets its place and switch.
func remove(id: String) -> String:
	if bool(app.get("zenith").get("locked")):
		return Content.RUNNING
	for p: Dictionary in everything():
		if str(p["id"]) != id:
			continue
		if not bool(p["removable"]):
			return "%s came with Zenith. Switch it off instead." % str(p["name"])
		var problem := Content.trash(str(p["path"]))
		if problem != "":
			return problem
		for key: String in ["order", "off"]:
			var saved := saved_order() if key == "order" else saved_off()
			if saved.has(id):
				saved = saved.duplicate()
				saved.erase(id)
				_write(key, saved)
		changed.emit()
		return ""
	return "This pack isn't there any more."
