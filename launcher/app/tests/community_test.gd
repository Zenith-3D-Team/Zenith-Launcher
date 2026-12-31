extends SceneTree
## The catalogue, add-ons and model packs (scripts/core/catalog.gd, addons.gd, packs.gd) against a small web server in
## this process, with stand-ins for the parts they ask. Everything is written under --scratch=:
##   -s res://tests/community_test.gd -- --scratch=<dir> --zenith-user-dir=<dir>/zenith --config=<dir>/launcher.cfg --cache-dir=<dir>/cache
## (launcher/tools/check.py gives all of them).

const GameMods := preload("res://scripts/core/game_mods.gd")
const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Config := preload("res://scripts/core/config.gd")
const Net := preload("res://scripts/core/net.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")
const Content := preload("res://scripts/core/content.gd")
const Catalog := preload("res://scripts/core/catalog.gd")
const Addons := preload("res://scripts/core/addons.gd")
const Packs := preload("res://scripts/core/packs.gd")

const CLIENT_SETTINGS := "client/scripts/menu/settings.gd"


class Installs extends RefCounted:
	signal changed
	var now := {}
	var others: Array = []

	func current() -> Dictionary:
		return now

	func list() -> Array:
		return [now] + others


class Factorio extends RefCounted:
	var data := ""

	func data_dir() -> String:
		return data


class App extends Node:
	var config: Object
	var zenith: Object
	var net: Object
	var factorio: Object
	var installs: Object
	var game: Object
	var catalog: Object
	var addons: Object
	var packs: Object



## What a page asks of the launcher, on the test's own parts.
class PageApp extends Control:
	var zenith: Object
	var catalog: Object
	var game: Object
	var net: Object
	var addons: Object
	var packs: Object
	var installs: Object
	var factorio: Object
	var asked := 0
	var said := ""  # the last question, title and text

	func _init(a: App) -> void:
		zenith = a.zenith
		catalog = a.catalog
		net = a.net
		addons = a.addons
		packs = a.packs
		installs = a.installs
		factorio = a.factorio

	func confirm(title: String, question: String, yes: String, _kind := "") -> bool:
		asked += 1
		said = "%s | %s | %s" % [title, question, yes]
		return false

	func open_page(_name: String, _args := {}) -> void:
		pass

	func toast(_text: String, _kind := "") -> void:
		pass


## Serves a folder to this process only; answers Range as a real host does. `asked` counts the requests.
class Site extends Node:
	var root := ""
	var port := 0
	var asked: Array[String] = []
	var refuses := 0  # answers everything with this code
	var _tcp := TCPServer.new()
	var _open: Array = []  # [peer, what it said so far]

	func start(dir: String) -> bool:
		root = dir
		for p in range(35500, 35600):
			if _tcp.listen(p, "127.0.0.1") == OK:
				port = p
				return true
		return false

	func url(path: String) -> String:
		return "http://127.0.0.1:%d/%s" % [port, path]

	func _process(_delta: float) -> void:
		while _tcp.is_connection_available():
			_open.append([_tcp.take_connection(), ""])
		for c: Array in _open.duplicate():
			var peer: StreamPeerTCP = c[0]
			peer.poll()
			if peer.get_available_bytes() > 0:
				c[1] = str(c[1]) + peer.get_utf8_string(peer.get_available_bytes())
			if str(c[1]).contains("\r\n\r\n"):
				_answer(peer, str(c[1]))
				_open.erase(c)
			elif peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_open.erase(c)

	func _answer(peer: StreamPeerTCP, request: String) -> void:
		var path := request.get_slice(" ", 1).trim_prefix("/").uri_decode()
		asked.append(path)
		var file := root.path_join(path)
		var body := PackedByteArray()
		var head := "HTTP/1.1 404 Not Found\r\n"
		if refuses > 0:
			head = "HTTP/1.1 %d No\r\n" % refuses
		elif FileAccess.file_exists(file):
			body = FileAccess.get_file_as_bytes(file)
			head = "HTTP/1.1 200 OK\r\n"
			var at := request.to_lower().find("range: bytes=")
			if at >= 0:
				var span := request.substr(at + 13).get_slice("\r\n", 0).split("-")
				var from := int(span[0])
				var to := mini(int(span[1]), body.size() - 1)
				head = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes %d-%d/%d\r\n" % [from, to, body.size()]
				body = body.slice(from, to + 1)
		peer.put_data((head + "Content-Length: %d\r\nConnection: close\r\n\r\n" % body.size()).to_utf8_buffer() + body)
		peer.disconnect_from_host()


var passed := 0
var failed := 0
var scratch := ""
var site: Site
var app: App
var zenith: ZenithSettings
var catalog: Catalog
var addons: Addons
var packs: Packs
var key: CryptoKey
var other_key: CryptoKey


func check(what: String, good: bool, detail: Variant = "") -> void:
	if good:
		passed += 1
		print("ok    ", what)
	else:
		failed += 1
		print("FAIL  ", what, "  ", detail)


func same(what: String, got: Variant, wanted: Variant) -> void:
	check(what, got == wanted, "got %s, wanted %s" % [got, wanted])


func _initialize() -> void:
	scratch = Args.value("--scratch=").replace("\\", "/")
	if scratch == "" or not Paths.zenith_user_dir().begins_with(scratch) or not Paths.cache_dir().begins_with(scratch) \
			or not Paths.config_file().begins_with(scratch):
		print("FAIL  give --scratch, and --zenith-user-dir, --config and --cache-dir inside it")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	Content.trash_to = scratch + "/bin"
	_make_app()
	var crypto := Crypto.new()
	key = crypto.generate_rsa(2048)
	other_key = crypto.generate_rsa(2048)
	key.save(scratch + "/catalog_key.pub", true)
	_versions()
	_names()
	_shipped()
	await _looks_to_install()  # here: the list in use is the shipped one
	await _catalogue()
	await _pictures()
	await _addon_installs()
	_addon_list()
	_dependencies()
	await _uninstall()
	await _left_look_installs()
	_pack_order()
	_mods_row()
	await _model_addons()
	_look_packs()
	await _pack_installs()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _make_app() -> void:
	app = App.new()
	root.add_child(app)
	site = Site.new()
	root.add_child(site)
	check("the test's server listens", site.start(scratch + "/site"))
	app.config = Config.new()
	app.config.call("set_value", "network", "mode", "manual")
	zenith = ZenithSettings.new()
	app.zenith = zenith
	var net := Net.new()
	net.config = app.config
	app.add_child(net)
	app.net = net
	app.installs = Installs.new()
	(app.installs as Installs).now = {"dir": scratch + "/versions/0.3.3", "version": "0.3.3", "exe": "", "channel": "public", "managed": true}
	app.factorio = Factorio.new()
	catalog = Catalog.new()
	addons = Addons.new()
	packs = Packs.new()
	app.catalog = catalog
	app.addons = addons
	app.packs = packs
	for part: Node in [catalog, addons, packs]:
		app.add_child(part)
		part.call("setup", app)
	catalog.mod_models._known = true  # as after a look at GitHub that found none (mod_models_test.gd has the rest)


# --- making things ---------------------------------------------------------------------------------------------------

func write(path: String, body: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(body)
	f.close()


func text(path: String, body: String) -> void:
	write(path, body.to_utf8_buffer())


## A zip of {name: text or bytes}.
func zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name: String in files:
		z.start_file(name)
		var body: Variant = files[name]
		z.write_file(body if body is PackedByteArray else str(body).to_utf8_buffer())
		z.close_file()
	z.close()


func addon_zip(path: String, id: String, version: String, extra := {}, more := {}) -> void:
	var manifest := {"id": id, "name": id.capitalize(), "version": version, "api": 1.7, "entry": "main.gd", "author": "somebody"}
	manifest.merge(extra, true)
	var files := {id + "/addon.json": JSON.stringify(manifest), id + "/main.gd": "extends Node\n"}
	files.merge(more)
	zip(path, files)


## A catalogue's version of a file the site has.
func version_of(path: String, version: String, more := {}) -> Dictionary:
	var v := {"version": version, "url": site.url(path), "sha256": FileAccess.get_sha256(scratch + "/site/" + path),
		"size": FileAccess.get_size(scratch + "/site/" + path), "released": "2030-01-01", "zenith_min": "0.3.0", "changes": "x"}
	v.merge(more, true)
	return v


func entry(id: String, versions: Array, kind := "addon", more := {}) -> Dictionary:
	var e := {"id": id, "kind": kind, "name": id.capitalize(), "author": "somebody", "team": false, "summary": "A thing.", "description": "Text.",
		"licence": "GPL-3.0", "homepage": "https://example.org", "source": "https://example.org", "tags": [], "pictures": [], "versions": versions}
	e.merge(more, true)
	return e


func offer(e: Dictionary, latest: Dictionary) -> Dictionary:
	var out := e.duplicate()
	out["latest"] = latest
	out["why"] = ""
	return out


## Puts a catalogue on the site as hub.py build does. `with` null: no signature file.
func publish(data: Dictionary, with: CryptoKey) -> void:
	var body := JSON.stringify(data).to_utf8_buffer()
	var name := "catalog-%s.json" % sha(body).left(16)
	write(scratch + "/site/v1/" + name, body)
	var sig := scratch + "/site/v1/catalog.json.sig"
	if with == null:
		DirAccess.remove_absolute(sig)
		return
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, sha(body).hex_decode(), with)
	text(sig, JSON.stringify({"schema": 1, "file": name, "sha256": sha(body), "signature": Marshalls.raw_to_base64(signature)}))


