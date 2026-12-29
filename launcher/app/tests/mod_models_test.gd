extends "res://tests/community_test.gd"
## The models for Factorio's mods from their repository's releases (scripts/core/mod_models.gd, catalog.gd, addons.gd) and
## the Model packs page's Mods tab, against a pretended GitHub in this process. Started as community_test.gd is. With
## --dist=<folder> it installs every zip in there too: what the repository's build.py made for a release.

const ModModels := preload("res://scripts/core/mod_models.gd")

const SAYS := "Not released yet."


## A player who says yes to every question, and what the launcher told them.
class Player extends PageApp:
	var told: Array[String] = []

	func confirm(title: String, question: String, yes: String, _kind := "") -> bool:
		asked += 1
		said = "%s | %s | %s" % [title, question, yes]
		return true

	func toast(text: String, kind := "") -> void:
		told.append("%s: %s" % [kind, text])

	func busy(_what: String) -> Callable:
		return func() -> void: pass


var player: Player
var shelf: Control


func _run() -> void:
	Content.trash_to = scratch + "/bin"
	_make_app()
	var crypto := Crypto.new()
	key = crypto.generate_rsa(2048)
	key.save(scratch + "/catalog_key.pub", true)
	catalog.shipped_file = scratch + "/shipped.json"
	text(catalog.shipped_file, JSON.stringify(list_of(5, [_made_for("ships-models", "Ships"), _made_for("drones-models", "Drones")])))
	catalog.load_kept()
	var models := catalog.mod_models
	models._known = false
	models.url = site.url("api/releases")
	models.page = site.url("mods/releases/")
	_reading()
	root.theme = (load("res://scripts/ui/ui.gd") as GDScript).call("theme")
	player = Player.new(app)
	root.add_child(player)
	shelf = (load("res://scripts/ui/shelf.gd") as GDScript).new()
	player.add_child(shelf)
	shelf.call("start", player, "mod", addons)
	await _nothing_out()
	await _first_release()
	await _by_itself()
	await _update()
	await _more_copies()
	_only_the_repository()
	await _new_pack()
	await _taken_out()
	await _refused()
	await _real(Args.value("--dist="))
	await _no_connection()
	await _at_the_limit()
	player.queue_free()
	await process_frame
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


# --- making things ---------------------------------------------------------------------------------------------------

func _made_for(id: String, title: String) -> Dictionary:
	return entry(id, [], "addon", {"name": title + " Models (placeholder)", "team": true,
		"made_for": [{"mod": title, "title": title, "author": "Klonan", "licence": "MIT"}]})


## A pack's zip as the repository's build.py makes it, at a release's address, and what GitHub says of it.
func _asset(tag: String, id: String, version: String, more := {}, manifest := {}, name := "") -> Dictionary:
	var file := name if name != "" else "%s_%s.zip" % [id, version]
	var path := "mods/releases/download/%s/%s" % [tag, file]
	var m := {"id": id, "name": id.capitalize(), "version": version, "api": 1.91, "author": "unjustodin", "model_pack": "models", "recommends_for": ["Ships"]}
	m.merge(manifest, true)
	var files := {id + "/addon.json": JSON.stringify(m), id + "/LICENSE": "GPL", id + "/README.md": "x", id + "/models/pack.json": "{}", id + "/models/boat.glb": "glTF " + version}
	files.merge(more, true)
	zip(scratch + "/site/" + path, files)
	return {"name": file, "size": FileAccess.get_size(scratch + "/site/" + path), "state": "uploaded",
		"digest": "sha256:" + FileAccess.get_sha256(scratch + "/site/" + path), "browser_download_url": site.url(path)}


func _release(tag: String, assets: Array, more := {}) -> Dictionary:
	var r := {"tag_name": tag, "name": tag, "draft": false, "prerelease": false, "published_at": "2030-01-0%sT12:00:00Z" % tag.trim_prefix("v").left(1),
		"html_url": site.url("mods/releases/tag/" + tag), "body": "", "assets": assets}
	r.merge(more, true)
	return r


func _github(releases: Array) -> void:
	text(scratch + "/site/api/releases", JSON.stringify(releases))


## Presses "Check for updates" and waits for the answer.
func _press_check() -> void:
	player.told.clear()
	await shelf.call("_on_check")
	shelf.call("_refresh")


func _card_of(name: String) -> Control:
	for c: Node in (shelf.get("_grid") as Node).get_children():
		if not c.is_queued_for_deletion() and _words(c).contains(name):
			return c
	return null


