extends Control
## The pictures of the model packs for the Model packs page (core/pack_pictures.gd): found on a worker and kept while the
## launcher runs. A pack without one has its model drawn once, out of sight. The page waits for none of it: what this
## needs is loaded on a thread, and what draws models only when one has to be drawn.

signal came(id: String)  # look at of() again

const Content := preload("res://scripts/core/content.gd")
const Work := preload("res://scripts/core/work.gd")
const FOUND := "res://scripts/core/pack_pictures.gd"
const VIEW := "res://scripts/ui/model_view.gd"
const WORK := "res://scripts/core/model_work.gd"
const CHOICES := "res://scripts/core/model_choices.gd"
const SIDE := 128.0  # px of a drawn one

var app: Node
var can_draw := DisplayServer.get_name() != "headless"
var busy := false
var _pictures := {}  # stamp -> Texture2D, null for a pack without one
var _stamps := {}  # pack id -> its stamp when it was last looked at
var _all: Array = []
var _again := false
var _found: GDScript


func _init() -> void:
	top_level = true  # takes no place on the page
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func of(id: String) -> Texture2D:
	return _pictures.get(_stamps.get(id, ""))


## Finds those of core/packs.gd's list that aren't there yet.
func want(all: Array) -> void:
	_all = all.duplicate(true)
	_again = busy
	if busy or not is_inside_tree():
		return
	busy = true
	if _found == null:
		_found = await Work.script(FOUND)
	var found := _found
	var dir := str((app.get("installs").call("current") as Dictionary).get("dir", ""))
	var data := str(app.get("factorio").call("data_dir"))
	var list := _all
	var have := _pictures.duplicate()
	var got: Dictionary = await Content.off_thread(app, func() -> Variant: return found.call("look", list, dir, data, have))
	_stamps.clear()
	for p: Dictionary in list:
		var id := str(p["id"])
		var one: Dictionary = got["packs"].get(id, {})  # none for a pack that Zenith refuses
		_stamps[id] = one.get("stamp", "")
		if one.get("picture") != null:
			_take(id, one["picture"])
			continue
		if one.get("model") == "" and not have.has(one["stamp"]):
			_pictures[one["stamp"]] = null  # there is nothing: not looked for again
		came.emit(id)
	for id: String in got["packs"]:
		if str(got["packs"][id]["model"]) != "" and is_inside_tree() and not _again:
			await _stand_in(got["catalog"], list, id, got["packs"][id])
	busy = false
	if _again:
		want(_all)


func _take(id: String, img: Image) -> void:
	img.generate_mipmaps()
	_pictures[_stamps[id]] = ImageTexture.create_from_image(img)
	came.emit(id)


func _stand_in(c: RefCounted, list: Array, id: String, one: Dictionary) -> void:
	var name := str(one["model"])
	var stamp := str(one["stamp"])
	var img: Image = await _still(c, list, id, name) if can_draw else null
	if not is_inside_tree():
		return
	var found := _found
	if img != null:
		img = await Content.off_thread(app, func() -> Variant: return found.call("drawn", stamp, img))
	if img == null and is_inside_tree():
		img = await Content.off_thread(app, func() -> Variant: return found.call("instead", c, id, name))
	if img != null:
		_take(id, img)
	else:
		_pictures[stamp] = null


## The model as the viewer first shows it; null when that can't be.
func _still(c: RefCounted, list: Array, id: String, name: String) -> Image:
	var scripts: Array = []
	for path: String in [VIEW, WORK, CHOICES]:
		scripts.append(await Work.script(path))
	if scripts.has(null) or not is_inside_tree():
		return null
	var choices: RefCounted = scripts[2].new(app, c)
	choices.call("reload", list)
	var view: Control = scripts[0].new()
	view.set("app", app)
	view.set("standing", true)
	view.custom_minimum_size = Vector2.ZERO
	add_child(view)
	view.position = Vector2(-9000, 0)
	view.size = Vector2.ONE * SIDE
	var family := str((c.get("names") as RefCounted).call("family", name))
	view.call("show_from", (scripts[1].call("of", c, choices, id, "models", family, name) as Dictionary)["load"])
	if view.get("busy"):
		await Signal(view, "shown_model")
	var img: Image = null
	if str(view.get("problem")) == "":
		while not is_visible_in_tree():  # nothing is drawn while another page is open
			await visibility_changed
		img = await _photo(view)
		if img != null and bool(_found.call("is_dark", img)) and is_inside_tree():
			view.call("on_lighter")
			img = await _photo(view)
	view.queue_free()
	return img if img != null and not img.is_empty() else null


func _photo(view: Control) -> Image:
	for i in 2:
		queue_redraw()  # the launcher draws only when something has changed
		await RenderingServer.frame_post_draw
	return view.call("still")