func sha(body: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(body)
	return h.finish().hex_encode()


func list_of(serial: int, addon_entries: Array, more := {}) -> Dictionary:
	var d := {"schema": 1, "serial": serial, "generated": "2030-01-01T00:00:00Z", "launcher": {}, "addons": addon_entries, "packs": [], "news": []}
	d.merge(more, true)
	return d


func ids(list: Array) -> Array:
	return list.map(func(e: Dictionary) -> String: return str(e["id"]))


# --- the checks ------------------------------------------------------------------------------------------------------

func _versions() -> void:
	same("1.10.0 is newer than 1.9.2", Content.compare_versions("1.10.0", "1.9.2"), 1)
	same("0.3 and 0.3.0 are the same", Content.compare_versions("0.3", "0.3.0"), 0)
	same("0.3.4-dev counts as 0.3.4", Content.compare_versions("0.3.4-dev", "0.3.4"), 0)


func _names() -> void:
	for bad: String in ["../x.gd", "a/../../x", "/etc/x", "C:/x", "a\\..\\x", "a//b"]:
		check("a zip name that leaves its folder is refused: " + bad, Content.names_problem(PackedStringArray(["ok.gd", bad])) != "")
	same("ordinary names are fine", Content.names_problem(PackedStringArray(["a/", "a/b..c.gd", "addon.json"])), "")
	var bomb := PackedByteArray()
	bomb.resize(3 * 1024 * 1024)
	bomb.fill(32)
	zip(scratch + "/bomb.zip", {"a/addon.json": bomb})
	check("a manifest that unpacks to megabytes isn't read", str(Content.read_zip(scratch + "/bomb.zip", "addon.json")["problem"]) == "its addon.json is far too large" and Content.zip_json(scratch + "/bomb.zip", "a/addon.json").is_empty())


func _shipped() -> void:
	catalog.test_url = ""
	catalog.load_kept()
	same("the shipped catalogue is used without a host", str(catalog.status()["source"]), "shipped")
	check("and says why", str(catalog.status()["error"]).contains("no online catalogue"))
	check("it has add-ons in it", not catalog.entries("addon").is_empty())
	for kind: String in ["addon", "pack"]:
		var sources := ProjectSettings.globalize_path("res://").path_join("../hub/entries/%ss" % kind).simplify_path()
		if DirAccess.dir_exists_absolute(sources):
			var files := Array(DirAccess.get_files_at(sources)).filter(func(f: String) -> bool: return f.ends_with(".json"))
			same("every reviewed %s is in it" % kind, catalog.entries(kind).size(), files.size())
	var for_mods: Array = catalog.entries("pack")
	check("the only packs yet are the models for mods, which have no version here and say so", for_mods.all(func(e: Dictionary) -> bool: return e.has("made_for") and (e["versions"] as Array).is_empty() and str(e["why"]) == "Not released yet."))
	check("every add-on has a version that fits Zenith 0.3.3", catalog.entries("addon").all(func(e: Dictionary) -> bool: return not (e["latest"] as Dictionary).is_empty()))
	var unmarked := for_mods.filter(func(e: Dictionary) -> bool: return not str(e["name"]).ends_with("(placeholder)") or not ["", "-card"].all(func(end: String) -> bool: return ResourceLoader.exists("res://assets/mods/%s%s.webp" % [str(e["id"]), end])))
	check("each of those says it is a placeholder and has its picture", for_mods.size() >= 7 and unmarked.is_empty(), ids(unmarked))
	same("a mod's page", Catalog.mod_page("Flare Stack"), "https://mods.factorio.com/mod/Flare%20Stack")


func _catalogue() -> void:
	addon_zip(scratch + "/site/files/good_1.0.0.zip", "good", "1.0.0")
	var v := version_of("files/good_1.0.0.zip", "1.0.0")
	var good := entry("good", [v])
	catalog.shipped_file = scratch + "/shipped.json"
	text(catalog.shipped_file, JSON.stringify(list_of(5, [entry("old", [v])])))
	catalog.test_url = site.url("v1/catalog.json")
	catalog.load_kept()
	check("no key: only the shipped catalogue", str(catalog.status()["error"]).contains("no key"), catalog.status())
	catalog.test_key = scratch + "/catalog_key.pub"
	catalog.load_kept()

	publish(list_of(6, [good]), key)
	same("nothing is asked by itself in manual mode", await catalog.refresh(false), "")
	same("no request was made", site.asked.size(), 0)

	publish(list_of(6, [good]), null)
	check("no signature: refused", await catalog.refresh(true) != "")
	same("and the list stays", ids(catalog.entries("addon")), ["old"])
	publish(list_of(6, [good]), other_key)
	check("somebody else's signature: refused", (await catalog.refresh(true)).contains("signature"))
	same("the source stays the shipped one", str(catalog.status()["source"]), "shipped")
	publish(list_of(6, [good]), key)
	var envelope := Content.parse(FileAccess.get_file_as_string(scratch + "/site/v1/catalog.json.sig"))
	var listed := scratch + "/site/v1/" + str(envelope["file"])
	var right := FileAccess.get_file_as_string(listed)
	text(listed, right.replace("A thing.", "A thinG."))
	check("a changed catalogue: refused", (await catalog.refresh(true)).contains("signature"))
	text(listed, right)
	same("a good one: used", await catalog.refresh(true), "")
	same("its entries are there", ids(catalog.entries("addon")), ["good"])
	same("it says it is online", str(catalog.status()["source"]), "online")

	publish(list_of(5, [entry("old", [v])]), key)
	check("a lower serial: refused", (await catalog.refresh(true)).contains("older"))
	same("the newer list stays", ids(catalog.entries("addon")), ["good"])
	var again := Catalog.new()
	again.test_url = catalog.test_url
	again.test_key = catalog.test_key
	again.shipped_file = catalog.shipped_file
	app.add_child(again)
	again.setup(app)
	same("the next start uses the kept one", [str(again.status()["source"]), ids(again.entries("addon"))], ["cached", ["good"]])
	var kept := again._kept_file()
	text(kept, FileAccess.get_file_as_string(kept).replace("good", "evil"))
	again.load_kept()
	same("unless somebody changed it", str(again.status()["source"]), "shipped")
	check("a roll-back is refused after a restart too", (await again.refresh(true)).contains("older"))
	again.queue_free()

	var newer := list_of(7, [good])
	newer["schema"] = 2
	publish(newer, key)
	check("an unknown schema: says to update the launcher", (await catalog.refresh(true)).contains("Update the launcher"))

	var no_sha := v.duplicate()
	no_sha["sha256"] = "abc"
	var plain := v.duplicate()
	plain["url"] = "http://example.org/x.zip"
	var odd := v.duplicate()
	odd["version"] = "../1"
	publish(list_of(8, [entry("bad", [no_sha]), good, entry("http", [plain]), entry("../up", [v]), entry("odd", [odd]), 7, {"id": "empty"},
		entry("last", [v])], {"news": [{"id": "001-x", "title": "News", "date": "2030-01-02", "body": "b"}, 3],
		"launcher": {"version": "9.0.0", "url": "https://example.org/l"}}), key)
	same("bad entries are left out", await catalog.refresh(true), "")
	same("the good ones stay", ids(catalog.entries("addon")), ["good", "last"])
	same("news is read", int(catalog.news()[0]["published"]), 1893542400)
	same("the newest launcher is read", str(catalog.launcher()["version"]), "9.0.0")

	var fits := entry("fits", [version_of("files/good_1.0.0.zip", "3.0", {"zenith_min": "0.4.0"}),
		version_of("files/good_1.0.0.zip", "2.0", {"zenith_min": "0.3.2", "zenith_max": "0.3.9"}), version_of("files/good_1.0.0.zip", "1.0")])
	publish(list_of(9, [fits, entry("later", [fits["versions"][0]]),
		entry("gone", [version_of("files/good_1.0.0.zip", "1.0", {"zenith_min": "0.1.0", "zenith_max": "0.3.2"})])]), key)
	await catalog.refresh(true)
	same("the newest version that fits is chosen", str(catalog.entry("addon", "fits")["latest"]["version"]), "2.0")
	check("too new for this Zenith: says what it needs", str(catalog.entry("addon", "later")["why"]).contains("0.4.0") and (catalog.entry("addon", "later")["latest"] as Dictionary).is_empty())
	check("too old for this Zenith: says up to where", str(catalog.entry("addon", "gone")["why"]).contains("up to Zenith 0.3.2"))


func _pictures() -> void:
	var image := Image.create(4, 3, false, Image.FORMAT_RGB8)
	write(scratch + "/site/files/one.png", image.save_png_to_buffer())
	var p := {"url": site.url("files/one.png"), "sha256": FileAccess.get_sha256(scratch + "/site/files/one.png"), "width": 4, "height": 3}
	site.asked.clear()
	same("no picture is fetched by itself in manual mode", [await catalog.picture(p), site.asked.size()], [null, 0])
	var t: Texture2D = await catalog.picture(p, true)
	check("a picture from the catalogue's host is shown", t != null and t.get_size() == Vector2(4, 3))
	var elsewhere := p.duplicate()
	elsewhere["url"] = str(p["url"]).replace(":%d/" % site.port, ":%d1/" % site.port)
	check("one from another host isn't asked for", not catalog.own_picture(elsewhere) and await catalog.picture(elsewhere, true) == null)
	var other := p.duplicate()
	other["sha256"] = "0".repeat(64)
	check("one that was changed isn't shown", await catalog.picture(other, true) == null)


func _addon_installs() -> void:
	var dir := Paths.user_addons_dir()
	var e := entry("good", [])
	var v := version_of("files/good_1.0.0.zip", "1.0.0")
	same("an add-on installs", await addons.install(offer(e, v)), "")
	check("its zip is in Zenith's add-ons folder", FileAccess.file_exists(dir + "/good_1.0.0.zip"))
	check("no settings file is made for it", not zenith.exists())
	same("it is off", bool(addons.item("good")["on"]), false)
	check("it isn't taken for the team's", not addons.is_team(addons.item("good")))

	var wrong := v.duplicate()
	wrong["version"] = "1.0.1"
	wrong["sha256"] = "0".repeat(64)
	check("a wrong SHA-256: refused", await addons.install(offer(e, wrong)) != "")
	check("nothing of it stays", not FileAccess.file_exists(dir + "/good_1.0.1.zip"))
	addon_zip(scratch + "/site/files/liar.zip", "other", "1.0.0")
	check("another add-on in the zip: refused", (await addons.install(offer(e, version_of("files/liar.zip", "1.0.0")))).contains("other"))
	check("another version in the zip: refused", (await addons.install(offer(e, version_of("files/good_1.0.0.zip", "1.1.0")))).contains("1.1.0"))
	addon_zip(scratch + "/site/files/slip.zip", "good", "1.2.0", {}, {"../../evil.gd": "x"})
	check("a zip that writes outside its folder: refused", (await addons.install(offer(e, version_of("files/slip.zip", "1.2.0")))).contains("unsafe name"))
	same("the installed one is untouched", str(addons.item("good")["version"]), "1.0.0")

	same("switched on", addons.set_on("good", true), "")
	check("a new settings file has Zenith's marks", bool(zenith.get_value("meta", "addons_off_by_default", false)))
	addon_zip(scratch + "/site/files/good_1.1.0.zip", "good", "1.1.0")
	same("an update installs", await addons.install(offer(e, version_of("files/good_1.1.0.zip", "1.1.0"))), "")
	same("the update stays on", [str(addons.item("good")["version"]), bool(addons.item("good")["on"])], ["1.1.0", true])
	check("the older zip went to the recycle bin", not FileAccess.file_exists(dir + "/good_1.0.0.zip"))

	zenith.locked = true
	check("nothing changes while Zenith runs", addons.set_on("good", false) != "" and addons.uninstall("good") != "" \
		and await addons.install(offer(e, v)) != "" and packs.set_order([]) != "" and packs.set_on("builtin:fue5", false) != "")
	zenith.locked = false
	same("removed", addons.uninstall("good"), "")
	check("its files and its switch are gone", addons.item("good").is_empty() and not zenith.has_value("addons", "good"))

	# A settings file from before add-ons started off: Zenith would switch on everything it finds once.
	text(Paths.zenith_settings_file(), "[graphics]\n\nfov=70\n")
	zenith._stamp = -1
	zenith.reload()
	await addons.install(offer(e, version_of("files/good_1.1.0.zip", "1.1.0")))
	same("with an old settings file a new add-on is saved as off", zenith.get_value("addons", "good"), false)
	addons.uninstall("good")
	# The add-on can't be brought in: the switch written for it goes again.
	DirAccess.make_dir_recursive_absolute(dir + "/good_1.1.0.zip.part/x")
	check("a put that fails is said", await addons.install(offer(e, version_of("files/good_1.1.0.zip", "1.1.0"))) != "")
	check("and leaves neither the add-on nor a switch", addons.item("good").is_empty() and not zenith.has_value("addons", "good"))
	DirAccess.remove_absolute(dir + "/good_1.1.0.zip.part/x")
	DirAccess.remove_absolute(dir + "/good_1.1.0.zip.part")

	var settings := FileAccess.get_file_as_string(Paths.zenith_settings_file())
	text(Paths.zenith_settings_file(), settings + "\n[addons]\n\nx = = 1\n")
	var broken := FileAccess.get_file_as_string(Paths.zenith_settings_file())
	same("a damaged settings file refuses the install", await addons.install(offer(e, version_of("files/good_1.1.0.zip", "1.1.0"))), Content.BAD_SETTINGS)
	check("no zip is left and the file isn't touched", not FileAccess.file_exists(dir + "/good_1.1.0.zip") \
		and FileAccess.get_file_as_string(Paths.zenith_settings_file()) == broken)
	text(Paths.zenith_settings_file(), "")
	same("an empty one too", await addons.install(offer(e, version_of("files/good_1.1.0.zip", "1.1.0"))), Content.BAD_SETTINGS)
	same("and a switch", addons.set_on("good", true), Content.BAD_SETTINGS)
	check("the zip isn't there and the file is as it was", not FileAccess.file_exists(dir + "/good_1.1.0.zip") and FileAccess.get_size(Paths.zenith_settings_file()) == 0)
	text(Paths.zenith_settings_file(), settings)
	zenith._stamp = -1
	zenith.reload()


func _addon_list() -> void:
	var dir := Paths.user_addons_dir()
	var own := scratch + "/versions/0.3.3/addons"
	addon_zip(own + "/camera_1.0.0.zip", "camera", "1.0.0")
	addon_zip(own + "/hills_1.0.0.zip", "hills", "1.0.0")
	text(own + "/bundled.json", '{"camera": true, "hills": false}')
	zenith.set_value("meta", "addons_off_by_default", true)
	same("bundled add-ons start as the download says", [bool(addons.item("camera")["on"]), bool(addons.item("hills")["on"])], [true, false])
	check("a bundled one counts as the team's", addons.is_team(addons.item("camera")))
	addon_zip(dir + "/camera_1.2.0.zip", "camera", "1.2.0")
	var m := addons.item("camera")
	same("of two with one id the newer is used", [str(m["version"]), bool(m["user"]), bool(m["bundled"]), bool(m["on"])], ["1.2.0", true, true, true])
	check("a zip that only has the id isn't taken for the team's", not addons.is_team(m))
	addon_zip(dir + "/hills_0.9.0.zip", "hills", "0.9.0")
	same("also when it is the bundled one", str(addons.item("hills")["version"]), "1.0.0")
	addons.set_on("camera", false)
	DirAccess.remove_absolute(dir + "/camera_1.2.0.zip")
	same("without the player's copy the bundled one is used, the switch kept", [str(addons.item("camera")["version"]), bool(addons.item("camera")["on"])], ["1.0.0", false])
	text(dir + "/broken/addon.json", "{")
	text(dir + "/notes.zip", "not a zip")
	check("broken ones are listed with the reason", str(addons.item("broken")["problem"]) != "" and str(addons.item("notes")["problem"]) != "")
	addons.uninstall("broken")
	addons.uninstall("notes")


func _dependencies() -> void:
	var dir := Paths.user_addons_dir()
	addon_zip(dir + "/needy_1.0.0.zip", "needy", "1.0.0", {"dependencies": ["camera >= 1.0.0", "? hills", "good >= 1.0", "mod:night-shift", "! rival"]})
	var m := addons.item("needy")
	same("what is missing is named", (m["missing"] as Array).map(func(n: Dictionary) -> Array: return [n["id"], n["state"]]),
		[["camera", "off"], ["good", "absent"], ["night-shift", "mod"]])
	check("its needs are a sentence", str(m["needs"]).begins_with("Needs Camera 1.0.0 or newer, good 1.0 or newer") and str(m["needs"]).contains("rival"), m["needs"])
	addons.set_on("camera", true)
	addons.set_on("needy", true)
	same("one that is on satisfies it", (addons.item("needy")["missing"] as Array).size(), 2)
	same("the other says who needs it", addons.item("camera")["needed_by"], ["Needy"])


## model_packs.gd ordered(): new ones on top by name, the saved order, then built-in ones; off by id.
func _link(at: String, to: String) -> void:
	if OS.get_name() == "Windows":
		OS.execute("cmd.exe", ["/c", "mklink", "/J", at.replace("/", "\\"), to.replace("/", "\\")])
	else:
		DirAccess.open(at.get_base_dir()).create_link(to, at)


## A look that left the download, installed where nobody has switched it: saved as off, so that Zenith's first start
## doesn't take it for one the old download had on.
func _left_look_installs() -> void:
	var file := Paths.zenith_settings_file()
	var were := FileAccess.get_file_as_string(file)
	var listed: Dictionary = catalog._data
	var look := "grim-industrial"
	addon_zip(scratch + "/site/files/grim_0.2.0.zip", look, "0.2.0")
	var v := version_of("files/grim_0.2.0.zip", "0.2.0")
	var e := entry(look, [v], "addon", {"team": true})
	text(file, "[meta]\n\naddons_off_by_default=true\n")  # as 0.3.3 left it, or as an older launcher made it
	zenith._stamp = -1
	zenith.reload()
	same("installs", await addons.install(offer(e, v)), "")
	same("saved as off", zenith.get_value("addons", look), false)
	addons.uninstall(look)
	DirAccess.remove_absolute(file)
	zenith._stamp = -1
	zenith.reload()
	same("with no settings file it installs", await addons.install(offer(e, v)), "")
	check("and none is made: Zenith's new one never takes it for a download's", not FileAccess.file_exists(file))
	addons.uninstall(look)
	app.config.call("set_value", "addons", "uninstalled", [])
	catalog._data = listed
	text(file, were)
	zenith._stamp = -1
	zenith.reload()


## Every installed add-on can be uninstalled, those that came with a download too: every copy goes, its settings stay,
## and what came with a download is written down so that an update leaves it out.
func _uninstall() -> void:
	var dir := Paths.user_addons_dir()
	var own := scratch + "/versions/0.3.3/addons"
	var older := scratch + "/versions/0.3.2/addons"
	addon_zip(own + "/comet_1.0.0.zip", "comet", "1.0.0")
	addon_zip(own + "/orbit_1.0.0.zip", "orbit", "1.0.0", {"dependencies": ["comet"]})
	addon_zip(older + "/comet_0.9.0.zip", "comet", "0.9.0")
	text(own + "/bundled.json", '{"camera": true, "hills": false, "comet": true, "orbit": true}')
	(app.installs as Installs).others = [{"dir": scratch + "/versions/0.3.2", "version": "0.3.2", "managed": true}]
	addon_zip(dir + "/comet_1.1.0.zip", "comet", "1.1.0")
	zenith.set_value("addon_comet", "tail", 7)
	text(Paths.zenith_user_dir().path_join("addons-data/comet/kept.json"), "{}")
	same("comet is on, and orbit needs it", [bool(addons.item("comet")["on"]), addons.item("comet")["needed_by"]], [true, ["Orbit"]])

	var page: Control = (load("res://scripts/pages/addons.gd") as GDScript).new()
	var stand := PageApp.new(app)
	root.add_child(stand)
	page.set("app", stand)
	stand.add_child(page)
	page.call("build")
	await addons.settings().update(page)
	for id: String in ["comet", "orbit", "hills", "needy"]:
		var row: Control = page.call("_row", addons.item(id))
		var found := row.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return str(b.get_meta("focus_key", "")) == id + "/uninstall")
		check("%s has Uninstall, wherever it came from" % id, found.size() == 1 and (found[0] as Button).text == "Uninstall" and not (found[0] as Button).disabled)
		check("%s: no Remove beside it" % id, not row.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == "Remove"))
		row.free()
	zenith.locked = true
	var held: Control = page.call("_row", addons.item("comet"))
	check("not while Zenith runs", held.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Uninstall").all(func(b: Button) -> bool: return b.disabled))
	held.free()
	same("and nothing happens then", addons.uninstall("comet"), Content.RUNNING)
	zenith.locked = false
	page.call("_on_uninstall", addons.item("comet"))
	await process_frame
	for part: String in ["Uninstall Comet?", "recycle bin", "settings stay", "worlds", "Orbit", "Official", "Other Zenith versions", "| Uninstall"]:
		check("the question says %s" % part, stand.said.contains(part), stand.said)
	check("asked first: nothing is gone", FileAccess.file_exists(own + "/comet_1.0.0.zip") and FileAccess.file_exists(dir + "/comet_1.1.0.zip"))

	Content.stuck = dir
	check("the player's copy can't go: said", addons.uninstall("comet").contains("Comet"))
	check("and nothing is changed", FileAccess.file_exists(own + "/comet_1.0.0.zip") and FileAccess.file_exists(dir + "/comet_1.1.0.zip") \
		and addons.uninstalled().is_empty() and bool(addons.item("comet")["on"]))
	Content.stuck = own
	check("the version's copy can't go: said", addons.uninstall("comet").contains("partly"))
	check("the player's own went first", not FileAccess.file_exists(dir + "/comet_1.1.0.zip") and FileAccess.file_exists(own + "/comet_1.0.0.zip"))
	same("and it is written down, so an update leaves it out", [addons.uninstalled(), zenith.get_value("addons", "comet")], [["comet"], false])
	Content.stuck = ""
	addon_zip(dir + "/comet_1.1.0.zip", "comet", "1.1.0")

	# Through a link the files are another folder's.
	var real := scratch + "/elsewhere/addons"
	addon_zip(real + "/comet_1.0.0.zip", "comet", "1.0.0")
	text(real + "/bundled.json", '{"comet": true}')
	var now: Dictionary = (app.installs as Installs).now
	for linked: Array in [["the addons folder", scratch + "/versions/linked/addons", real, scratch + "/versions/linked"],
			["the version's folder", scratch + "/versions/whole", scratch + "/elsewhere", scratch + "/versions/whole"]]:
		DirAccess.make_dir_recursive_absolute(str(linked[1]).get_base_dir())
		_link(str(linked[1]), str(linked[2]))
		(app.installs as Installs).now = {"dir": linked[3], "version": "0.3.4", "managed": true}
		var why := addons.uninstall("comet")
		check("%s is a link: refused in words" % linked[0], why.contains("link to another folder"), why)
		check("%s: nothing is gone" % linked[0], FileAccess.file_exists(real + "/comet_1.0.0.zip") and FileAccess.file_exists(dir + "/comet_1.1.0.zip"))
		DirAccess.remove_absolute(str(linked[1]))  # the link alone
	(app.installs as Installs).now = now

	same("uninstalled", addons.uninstall("comet"), "")
	check("no copy is left of the version in use or the player's", addons.item("comet").is_empty() and not FileAccess.file_exists(own + "/comet_1.0.0.zip") \
		and not FileAccess.file_exists(dir + "/comet_1.1.0.zip"))
	check("another version keeps its own", FileAccess.file_exists(older + "/comet_0.9.0.zip"))
	check("it is switched off, should a copy turn up again", zenith.get_value("addons", "comet") == false)
	check("its settings and files stay", zenith.get_value("addon_comet", "tail") == 7 and FileAccess.file_exists(Paths.zenith_user_dir().path_join("addons-data/comet/kept.json")))
	same("written down for the next update", addons.uninstalled(), ["comet"])

	addon_zip(scratch + "/site/files/comet_1.2.0.zip", "comet", "1.2.0")
	var e := entry("comet", [version_of("files/comet_1.2.0.zip", "1.2.0")])
	same("Install brings it back", await addons.install(offer(e, version_of("files/comet_1.2.0.zip", "1.2.0"))), "")
	same("switched off, and no longer left out", [str(addons.item("comet")["version"]), bool(addons.item("comet")["on"]), addons.uninstalled()], ["1.2.0", false, []])

	addon_zip(dir + "/mine_1.0.0.zip", "mine", "1.0.0")
	addons.set_on("mine", true)
	same("one of the player's own", addons.uninstall("mine"), "")
	check("its switch is forgotten and nothing is left out later", not zenith.has_value("addons", "mine") and addons.uninstalled().is_empty(), [zenith.get_value("addons", "mine"), addons.uninstalled()])
	var look := "cell-shaded-shaders"
	var listed: Dictionary = catalog._data
	addon_zip(scratch + "/site/files/cell_0.1.0.zip", look, "0.1.0")
	catalog._data = {"addons": [entry(look, [version_of("files/cell_0.1.0.zip", "0.1.0")], "addon", {"name": "Cell Shaded shaders", "team": true})], "packs": []}
	zenith.set_value("graphics", "look", look + "/ink")
	var offered := func() -> Array:
		page.call("_fill")
		return page.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
			return str(b.get_meta("focus_key", "")) == look + "/offer" and not b.is_queued_for_deletion()).map(func(b: Button) -> String: return b.text)
	same("the look in use isn't there: offered by name", offered.call(), ["Install Cell Shaded shaders"])
	zenith.set_value("addons", look, false)
	same("not one that is switched off", offered.call(), [])
	zenith.reset_value("addons", look)
	addon_zip(dir + "/%s_0.1.0.zip" % look, look, "0.1.0")
	same("not one that is there", offered.call(), [])
	same("uninstalled", addons.uninstall(look), "")
	same("and not offered again", offered.call(), [])
	zenith.set_value("graphics", "look", "factorio")
	zenith.reset_value("addons", look)
	same("nor without its look in use", offered.call(), [])
	catalog._data = listed
	check("one that isn't there is said", addons.uninstall("mine") != "")
	for id: String in ["comet", "orbit"]:
		addons.uninstall(id)
	app.config.call("set_value", "addons", "uninstalled", [])
	(app.installs as Installs).others = []
	stand.queue_free()
	await process_frame


