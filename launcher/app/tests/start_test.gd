extends SceneTree
## The launcher starts fast: nothing is loaded, read or asked for at start but what the window and the Play page need.
## Opens the real main scene and looks at which of its scripts are there.
##   -s res://tests/start_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)
##
## Another script here at start? Load it when its page is opened (main.gd PARTS_LATER, news.gd open_videos()). Only what the first
## page can't do without belongs in AT_START.

const AT_START := [
	"main.gd",
	"core/args.gd", "core/catalog.gd", "core/config.gd", "core/content.gd",
	"core/factorio.gd", "core/game.gd", "core/in_place.gd", "core/installs.gd", "core/last_world.gd", "core/moved.gd", "core/net.gd", "core/news.gd", "core/one_window.gd", "core/paths.gd", "core/pck.gd",
	"core/releases.gd", "core/request.gd", "core/saves.gd", "core/versions.gd", "core/work.gd", "core/zenith_settings.gd",
	"pages/play.gd", "ui/gear.gd", "ui/ground.gd", "ui/link_icon.gd", "ui/motion.gd", "ui/nav.gd", "ui/page.gd", "ui/raised.gd", "ui/stage.gd", "ui/text_size.gd", "ui/ui.gd", "ui/waiting.gd", "ui/window_place.gd",
]
const MOST_MSEC := 3000  # far over what it takes (about 0.2 s), so a busy computer doesn't fail it


func _initialize() -> void:
	_run()


func _run() -> void:
	var failed := 0
	var before := _loaded()
	if not before.is_empty():
		failed += 1
		print("FAIL  something loads the launcher's scripts before its window: ", before)
	var at := Time.get_ticks_usec()
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var took := (Time.get_ticks_usec() - at) / 1000.0
	var there := _loaded()
	var more := there.filter(func(s: String) -> bool: return not AT_START.has(s))
	if more.is_empty():
		print("ok    only what the first page needs is loaded")
	else:
		failed += 1
		print("FAIL  loaded at start, but no page that needs it is open: ", more)
	if there.size() < 10:
		failed += 1
		print("FAIL  this check no longer sees which scripts are loaded: ", there)
	if took < MOST_MSEC:
		print("ok    the first page is there after %.0f ms" % took)
	else:
		failed += 1
		print("FAIL  the first page took %.0f ms" % took)
	var newer: Button = main.get("_newer")
	var side := (main.get("_play") as Control).get_parent().get_parent() as Control
	(main.get("_newer_news") as Control).visible = true
	newer.visible = true
	newer.clip_text = false
	for font: String in ["the font there is", "Godot's own font"]:  # the second is what a player without a Factorio that was found sees
		if font == "Godot's own font":
			main.theme = (load("res://scripts/ui/ui.gd") as GDScript).call("theme", "")
			await process_frame
		for text: String in ["Update launcher", "Restart launcher", "Updating…"]:
			newer.text = text
			if side.get_combined_minimum_size().x > side.custom_minimum_size.x:
				failed += 1
				print("FAIL  \"%s\" makes the list of pages wider with %s: %d px" % [text, font, side.get_combined_minimum_size().x])
	var high := side.get_combined_minimum_size().y
	var room: Vector2 = main.get("SMALLEST")
	if high <= room.y:
		print("ok    the list of pages fits the smallest window: %d of %d px" % [high, room.y])
	else:
		failed += 1
		print("FAIL  the list of pages needs %d px of the smallest window's %d" % [high, room.y])
	print("%d passed, %d failed" % [5 - failed, failed])
	main.queue_free()
	await process_frame
	quit(1 if failed > 0 else 0)


## The launcher's scripts that are in memory, by their place under scripts/.
func _loaded(dir := "res://scripts") -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") and ResourceLoader.has_cached(dir.path_join(f)):
			out.append(dir.path_join(f).trim_prefix("res://scripts/"))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_loaded(dir.path_join(d)))
	return out
