extends Node
## The community catalogue (launcher/hub/README.md): add-ons, model packs and news, from the newest valid of the one
## the launcher ships with, the one kept from last time, and the one online.
##
## An online one is only used when it is signed with a key in this launcher (data/catalog_key.pub; several keys may
## stand in it one after the other, for changing keys) and its serial isn't lower than the last one used: somebody who
## gets into the host can't change what players install, nor bring back an old list with a bad version in it. The
## signature file names the catalogue it is for, so the two can't be from different moments.
##
## The packs of models for a Factorio mod (`made_for`) have no version here: theirs is their repository's newest
## release's (mod_models.gd).

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Content := preload("res://scripts/core/content.gd")

const DEFAULT_URL := ""  # no host yet; config network/catalog_url or --catalog= gives one
const SCHEMA := 1
const SHIPPED := "res://data/catalog.json"
const KEY := "res://data/catalog_key.pub"
const LOCAL := "http://127.0.0.1:"
const KEY_END := "-----END PUBLIC KEY-----"
const MAX_BYTES := 8 * 1024 * 1024
const MAX_PICTURE := 4 * 1024 * 1024

signal changed

var app: Object
## Tests: instead of --catalog= and --catalog-key=, and the shipped file.
var test_url := ""
var test_key := ""
var shipped_file := SHIPPED
var _data := {}
var _source := "shipped"
var _error := ""
var _busy := false
var _has_models := false
var mod_models: RefCounted:  # mod_models.gd, loaded when a page first needs it: the start doesn't
	get:
		if mod_models == null:
			mod_models = (load("res://scripts/core/mod_models.gd") as GDScript).new()
			mod_models.call("setup", app)
			mod_models.connect("changed", changed.emit)
			_has_models = true
		return mod_models


func setup(a: Object) -> void:
	app = a
	load_kept()


## The address in use, "" when there is none.
func url() -> String:
	if test_url != "":
		return test_url
	var given := Args.value("--catalog=")
	if given == "" and app != null and app.get("config") != null:
		given = str(app.get("config").call("get_value", "network", "catalog_url")).strip_edges()
	return given if given != "" else DEFAULT_URL


## The shipped catalogue, or the one kept from the last visit when it is newer.
func load_kept() -> void:
	_data = _clean(Content.parse(FileAccess.get_file_as_string(shipped_file)))
	_source = "shipped"
	_error = _why_offline()
	if _error != "":
		return
	var file := _kept_file()
	if not FileAccess.file_exists(file) or not FileAccess.file_exists(file + ".sig"):
		return
	var kept := _open(FileAccess.get_file_as_bytes(file), Content.parse(FileAccess.get_file_as_string(file + ".sig")))
	if str(kept["error"]) == "" and int(kept["data"]["serial"]) >= int(_data.get("serial", 0)):
		_data = kept["data"]
		_source = "cached"


## Why only the shipped catalogue can be used, or "".
func _why_offline() -> String:
	if url() == "":
		return "There is no online catalogue yet. This is the list the launcher came with."
	if _keys().is_empty():
		return "This launcher has no key to check the online catalogue with, so it shows the list it came with."
	return ""


## Each address has its own kept copy and serial: a test server's never stands in for the real one.
func _kept_file() -> String:
	return Paths.cache_dir().path_join("catalog").path_join(url().sha256_text().left(16) + ".json")


func _serial_key() -> String:
	return "serial_" + url().sha256_text().left(16)


func _last_serial() -> int:
	var kept: Variant = app.get("config").call("get_value", "catalog", _serial_key()) if app != null and app.get("config") != null else null
	return int(kept) if kept != null else 0


func _keys() -> Array[CryptoKey]:
	var text := FileAccess.get_file_as_string(KEY) if FileAccess.file_exists(KEY) else ""
	var other := test_key if test_key != "" else Args.value("--catalog-key=")
	if other != "" and url().begins_with(LOCAL):
		text = FileAccess.get_file_as_string(other)
	var out: Array[CryptoKey] = []
	for part in text.replace("\r\n", "\n").split(KEY_END, false):
		if not part.contains("-----BEGIN PUBLIC KEY-----"):
			continue
		var key := CryptoKey.new()
		if key.load_from_string(part.strip_edges() + "\n" + KEY_END + "\n", true) == OK:
			out.append(key)
	return out


