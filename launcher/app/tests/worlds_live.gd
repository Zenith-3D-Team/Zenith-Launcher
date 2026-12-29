extends SceneTree
## The launcher driven by tools/worlds_live_check.py against the real Factorio: a new world's options, pictures and file, or the mods
## of a world there is. Says as JSON what came out and with which line it would start Zenith; it starts only Factorio itself.
##   -s res://tests/worlds_live.gd -- --version-dir=<dir> --live=new | --live=mods --save=<save> [--turn=name:on,name:off] | --live=play --save=<save>

const Args := preload("res://scripts/core/args.gd")
const MapOptions := preload("res://scripts/core/map_options.gd")
const WorldMods := preload("res://scripts/core/world_mods.gd")

var main: Control
var out := {"line": []}


func _initialize() -> void:
	_run()


func _until(what: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not what.call() and Time.get_ticks_msec() < end:
		await process_frame
	return what.call()


func _run() -> void:
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 4:
		await process_frame
	while main.dialog_open():
		main.close_dialog()
		await process_frame
	main.installs.add_folder(Args.value("--version-dir="))
	main.installs.select(Args.value("--version-dir="))
	main.config.set_value("game", "extra_args", Args.value("--extra="))
	main.game.run = func(exe: String, line: PackedStringArray) -> int:
		out["line"] = [exe] + Array(line)
		return -1
	await call("_" + Args.value("--live="))
	for i in 6:
		await process_frame
	print("OUT " + JSON.stringify(out))
	quit()


func _new() -> void:
	main.open_page("worlds", {"do": "new"})
	await process_frame
	var form: Variant = main._pages["worlds"][0].get("_form")
	await _until(func() -> bool: return form._loading == 0 and (form._wrong != "" or not form.options.is_empty()), 200.0)
	out["wrong"] = form._wrong
	out["on"] = form.on.keys()
	out["left"] = form._switches._said.text
	if form._wrong != "":
		return
	out["controls"] = form.options["controls"].map(func(c: Dictionary) -> String: return "%s/%s/%s" % [c["planet"], c["category"], c["label"]])
	out["presets"] = form.options["presets"].map(func(p: Dictionary) -> String: return p["label"])
	out["types"] = form.options["types"].map(func(t: Dictionary) -> String: return t["name"])
	# Factorio and Space Age only: all the planets.
	form._mode.select(1)
	form._mode.item_selected.emit(1)
	await form.load_options()
	out["none"] = form.on.keys()
	out["planets"] = form.options.get("planets", []).map(func(p: Dictionary) -> String: return p["name"])
	out["controls_none"] = form.options.get("controls", []).map(func(c: Dictionary) -> String: return "%s/%s/%s" % [c["planet"], c["category"], c["label"]])
	out["pictures"] = {}
	form._seed.text = "77"
	for planet: String in ["nauvis", "vulcanus"]:
		for i in form._planet.item_count:
			if form._planet.get_item_metadata(i) == planet:
				form._planet.select(i)
				await _picture(form, planet)
	# The player's own again, with other values.
	form._mode.select(0)
	form._mode.item_selected.emit(0)
	await form.load_options()
	form.choose_preset("death-world")
	form._put("gen/autoplace_controls/live-ore/size", 6.0)
	form._put("gen/autoplace_controls/live-ore/frequency", 6.0)
	form._put("gen/autoplace_controls/coal/size", 0.0)
	form._put("gen/width", 400)
	form._put("gen/height", 300)
	form._put("map/pollution/diffusion_ratio", 0.05)
	form._put("map/difficulty_settings/technology_price_multiplier", 3)
	form._planet.select(0)
	form._zoom.select(0)
	await _picture(form, "own")
	form._seed.text = "0"
	await _picture(form, "seed_0")
	await _picture(form, "seed_0_again")
	form._seed.text = "0" if Args.has("--seed-0") else "77"
	form.exchange = ">>>eNpjYBBgAAAAAA==<<<"
	out["bad_exchange"] = form._exchange_words((await main.factorio_run.preview(form.settings, form.exchange, "", "nauvis", 512, form.on, form.mods))["why"])
	form.exchange = ""
	form._name.text = "Zero" if Args.has("--seed-0") else "Live"
	await form.create()


func _picture(form: Variant, called: String) -> void:
	var from := Time.get_ticks_msec()
	var ok: bool = await form.preview()
	var image: Image = form._picture.texture.get_image() if ok else null
	var colours := {}
	if image != null:
		for i in 2000:
			colours[image.get_pixel(i * 37 % image.get_width(), i * 91 % image.get_height()).to_html(false)] = true
	out["pictures"][called] = {"ok": ok, "size": [image.get_width(), image.get_height()] if image != null else [], "ms": Time.get_ticks_msec() - from, "colours": colours.size(), "is": hash(image.get_data()) if image != null else 0}


func _mods() -> void:
	var path := Args.value("--save=")
	var of: Dictionary = await WorldMods.read(main, path)
	out["why"] = of["why"]
	if of["why"] != "":
		return
	out["has"] = of["has"].keys()
	out["missing"] = of["missing"]
	var want: Dictionary = of["on"].duplicate()
	for t in Args.value("--turn=").split(",", false):
		if t.ends_with(":on"):
			want[t.get_slice(":", 0)] = true
		else:
			want.erase(t.get_slice(":", 0))
	if Args.value("--turn=") != "":
		out["saved"] = await WorldMods.save(main, path, of, want)
		out["backups"] = main.saves.backups(path).map(func(b: Dictionary) -> String: return b["path"])


func _play() -> void:
	main.game.play_save(Args.value("--save="))
	await process_frame
	await _until(func() -> bool: return not main.game.preparing, 30.0)


## All that can be done with a world that Zenith moved among Factorio's.
func _combined() -> void:
	(load("res://scripts/core/content.gd") as GDScript).set("trash_to", Args.value("--cache-dir=").path_join("bin"))
	var there := Args.value("--there=")
	var saves: Variant = main.saves
	var path := there.path_join("Live.zip")
	var all: Array = saves.list()
	out["listed"] = all.map(func(s: Dictionary) -> String: return "%s|%s" % [s["source"], s["path"]])
	out["played"] = all[0]["played"] if not all.is_empty() else 0
	var why := {}
	why["rename"] = saves.rename(path, "Live again")
	why["duplicate"] = await saves.duplicate(there.path_join("Live again.zip"))
	why["back up"] = await saves.backup(there.path_join("Live again copy.zip"))
	why["delete"] = saves.trash(there.path_join("Live again copy.zip"))
	var back: String = await saves.restore(saves.backups()[0]["path"])
	why["restore"] = saves.error
	why["rename what came back"] = saves.rename(back, "Live")
	out["why"] = why