func _buttons(of: Node) -> Array:
	return of.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text != "").map(func(b: Button) -> String: return b.text)


## Whether each of these is on a card as a line of its own.
func _says(name: String, lines: Array) -> bool:
	var there := _card_of(name).find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	return lines.all(func(line: String) -> bool: return there.has(line))


## Presses a card's button and waits until its work is done (a download that failed is told by the window, not the page).
func _press(name: String, button: String) -> void:
	player.told.clear()
	for b: Button in _card_of(name).find_children("*", "Button", true, false):
		if b.text == button:
			b.pressed.emit()
	while not addons._busy.is_empty():
		await process_frame
	for i in 3:
		await process_frame
	shelf.call("_refresh")


func _files() -> Array:
	return Array(DirAccess.get_files_at(Paths.user_addons_dir())) if DirAccess.dir_exists_absolute(Paths.user_addons_dir()) else []


# --- the checks ------------------------------------------------------------------------------------------------------

func _reading() -> void:
	var at := "https://github.com/Zenith-3D-Team/Zenith-Mod-Models/releases/"
	var file := func(tag: String, name: String, more := {}) -> Dictionary:
		var a := {"name": name, "size": 10, "digest": "sha256:" + "a".repeat(64), "browser_download_url": at + "download/" + tag + "/" + name}
		a.merge(more, true)
		return a
	var release := func(tag: String, assets: Variant, more := {}) -> Dictionary:
		var r := {"tag_name": tag, "html_url": at + "tag/" + tag, "published_at": "2030-01-0%dT00:00:00Z" % (int(tag) % 10), "assets": assets}
		r.merge(more, true)
		return r
	var read := func(list: Variant) -> Dictionary:
		var out := {}
		var got := ModModels.parse(list)
		for id: String in got["packs"]:
			out[id] = str(got["packs"][id]["version"])
		return out
	same("the address asked is the one repository's", [ModModels.URL.begins_with("https://api.github.com/repos/Zenith-3D-Team/Zenith-Mod-Models/releases"), ModModels.PAGE], [true, at])
	same("nothing in an answer that is none", [read.call(null), read.call({"message": "Not Found"}), read.call([7, {}, {"tag_name": "v1"}]), read.call([release.call("v1", null)])], [{}, {}, {}, {}])
	same("the newest version of each, by its file's name", read.call([release.call("v1", [file.call("v1", "ks-power-models_0.2.0.zip"), file.call("v1", "a_1.9.0.zip"), file.call("v1", "a_1.10.0.zip"), 7, {}])]),
		{"ks_power_models": "0.2.0", "a": "1.10.0"})
	same("the newest finished release, whatever the order", read.call([release.call("v9", [file.call("v9", "a_1.0.0.zip")]), release.call("v10", [file.call("v10", "a_2.0.0.zip")]),
		release.call("v11", [file.call("v11", "a_3.0.0.zip")], {"draft": true}), release.call("v12", [file.call("v12", "a_4.0.0.zip")], {"prerelease": true}), release.call("test", [file.call("test", "a_5.0.0.zip")])]), {"a": "2.0.0"})
	same("a pack that isn't in it is out", read.call([release.call("v2", [file.call("v2", "a_1.0.0.zip")]), release.call("v1", [file.call("v1", "a_1.0.0.zip"), file.call("v1", "b_1.0.0.zip")])]), {"a": "1.0.0"})
	var wrong := {}
	for change: Dictionary in [{"browser_download_url": "https://example.org/a_1.0.0.zip"}, {"browser_download_url": at + "download/v0/a_1.0.0.zip"}, {"browser_download_url": "https://github.com/somebody/else/releases/download/v1/a_1.0.0.zip"},
			{"digest": null}, {"digest": "sha256:abc"}, {"digest": "md5:" + "a".repeat(64)}, {"size": 0}, {"size": ModModels.MOST + 1}, {"name": "a.zip"}, {"name": "../a_1.0.0.zip"}, {"name": "a_1.0.0.exe"}, {"name": "a_1.0.0-beta.zip"}, {"name": "A_1.0.0.zip"}]:
		wrong.merge(read.call([release.call("v1", [file.call("v1", "a_1.0.0.zip", change)])]))
	same("a file elsewhere, without a sum, too large or oddly named is left out", wrong, {})
	same("a release elsewhere too", read.call([release.call("v1", [file.call("v1", "a_1.0.0.zip")], {"html_url": "https://github.com/somebody/else/releases/tag/v1"})]), {})
	var got := ModModels.parse([release.call("v2", [file.call("v2", "a_1.0.0.zip"), file.call("v2", "b_1.0.0.zip", {"digest": "sha256:" + "b".repeat(64)})]), release.call("v1", [file.call("v1", "a_1.0.0.zip"), file.call("v1", "b_1.0.0.zip")])])
	same("a version's day is the one it first came out", [got["packs"]["a"]["released"], got["packs"]["b"]["released"], got["url"]], ["2030-01-01", "2030-01-02", at + "tag/v2"])