## Asks for the newest catalogue. "" when it was read (or nothing may be asked now), else what went wrong. By itself it
## looks for the models for mods too; nobody waits for that.
func refresh(manual := false) -> String:
	if not manual:
		mod_models.call("refresh")
	var why := _why_offline()
	if why != "":
		_error = why
		return why if manual and url() != "" else ""  # no host yet: nothing went wrong
	if _busy or not bool(app.get("net").call("allowed", manual)):
		return ""
	_busy = true
	var got: Dictionary = await _fetch(manual)
	if str(got["error"]) != "" and bool(got.get("again", false)):
		# The two files can be from the moments before and after an update when a cache sits between.
		await get_tree().create_timer(1.5).timeout
		got = await _fetch(manual)
	_busy = false
	_error = str(got["error"])
	if _error == "":
		_data = got["data"]
		_source = "online"
		app.get("config").call("set_value", "catalog", _serial_key(), int(_data["serial"]))
		_keep(got["body"], got["envelope"])
	changed.emit()
	return _error


## {error, again: worth one more try, data, body, envelope}
func _fetch(manual: bool) -> Dictionary:
	var net: Object = app.get("net")
	var r: Dictionary = await net.call("fetch", url() + ".sig", manual, "", 64 * 1024)
	if not bool(r["ok"]) or bool(r["cached"]):
		return {"error": "The online catalogue can't be reached (%s)." % str(r["error"])}
	var envelope := Content.parse((r["body"] as PackedByteArray).get_string_from_utf8())
	var name := str(envelope.get("file", ""))
	if envelope.is_empty() or name != name.get_file() or not name.ends_with(".json") or name.contains(":") or name.contains("\\"):
		return {"error": "The online catalogue's signature can't be read, so it isn't used.", "again": true}
	r = await net.call("fetch", url().get_base_dir().path_join(name), manual, "", MAX_BYTES)
	if not bool(r["ok"]):
		return {"error": "The online catalogue can't be reached (%s)." % str(r["error"]), "again": true}
	var out := _open(r["body"], envelope)
	out["again"] = str(out["error"]) != "" and not bool(out.get("signed", false))
	out["body"] = r["body"]
	out["envelope"] = envelope
	if str(out["error"]) == "" and int(out["data"]["serial"]) < maxi(_last_serial(), int(_data.get("serial", 0))):
		return {"error": "The online catalogue is older than the one you already have, so it isn't used."}
	return out


## Checks a signed catalogue and reads it: {error, signed, data}.
func _open(body: PackedByteArray, envelope: Dictionary) -> Dictionary:
	var signature := Marshalls.base64_to_raw(str(envelope.get("signature", "")))
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(body)
	var hash_bytes := h.finish()
	var good := false
	if not signature.is_empty() and str(envelope.get("sha256", "")) == hash_bytes.hex_encode():
		var crypto := Crypto.new()
		for key in _keys():
			good = good or crypto.verify(HashingContext.HASH_SHA256, hash_bytes, signature, key)
	if not good:
		return {"error": "The online catalogue's signature doesn't match, so it isn't used. If this stays so, please report it."}
	var raw := Content.parse(body.get_string_from_utf8())
	if int(raw.get("schema", 0)) != SCHEMA:
		return {"error": "The online catalogue is made for a newer launcher. Update the launcher to see it.", "signed": true}
	return {"error": "", "signed": true, "data": _clean(raw)}


func _keep(body: PackedByteArray, envelope: Dictionary) -> void:
	var file := _kept_file()
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	for pair: Array in [[file, body], [file + ".sig", JSON.stringify(envelope).to_utf8_buffer()]]:
		var f := FileAccess.open(str(pair[0]), FileAccess.WRITE)
		if f != null:
			f.store_buffer(pair[1])
			f.close()


# --- reading ---------------------------------------------------------------------------------------------------------

## The catalogue with only the entries that can be used; one that can't is left out, not the whole list.
static func _clean(raw: Dictionary) -> Dictionary:
	var out := {"serial": int(raw.get("serial", 0)), "generated": 0, "launcher": {}, "addons": [], "packs": [], "news": []}
	if int(raw.get("schema", 0)) != SCHEMA:
		return out
	out["generated"] = int(Time.get_unix_time_from_datetime_string(str(raw.get("generated", "")).trim_suffix("Z")))
	for kind: String in ["addons", "packs"]:
		var seen := {}
		for e: Variant in _array(raw.get(kind)):
			var problem := entry_problem(e, kind)
			if problem == "" and seen.has(str(e["id"]).replace("-", "_")):
				problem = "it is there twice"
			if problem != "":
				print("[catalog] an entry in %s was left out: %s" % [kind, problem])
				continue
			seen[str(e["id"]).replace("-", "_")] = true
			(out[kind] as Array).append(e)
	for n: Variant in _array(raw.get("news")):
		if n is Dictionary and str(n.get("id", "")) != "" and str(n.get("title", "")) != "":
			(out["news"] as Array).append(n)
	var launcher: Variant = raw.get("launcher")
	if launcher is Dictionary and str(launcher.get("version", "")) != "" and web_url(launcher.get("url")) != "":
		out["launcher"] = {"version": str(launcher["version"]), "url": str(launcher["url"])}
	return out


