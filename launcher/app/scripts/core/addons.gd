extends Node
## Zenith's add-ons: the player's (Zenith's user folder, addons/) and those that came with the version in use (its own
## addons/), read as Zenith reads them (client/scripts/addons/addon_loader.gd), switched on and off in its settings
## file, and installed from the catalogue.
##
## An add-on is a program with the player's rights. One that is installed here stays off until the player switches it
## on; an update keeps the switch as it was.

const Content := preload("res://scripts/core/content.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Work := preload("res://scripts/core/work.gd")

const MANIFEST := "addon.json"
## Zenith's mark for a settings file made since add-ons start off. In an older file it switches on every add-on it
## finds, once (addon_loader.gd _migrate_once), so one installed here is saved as off there.
const OFF_MARK := "addons_off_by_default"
## Before this version Zenith had no add-ons with a model pack ("model_pack" in addon.json).
const MODELS_SINCE := "0.3.4"
## The looks the download carried up to 0.3.3 and no longer does (tools/release/package.py OTHER_ADDONS).
const LEFT_LOOKS := ["cozy-shaders", "grim-industrial", "cell-shaded-shaders"]
## What the models for a Factorio mod may hold: models, pictures, sounds and text. Anything else could be a program.
const MODEL_FILES := ["glb", "gltf", "bin", "png", "jpg", "jpeg", "webp", "ogg", "json", "md", "txt"]
const MODEL_NAMES := ["LICENSE", "COPYING", "NOTICE"]
const MOST_UNPACKED := 1024 * 1024 * 1024
const ZIP_LISTS := "res://scripts/core/model_catalog.gd"  # read when it is needed: it would hold up the start
const PREFIXES := ["(?)", "!", "?", "~", "+"]
const OPS := ["<=", ">=", "<", ">", "="]

signal changed

var app: Object
var _read := {}  # path|modified|size -> its manifest, so a refresh opens no zip twice
var _busy := {}  # ids being installed
var _settings: RefCounted  # core/addon_settings.gd, from when the Add-ons page first asks


func setup(a: Object) -> void:
	app = a


## Every add-on Zenith would find, the player's first. Each {id, name, version, author, description, on, bundled (one
## came with this version), path, problem ("" or why Zenith can't load it), needs (a line, "" when nothing), update (the
## catalogue's entry when it has a newer version, else {}), user (the copy in use is the player's, not the version's),
## missing ([{id, name, text, state: "absent" | "off" | "version" | "mod", entry}]), needed_by (names),
## model_pack (its folder of models, "" without one), under (that folder in its zip, else ""), models_only (nothing else is
## in it: no program), for_mods (the Factorio mods it is for)}.
func list() -> Array:
	var out := _scan()
	var catalog: Object = app.get("catalog")
	for m: Dictionary in out:
		m["update"] = {}
		if bool(m["models_only"]) and str(m["problem"]) == "" and not Packs.is_recent(app, MODELS_SINCE):
			m["problem"] = "it needs Zenith %s or newer" % MODELS_SINCE
		if catalog != null:
			var e: Dictionary = catalog.call("entry", "addon", str(m["id"]))
			if bool(e.get("team", false)) and str(m["author"]) == str(e.get("author", "")):
				m["name"] = str(e["name"])  # one that was renamed since: Cozy Look calls itself "Cozy shaders" up to 0.8.0
			if not e.is_empty() and not (e["latest"] as Dictionary).is_empty() \
					and Content.compare_versions(str(e["latest"]["version"]), str(m["version"])) > 0:
				m["update"] = e
		m["missing"] = _missing(m, out)
		m["needs"] = _needs_text(m, out)
		m["needed_by"] = []
	for m: Dictionary in out:
		if not bool(m["on"]):
			continue
		for d: Dictionary in m["dependencies"]:
			var other := find(out, str(d["name"]))
			if not other.is_empty() and not bool(d["mod"]) and str(d["prefix"]) in ["", "~"]:
				(other["needed_by"] as Array).append(str(m["name"]))
	return out


## What each add-on lets the player set (core/addon_settings.gd): made here at the first call, so the launcher's start
## doesn't wait for it. Its update() reads the lists.
func settings() -> RefCounted:
	if _settings == null:
		_settings = (load("res://scripts/core/addon_settings.gd") as GDScript).new()
	return _settings


func item(id: String) -> Dictionary:
	return find(list(), id)


static func find(all: Array, id: String) -> Dictionary:
	for m: Dictionary in all:
		if Content.same_id(str(m["id"]), id):
			return m
	return {}


## The add-ons that came with the version in use: {id: on at first}.
func bundled_defaults() -> Dictionary:
	var dir := _install_addons()
	return Content.parse(FileAccess.get_file_as_string(dir.path_join("bundled.json"))) \
		if dir != "" and FileAccess.file_exists(dir.path_join("bundled.json")) else {}


func _install_addons() -> String:
	var installs: Object = app.get("installs")
	var now: Dictionary = installs.call("current") if installs != null else {}
	return str(now["dir"]).path_join("addons") if not now.is_empty() else ""


func _scan() -> Array:
	var out: Array = []
	var defaults := bundled_defaults()
	for place: Array in [[Paths.user_addons_dir(), true], [_install_addons(), false]]:
		for path in _candidates(str(place[0])):
			var m: Dictionary = _manifest(path).duplicate(true)
			m["user"] = bool(place[1])
			m["bundled"] = not bool(place[1])
			var kept := find(out, str(m["id"]))
			if kept.is_empty():
				m["on"] = _on(str(m["id"]), defaults)
				out.append(m)
				continue
			# Of two with one id Zenith uses the newer, the first found when they are the same.
			var both := bool(kept["bundled"]) or bool(m["bundled"])
			if str(m["problem"]) == "" and (str(kept["problem"]) != "" or Content.compare_versions(str(m["version"]), str(kept["version"])) > 0):
				m["on"] = kept["on"]
				out[out.find(kept)] = m
				kept = m
			kept["bundled"] = both
	return out


## The folders and zips of a folder of add-ons, in Zenith's order.
static func _candidates(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return out
	var subs := DirAccess.get_directories_at(dir)
	subs.sort()
	for sub in subs:
		if FileAccess.file_exists(dir.path_join(sub).path_join(MANIFEST)):
			out.append(dir.path_join(sub))
	var files := DirAccess.get_files_at(dir)
	files.sort()
	for f in files:
		if f.to_lower().ends_with(".zip"):
			out.append(dir.path_join(f))
	return out


func _manifest(path: String) -> Dictionary:
	var zipped := path.to_lower().ends_with(".zip")
	var file := path if zipped else path.path_join(MANIFEST)
	var stamp := "%s|%d|%d" % [path, FileAccess.get_modified_time(file), FileAccess.get_size(file)]
	if _read.has(stamp):
		return _read[stamp]
	var base := path.get_file().get_basename() if zipped else path.get_file()
	var m := {"id": base, "name": base, "version": "", "author": "", "description": "", "path": path, "problem": "", "dependencies": [],
		"model_pack": "", "under": "", "models_only": false, "for_mods": []}
	var j := {}
	var z := {}
	if zipped:
		var cut := base.rfind("_")  # <name>_<version>.zip
		if cut > 0 and base.substr(cut + 1).replace(".", "").is_valid_int():
			m["id"] = base.left(cut)
		z = Content.read_zip(path, MANIFEST)
		j = z["manifest"]
		m["problem"] = str(z["problem"])
		if str(m["problem"]) == "" and str(z["manifest_path"]) == "":
			m["problem"] = "the zip has no addon.json at its top or one folder down"
	else:
		j = Content.parse(FileAccess.get_file_as_string(file))
	if str(m["problem"]) == "" and j.is_empty():
		m["problem"] = "its addon.json can't be read"
	for key: String in ["id", "name", "version", "author", "description"]:
		if j.has(key) and j[key] != null:
			m[key] = str(j[key])
	if str(m["problem"]) == "":
		if not Content.valid_id(str(m["id"])):
			m["problem"] = "its id must be lower case letters, digits, - and _"
		elif str(m["version"]) == "":
			m["problem"] = "its addon.json has no version"
	_take_models(m, j, z)
	var raw: Variant = j.get("dependencies", [])
	if raw is Array:
		for text: Variant in raw:
			var d := _dependency(str(text))
			if not d.is_empty():
				(m["dependencies"] as Array).append(d)
	_read[stamp] = m
	return m



## An add-on's models: `z` is its zip as read, {} for a folder. The rules are Zenith's (addon_loader.gd _fill(),
## problem_of() and models_only()).
static func _take_models(m: Dictionary, j: Dictionary, z: Dictionary) -> void:
	var mods: Variant = j.get("recommends_for", [])
	for mod: Variant in mods if mods is Array else []:
		if mod is String and str(mod).strip_edges() != "":
			(m["for_mods"] as Array).append(str(mod).strip_edges())
	var pack := _said(j, "model_pack").replace("\\", "/").trim_suffix("/")
	if pack == "":
		return
	m["model_pack"] = pack
	m["models_only"] = _said(j, "entry") == "" and _said(j, "native_entry") == ""
	if str(m["problem"]) != "":
		return
	if pack.begins_with("/") or pack.contains(":") or Array(pack.split("/")).any(func(part: String) -> bool: return part in ["", ".", ".."]):
		m["problem"] = "its model pack must be a folder inside the add-on"
	elif z.is_empty():
		if not DirAccess.dir_exists_absolute(str(m["path"]).path_join(pack)):
			m["problem"] = "its model pack folder is missing"
	else:
		var inner := str(z["manifest_path"]).get_base_dir()
		m["under"] = (inner + "/" if inner != "" else "") + pack + "/"
		if not Array(z["files"]).any(func(f: String) -> bool: return f.begins_with(str(m["under"]))):
			m["problem"] = "its model pack folder is missing from the zip"


static func _said(j: Dictionary, key: String) -> String:
	return str(j[key]) if j.get(key) != null else ""


## As Zenith decides it: switched by the player, else as the download says, else off (on in a settings file from
## before add-ons started off, which Zenith is about to change over).
func _on(id: String, defaults: Dictionary) -> bool:
	var zenith: Object = app.get("zenith")
	if bool(zenith.call("has_value", "addons", id)):
		return bool(zenith.call("get_value", "addons", id))
	if defaults.has(id):
		return bool(defaults[id])
	return _old_settings()


## A settings file is there, and can't be read: Zenith may make a new one or take a part of it, so nobody can say what
## an add-on's switch would be.
func _settings_damaged() -> bool:
	return Paths.damaged_cfg(Paths.zenith_settings_file())


func _old_settings() -> bool:
	var zenith: Object = app.get("zenith")
	return bool(zenith.call("exists")) and not bool(zenith.call("has_value", "meta", OFF_MARK))


# --- what an add-on needs (addon.json "dependencies", as Factorio's info.json) ----------------------------------------

## "? cinematic-camera >= 0.3.0" as {prefix, name, mod, op, version}, or {} when it can't be read.
static func _dependency(text: String) -> Dictionary:
	var rest := text.strip_edges()
	var prefix := ""
	for p: String in PREFIXES:
		if rest.begins_with(p):
			prefix = p
			rest = rest.substr(p.length()).strip_edges()
			break
	var op := ""
	var version := ""
	for o: String in OPS:
		var at := rest.find(o)
		if at > 0:
			op = o
			version = rest.substr(at + o.length()).strip_edges()
			rest = rest.left(at).strip_edges()
			break
	var is_mod := rest.begins_with("mod:")
	rest = rest.trim_prefix("mod:")
	if rest == "" or rest.contains(" "):
		return {}
	return {"prefix": prefix, "name": rest, "mod": is_mod, "op": op, "version": version}


static func _fits(d: Dictionary, version: String) -> bool:
	var c := Content.compare_versions(version, str(d["version"]))
	match str(d["op"]):
		"<":
			return c < 0
		"<=":
			return c <= 0
		"=":
			return c == 0
		">=":
			return c >= 0
		">":
			return c > 0
	return true


## What it needs and doesn't have: another add-on that isn't there, is off or is of another version, or a Factorio mod
## (which the launcher can't look for: the game decides that).
func _missing(m: Dictionary, all: Array) -> Array:
	var out: Array = []
	var catalog: Object = app.get("catalog")
	for d: Dictionary in m["dependencies"]:
		if not str(d["prefix"]) in ["", "~"]:
			continue
		var text := _dependency_text(d, all)
		if bool(d["mod"]):
			out.append({"id": str(d["name"]), "name": str(d["name"]), "text": text, "state": "mod", "entry": {}})
			continue
		var there := find(all, str(d["name"]))
		if not there.is_empty() and _fits(d, str(there["version"])) and bool(there["on"]):
			continue
		var state := "absent" if there.is_empty() else "off" if _fits(d, str(there["version"])) else "version"
		var e: Dictionary = catalog.call("entry", "addon", str(d["name"])) if catalog != null and state != "off" else {}
		if not e.is_empty() and ((e["latest"] as Dictionary).is_empty() or not _fits(d, str(e["latest"]["version"]))):
			e = {}
		out.append({"id": str(d["name"]), "name": str(there.get("name", e.get("name", d["name"]))), "text": text, "state": state, "entry": e})
	return out


static func _dependency_text(d: Dictionary, all: Array) -> String:
	var who := "the Factorio mod " + str(d["name"]) if bool(d["mod"]) else str(find(all, str(d["name"])).get("name", d["name"]))
	var v := str(d["version"])
	match str(d["op"]):
		"<":
			return "%s older than %s" % [who, v]
		"<=":
			return "%s %s or older" % [who, v]
		"=":
			return "%s %s" % [who, v]
		">=":
			return "%s %s or newer" % [who, v]
		">":
			return "%s newer than %s" % [who, v]
	return who


static func _needs_text(m: Dictionary, all: Array) -> String:
	var needs := PackedStringArray()
	var never := PackedStringArray()
	for d: Dictionary in m["dependencies"]:
		if str(d["prefix"]) in ["", "~"]:
			needs.append(_dependency_text(d, all))
		elif str(d["prefix"]) == "!":
			never.append(_dependency_text(d, all))
	var parts := PackedStringArray()
	if not needs.is_empty():
		parts.append("Needs %s." % ", ".join(needs))
	if not never.is_empty():
		parts.append("Doesn't work together with %s." % ", ".join(never))
	return " ".join(parts)


# --- changes ---------------------------------------------------------------------------------------------------------

## "" or why nothing was changed.
func set_on(id: String, on: bool) -> String:
	var zenith: Object = app.get("zenith")
	if bool(zenith.get("locked")):
		return Content.RUNNING
	if not bool(zenith.call("set_value", "addons", id, on)):
		return Content.BAD_SETTINGS
	changed.emit()
	return ""


## Whether the copy in use is known to be the team's own: it came with Zenith, or is the very file the catalogue lists
## for a team add-on. A zip that only calls itself by the same id isn't. (Its few MB are read here.)
func is_team(m: Dictionary) -> bool:
	if not bool(m["user"]):
		return true
	var catalog: Object = app.get("catalog")
	var e: Dictionary = catalog.call("entry", "addon", str(m["id"])) if catalog != null else {}
	if e.is_empty() or not bool(e.get("team", false)) or not str(m["path"]).to_lower().ends_with(".zip"):
		return false
	var sha := FileAccess.get_sha256(str(m["path"]))
	for v: Dictionary in e["versions"]:
		if str(v["sha256"]) == sha:
			return true
	return false


## Installs or updates from a catalogue entry (its `latest`). "" or what went wrong. The switch isn't touched: a new
## one is off, one that was on stays on.
func install(entry: Dictionary) -> String:
	var id := str(entry.get("id", ""))
	if not Content.valid_id(id):
		return "This entry can't be installed: its id isn't valid."
	if bool(app.get("zenith").get("locked")):
		return Content.RUNNING
	if _busy.has(id):
		return "%s is being installed already." % str(entry["name"])
	if _settings_damaged():
		return Content.BAD_SETTINGS
	_busy[id] = true
	var why: String = await _install(entry, id)
	_busy.erase(id)
	changed.emit()
	return why


func busy(id: String) -> bool:
	return _busy.has(id)


## What closing the launcher now would cut short, as a sentence for the player, or "".
func under_way() -> String:
	return "An add-on is still being installed. It won't be there if you close now; installing it again goes on from what was downloaded." if not _busy.is_empty() else ""


func _install(entry: Dictionary, id: String) -> String:
	var got: Array = await Content.fetch(app.get("net"), entry)
	if str(got[0]) != "":
		return str(got[0])
	var file := str(got[1])
	var version := str(entry["latest"]["version"])
	var lists: GDScript = null
	if entry.get("made_for") is Array and not (entry["made_for"] as Array).is_empty():
		lists = await Work.script(ZIP_LISTS)
	var problem := str(await Content.off_thread(self, func() -> Variant:
		var why := check_zip(file, id, version)
		return why if why != "" or lists == null else models_problem(file, lists.call("zip_sizes", file))))
	if problem != "":
		DirAccess.remove_absolute(file)
		return "%s wasn't installed: %s. Please report it." % [str(entry["name"]), problem]
	if bool(app.get("zenith").get("locked")):  # started meanwhile; the checked file stays in the cache
		return Content.RUNNING
	# Off is written before the add-on is there: Zenith would switch it on (OFF_MARK) if that came later and failed.
	var before := find(_scan(), id)
	var zenith: Object = app.get("zenith")
	zenith.call("reload")
	# A look that left the download too: Zenith's first scan would take it for one the old download had on.
	var write_off := (before.is_empty() or str(before["problem"]) != "") and not bool(zenith.call("has_value", "addons", id)) \
		and (_old_settings() or LEFT_LOOKS.has(id) and bool(zenith.call("exists")))
	if _settings_damaged() or (write_off and not bool(zenith.call("set_value", "addons", id, false))):
		return Content.BAD_SETTINGS
	var old := _players(id)
	var target := Paths.user_addons_dir().path_join("%s_%s.zip" % [id, version])
	problem = Content.put(file, target)
	if problem != "":
		if write_off:
			zenith.call("reset_value", "addons", id)
		return problem
	_leave_out(id, false)
	for path in old:
		if path.to_lower().ends_with(".zip") and path.to_lower() != target.to_lower():
			problem = Content.trash(path)
			if problem != "":
				return "%s %s is installed, but the older one is still there: %s" % [str(entry["name"]), version, problem]
	return ""


## Why a zip isn't the add-on the catalogue says, or "". On a worker.
static func check_zip(path: String, id: String, version: String) -> String:
	var z := Content.read_zip(path, MANIFEST)
	if str(z["problem"]) != "":
		return str(z["problem"])
	var names := Content.names_problem(z["files"])
	if names != "":
		return names
	var m: Dictionary = z["manifest"]
	if m.is_empty():
		return "it has no addon.json that can be read"
	if str(m.get("id", "")) != id:
		return "the zip holds the add-on \"%s\", not \"%s\"" % [str(m.get("id", "")).left(64), id]
	if str(m.get("version", "")) != version:
		return "the zip holds version %s, not %s" % [str(m.get("version", "")).left(32), version]
	return ""


## Why a checked zip isn't only models, or "". `sizes`: its files and what each takes unpacked. On a worker.
static func models_problem(path: String, sizes: Dictionary) -> String:
	var z := Content.read_zip(path, MANIFEST)
	var m := {"path": path, "problem": "", "model_pack": "", "under": "", "models_only": false, "for_mods": []}
	_take_models(m, z["manifest"], z)
	if str(m["problem"]) != "":
		return str(m["problem"])
	if not bool(m["models_only"]):
		return "it is a program, and only models are expected"
	var files := Array(z["files"]).filter(func(f: String) -> bool: return not f.ends_with("/"))
	if sizes.size() != files.size():
		return "the zip's list of files can't be read"
	var total := 0
	for f: String in files:
		if not f.get_extension().to_lower() in MODEL_FILES and not f.get_file() in MODEL_NAMES:
			return "it holds a file that isn't a model, a picture or a text (%s)" % f.left(80)
		total += int(sizes.get(f, MOST_UNPACKED + 1))
	return "it takes far too much room unpacked" if total > MOST_UNPACKED else ""


## Every copy of an add-on that uninstall() takes, for the question before it: one can be a folder the player made.
func copies(id: String) -> PackedStringArray:
	var out := PackedStringArray()
	for path in _players(id):
		out.append(path.get_file() if path.to_lower().ends_with(".zip") else "the folder " + path.get_file())
	for path in _copies(_install_addons(), id):
		out.append(path.get_file() + " (came with Zenith)")
	return out


## The player's own copies of an add-on, folders and zips.
func _players(id: String) -> PackedStringArray:
	return _copies(Paths.user_addons_dir(), id)


## The copies of an add-on in one folder of add-ons.
func _copies(dir: String, id: String) -> PackedStringArray:
	var out := PackedStringArray()
	for path in _candidates(dir):
		if Content.same_id(str(_manifest(path)["id"]), id):
			out.append(path)
	return out


## Which of LEFT_LOOKS has the look picked in Zenith's Settings > Graphics > Look and isn't switched off, or "".
static func look_in_use(zenith: Object) -> String:
	if zenith == null:
		return ""
	zenith.call("reload")
	var id := str(zenith.call("get_value", "graphics", "look", "")).get_slice("/", 0)
	var off: bool = bool(zenith.call("has_value", "addons", id)) and not bool(zenith.call("get_value", "addons", id))
	return id if LEFT_LOOKS.has(id) and not off else ""


## The list's entry for that look when its add-on isn't installed, so the page can offer it, or {}.
func look_missing() -> Dictionary:
	var id := look_in_use(app.get("zenith"))
	var catalog: Object = app.get("catalog")
	if id == "" or catalog == null or not find(_scan(), id).is_empty():
		return {}
	var e: Dictionary = catalog.call("entry", "addon", id)
	return e if not e.is_empty() and not (e["latest"] as Dictionary).is_empty() else {}


## The ids of the add-ons the player uninstalled that came with a download, kept in the launcher's own settings: an
## update leaves them out of the new version (releases.gd). Installing one again takes it off the list.
func uninstalled() -> Array:
	var kept: Variant = (app.get("config") as Object).call("get_value", "addons", "uninstalled")
	return (kept as Array).duplicate() if kept is Array else []


func _leave_out(id: String, out: bool) -> void:
	var ids := uninstalled()
	if ids.has(id) == out:
		return
	if out:
		ids.append(id)
	else:
		ids.erase(id)
	(app.get("config") as Object).call("set_value", "addons", "uninstalled", ids)


## Whether another version the launcher installed has a copy of its own. Uninstalling leaves those alone.
func in_other_versions(id: String) -> bool:
	var installs: Object = app.get("installs")
	if installs == null:
		return false
	var now := _install_addons()
	for i: Dictionary in installs.call("list"):
		var dir := str(i["dir"]).path_join("addons")
		if bool(i.get("managed", false)) and dir != now and not _copies(dir, id).is_empty():
			return true
	return false


## Whether a folder is a link or a junction: what lies in it is another folder's.
static func _is_link(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	return parent != null and parent.is_link(path)


## Moves the player's copies of an add-on and the one in the version in use to the recycle bin; other versions keep
## theirs. Its settings and the files it wrote stay. One that came with a download is switched off and written down, so
## an update leaves it out; the switch of any other is forgotten. "" or why not.
func uninstall(id: String) -> String:
	var zenith: Object = app.get("zenith")
	if bool(zenith.get("locked")):
		return Content.RUNNING
	var releases: Object = app.get("releases")
	if _busy.has(id) or releases != null and bool(releases.call("installing")):
		return "Something is being installed. Uninstall the add-on when that is done."
	zenith.call("reload")
	if _settings_damaged():
		return Content.BAD_SETTINGS
	var m := find(_scan(), id)
	if m.is_empty():
		return "This add-on isn't installed."
	var now := _install_addons()
	var theirs := _copies(now, id)
	var mine := _players(id)
	if not mine.is_empty() and _is_link(Paths.user_addons_dir()) \
			or not theirs.is_empty() and (_is_link(now) or _is_link(now.get_base_dir())):
		return "%s is in a folder that is reached through a link to another folder, so the launcher leaves it alone. Remove it yourself in the file manager." % str(m["name"])
	var came := LEFT_LOOKS.has(id) or bundled_defaults().has(id) or not theirs.is_empty() or in_other_versions(id)
	# The player's copy first: should the version's then stay, what is left is noted below.
	var gone := false
	for path in mine + theirs:
		var problem := Content.trash(path)
		if problem == "":
			gone = true
			continue
		var said := "%s can't be uninstalled: %s If Zenith's folder is read-only, switch the add-on off instead." % [str(m["name"]), problem]
		if gone:
			said = "%s is only partly uninstalled: %s What is left is switched off, and a new version of Zenith leaves it out." % [str(m["name"]), problem]
			if came:
				_leave_out(id, true)
			zenith.call("set_value", "addons", id, false)
		changed.emit()
		return said
	if came:
		_leave_out(id, true)
		if not bool(zenith.call("set_value", "addons", id, false)):
			changed.emit()
			return Content.BAD_SETTINGS
	elif bool(zenith.call("exists")):
		zenith.call("reset_value", "addons", id)
	changed.emit()
	return ""