## The repository is private or empty: calm, and no error anywhere.
func _nothing_out() -> void:
	shelf.call("_refresh")
	check("before anybody asked, it says how to", _words(_card_of("Ships")).contains("Press Check for updates") and (shelf.get("_check") as Button).visible, _words(shelf))
	same("nothing is asked by itself in manual mode", [await catalog.mod_models.refresh(), site.asked.size()], ["", 0])
	await _press_check()
	same("asked once", site.asked, ["api/releases"])
	same("a repository that isn't there is no error", player.told, ["good: The list is up to date."])
	var words := _words(_card_of("Ships"))
	check("they aren't out yet", words.contains(SAYS) and not words.contains("Install") and not words.contains("Version"), words)
	check("and there is no page to open", not (shelf.get("_all_packs") as Control).visible)
	_github([])
	await _press_check()
	check("the same while it is empty", _words(_card_of("Ships")).contains(SAYS) and player.told == ["good: The list is up to date."], player.told)
	shelf.call("show_entry", "ships-models")
	words = _words(shelf.get("_detail"))
	check("in full too, without a page that isn't there", words.contains(SAYS) and not words.contains("Open its web page"), words)
	shelf.call("close_entry")


func _first_release() -> void:
	_github([_release("v1", [_asset("v1", "ships-models", "0.1.0")])])
	await _press_check()
	var words := _words(_card_of("Ships"))
	check("this Zenith is too old for them: version, size and what it needs", words.contains("Version 0.1.0 · ") and words.contains("KB") and words.contains("Needs Zenith 0.3.4 or newer; you have 0.3.3.") and not words.contains("Install"), words)
	((app.installs as Installs).now as Dictionary)["version"] = "0.3.4"
	shelf.call("_refresh")
	words = _words(_card_of("Ships"))
	check("a new pack can be installed", words.contains("Version 0.1.0 · ") and words.contains("Install") and not words.contains(SAYS), words)
	check("one that isn't in the release can't", _words(_card_of("Drones")).contains(SAYS) and not _buttons(_card_of("Drones")).has("Install"))
	check("the page with all of them can be opened", (shelf.get("_all_packs") as Control).visible)
	await _press("Ships", "Install")
	same("it installs, and is off", [player.told, _files(), addons.item("ships-models")["on"], addons.item("ships-models")["problem"]],
		[["good: Ships Models (placeholder) is installed and off. Switch it on here."], ["ships-models_0.1.0.zip"], false, ""])
	words = _words(_card_of("Ships"))
	check("its card says so", _says("Ships", ["Version 0.1.0 · added by you", "Off"]), words)
	same("with Uninstall", _buttons(_card_of("Ships")), ["Uninstall"])
	(_card_of("Ships").find_children("*", "CheckButton", true, false)[0] as CheckButton).button_pressed = true
	shelf.call("_refresh")
	check("its switch works", bool(addons.item("ships-models")["on"]) and _says("Ships", ["Version 0.1.0 · added by you", "On"]))
	check("the player's own copy counts as the team's", addons.is_team(addons.item("ships-models")))


## In automatic mode: when the page is shown, and not again in half an hour.
func _by_itself() -> void:
	app.config.call("set_value", "network", "mode", "auto")
	catalog.mod_models._asked_at = 0
	site.asked.clear()
	catalog.refresh()
	catalog.refresh()
	var until := Time.get_ticks_msec() + 5000
	while catalog.mod_models._asked_at == 0 and Time.get_ticks_msec() < until:
		await process_frame
	catalog.refresh()
	await process_frame
	same("asked once by itself", site.asked, ["api/releases"])
	app.config.call("set_value", "network", "mode", "manual")


