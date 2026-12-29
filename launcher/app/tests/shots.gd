extends Node
## Pictures of every page (launcher/tools/check.py --shots): `-- --shots=<dir> [--shot-pages=play,worlds] [--shot-size=1280x800] [--shot-scale=1.5]`.
## The window is off the screen and never takes the focus.

const Args := preload("res://scripts/core/args.gd")
const MAIN := preload("res://scenes/main.tscn")


func _ready() -> void:
	var size := Args.value("--shot-size=", "1280x800")
	var w := get_window()
	w.unfocusable = true
	OS.low_processor_usage_mode = false  # else no frame is drawn, and none waited for ends, while nothing changes
	w.size = Vector2i(int(size.get_slice("x", 0)), int(size.get_slice("x", 1)))
	w.position = Vector2i(-6000, -6000)
	var app: Control = MAIN.instantiate()
	add_child(app)
	w.content_scale_factor = float(Args.value("--shot-scale=", "1"))
	w.min_size = Vector2i.ZERO  # main.gd's, for this screen's scale
	w.size = Vector2i(int(size.get_slice("x", 0)), int(size.get_slice("x", 1)))
	w.position = Vector2i(-6000, -6000)
	var out := Args.value("--shots=")
	DirAccess.make_dir_recursive_absolute(out)
	var only := Args.value("--shot-pages=").split(",", false)
	for p: Array in app.get("PAGES"):
		var id := str(p[0])
		if (not only.is_empty() and not only.has(id)) or not ResourceLoader.exists(str(p[2])):
			continue
		app.call("open_page", id)
		await get_tree().create_timer(0.25).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(id + ".png"))
		print("shot ", id)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("_last.png"))
	get_tree().quit(0 if _fits(app) else 1)


## Does everything fit in the smallest window, with the "newer launcher" button in the sidebar too?
func _fits(app: Control) -> bool:
	(app.get("_newer") as Button).text = "Update launcher"
	(app.get("_newer") as Button).visible = true
	(app.get("_newer_news") as Button).visible = true
	var needs := (app.get("_play") as Control).get_parent().get_parent() as Control
	var room: Vector2 = app.get("SMALLEST")
	var high := needs.get_combined_minimum_size().y
	print("the sidebar needs %d of %d" % [high, room.y])
	if high > room.y:
		printerr("ERROR: the sidebar is higher than the smallest window")
	return high <= room.y
