extends Node
## The launcher in its own window, used as a player would by launcher/tools/window_case.py: a command is a JSON file in
## --case-drive=<folder>, `<n>.do`: [name, arguments...]; its answer is `<n>.done`. Clicks are events given to this window.
##
## It switches playing in place on (in_place.gd `on`), and only here: in a scene no download has, and only when every folder
## the launcher would use is inside --case-root, which has the runner's mark in it.

const Args := preload("res://scripts/core/args.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Paths := preload("res://scripts/core/paths.gd")
const MAIN := preload("res://scenes/main.tscn")
const MARK := "window-case"

var app: Variant
var dir := Args.value("--case-drive=")
var root := Args.value("--case-root=").replace("\\", "/")
var n := 1
var working := false


func _ready() -> void:
	var own := [dir, Paths.zenith_user_dir(), Paths.default_library_dir(), Paths.config_file(), Paths.cache_dir(), OS.get_user_data_dir(), InPlace.factorios_dir()]
	if root == "" or not FileAccess.file_exists(root.path_join(MARK)) or not own.all(func(p: String) -> bool: return p.replace("\\", "/").begins_with(root + "/")):
		print("FAIL  start this with launcher/tools/window_case.py: not every folder is the test's own: ", own)
		get_tree().quit(2)
		return
	InPlace.on = true
	var w := get_window()
	app = MAIN.instantiate()
	add_child(app as Node)
	w.content_scale_factor = 1.0
	w.min_size = Vector2i.ZERO
	w.size = Vector2i(1280, 800)
	w.position = Vector2i(-6000, -6000)
	for i in 5:
		await get_tree().process_frame
	w.unfocusable = true  # only once it is shown: set before, Godot 4.8 never shows it


func _process(_delta: float) -> void:
	var file := dir.path_join("%d.do" % n)
	if app == null or working or not FileAccess.file_exists(file):
		return
	working = true
	var command: Array = JSON.parse_string(FileAccess.get_file_as_string(file))
	var answer: Variant = await callv("do_" + str(command[0]), command.slice(1))
	var f := FileAccess.open(dir.path_join("%d.part" % n), FileAccess.WRITE)
	f.store_string(JSON.stringify(answer))
	f.close()
	DirAccess.rename_absolute(dir.path_join("%d.part" % n), dir.path_join("%d.done" % n))
	n += 1
	working = false


func do_facts() -> Dictionary:
	return {"display": DisplayServer.get_name(), "pid": OS.get_process_id(), "user": OS.get_user_data_dir(), "zenith_user": Paths.zenith_user_dir(),
		"saves": InPlace.factorios_dir()}


## The version to play with and its settings. What went wrong, or "".
func do_prepare(zenith: String, settings: Array, options: String) -> String:
	var no := str(app.installs.add_folder(zenith))
	if no != "":
		return no
	app.installs.select(str(app.installs.list()[0]["dir"]))
	for s: Array in settings:
		if not bool(app.zenith.set_value(s[0], s[1], s[2])):
			return "the setting %s wasn't kept" % s[1]
	app.config.set_value("game", "extra_args", options)
	return ""


func do_open(page: String) -> bool:
	app.open_page(page)
	return true


func do_game() -> Dictionary:
	return {"running": bool(app.game.running()), "pid": int(app.game._pid) if int(app.game._pid) > 0 else int(app.game._other),
		"in_place": bool(app.game.in_place()), "version": str((app.installs.current() as Dictionary).get("version", ""))}


## What the Worlds page shows: its saves, the one that is chosen, and all its words.
func do_worlds() -> Dictionary:
	var page: Variant = app._pages["worlds"][0]
	var all: Array = (page._all as Array).map(func(s: Dictionary) -> Dictionary: return {"path": s["path"], "modified": int(s["modified"]), "size": int(s["size"]),
		"in_place": bool(s.get("in_place", false)), "played": int(s["played"])})
	var words := PackedStringArray()
	for l: Label in (page as Node).find_children("*", "Label", true, false):
		if l.is_visible_in_tree():
			words.append(l.text)
	return {"saves": all, "chosen": str((page._chosen as Dictionary).get("path", "")), "words": " | ".join(words)}


## A left click in the middle of the button with this text on `page`, or what kept it from being one.
func do_click(text: String, page: String) -> String:
	var w := get_window()
	var b: Button = null
	for one: Button in (app._pages[page][0] as Node).find_children("*", "Button", true, false):
		if one.text == text and one.is_visible_in_tree():
			b = one
	if b == null:
		return "there is no button %s" % text
	if b.disabled:
		return "the button %s can't be pressed: %s" % [text, b.tooltip_text]
	var at := b.get_global_transform_with_canvas() * (b.size * 0.5)
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	w.push_input(move, true)
	await _frames(3)
	var under := w.gui_get_hovered_control()
	if under != b and not (under != null and b.is_ancestor_of(under)):
		return "something lies over the button %s: %s" % [text, under]
	var pressed := [false]
	b.pressed.connect(func() -> void: pressed[0] = true, CONNECT_ONE_SHOT)
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at
		e.global_position = at
		e.button_index = MOUSE_BUTTON_LEFT
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		e.pressed = down
		w.push_input(e, true)
		await _frames(2)
	return "" if pressed[0] else "the click didn't press %s" % text


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func do_shot(file: String) -> bool:
	if DisplayServer.get_name() == "headless":
		return false  # nothing is drawn there
	OS.low_processor_usage_mode = false  # else no frame is drawn while nothing changes
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(file)
	OS.low_processor_usage_mode = true
	return error == OK


func do_quit() -> bool:
	get_tree().quit.call_deferred()
	return true