func _update() -> void:
	_github([_release("v2", [_asset("v2", "ships-models", "0.2.0"), _asset("v2", "drones-models", "0.1.0")]), _release("v1", [_asset("v1", "ships-models", "0.1.0")])])
	await _press_check()
	var words := _words(_card_of("Ships"))
	check("a newer version is offered", _says("Ships", ["Version 0.1.0 · added by you", "0.2.0 is newer", "On"]), words)
	same("with Update beside Uninstall", _buttons(_card_of("Ships")), ["Update", "Uninstall"])
	same("the Add-ons page knows it too", str((addons.item("ships-models")["update"] as Dictionary).get("id", "")), "ships-models")
	await _press("Ships", "Update")
	same("it is updated, and on as before", [player.told, _files(), addons.item("ships-models")["version"], addons.item("ships-models")["on"]],
		[["good: Ships Models (placeholder) 0.2.0 is installed."], ["ships-models_0.2.0.zip"], "0.2.0", true])
	check("the old one is in the recycle bin", Array(DirAccess.get_files_at(scratch + "/bin")).any(func(f: String) -> bool: return f.ends_with("ships-models_0.1.0.zip")))
	same("and nothing is left to do", _buttons(_card_of("Ships")), ["Uninstall"])


## An older zip that can't be moved stays beside the new one, and a player can have a folder of their own with the same id:
## Uninstall takes them all, so its question names them.
func _more_copies() -> void:
	await _press("Drones", "Install")
	addons.set_on("drones-models", true)
	_github([_release("v2.1", [_asset("v2.1", "ships-models", "0.2.0"), _asset("v2.1", "drones-models", "0.2.0")])])
	await _press_check()
	Content.stuck = Paths.user_addons_dir().path_join("drones-models_0.1.0.zip")
	await _press("Drones", "Update")
	Content.stuck = ""
	check("an old zip that can't be moved: said, and the new one is there", player.told.size() == 1 and player.told[0].begins_with("bad: Drones Models (placeholder) 0.2.0 is installed, but the older one is still there: ") \
		and _files() == ["drones-models_0.1.0.zip", "drones-models_0.2.0.zip", "ships-models_0.2.0.zip"], [player.told, _files()])
	same("the newer one counts, on as before, and nothing is left to update", [addons.item("drones-models")["version"], addons.item("drones-models")["on"], _buttons(_card_of("Drones"))], ["0.2.0", true, ["Uninstall"]])
	var mine := Paths.user_addons_dir().path_join("my drones")
	text(mine + "/addon.json", JSON.stringify({"id": "drones-models", "name": "Mine", "version": "0.0.1", "api": 1.91, "model_pack": "models"}))
	text(mine + "/models/pack.json", "{}")
	addons.emit_signal("changed")
	shelf.call("_refresh")
	await _press("Drones", "Uninstall")
	check("Uninstall says how many copies go, and names them", player.said.contains("There are 3 copies, and all of them go: the folder my drones, drones-models_0.1.0.zip, drones-models_0.2.0.zip."), player.said)
	check("and all are in the recycle bin", _files() == ["ships-models_0.2.0.zip"] and not DirAccess.dir_exists_absolute(mine) and addons.item("drones-models").is_empty(), _files())


## A list can't send a pack's download anywhere else, not even a signed one.
func _only_the_repository() -> void:
	var before := catalog._data
	var ships := _made_for("ships-models", "Ships")
	var boats := _made_for("boats-models", "Boats")
	for e: Dictionary in [ships, boats]:
		e["versions"] = [{"version": "9.0.0", "url": "https://example.org/x.zip", "sha256": "0".repeat(64), "size": 5, "released": "2030-01-01", "changes": ""}]
	catalog._data = Catalog._clean(list_of(5, [ships, boats]))
	var got := catalog.entry("addon", "ships-models")
	same("a list's own version of a pack doesn't count", [got["latest"]["version"], (got["versions"] as Array).size(), str(got["latest"]["url"]).begins_with(site.url("mods/"))], ["0.2.0", 1, true])
	got = catalog.entry("addon", "boats-models")
	same("nor when the repository doesn't have it", [got["latest"], got["versions"], got["why"]], [{}, [], SAYS])
	catalog._data = before


