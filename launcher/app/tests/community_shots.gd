extends Node
## Pictures of the Add-ons and Model packs pages' states that shots.tscn doesn't reach, with made-up add-ons and packs:
## `res://tests/community_shots.tscn --position -6000,-6000 -- --shots=<dir> [--shot-size=1280x800]` and the options of
## shots.tscn that keep it in a scratch folder. Off the screen, never focused.
##
## With --shot-viewer it takes pictures of the model viewer instead and makes no packs up: give --library-dir a folder with
## a real Zenith in it (0.3.3/Zenith.exe, Zenith.pck, BUILD.json and models/). --shot-viewer=<pack id>|<tab>|<name>, and more
## after commas, asks for others than VIEWER's; the tabs are models, items, icons, tiles and decor.

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const MAIN := preload("res://scenes/main.tscn")

const VIEWER := ["zip:Zenith.zip|models|electric-mining-drill", "zip:Zenith.zip|models|character", "builtin:placeholders|models|assembling-machine-3",
	"builtin:wube3dp|models|big-biter", "builtin:placeholders|items|iron-plate", "zip:Cozy.zip|icons|item/iron-plate", "zip:Cozy.zip|tiles|grass-1",
	"builtin:factorio|models|lab"]

var _out := ""


func _ready() -> void:
	if Args.value("--zenith-user-dir=") == "" or Args.value("--library-dir=") == "" or Args.value("--config=") == "":
		push_error("give --zenith-user-dir, --library-dir and --config: this writes into them")
		get_tree().quit(1)
		return
	_out = Args.value("--shots=")
	DirAccess.make_dir_recursive_absolute(_out)
	var viewer := Args.value("--shot-viewer=")
	if viewer == "" and OS.get_cmdline_user_args().has("--shot-viewer"):
		viewer = ",".join(VIEWER)
	if viewer == "":
		_fill_folders()
	var size := Args.value("--shot-size=", "1280x800")
	var pixels := Vector2i(int(size.get_slice("x", 0)), int(size.get_slice("x", 1)))
	var w := get_window()
	w.unfocusable = true
	OS.low_processor_usage_mode = false  # else no frame is drawn, and none waited for ends, while nothing changes
	var app: Control = MAIN.instantiate()
	add_child(app)
	w.content_scale_factor = 1.0
	w.min_size = Vector2i.ZERO  # main.gd's, for this screen's scale
	w.size = pixels
	w.position = Vector2i(-6000, -6000)
	if viewer != "":
		await _shoot_viewer(app, viewer.split(","))
		get_tree().quit()
		return
	app.call("open_page", "addons")
	await _shot("addons_installed")
	app.call("open_page", "addons", {"tab": "community"})
	await _shot("addons_community")
	await _optional(app)
	app.call("open_page", "addons", {"entry": "cinematic-camera"})
	await _shot("addons_entry")
	w.size = Vector2i(app.get("SMALLEST"))  # there an entry has the page for itself
	await _shot("addons_entry_small")
	(app.get("_pages")["addons"][0] as Control).get("_official").call("close_entry")
	await _shot("addons_official_small")
	w.size = pixels
	app.call("open_page", "addons", {"tab": "installed"})
	var addons_page: Control = app.get("_pages")["addons"][0]
	addons_page.call("open_tab", 0)
	addons_page.call("_open_options", app.get("addons").call("item", "cinematic-camera"))
	await _shot("addons_settings")
	app.call("open_page", "packs")
	await _shot("packs_installed")
	app.call("open_page", "packs", {"tab": "community"})
	await _shot("packs_community")
	app.call("open_page", "packs", {"tab": "mods"})
	await _shot("packs_mods")
	app.call("open_page", "packs", {"tab": "mods", "entry": "cargo-ships-models"})
	await _shot("packs_mod_entry")
	await _new_models(app)
	await _models(app)
	app.get("zenith").set("locked", true)
	app.call("open_page", "addons", {})
	(app.get("addons") as Object).emit_signal("changed")
	await _shot("addons_locked")
	app.get("zenith").set("locked", false)
	# The question before somebody else's add-on is switched on.
	var page: Control = app.get("_pages")["addons"][0]
	page.call("open_tab", 0)
	page.call("_on_switch", app.get("addons").call("item", "night-lamps"), true)
	await _shot("addons_question")
	get_tree().quit()