## Why an entry can't be shown or installed, or "".
static func entry_problem(e: Variant, kind: String) -> String:
	if not e is Dictionary:
		return "it isn't an object"
	var id := str(e.get("id", ""))
	if not Content.valid_id(id):
		return "its id \"%s\" isn't one" % id.left(40)
	if str(e.get("kind", "")) != kind.trim_suffix("s"):
		return "%s is of another kind" % id
	for key: String in ["name", "author", "summary", "licence"]:
		if not e.get(key) is String or str(e[key]).strip_edges() == "":
			return "%s has no %s" % [id, key]
	if not e.get("versions") is Array:
		return "%s has no version" % id
	var mods := _array(e.get("made_for"))
	if not mods.is_empty() and (kind != "packs" or not e.get("team") is bool or not e["team"]):
		return "%s says it is for a mod, which only the team's model packs do" % id  # the page calls them all Zenith's
	for m: Variant in mods:
		if not m is Dictionary or not ["mod", "title", "author", "licence"].all(func(k: String) -> bool: return m.get(k) is String and str(m[k]).strip_edges() != "" and str(m[k]).length() <= 100):
			return "%s doesn't say well which mod it is for" % id
	if e.has("zenith_min") and (mods.is_empty() or not e["zenith_min"] is String or not _version_ok(e["zenith_min"])):
		return "%s doesn't say well which Zenith it needs" % id
	var versions := _array(e.get("versions"))
	if versions.is_empty() and mods.is_empty():
		return "%s has no version" % id
	for v: Variant in versions:
		if not v is Dictionary or not _version_ok(str(v.get("version", ""))) or not _https(v.get("url")) \
				or not _sha_ok(str(v.get("sha256", ""))) or int(v.get("size", 0)) <= 0:
			return "%s has a version that can't be checked" % id
	return ""


## Part of a file's name, so nothing but digits and dots.
static func _version_ok(v: String) -> bool:
	return v != "" and v.replace(".", "").is_valid_int() and not v.contains("..") and not v.contains("-") and not v.contains("+") and v.length() <= 32


static func _sha_ok(sha: String) -> bool:
	return sha.length() == 64 and sha.is_valid_hex_number()


static func _https(value: Variant) -> bool:
	return value is String and (str(value).begins_with("https://") or str(value).begins_with(LOCAL))


## An address to open in the browser, or "" when it isn't a web page's.
static func web_url(value: Variant) -> String:
	return str(value) if value is String and str(value).begins_with("https://") else ""


## A Factorio mod's page on the mod portal, by the name it has there.
static func mod_page(mod: String) -> String:
	return "https://mods.factorio.com/mod/" + mod.uri_encode()


static func _array(value: Variant) -> Array:
	return value if value is Array else []


# --- what it holds ---------------------------------------------------------------------------------------------------

## The entries of a kind ("addon" or "pack"), each with `latest`, its newest version that fits the Zenith in use
## ({} and `why` when none does).
func entries(kind: String) -> Array:
	var zenith := ""
	if app != null and app.get("installs") != null:
		zenith = str((app.get("installs").call("current") as Dictionary).get("version", ""))
	var out: Array = []
	for e: Dictionary in _data.get(kind.trim_suffix("s") + "s", []):
		var entry := e.duplicate()
		var for_mod := not _array(e.get("made_for")).is_empty()
		var out_now: Dictionary = mod_models.call("version_of", str(e["id"]), str(e.get("zenith_min", ""))) if for_mod else {}
		if for_mod:  # never one this list names: they come from their repository and nowhere else
			entry["versions"] = [out_now] if not out_now.is_empty() else []
		entry.merge(_choose(entry["versions"], zenith), true)
		if for_mod and (entry["versions"] as Array).is_empty():
			entry["why"] = str(mod_models.call("why"))
		out.append(entry)
	return out


## One entry by its id, or {}.
func entry(kind: String, id: String) -> Dictionary:
	for e: Dictionary in entries(kind):
		if Content.same_id(str(e["id"]), id):
			return e
	return {}


## The models for Factorio's mods that are new to the player: out, fit for the Zenith in use, not there yet and never shown
## (see_mods()). From what is known here; it asks for nothing, and knows none before mod_models.gd is loaded.
func new_mods() -> Array:
	if not _has_models or app == null or app.get("config") == null or app.get("installs") == null \
			or (app.get("installs").call("current") as Dictionary).is_empty():
		return []
	var seen := _array(app.get("config").call("get_value", "packs", "seen"))
	var out := entries("pack").filter(func(e: Dictionary) -> bool:
		return not _array(e.get("made_for")).is_empty() and not (e["latest"] as Dictionary).is_empty() and not seen.has(str(e["id"])))
	var packs: Object = app.get("packs")
	if out.is_empty() or packs == null:
		return out
	var have: Array = packs.call("list")
	return out.filter(func(e: Dictionary) -> bool: return (packs.call("find", have, str(e["id"])) as Dictionary).is_empty())