## A pack made after this launcher: its entry comes with the signed catalogue, its zip with the release.
func _new_pack() -> void:
	_github([_release("v3", [_asset("v3", "ships-models", "0.2.0"), _asset("v3", "drones-models", "0.1.0"), _asset("v3", "warehouse-models", "0.1.0")])])
	await _press_check()
	check("one no list knows isn't shown", _card_of("Warehouse") == null and catalog.entry("addon", "warehouse-models").is_empty())
	catalog.test_url = site.url("v1/catalog.json")
	catalog.test_key = scratch + "/catalog_key.pub"
	catalog.load_kept()
	publish(list_of(6, [_made_for("ships-models", "Ships"), _made_for("drones-models", "Drones"), _made_for("warehouse-models", "Warehouse")]), key)
	await _press_check()
	check("with a signed catalogue it appears, without a new launcher", _card_of("Warehouse") != null and _buttons(_card_of("Warehouse")) == ["Install"], player.told)
	await _press("Warehouse", "Install")
	check("and installs", _files().has("warehouse-models_0.1.0.zip"), player.told)


func _taken_out() -> void:
	await _press("Warehouse", "Uninstall")
	check("Uninstall asks first", player.said.begins_with("Uninstall Warehouse Models? | It goes to the recycle bin.") and not player.said.contains("Its settings"), player.said)
	same("and takes it out", [player.told, _files(), addons.item("warehouse-models")], [["good: Warehouse Models is uninstalled."], ["ships-models_0.2.0.zip"], {}])
	same("it can be installed again", _buttons(_card_of("Warehouse")), ["Install"])
	# The next release is without the ships.
	_github([_release("v4", [_asset("v4", "drones-models", "0.1.0"), _asset("v4", "warehouse-models", "0.1.0")])])
	await _press_check()
	var words := _words(_card_of("Ships"))
	check("a pack that is taken out stays where it is installed", _says("Ships", ["Version 0.2.0 · added by you", "On"]) and _buttons(_card_of("Ships")) == ["Uninstall"] and _files() == ["ships-models_0.2.0.zip"], words)
	await _press("Ships", "Uninstall")
	words = _words(_card_of("Ships"))
	check("and isn't offered any more", words.contains(SAYS) and _buttons(_card_of("Ships")).is_empty() and _files().is_empty(), words)
	check("its switch is forgotten with it", not zenith.has_value("addons", "ships-models"))


func _refused() -> void:
	var asset := _asset("v5", "ships-models", "1.0.0")
	asset["digest"] = "sha256:" + "0".repeat(64)
	_github([_release("v5", [asset])])
	await _press_check()
	await _press_refused("a wrong SHA-256")
	var n := 0
	for wrong: Array in [["a program", {}, {"entry": "main.gd"}, "it is a program"], ["a native one", {}, {"native_entry": "x"}, "it is a program"],
			["a script nobody names", {"ships-models/models/x.gd": "extends Node"}, {}, "(ships-models/models/x.gd)"], ["a library", {"ships-models/models/a.dll": "MZ"}, {}, "a.dll"],
			["a scene", {"ships-models/models/a.tscn": "x"}, {}, "a.tscn"], ["a file without an ending", {"ships-models/models/run": "x"}, {}, "models/run"],
			["no models", {}, {"model_pack": "nowhere"}, "missing"], ["models from elsewhere", {}, {"model_pack": "../x"}, "inside"], ["another pack", {}, {"id": "drones-models"}, "drones-models"],
			["another version", {}, {"version": "2.0.0"}, "2.0.0"], ["a file for another folder", {"../evil.glb": "x"}, {}, "unsafe name"]]:
		n += 1
		_github([_release("v6", [_asset("v6", "ships-models", "1.0.%d" % n, wrong[1], wrong[2])])])
		await _press_check()
		await _press_refused(wrong[0], wrong[3])
	var path := scratch + "/site/mods/releases/download/v4/warehouse-models_0.1.0.zip"
	var sizes: Dictionary = (load(Addons.ZIP_LISTS) as GDScript).call("zip_sizes", path)
	same("a good one is one", Addons.models_problem(path, sizes), "")
	sizes["warehouse-models/models/boat.glb"] = 3 * 1024 * 1024 * 1024
	check("one that would fill the disk", Addons.models_problem(path, sizes).contains("room"))
	check("one whose list can't be read", Addons.models_problem(path, {}) != "")


func _press_refused(what: String, why := "") -> void:
	await _press("Ships", "Install")
	var told := " ".join(PackedStringArray(player.told))
	check("%s: refused" % what, _files().is_empty() and addons.item("ships-models").is_empty() and (why == "" or told.begins_with("bad: Ships Models (placeholder) wasn't installed") and told.contains(why)), [told, _files()])