## The two looks that don't come with Zenith, as the launcher's own list has them and with newer releases of both: not
## installed, and installed with one on and one off.
func _optional(app: Control) -> void:
	var addons: Object = app.get("addons")
	var files := {"cozy-shaders": ["Cozy shaders", "0.7.0", "0.8.0"], "grim-industrial": ["Grim Industrial", "0.1.0", "0.2.0"]}
	await _official(app, "addons_optional_not_there")
	app.call("open_page", "addons", {"tab": "official", "entry": "grim-industrial"})
	await _shot("addons_optional_entry")
	for id: String in files:
		_addon(Paths.user_addons_dir() + "/%s_%s.zip" % [id, files[id][1]], {"id": id, "name": files[id][0], "version": files[id][1], "description": "A look."})
	addons.call("set_on", "cozy-shaders", true)
	addons.call("set_on", "grim-industrial", false)
	await _official(app, "addons_optional_there")
	for e: Dictionary in app.get("catalog").get("_data")["addons"]:
		if files.has(str(e["id"])):
			var newer: Dictionary = (e["versions"][0] as Dictionary).duplicate()
			newer["version"] = files[e["id"]][2]
			e["versions"] = [newer] + (e["versions"] as Array)
	await _official(app, "addons_optional_newer")
	(app.get("_pages")["addons"][0] as Control).call("open_tab", 0)
	await _shot("addons_optional_under_installed")
	for id: String in files:
		DirAccess.remove_absolute(Paths.user_addons_dir() + "/%s_%s.zip" % [id, files[id][1]])
	await _official(app, "addons_optional_newer_not_there")


## The models for mods on the day they come out: "New" on the first page, at the tab and on the cards.
func _new_models(app: Control) -> void:
	var build := Args.value("--library-dir=").path_join("0.3.3/BUILD.json")
	var before := FileAccess.get_file_as_string(build)
	_text(build, before.replace("0.3.3", "0.3.4"))
	var models: RefCounted = app.get("catalog").get("mod_models")
	for e: Dictionary in app.get("catalog").call("entries", "pack"):
		models.get("_packs")[str(e["id"]).replace("-", "_")] = {"version": "0.2.0", "url": "http://127.0.0.1:9/x.zip", "sha256": "0".repeat(64), "size": 7850055,
			"released": "2030-01-01", "zenith_min": "0.3.4", "changes": ""}
	app.get("config").call("set_value", "packs", "seen", [])
	(app.get("_pages")["packs"][0] as Control).call("open_tab", 0)
	app.call("open_page", "play")
	app.get("installs").call("rescan")
	app.get("catalog").emit_signal("changed")
	await _shot("new_models_home")
	app.call("open_page", "packs")
	await _shot("new_models_installed")
	app.call("open_page", "packs", {"tab": "mods", "all": true})
	await _shot("new_models_mods")
	(models.get("_packs") as Dictionary).clear()
	_text(build, before)
	app.get("installs").call("rescan")


## The models for mods with a Zenith that can use them: one is on, one off, one older than what is out, the others aren't there.
func _models(app: Control) -> void:
	var build := Args.value("--library-dir=").path_join("0.3.3/BUILD.json")
	var before := FileAccess.get_file_as_string(build)
	_text(build, before.replace("0.3.3", "0.3.4"))
	app.get("installs").call("rescan")
	var files := {"flare-stack-models": ["Flare Stack", "0.2.0", true], "aircraft-models": ["Aircraft", "0.1.0", true], "cargo-ships-models": ["Cargo Ships", "0.2.0", false]}
	for id: String in files:
		var m := {"id": id, "name": files[id][0] + " Models (placeholder)", "version": files[id][1], "author": "unjustodin"}
		_zip(str(app.get("packs").call("folder")).path_join(id + ".zip"), {"pack.json": JSON.stringify(m), "a.glb": "x"})
		app.get("packs").call("set_on", "zip:%s.zip" % id, files[id][2])
	app.call("open_page", "packs", {"tab": "mods"})
	var shelf := app.get("_pages")["packs"][0].get("_mods") as Control
	shelf.call("close_entry")
	await _shot("packs_mods_there")
	for s: ScrollContainer in shelf.find_children("*", "ScrollContainer", true, false):
		if s.is_visible_in_tree():
			s.scroll_vertical = 99999
	await _shot("packs_mods_there_end")
	app.call("open_page", "packs", {"tab": "mods", "entry": "aircraft-models"})
	await _shot("packs_mod_entry_there")
	for id: String in files:
		app.get("packs").call("remove", "zip:%s.zip" % id)
	_text(build, before)
	app.get("installs").call("rescan")


