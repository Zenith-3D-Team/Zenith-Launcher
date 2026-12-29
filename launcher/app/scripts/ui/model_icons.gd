extends Node
## The small pictures of the model viewer's list: made on a worker in the list's order, turned into textures here a few
## a frame, and kept while the viewer is open.

signal came(key: String, texture: Texture2D)

const Catalog := preload("res://scripts/core/model_catalog.gd")
const Pictures := preload("res://scripts/core/factorio_pictures.gd")
const Work := preload("res://scripts/core/work.gd")

const SIDE := 32
const BUDGET_MS := 3.0  # of a frame

var catalog: Catalog
var _kept := {}  # pack|tab|key -> Texture2D, null for none
var _job := {"over": true}
var _done: Array = []
var _lock := Mutex.new()
var _prefix := ""


func _init() -> void:
	set_process(false)


func _exit_tree() -> void:
	stop()


func stop() -> void:
	_job["over"] = true
	set_process(false)


func has(pack: String, tab: String, key: String) -> bool:
	return _kept.has(_name(pack, tab, key))


func texture(pack: String, tab: String, key: String) -> Texture2D:
	return _kept.get(_name(pack, tab, key))


## Models and items have Factorio's icon whatever the pack; the other tabs the pack's own picture.
static func _name(pack: String, tab: String, key: String) -> String:
	return "%s|%s|%s" % ["" if tab in ["models", "items"] else pack, tab, key]


## Makes the ones not there yet, in this order; what was still being made for another list stops.
func want(pack: String, tab: String, keys: Array) -> void:
	stop()
	var missing := keys.filter(func(k: String) -> bool: return not has(pack, tab, k))
	if missing.is_empty() or catalog == null:
		return
	var job := {"over": false, "task": -1}
	_job = job
	_done = []
	_prefix = _name(pack, tab, "")
	_work(get_parent(), catalog, pack, tab, missing, job, _done, _lock)
	set_process(true)


## Static: it outlives the viewer by at most one picture.
static func _work(node: Node, from: Catalog, pack: String, tab: String, keys: Array, job: Dictionary, into: Array, lock: Mutex) -> void:
	var tree := node.get_tree()
	var task := Work.begin(func() -> void:
		for k: String in keys:
			if job["over"]:
				return
			var img := picture(from, pack, tab, k)
			lock.lock()
			into.append([k, Pictures.fit(img, SIDE) if img != null else null])
			lock.unlock())
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	job["done"] = true


## A key's picture in a pack (the Factorio pack: the install's own), any size; null without one. On a worker.
static func picture(from: Catalog, pack: String, tab: String, key: String, side := SIDE) -> Image:
	if pack == Catalog.FACTORIO or tab in ["models", "items"]:
		match tab:
			"tiles":
				return from.factorio.tile(from.tiles[key]) if from.has_tile(key) else null
			"decor":
				return from.factorio.decorative(from.decor.get(key))
		var layers := from.icon_layers(key)
		if layers.is_empty() and tab == "models":  # a part or a corpse: what it belongs to
			var at := key.rfind("-")
			while at > 0 and layers.is_empty():
				layers = from.icon_layers(key.left(at))
				at = key.left(at).rfind("-")
		return from.factorio.icon(layers, side)
	var p := from.pack(pack)
	var file := ""
	if tab == "icons":
		for k: String in [("" if key.contains("/") else "item/") + key, key.get_file()]:
			var found := from.names.variants_in(p["icons"], k)
			if not found.is_empty():
				file = str(p["icons"][found[0]])
				break
	else:
		for f: String in from.files_of(pack, tab, key):
			if not f.get_extension().to_lower() in Catalog.MODEL_EXTS:
				file = f
				break
	var img := from.picture(p, file) if file != "" else null
	if img == null or tab == "decor":
		return img
	if tab == "tiles":
		return Pictures.cut_tile(img, int(_tile_rule(p, key).get("count", 1)) if from.files_of(pack, tab, key).size() == 1 else 1)
	return Pictures.square(img)


## What a pack.json says of a tile: the general rules first, its own last.
static func _tile_rule(p: Dictionary, key: String) -> Dictionary:
	var rules: Dictionary = (p["info"] as Dictionary).get("tiles", {})
	var out := {}
	var fits := rules.keys().filter(func(r: String) -> bool: return r.contains("*") and key.match(r))
	fits.sort_custom(func(a: String, b: String) -> bool: return a.length() < b.length())
	for r: String in fits + [key]:
		out.merge(rules.get(r, {}), true)
	return out if out.get("count") == null or out["count"] is float or out["count"] is int else {}


func _process(_delta: float) -> void:
	var until := Time.get_ticks_usec() + int(BUDGET_MS * 1000.0)
	while Time.get_ticks_usec() < until:
		_lock.lock()
		var next: Variant = _done.pop_front()
		_lock.unlock()
		if next == null:
			if _job.has("done"):
				set_process(false)
			return
		var t: Texture2D = ImageTexture.create_from_image(next[1]) if next[1] != null else null
		_kept[_prefix + str(next[0])] = t
		if t != null:
			came.emit(str(next[0]), t)