func _real(dist: String) -> void:
	var assets: Array = []
	var entries: Array = []
	for file in DirAccess.get_files_at(dist) if dist != "" else PackedStringArray():
		var path := "mods/releases/download/v7/" + file
		write(scratch + "/site/" + path, FileAccess.get_file_as_bytes(dist.path_join(file)))
		assets.append({"name": file, "size": FileAccess.get_size(scratch + "/site/" + path), "digest": "sha256:" + FileAccess.get_sha256(scratch + "/site/" + path), "browser_download_url": site.url(path)})
		entries.append(_made_for(file.get_slice("_", 0), file.get_slice("_", 0).capitalize()))
	if assets.is_empty():
		return
	_github([_release("v7", assets)])
	await _press_check()
	var before := catalog._data
	catalog._data = Catalog._clean(list_of(1, entries))
	for e: Dictionary in catalog.entries("addon"):
		var why := await addons.install(e)
		var m := addons.item(str(e["id"]))
		check("%s installs: %s, for %s" % [e["id"], m.get("version"), m.get("for_mods")], why == "" and str(m["problem"]) == "" and bool(m["models_only"]) and not bool(m["on"]), [why, m])
		addons.uninstall(str(e["id"]))
	same("every zip of the release", catalog.entries("addon").size(), assets.size())
	catalog._data = before


## No connection: the list from before stays, and the next start has it too.
func _no_connection() -> void:
	_github([_release("v7", [_asset("v7", "ships-models", "2.0.0")])])
	await _press_check()
	var good: String = catalog.mod_models.url
	var kept := FileAccess.get_file_as_bytes(Net._cache_file(good))
	var nowhere := "http://127.0.0.1:9/releases"
	write(Net._cache_file(nowhere), kept)
	catalog.mod_models.url = nowhere
	catalog.test_url = ""
	(app.net as Net).timeout_ms = 1000
	await _press_check()
	check("said calmly, not as an error", player.told.size() == 1 and player.told[0].begins_with("warn: GitHub can't be asked") and player.told[0].contains("from before"), player.told)
	check("and the list stays", _words(_card_of("Ships")).contains("Version 2.0.0 · "), _words(_card_of("Ships")))
	var next := Catalog.new()
	next.shipped_file = catalog.shipped_file
	app.add_child(next)
	next.setup(app)
	next.mod_models.url = good
	next.mod_models.page = catalog.mod_models.page
	next.mod_models.setup(app)  # reads what was kept for that address
	same("the next start has it without asking", str(next.entry("addon", "ships-models")["latest"]["version"]), "2.0.0")
	next.mod_models.url = "http://127.0.0.1:9/never"
	next.mod_models._take(null)
	await next.mod_models.refresh(true)
	check("without a list from before, none is there", (next.entry("addon", "ships-models")["latest"] as Dictionary).is_empty())
	next.queue_free()
	(app.net as Net).timeout_ms = Net.TIMEOUT_MS
	# Gone private again: GitHub says 404, and what was kept goes too.
	catalog.mod_models.url = good
	DirAccess.remove_absolute(scratch + "/site/api/releases")
	await _press_check()
	check("a repository taken away offers nothing", _words(_card_of("Ships")).contains(SAYS) and (app.net as Net).kept_body(good).is_empty(), _words(_card_of("Ships")))


## GitHub answers 403 when it was asked too often: calm, the list stays, and it isn't asked again by itself for half an hour.
func _at_the_limit() -> void:
	_github([_release("v8", [_asset("v8", "ships-models", "2.1.0")])])
	await _press_check()
	site.refuses = 403
	await _press_check()
	check("at GitHub's limit it says so calmly", player.told.size() == 1 and player.told[0].begins_with("warn: GitHub can't be asked") and player.told[0].contains("try again later") and player.told[0].contains("from before"), player.told)
	check("and the list stays, with its button", _words(_card_of("Ships")).contains("Version 2.1.0 · ") and _buttons(_card_of("Ships")) == ["Install"], _words(_card_of("Ships")))
	app.config.call("set_value", "network", "mode", "auto")
	catalog.mod_models._asked_at = 0
	site.asked.clear()
	player.told.clear()
	for i in 3:  # a page opened three times
		catalog.refresh()
		var until := Time.get_ticks_msec() + 5000
		while catalog.mod_models._asking and Time.get_ticks_msec() < until:
			await process_frame
	same("asked once by itself, refused or not, and nothing is said", [site.asked, player.told], [["api/releases"], []])
	app.config.call("set_value", "network", "mode", "manual")
	site.refuses = 0
	await _press_check()
	same("Check for updates asks all the same", player.told, ["good: The list is up to date."])
