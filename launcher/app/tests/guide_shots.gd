extends Node
## Pictures of the Guide's pages from top to bottom (launcher/tools/check.py --shots): `-- --shots=<dir>
## [--guide-pages=start,settings] [--guide-search=words] [--shot-size=1920x1080] [--shot-scale=1.5] [--folds] [--most=3]`. --folds opens the folded parts;
## --most: so many pictures of a page at most. Then one of the list of pages, and with --guide-search what that finds. With
## [--guide-ask="Why is it slow?|no sound"] instead one for each question: it is typed, and the first answer pressed.
## The window is off the screen and never takes the focus.

const Args := preload("res://scripts/core/args.gd")
const MAIN := preload("res://scenes/main.tscn")


func _ready() -> void:
	var text := Args.value("--shot-size=", "1280x800")
	var size := Vector2i(int(text.get_slice("x", 0)), int(text.get_slice("x", 1)))
	var w := get_window()
	w.unfocusable = true
	OS.low_processor_usage_mode = false  # else no frame is drawn, and none waited for ends, while nothing changes
	var app: Control = MAIN.instantiate()
	add_child(app)
	w.content_scale_factor = float(Args.value("--shot-scale=", "1"))
	w.min_size = Vector2i.ZERO  # main.gd's, for this screen's scale
	w.size = size
	w.position = Vector2i(-6000, -6000)
	var out := Args.value("--shots=")
	DirAccess.make_dir_recursive_absolute(out)
	var ids := Args.value("--guide-pages=").split(",", false)
	var asked := Args.value("--guide-ask=").split("|", false)
	if ids.is_empty() and asked.is_empty():
		for d: Dictionary in app.docs.call("list"):
			if not (app.docs.call("page", str(d["id"])) as Dictionary).is_empty():
				ids.append(str(d["id"]))
	var failed := 0
	for id in ids:
		app.call("open_page", "guide", {"id": id})
		var guide: Control = app.get("_pages")["guide"][0]
		var reader: ScrollContainer = guide.get("_reader")
		var view: Control = guide.get("_view")
		for n in 600:
			await get_tree().process_frame
			if view != null and bool(view.get("done")):
				break
		if view != null and Args.has("--folds"):
			view.call("unfold")
			for f: Array in view.get("_folds"):
				for n in 600:
					await get_tree().process_frame
					if bool((f[2] as Control).get_child(0).get("done")):
						break
		for n in 6:
			await get_tree().process_frame
		var step := int(reader.size.y) - 60
		var last := int(reader.get_v_scroll_bar().max_value - reader.size.y)
		var at := 0
		var n := 1
		while true:
			reader.scroll_vertical = at
			for i in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out.path_join("%s-%02d.png" % [id, n]))
			if at >= last or n >= int(Args.value("--most=", "99")):
				break
			at = mini(at + step, last)
			n += 1
		var wide := _too_wide(guide.get("_text"), guide.size.x - 28.0)
		print("shot %s: %d pictures, %d px high in steps of %d" % [id, n, last + int(reader.size.y), step], "" if wide == "" else "  FAIL  wider than the page: " + wide)
		failed += int(wide != "")
	for i in asked.size():
		failed += int(not await _ask(app, asked[i], out.path_join("ask-%02d.png" % (i + 1))))
	if not asked.is_empty():
		get_tree().quit(1 if failed > 0 else 0)
		return
	var guide: Control = app.get("_pages")["guide"][0]
	for words: String in ["", Args.value("--guide-search=")]:
		if words != "":
			app.call("open_page", "guide", {"search": words})
		guide.call("_show_list", true)
		for n in 5:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("_search.png" if words != "" else "_list.png"))
	get_tree().quit(1 if failed > 0 else 0)


## A question is typed, and the first answer pressed: a picture of where that leads.
func _ask(app: Control, question: String, picture: String) -> bool:
	app.call("open_page", "guide", {"search": question})
	var guide: Control = app.get("_pages")["guide"][0]
	for n in 5:
		await get_tree().process_frame
	var cards := (guide.get("_left") as Control).get_children().filter(func(c: Node) -> bool: return c is PanelContainer)
	print("ask \"%s\": %d answers" % [question, cards.size()], "  FAIL  nothing found" if cards.is_empty() else "")
	if cards.is_empty():
		return false
	(cards[0].get_child(-1) as Button).pressed.emit()
	for n in 600:
		await get_tree().process_frame
		if guide.get("_view") != null and bool((guide.get("_view") as Control).get("done")):
			break
	for n in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(picture)
	return true


## The first thing that sticks out of the page at its right side.
func _too_wide(of: Control, room: float) -> String:
	for c: Control in of.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and c.get_global_rect().end.x > (get_child(0).get("_body") as Control).global_position.x + room:
			return "%s %s" % [c.get_class(), c.get_global_rect()]
	return ""