func _pack_order() -> void:
	var dir := scratch + "/versions/0.3.3/models"
	zip(dir + "/Zenith.zip", {"pack.json": '{"name": "Zenith"}', "a.glb": "x"})
	zip(dir + "/Cozy.zip", {"pack.json": '{"name": "Cozy", "look": "cozy"}', "tiles/grass-1.png": "x"})
	text(dir + "/mine/items/iron-plate.glb", "x")
	text(dir + "/mine/pack.json", '{"license": "CC0-1.0"}')
	text(dir + "/empty/readme.txt", "x")
	same("the packs without a saved order", ids(packs.list()), ["zip:Cozy.zip", "dir:mine", "zip:Zenith.zip", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio"])
	same("a licence in either spelling is read", packs.list()[1]["licence"], "CC0-1.0")
	same("Cozy is off, as Zenith has it", packs.list().map(func(p: Dictionary) -> bool: return bool(p["on"])), [false, true, true, true, true, true, true])
	same("a pack switched off", packs.set_on("builtin:wube3dp", false), "")
	var off: Array = zenith.get_value("model_packs", "off")
	check("the packs Zenith has off by itself stay off", off.has("zip:Cozy.zip") and off.has("zip:GrimIndustrial.zip") and off.has("builtin:wube3dp"), off)
	same("switched on again", [packs.set_on("builtin:wube3dp", true), packs.list().all(func(p: Dictionary) -> bool: return bool(p["on"]) or str(p["id"]) == "zip:Cozy.zip")], ["", true])
	var order := ["zip:Zenith.zip", "builtin:placeholders", "zip:Cozy.zip", "dir:mine", "builtin:fue5", "builtin:wube3dp", "builtin:factorio"]
	same("an order is saved", [packs.set_order(order), zenith.get_value("model_packs", "order"), ids(packs.list())], ["", order, order])
	text(dir + "/loose.glb", "x")
	same("a new pack goes on top", ids(packs.list()), ["loose"] + order)
	zenith.set_value("model_packs", "order", ["zip:Default.zip", "zip:gone.zip", "builtin:fue5"])
	same("old and missing ids are read as Zenith does", ids(packs.list()), ["zip:Cozy.zip", "loose", "dir:mine", "zip:Zenith.zip", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio"])
	check("a pack that came with Zenith isn't removed", packs.remove("zip:Zenith.zip") != "")
	var source := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path().path_join(CLIENT_SETTINGS)
	if FileAccess.file_exists(source):
		check("the packs off by default are the client's", FileAccess.get_file_as_string(source).contains("const DEFAULT_OFF_PACKS := " + JSON.stringify(Packs.DEFAULT_OFF)
			.replace(",", ", ")), Packs.DEFAULT_OFF)
		check("the order without a saved one is the client's", FileAccess.get_file_as_string(source).contains("const DEFAULT_PACK_ORDER := " + JSON.stringify(Packs.DEFAULT_ORDER)
			.replace(",", ", ")), Packs.DEFAULT_ORDER)


## The page's "Mods" row: the packs with "for_mods", closed at first; folding never changes the order, and Up and Down
## step over a closed row, moving only the pack pressed.
func _mods_row() -> void:
	var used := ["a", "m1", "x", "m2", "b"]
	var mods := ["m1", "m2"]
	same("down past the closed row", Packs.step_past_mods(used, mods, "a", 1), ["m1", "a", "x", "m2", "b"])
	same("up past it", Packs.step_past_mods(used, mods, "x", -1), ["a", "x", "m1", "m2", "b"])
	same("up under it", Packs.step_past_mods(used, mods, "b", -1), ["a", "m1", "b", "x", "m2"])
	var dir := scratch + "/versions/0.3.3/models"
	text(dir + "/ducts/a.glb", "x")
	text(dir + "/ducts/pack.json", '{"name": "Ducts", "for_mods": ["FluidMustFlow"]}')
	var page: Control = (load("res://scripts/pages/packs.gd") as GDScript).new()
	var stand := PageApp.new(app)
	root.add_child(stand)
	page.set("app", stand)
	stand.add_child(page)
	page.call("build")
	var cards := func() -> Array:
		page.call("_fill")
		return (page.get("_list") as Control).get_children().filter(func(c: Node) -> bool:
			return str(c.get_meta("pack", "")) == "dir:ducts")
	var heads := func() -> Array:
		return (page.get("_list") as Control).find_children("*", "Button", false, false).map(func(b: Button) -> String: return b.text.substr(2))
	var order := ids(packs.list())
	same("closed at first", [cards.call().size(), heads.call()], [0, ["Mods (1)"]])
	page.get("_mods_open")["used"] = true
	same("opened", cards.call().size(), 1)
	same("the order is as it was", ids(packs.list()), order)
	stand.queue_free()
	DirAccess.remove_absolute(dir + "/ducts/a.glb")
	DirAccess.remove_absolute(dir + "/ducts/pack.json")
	DirAccess.remove_absolute(dir + "/ducts")


## Add-ons with a model pack (Zenith 0.3.4): what is read of them, their pack's place, and the page.
func _model_addons() -> void:
	var dir := Paths.user_addons_dir()
	var now: Dictionary = (app.installs as Installs).now
	var before: Dictionary = {"order": zenith.get_value("model_packs", "order"), "off": zenith.get_value("model_packs", "off")}
	var only := {"entry": null, "model_pack": "models/", "recommends_for": ["cargo-ships", 7, " ", "KS_Power"], "api": 1.91}
	addon_zip(dir + "/ships_1.0.0.zip", "ships", "1.0.0", only, {"ships/models/boat.glb": "x", "ships/models/pack.json": '{"name": "Ships", "homepage": "https://example.com/ships", "license": "GPL-3.0"}'})
	addon_zip(dir + "/both_1.0.0.zip", "both", "1.0.0", {"model_pack": "art"}, {"both/art/car.glb": "x"})
	text(dir + "/rail/addon.json", JSON.stringify({"id": "rail", "name": "Rail", "version": "1.0.0", "api": 1, "model_pack": "models"}))
	text(dir + "/rail/models/wagon.glb", "x")
	addon_zip(dir + "/gone_1.0.0.zip", "gone", "1.0.0", {"entry": "", "model_pack": "models"})
	addon_zip(dir + "/out_1.0.0.zip", "out", "1.0.0", {"entry": "", "model_pack": "../models"})
	check("a Zenith from before them says so", str(addons.item("ships")["problem"]).contains("0.3.4"), addons.item("ships")["problem"])
	same("one with a program as well still works there", addons.item("both")["problem"], "")
	addons.set_on("both", true)
	check("without its models", packs.list().all(func(p: Dictionary) -> bool: return str(p["kind"]) != "addon"))
	now["version"] = "0.3.4"
	var m := addons.item("ships")
	same("one with models only", [m["problem"], m["models_only"], m["model_pack"], m["for_mods"], addons.item("both")["models_only"]], ["", true, "models", ["cargo-ships", "KS_Power"], false])
	check("a folder that isn't there, or outside, is a problem", str(addons.item("gone")["problem"]).contains("missing") and str(addons.item("out")["problem"]).contains("inside"),
		[addons.item("gone")["problem"], addons.item("out")["problem"]])
	zenith.set_value("model_packs", "order", ["zip:Zenith.zip", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio"])
	var usual := ["zip:Cozy.zip", "loose", "dir:mine", "zip:Zenith.zip", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders"]
	same("an add-on's pack is there while it is on, over Factorio's pictures", ids(packs.list()), usual + ["addon:both", "builtin:factorio"])
	addons.set_on("ships", true)
	addons.set_on("rail", true)
	same("several by their ids", ids(packs.list()), usual + ["addon:both", "addon:rail", "addon:ships", "builtin:factorio"])
	var p: Dictionary = packs.list().filter(func(q: Dictionary) -> bool: return str(q["id"]) == "addon:ships")[0]
	same("what its pack.json says", [p["name"], p["homepage"], p["licence"], p["addon"], p["removable"], p["on"]], ["Ships", "https://example.com/ships", "GPL-3.0", "Ships", false, true])
	check("it isn't removed as a pack", packs.remove("addon:ships") != "")
	var order := ["addon:ships", "zip:Zenith.zip", "addon:both", "addon:rail"] + usual.filter(func(id: String) -> bool: return id != "zip:Zenith.zip") + ["builtin:factorio"]
	same("it moves as any pack", [packs.set_order(order), ids(packs.list())], ["", order])
	packs.set_on("addon:both", false)
	addons.set_on("both", false)
	addons.set_on("ships", false)
	var rest := order.filter(func(id: String) -> bool: return not id in ["addon:both", "addon:ships"])
	same("gone while its add-on is off", ids(packs.list()), rest)
	rest.reverse()
	packs.set_order(rest)
	packs.set_on("builtin:fue5", false)
	var saved: Array = zenith.get_value("model_packs", "order")
	same("its place is kept meanwhile, after what was before it", [saved[0], saved[saved.find("addon:both") - 1], saved.size()], ["addon:ships", "zip:Zenith.zip", order.size()])
	check("and its switch", (zenith.get_value("model_packs", "off") as Array).has("addon:both"))
	addon_zip(dir + "/lost_1.0.0.zip", "lost", "1.0.0", {"entry": "", "model_pack": "m", "dependencies": ["nowhere"]}, {"lost/m/a.glb": "x"})
	addons.set_on("lost", true)
	check("one that can't start gives no models", not ids(packs.list()).has("addon:lost"))
	addons.set_on("ships", true)
	await _model_addon_rows()
	await _mods_tab()
	for id in ["ships", "both", "rail", "gone", "out", "lost"]:
		addons.uninstall(id)
	now["version"] = "0.3.3"
	for key: String in before:
		zenith.set_value("model_packs", key, before[key])


## The Add-ons page: models to view, no Settings button, and no question about a program there isn't.
func _model_addon_rows() -> void:
	root.theme = (load("res://scripts/ui/ui.gd") as GDScript).call("theme")  # makes the fonts the pages use
	var page: Control = (load("res://scripts/pages/addons.gd") as GDScript).new()
	var rows := {}
	page.set("app", PageApp.new(app))
	root.add_child(page.get("app") as Node)
	(page.get("app") as Node).add_child(page)
	page.call("build")
	await addons.settings().update(page)
	for id: String in ["ships", "both", "rail"]:
		var row: Control = page.call("_row", addons.item(id))
		var words := ""
		for n in row.find_children("*", "Label", true, false):
			words += (n as Label).text + "\n"
		rows[id] = [row.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text != "").map(func(b: Button) -> String: return b.text), words]
		var buttons := row.get_child(0).get_child(-1) as HBoxContainer
		check("they stand close together", buttons != null and buttons.get_theme_constant("separation") == 6, buttons)
		row.free()
	same("the buttons of one with models only", [rows["ships"][0], rows["rail"][0], rows["both"][0]], [["View models", "Uninstall"], ["View models", "Uninstall"], ["Uninstall"]])
	check("it says what it is for", str(rows["ships"][1]).contains("Made for the Factorio mods cargo-ships, KS_Power.") and str(rows["ships"][1]).contains("3D models"), rows["ships"][1])
	check("and nothing about settings", not str(rows["ships"][1]).contains("settings") and str(rows["both"][1]).contains("settings"), [rows["ships"][1], rows["both"][1]])
	var stand: PageApp = page.get("app")
	page.call("_on_switch", addons.item("ships"), true)
	same("no question at the switch of one with models only", stand.asked, 0)
	page.call("_on_switch", addons.item("both"), true)
	same("but at one with a program", stand.asked, 1)
	stand.queue_free()
	await process_frame


## The Model packs page's Mods tab: each mod's name, author and page, the mark, and what can be done with its models.
func _mods_tab() -> void:
	var before: Dictionary = catalog._data
	var mod := {"mod": "Flare Stack", "title": "Flare Stack", "author": "GotLag", "licence": "MIT"}
	var second := {"mod": "KS_Power", "title": "KS Power", "author": "Klonan", "licence": "GNU GPLv3"}
	var made := entry("ships", [version_of("files/good_1.0.0.zip", "1.0.0")], "pack")
	made.merge({"name": "Ships (placeholder)", "made_for": [mod, second]}, true)
	var waits := entry("waits", [], "pack")
	waits.merge({"name": "Waits (placeholder)", "made_for": [second]}, true)
	made["team"] = true
	waits["team"] = true
	var bad: Array = []
	for wrong: Dictionary in [{"made_for": [{"mod": "x", "title": "X", "licence": "MIT"}]}, {"versions": null}, {"versions": "1"}, {"team": false}, {"team": "yes"}, {"made_for": []},
			{"zenith_min": "soon"}, {"zenith_min": 0.4}]:
		var e := waits.duplicate()
		e.merge(wrong, true)
		e["id"] = "bad-%d" % bad.size()
		bad.append(e)
	var addon := waits.duplicate()
	addon["kind"] = "addon"
	var usual := version_of("files/good_1.0.0.zip", "1.0.0")
	catalog._data = Catalog._clean({"schema": 1, "serial": 1, "addons": [addon, entry("no-version", []), entry("usual", [usual])], "packs": [made, waits] + bad + [entry("others", [usual], "pack")]})
	same("one without the mod's author, without versions, not the team's or not a pack is left out", [ids(catalog.entries("addon")), ids(catalog.entries("pack"))], [["usual"], ["ships", "waits", "others"]])
	var file := packs.folder().path_join("ships.zip")
	zip(file, {"ships/pack.json": JSON.stringify({"id": "ships", "name": "Ships (placeholder)", "version": "1.0.0"}), "ships/boat.glb": "model"})
	var stand := PageApp.new(app)
	root.add_child(stand)
	var shelves := {}
	for kind: String in ["mod", "pack", "addon"]:
		var shelf: Control = (load("res://scripts/ui/shelf.gd") as GDScript).new()
		stand.add_child(shelf)
		shelf.call("start", stand, kind, addons if kind == "addon" else packs)
		shelf.call("fill")
		shelves[kind] = shelf
	for kind: String in shelves:
		for card: Node in shelves[kind].get("_grid").get_children():
			var whole := card.get_child(0) as Button
			check("the whole of every card opens it", whole != null and whole.accessibility_name.ends_with(", details") and whole.focus_mode == Control.FOCUS_ALL, card.get_child(0))
	var words := _words(shelves["mod"])
	check("each names its mod and the author", words.contains("Flare Stack\nby GotLag") and words.contains("KS Power\nby Klonan"), words)
	same("each is marked as unofficial", words.count("Unofficial placeholder, not made or endorsed by the mod's author."), 2)
	check("a second author is named too", words.contains("GotLag\nand\nKS Power\nby Klonan"), words)
	check("one that isn't out has no Install", words.contains("Not released yet.") and not words.contains("Install\n"), words)
	check("they are among neither the community's packs nor its add-ons", _words(shelves["addon"]).contains("Usual") and _words(shelves["pack"]).contains("Others") and not (_words(shelves["addon"]) + _words(shelves["pack"])).contains("Ships"), [_words(shelves["addon"]), _words(shelves["pack"])])
	var find: LineEdit = shelves["mod"].get("_find")
	find.text = "gotlag"
	shelves["mod"].call("fill")
	check("the search finds a mod's author", _words(shelves["mod"]).contains("Flare Stack") and not _words(shelves["mod"]).contains("Waits"))
	shelves["mod"].call("show_entry", "ships")
	words = _words(shelves["mod"].get("_detail"))
	check("in full: every mod with its licence, and the models to view", words.contains("GotLag\n· MIT") and words.contains("Klonan\n· GNU GPLv3") and words.contains("View models") and words.contains("Unofficial placeholder"), words)
	var on: CheckButton = shelves["mod"].get("_detail").find_children("*", "CheckButton", true, false)[0]
	on.button_pressed = false
	on.grab_focus()
	check("its switch is the pack's", not bool(packs.item("ships")["on"]))
	await process_frame
	await process_frame
	var has := root.gui_get_focus_owner()
	check("and keeps the keyboard, not the hidden card's", has is CheckButton and (shelves["mod"].get("_detail") as Node).is_ancestor_of(has), has)
	shelves["mod"].call("show_entry", "waits")
	words = _words(shelves["mod"].get("_detail"))
	check("one that isn't out in full", words.contains("Not released yet.") and not words.contains("Versions"), words)
	_your_mods(shelves["mod"])
	for kind: String in shelves:
		(shelves[kind] as Node).free()
	packs.set_on("zip:ships.zip", true)
	DirAccess.remove_absolute(file)
	await _official_tab(stand, made)

	var page: Control = (load("res://scripts/pages/packs.gd") as GDScript).new()
	page.set("app", stand)
	stand.add_child(page)
	page.call("build")
	page.call("shown", {})
	var open := func() -> Array: return ["_installed", "_shelf", "_mods"].map(func(n: String) -> bool: return page.get(n) != null and (page.get(n) as Control).visible)
	same("the page opens on the installed packs, without the mods' list", [open.call(), page.get("_mods")], [[true, false, false], null])
	page.call("shown", {"tab": "mods", "entry": "waits"})
	same("a mod's models by address", [open.call(), page.get("_mods").get("_open")], [[false, false, true], "waits"])
	for i in [2, 1, 0]:
		page.call("open_tab", i)
		page.set("_viewer", Control.new())
		(page.get("_tabs") as Control).visible = false
		page.call("close_viewer")
		same("the viewer closes to the tab it was opened from", [open.call(), (page.get("_tabs") as Control).visible], [[i == 0, i == 1, i == 2], true])
	var pictures: Object = page.get("_pictures")  # they are looked for on a worker: not taken away under it
	var until := Time.get_ticks_msec() + 5000
	await process_frame
	while bool(pictures.get("busy")) and Time.get_ticks_msec() < until:
		await process_frame
	check("the packs' pictures were looked for", not bool(pictures.get("busy")))
	stand.queue_free()
	catalog._data = before
	await process_frame


## The team's own add-ons have a tab, and the community's says that it is in progress until somebody else's is in it.
class ModFolder extends RefCounted:
	var dir := ""

	func write_dirs() -> Array[String]:
		return [dir + " that isn't there", dir]


## The models for mods the player's Factorio has: first, marked, and alone with the button.
func _your_mods(shelf: Control) -> void:
	var factorio := ModFolder.new()
	factorio.dir = OS.get_temp_dir().replace("\\", "/").path_join("zenith-mods-%d" % OS.get_process_id())
	var mods := factorio.dir.path_join("mods")
	for folder: String in ["my_tools_2.0.1", "Unpacked", "no mod"]:
		DirAccess.make_dir_recursive_absolute(mods.path_join(folder))
	for file: String in ["KS_Power_1.2.3.zip", "mod-list.json", "holiday.zip", "my_tools_2.0.1/info.json", "Unpacked/info.json"]:
		text(mods.path_join(file), "{}")
	var names: Dictionary = GameMods.names(factorio)
	var found := names.keys()
	found.sort()
	same("the mods Factorio has, by the names of their files", found, ["KS_Power", "Unpacked", "my_tools"])
	same("none without a Factorio", GameMods.names(null), {})
	shelf.call("close_entry")
	(shelf.get("_find") as LineEdit).text = ""
	var shown := func() -> Array:
		shelf.call("fill")
		return (shelf.get("_grid") as Node).get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion()).map(func(c: Node) -> String:
			return "Ships" if _words(c).contains("Ships") else "Waits")
	shelf.set("_yours", {"Flare Stack": true})
	same("yours come first", shown.call(), ["Ships", "Waits"])
	check("and are marked", _words(shelf).count("In your Factorio") == 1, _words(shelf))
	var mine: Button = shelf.get("_mine")
	mine.set_pressed_no_signal(true)
	same("the button shows only those", shown.call(), ["Ships"])
	shelf.set("_yours", {"KS_Power": true})
	same("also by the second mod they are for", shown.call(), ["Ships", "Waits"])
	shelf.set("_yours", {})
	same("without any there is none", shown.call(), [])
	check("and that is said", _words(shelf).contains("None of these mods is in your Factorio."))
	shelf.call("_on_clear")
	check("Show everything lets the button go", not mine.button_pressed and shown.call().size() == 2)
	for file: String in ["KS_Power_1.2.3.zip", "mod-list.json", "holiday.zip", "my_tools_2.0.1/info.json", "Unpacked/info.json", "my_tools_2.0.1", "Unpacked", "no mod", ""]:
		DirAccess.remove_absolute(mods.path_join(file).trim_suffix("/"))
	DirAccess.remove_absolute(factorio.dir)


func _official_tab(stand: Control, mods: Dictionary) -> void:
	var before: Dictionary = catalog._data
	var ours := entry("ours", [version_of("files/good_1.0.0.zip", "1.0.0")])
	ours.merge({"name": "Our weather", "team": true}, true)
	var theirs := entry("theirs", [version_of("files/good_1.0.0.zip", "1.0.0")])
	theirs["name"] = "Their weather"
	catalog._data = {"addons": [ours], "packs": [mods]}
	var page: Control = (load("res://scripts/pages/addons.gd") as GDScript).new()
	page.set("app", stand)
	stand.add_child(page)
	page.call("build")
	page.call("shown", {})
	await process_frame
	await process_frame
	var tabs := func() -> Array: return (page.get("_tabs") as Control).get_children().map(func(b: Button) -> String: return b.text)
	var open := func() -> Array: return ["_installed", "_official", "_shelf"].map(func(n: String) -> bool: return (page.get(n) as Control).visible)
	same("three tabs, and the last says it is in progress", tabs.call(), ["Installed", "Official", "Community (WIP)"])
	page.call("open_tab", 1)
	await process_frame
	var words := _words(page.get("_official"))
	check("the team's are under Official, without the mods' models", words.contains("Our weather") and not words.contains("Ships") and open.call() == [false, true, false], [words, open.call()])
	page.call("open_tab", 2)
	await process_frame
	words = _words(page.get("_shelf"))
	check("Community has none of them, and says what it will be", not words.contains("Our weather") and words.contains("still a work in progress") and words.contains("under Official") and not words.contains("came with the launcher") and open.call() == [false, false, true], words)
	catalog._data = {"addons": [ours, theirs], "packs": [mods]}
	page.call("refresh")
	page.get("_shelf").call("refresh")
	await process_frame
	await process_frame
	words = _words(page.get("_shelf"))
	check("until there is one by somebody else", (tabs.call() as Array)[2] == "Community" and words.contains("Their weather") and not words.contains("work in progress"), [tabs.call(), words])
	for c: Array in [["ours", [false, true, false]], ["theirs", [false, false, true]]]:
		page.call("shown", {"entry": c[0]})
		same("%s opens under its own tab" % c[0], [open.call(), page.get("_official" if c[0] == "ours" else "_shelf").get("_open")], [c[1], c[0]])
	page.free()
	var packs: Control = (load("res://scripts/pages/packs.gd") as GDScript).new()
	packs.set("app", stand)
	stand.add_child(packs)
	packs.call("build")
	packs.call("shown", {})
	await process_frame
	await process_frame
	same("the packs' tab says so too", ((packs.get("_tabs") as Control).get_child(1) as Button).text, "Community (WIP)")
	packs.free()
	var shelf := load("res://scripts/ui/shelf.gd") as GDScript
	same("only a true \"team\" is ours", [true, false, null, "yes", 1, []].map(func(v: Variant) -> String: return shelf.call("kind_of", {"kind": "addon", "team": v})), ["official", "addon", "addon", "addon", "addon", "addon"])
	catalog._data = before


func _words(of: Node) -> String:
	var out := ""
	for n in of.find_children("*", "Control", true, false):
		if (n is Label or n is Button or n is LinkButton) and (n as Control).visible and str(n.get("text")) != "":
			out += str(n.get("text")) + "\n"
	return out


## Cozy and Grim Industrial don't come with Zenith from 0.3.4: the list the launcher came with has them under Official
## with Install, and with the download's address out of reach, Install says so and leaves nothing behind.
func _looks_to_install() -> void:
	root.theme = (load("res://scripts/ui/ui.gd") as GDScript).call("theme")  # the pages' fonts
	var page: Control = (load("res://scripts/pages/addons.gd") as GDScript).new()
	var stand := PageApp.new(app)
	root.add_child(stand)
	page.set("app", stand)
	stand.add_child(page)
	page.call("build")
	page.call("shown", {})
	page.call("open_tab", 1)
	await process_frame
	await process_frame
	for id: String in ["cozy-shaders", "grim-industrial"]:
		var e: Dictionary = catalog.entry("addon", id)
		check("%s is in the list the launcher came with, and not installed" % id,
			not e.is_empty() and not (e.get("latest", {}) as Dictionary).is_empty() and addons.item(id).is_empty())
		var official: Control = page.get("_official")
		var button: Array = official.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
			return str(b.get_meta("focus_key", "")) == id + "/install")
		check("%s: Official has it with Install" % id, button.size() == 1 and (button[0] as Button).text == "Install"
			and _words(official).contains(str(e.get("name", "?"))), _words(official).left(600))
	# An address that hasn't the file (no network at all takes the download's retries, over a minute: not here).
	var cozy: Dictionary = catalog.entry("addon", "cozy-shaders")
	var away: Dictionary = (cozy.get("latest", {}) as Dictionary).duplicate()
	away["url"] = site.url("files/not-there.zip")
	var why: String = await addons.install(offer(cozy, away))
	check("a download that fails: Install says it didn't finish", why.begins_with(Content.NOT_FETCHED), why)
	check("and nothing is installed", addons.item("cozy-shaders").is_empty())
	site.asked.clear()  # the checks after this count their own requests
	stand.queue_free()
	await process_frame


## A pack paired with an add-on's look (pack.json "look") is on the Model packs page only while that add-on is on, as
## Zenith lists it: one left in the models folder by 0.3.3 too. Its place and switch stay saved.
func _look_packs() -> void:
	var dir := scratch + "/versions/0.3.3/models"  # (the version in use says 0.3.4 by now)
	var now: Dictionary = (app.installs as Installs).now
	var id := "zip:GrimIndustrial.zip"
	zip(dir + "/GrimIndustrial.zip", {"pack.json": '{"name": "GrimIndustrial", "look": "grim-industrial/grim-static"}', "a.glb": "x"})
	zip(dir + "/Own.zip", {"pack.json": '{"name": "Own"}', "a.glb": "x"})
	var was := str(now.get("version", ""))
	now["version"] = "0.3.4"
	check("not listed without its add-on", not ids(packs.list()).has(id), ids(packs.list()))
	check("a player's own pack stays", ids(packs.list()).has("zip:Own.zip"))
	now["version"] = "0.3.3"
	check("with a Zenith before 0.3.4 neither", not ids(packs.list()).has(id))
	same("where it is can be said", packs.waiting(), ["GrimIndustrial"])
	now["version"] = "0.3.4"
	var addon := Paths.user_addons_dir() + "/grim-industrial_1.0.0.zip"
	addon_zip(addon, "grim-industrial", "1.0.0")
	check("nor while the add-on is off", not ids(packs.list()).has(id))
	addons.set_on("grim-industrial", true)
	check("listed once it is on", ids(packs.list()).has(id), ids(packs.list()))
	var order: Array = ids(packs.list())
	order.erase(id)
	order.insert(2, id)
	same("placed", packs.set_order(order), "")
	packs.set_on(id, false)
	addons.set_on("grim-industrial", false)
	check("off again: gone", not ids(packs.list()).has(id))
	var rest: Array = ids(packs.list())
	rest.reverse()
	same("the others moved meanwhile", packs.set_order(rest), "")
	packs.set_on("builtin:fue5", false)
	var saved: Array = zenith.get_value("model_packs", "order")
	check("its place and switch are kept", saved.has(id) and saved[saved.find(id) - 1] == order[1]
		and (zenith.get_value("model_packs", "off") as Array).has(id), [saved, zenith.get_value("model_packs", "off")])
	packs.set_on("builtin:fue5", true)
	addons.set_on("grim-industrial", true)
	var back: Array = packs.list().filter(func(p: Dictionary) -> bool: return str(p["id"]) == id)
	check("back as it was: off", back.size() == 1 and not bool(back[0]["on"]))
	addons.uninstall("grim-industrial")
	check("and gone with the add-on removed", not ids(packs.list()).has(id))
	DirAccess.remove_absolute(dir + "/GrimIndustrial.zip")
	DirAccess.remove_absolute(dir + "/Own.zip")
	now["version"] = was


func _pack_installs() -> void:
	var dir := scratch + "/versions/0.3.3/models"
	var e := entry("rusty", [], "pack")
	zip(scratch + "/site/files/rusty-1.zip", {"pack.json": '{"name": "Rusty", "version": "1.0.0"}', "pipe.glb": "model"})
	same("a pack installs", await packs.install(offer(e, version_of("files/rusty-1.zip", "1.0.0"))), "")
	check("it is on, above every saved pack", bool(packs.item("rusty")["on"]) and ids(packs.list()).find("zip:rusty.zip") < ids(packs.list()).find("zip:Zenith.zip"))
	var order := ids(packs.list())
	order.erase("zip:rusty.zip")
	order.insert(3, "zip:rusty.zip")
	packs.set_order(order)
	packs.set_on("zip:rusty.zip", false)
	zip(scratch + "/site/files/rusty-2.zip", {"pack.json": '{"name": "Rusty", "version": "2.0.0"}', "pipe.glb": "model 2"})
	same("an update installs", await packs.install(offer(e, version_of("files/rusty-2.zip", "2.0.0"))), "")
	same("and keeps its place and switch", [str(packs.item("rusty")["version"]), ids(packs.list()).find("zip:rusty.zip"), bool(packs.item("rusty")["on"])], ["2.0.0", 3, false])

	DirAccess.make_dir_recursive_absolute(dir + "/rusty.zip.part/x")
	zip(scratch + "/site/files/rusty-3.zip", {"pack.json": '{"name": "Rusty", "version": "3.0.0"}', "pipe.glb": "model 3"})
	check("an update that can't be written is said", await packs.install(offer(e, version_of("files/rusty-3.zip", "3.0.0"))) != "")
	same("and the pack that was there still works", [str(packs.item("rusty")["version"]), str(packs.item("rusty")["problem"])], ["2.0.0", ""])
	DirAccess.remove_absolute(dir + "/rusty.zip.part/x")
	DirAccess.remove_absolute(dir + "/rusty.zip.part")

	var picture := Crypto.new().generate_random_bytes(5000)
	write(scratch + "/factorio/data/base/graphics/icons/pipe.png", picture)
	text(scratch + "/factorio/data/base/info.json", "{}")
	(app.factorio as Factorio).data = scratch + "/factorio/data"
	zip(scratch + "/site/files/thief.zip", {"pack.json": '{"version": "1.0.0"}', "pipe.glb": "model", "pictures/renamed.png": picture})
	var why: String = await packs.install(offer(entry("thief", [], "pack"), version_of("files/thief.zip", "1.0.0")))
	check("a pack with a copy of Factorio's file: refused", why.contains("Factorio's own files") and not FileAccess.file_exists(dir + "/thief.zip"), why)
	check("a pack with a name Zenith uses: refused", await packs.install(offer(entry("zenith", [], "pack"), version_of("files/rusty-2.zip", "2.0.0"))) != "")
	check("a pack of another version: refused", (await packs.install(offer(e, version_of("files/rusty-1.zip", "3.0.0")))).contains("3.0.0"))
	var was: Dictionary = (app.installs as Installs).now
	var gone := scratch + "/versions/gone"
	DirAccess.make_dir_recursive_absolute(gone)
	(app.installs as Installs).now = {"dir": gone, "version": "0.3.4", "exe": "", "channel": "public", "managed": true}
	var said: Array = []
	var start := func() -> void: said.append(await packs.install(offer(e, version_of("files/rusty-2.zip", "2.0.0"))))
	start.call()
	DirAccess.remove_absolute(gone)  # the version is removed while the pack is downloaded
	while said.is_empty():
		await process_frame
	check("a pack for a version removed meanwhile: said, and no folder is made again", str(said[0]).contains("removed") and not DirAccess.dir_exists_absolute(gone), said[0])
	(app.installs as Installs).now = was
	same("removed", packs.remove("zip:rusty.zip"), "")
	check("its place and switch are forgotten", not (zenith.get_value("model_packs", "off") as Array).has("zip:rusty.zip") \
		and not (zenith.get_value("model_packs", "order") as Array).has("zip:rusty.zip") and not FileAccess.file_exists(dir + "/rusty.zip"))
	(app.installs as Installs).now = {}
	check("without Zenith: says to install it", (await packs.install(offer(e, version_of("files/rusty-1.zip", "1.0.0")))).contains("Install Zenith first") and packs.list().is_empty())
	same("without Zenith the newest version is shown", str(catalog.entry("addon", "fits")["latest"]["version"]), "3.0")
