extends Node
## Does in Zenith's window what a player does, for launcher/tools/window_case.py, which loads this add-on with --addons=.
## A command is a JSON file in --drive=<folder>: `<n>.do`, [name, arguments...]; its answer is `<n>.done`. Clicks and keys
## are events given to Zenith's own window at the place of the button, never the computer's mouse.

const FRONT_END := "res://scripts/menu/front_end.gd"

var dir := ""
var n := 1
var fe: Node = null
var working := false


func addon_start(_api: Variant) -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--drive="):
			dir = a.get_slice("=", 1)
	while dir != "" and FileAccess.file_exists(dir.path_join("%d.done" % n)):  # Zenith started itself again
		n += 1


func _process(_delta: float) -> void:
	if fe == null or not is_instance_valid(fe):
		fe = _front_end(get_tree().root)
	var file := dir.path_join("%d.do" % n)
	if dir == "" or fe == null or working or not FileAccess.file_exists(file):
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


func _front_end(from: Node) -> Node:
	if from.get_script() != null and str((from.get_script() as Script).resource_path) == FRONT_END:
		return from
	for c in from.get_children():
		var found := _front_end(c)
		if found != null:
			return found
	return null


func _top() -> Node:
	var all: Array = fe.get("_overlays")
	return all.back() if not all.is_empty() else null


## The words of what lies on top, for a sentence when something is not as expected.
func _words(o: Node) -> String:
	if o == null:
		return ""
	return " | ".join(PackedStringArray(o.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)))


func do_state() -> Dictionary:
	var states: Dictionary = (fe.get_script() as Script).get_script_constant_map()["State"]
	var top := _top()
	var menu: Variant = fe.get("_esc_menu")
	var save: Object = fe.get("world_save")
	var launcher: Object = fe.get("launcher")
	return {"state": str(states.find_key(int(fe.get("state")))), "top": str(top.name) if top != null else "", "words": _words(top),
		"menu": menu != null and is_instance_valid(menu), "said": str(save.get("said")) if save != null else "",
		"saving": (save != null and bool(save.call("busy"))) or not (fe.get("_progress") as Dictionary).is_empty(),
		"world": str(launcher.call("world_path")), "working": str(launcher.get("save_path")), "display": DisplayServer.get_name(),
		"user": OS.get_user_data_dir(), "pid": OS.get_process_id()}


func do_rcon(line: String) -> String:
	return str(await (fe.get("launcher").get("rcon") as Object).call("run", get_tree(), line))


func do_escape() -> bool:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.window_id = get_tree().root.get_window_id()
		e.keycode = KEY_ESCAPE
		e.physical_keycode = KEY_ESCAPE
		e.pressed = down
		Input.parse_input_event(e)
		for i in 3:
			await get_tree().process_frame
	return true


## A left click in the middle of the button called `button`, or what kept it from being one. `inside`: the window it is in.
func do_click(button: String, inside: String) -> String:
	var root := get_tree().root
	var window := root.find_child(inside, true, false)
	var b := window.find_child(button, true, false) as BaseButton if window != null else null
	if b == null or not b.is_visible_in_tree():
		return "there is no button %s in %s" % [button, inside]
	if b.disabled:
		return "the button %s can't be pressed: %s" % [button, b.tooltip_text]
	var at := root.get_final_transform() * (b.get_global_transform_with_canvas() * (b.size * 0.5))
	if not Rect2(Vector2.ZERO, Vector2(root.size)).has_point(at):
		return "the button %s is outside the window" % button
	var move := InputEventMouseMotion.new()
	move.window_id = root.get_window_id()
	move.position = at
	move.global_position = at
	Input.parse_input_event(move)
	for i in 3:
		await get_tree().process_frame
	var under := root.gui_get_hovered_control()
	if under != b and not (under != null and b.is_ancestor_of(under)):
		return "something lies over the button %s: %s" % [button, under]
	var pressed := [false]
	b.pressed.connect(func() -> void: pressed[0] = true, CONNECT_ONE_SHOT)
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.window_id = root.get_window_id()
		e.position = at
		e.global_position = at
		e.button_index = MOUSE_BUTTON_LEFT
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		e.pressed = down
		Input.parse_input_event(e)
		for i in 3:
			await get_tree().process_frame
	return "" if pressed[0] else "the click didn't press %s" % button