## Whether the dot is at Model packs: the player never looked at the models for mods, or there are new ones.
func mods_to_see() -> bool:
	return app != null and app.get("config") != null and (not bool(app.get("config").call("get_value", "packs", "looked")) or not new_mods().is_empty())


## The player has been shown these: they are new no longer. The first time that goes for all in the list, so that those
## GitHub tells of a moment later aren't new either. Kept in the launcher's own settings, nowhere else.
func see_mods(shown: Array) -> void:
	if not bool(app.get("config").call("get_value", "packs", "looked")):
		app.get("config").call("set_value", "packs", "looked", true)
		shown = entries("pack").filter(func(e: Dictionary) -> bool: return not _array(e.get("made_for")).is_empty())
	if not shown.is_empty():
		var seen := _array(app.get("config").call("get_value", "packs", "seen")).duplicate()
		for e: Dictionary in shown:
			if not seen.has(str(e["id"])):
				seen.append(str(e["id"]))
		app.get("config").call("set_value", "packs", "seen", seen)


## The newest version for Zenith `zenith` ("" not installed yet: the newest of all): {latest, why}.
static func _choose(versions: Array, zenith: String) -> Dictionary:
	if versions.is_empty():
		return {"latest": {}, "why": "Not released yet."}
	var best := {}
	var needs := ""
	var up_to := ""
	for v: Dictionary in versions:
		var low := str(v.get("zenith_min", ""))
		var high := str(v.get("zenith_max", ""))
		if zenith != "" and low != "" and Content.compare_versions(zenith, low) < 0:
			if needs == "" or Content.compare_versions(low, needs) < 0:
				needs = low
		elif zenith != "" and high != "" and Content.compare_versions(zenith, high) > 0:
			if up_to == "" or Content.compare_versions(high, up_to) > 0:
				up_to = high
		elif best.is_empty() or Content.compare_versions(str(v["version"]), str(best["version"])) > 0:
			best = v
	if not best.is_empty():
		return {"latest": best, "why": ""}
	if needs != "":
		return {"latest": {}, "why": "Needs Zenith %s or newer; you have %s." % [needs, zenith]}
	return {"latest": {}, "why": "Works up to Zenith %s; you have %s." % [up_to, zenith]}


## [{id, title, date ("YYYY-MM-DD"), published (the same, unix), body (markdown), url?}], newest first.
func news() -> Array:
	var out := (_data.get("news", []) as Array).duplicate(true)
	for n: Dictionary in out:
		n["published"] = int(Time.get_unix_time_from_datetime_string(str(n.get("date", ""))))
	return out


## The newest launcher, {version, url}, or {}.
func launcher() -> Dictionary:
	return _data.get("launcher", {})


## {source: shipped|cached|online, generated (unix), error: "" or a sentence}
func status() -> Dictionary:
	return {"source": _source, "generated": int(_data.get("generated", 0)), "error": _error}


## Whether a picture can be shown: only from the catalogue's own host, so nobody else learns who looks at an entry.
func own_picture(p: Variant) -> bool:
	var origin := "/".join(url().split("/").slice(0, 3)) + "/"  # https://<host>/
	return p is Dictionary and _https(origin) and _https(p.get("url")) and str(p["url"]).begins_with(origin) and _sha_ok(str(p.get("sha256", "")))


## An entry's picture, checked by its SHA-256, or null (not there, or not kept and nothing may be asked: `manual` false).
func picture(p: Dictionary, manual := false) -> Texture2D:
	if not own_picture(p):
		return null
	var r: Dictionary = await app.get("net").call("fetch", str(p["url"]), manual, "", MAX_PICTURE, true)
	var body: PackedByteArray = r["body"]
	if not bool(r["ok"]) or body.is_empty():
		return null
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(body)
	if h.finish().hex_encode() != str(p["sha256"]):
		return null
	var image: Variant = await Content.off_thread(self, func() -> Variant: return _decode(body))
	return ImageTexture.create_from_image(image) if image is Image else null


static func _decode(body: PackedByteArray) -> Variant:
	var image := Image.new()
	var err := ERR_INVALID_DATA
	if body.slice(0, 4) == PackedByteArray([0x89, 0x50, 0x4E, 0x47]):
		err = image.load_png_from_buffer(body)
	elif body.slice(0, 2) == PackedByteArray([0xFF, 0xD8]):
		err = image.load_jpg_from_buffer(body)
	elif body.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = image.load_webp_from_buffer(body)
	return image if err == OK else null