## The Official tab from the top, and its end when it is longer than the window.
func _official(app: Control, name: String) -> void:
	app.call("open_page", "addons", {"tab": "official"})
	var page := app.get("_pages")["addons"][0] as Control
	page.get("_official").call("close_entry")
	page.get("_official").call("refresh")
	await _shot(name)
	for s: ScrollContainer in page.find_children("*", "ScrollContainer", true, false):
		if s.is_visible_in_tree() and s.get_v_scroll_bar().max_value > s.size.y + 1.0:
			s.scroll_vertical = 99999
			await _shot(name + "_end")
			s.scroll_vertical = 0


func _shoot_viewer(app: Control, asked: PackedStringArray) -> void:
	app.call("open_page", "packs")
	var page: Control = app.get("_pages")["packs"][0]
	await _shot("packs_real")
	await get_tree().create_timer(5.0).timeout  # the packs' pictures are made after the page is there
	await _shot("packs_real_later")
	for a in asked:
		var p := a.split("|")
		app.call("open_page", "packs", {"models": p[0], "on": p[1], "key": p[2]})
		var until := Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < until:
			await get_tree().process_frame
			var v: Variant = page.get("_viewer")
			if v != null and str(v.get("_details").get("key")) == p[2] and not bool(v.get("_details").get("view").get("busy")) and not (v.get("_icons") as Node).is_processing():
				break
		if Time.get_ticks_msec() >= until:
			print("not there: ", a)
		await get_tree().create_timer(0.7).timeout
		await _shot("viewer_" + a.validate_filename().replace(" ", "_").replace("|", "_").replace("/", "_"))


func _shot(name: String) -> void:
	await get_tree().create_timer(0.3).timeout
	if DisplayServer.get_name() == "headless":  # only that the page gets there: nothing is ever drawn
		print("no picture without a screen: ", name)
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("shot ", name)


func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name: String in files:
		z.start_file(name)
		z.write_file(str(files[name]).to_utf8_buffer())
		z.close_file()
	z.close()


func _text(path: String, body: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(body)
	f.close()


func _addon(path: String, m: Dictionary) -> void:
	m.merge({"api": 1.7, "entry": "main.gd", "author": "Zenith"})
	_zip(path, {"addon.json": JSON.stringify(m), "main.gd": "extends Node\n"})


func _fill_folders() -> void:
	var version := Args.value("--library-dir=").path_join("0.3.3")
	DirAccess.make_dir_recursive_absolute(version)
	for f: Array in [[Paths.program_name(), ""], ["BUILD.json", '{"version": "0.3.3", "channel": "public"}'], ["addons/bundled.json", '{"cinematic-camera": true, "tooltips": false}']]:
		var path := version.path_join(str(f[0]))
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var out := FileAccess.open(path, FileAccess.WRITE)
		out.store_string(str(f[1]))
		out.close()
	_addon(version + "/addons/cinematic-camera_0.3.3.zip", {"id": "cinematic-camera", "name": "Cinematic camera", "version": "0.3.3", "author": "UnjustOdin",
		"description": "Free-flying shots, smooth camera moves, tracking shots, overhead timelapses and an idle mode, a recorder camera that films while you play, and screenshots at full detail, for Zenith. Changes only the camera, never the game."})
	_addon(version + "/addons/tooltips_0.1.0.zip", {"id": "tooltips", "name": "Tooltips", "version": "0.1.0",
		"description": "Customize machine details, production progress and fluid quantities by the cursor."})
	_addon(Paths.user_addons_dir() + "/night-lamps_1.2.0.zip", {"id": "night-lamps", "name": "Night lamps", "version": "1.2.0", "author": "a player",
		"description": "Lamps that flicker.", "dependencies": ["tooltips >= 0.1.0"]})
	_zip(Paths.user_addons_dir() + "/broken_1.0.0.zip", {"readme.txt": "x"})
	_zip(version + "/models/Zenith.zip", {"pack.json": '{"name": "Zenith", "author": "Vasillo", "description": "Textured models made for Zenith: belts, inserters, drills, walls, the engineer and more."}', "a.glb": "x"})
	_zip(version + "/models/Cozy.zip", {"pack.json": '{"name": "Cozy", "version": "1.0", "author": "Zenith", "look": "cozy-shaders/cozy", "description": "Ground and trees for the cozy look."}', "a.glb": "x"})
	_zip(version + "/models/rusty.zip", {"pack.json": '{"name": "Rusty pipes", "version": "1.0", "author": "a player", "licence": "CC BY 4.0", "description": "Pipes that have seen some weather."}', "a.glb": "x"})
