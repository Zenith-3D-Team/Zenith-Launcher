extends RefCounted
## Loads the models of the model viewer and keeps the last ones, so that going through a list doesn't lag. One model is
## loaded at a time: what is picked drops whatever was being prepared, and once it is there its neighbours are made ready.
##
## Reading and unpacking are done on workers, a picture used by several models once. Everything else is on the main thread,
## with little of a frame for the graphics card. What is kept goes by its last use, the oldest first.

const Loader := preload("res://scripts/core/model_loader.gd")
const Catalog := preload("res://scripts/core/model_catalog.gd")
const Work := preload("res://scripts/core/work.gd")

## Of pictures and shapes on the graphics card. A usual model takes 10 to 40 MB, so this holds the last ten or so, and is
## a thirtieth of what a computer with 8 GB has, where the graphics card may use the same memory.
const LIMIT := 256 * 1024 * 1024
const LARGEST_AHEAD := LIMIT / 4  # a model that takes more isn't prepared
const FREE_AHEAD := 1024 * 1024 * 1024  # nor is any when the computer has less than this left
const LOADS := 2  # files being read; one that nobody wants any more can't be stopped
const UPLOAD_MS := 8.0  # of a frame, for sending pictures to the graphics card
const UPLOAD_MS_AHEAD := 3.0
## Of unpacked pictures at a time: one of 4096 x 4096 is 64 MB before it is made smaller.
const UNPACKED := 256 * 1024 * 1024
const UNPACKED_AHEAD := 64 * 1024 * 1024
const AHEAD := 2  # pictures at once: the workers are for what was picked
const PATIENCE_MS := 5000  # for the workers when the launcher closes


class Job extends RefCounted:
	signal ended  # it is there, or dropped
	var id := ""
	var work: Callable
	var picked := false  # or only prepared
	var over := false  # nobody wants it any more
	var done := false
	var loaded: Loader.Loaded

	func end(with: Loader.Loaded) -> void:
		loaded = with
		done = true
		ended.emit()

	func drop() -> void:
		over = true
		ended.emit()


class Part extends RefCounted:  # a picture of the model being loaded
	var key := ""
	var data: PackedByteArray
	var uses: Array = []
	var side := 0
	var image: Image
	var texture: Texture2D
	var task := -1


var limit := LIMIT
var total := 0  # bytes kept
var unpacked := 0  # how many pictures were unpacked, for the tests
var patience := PATIENCE_MS
var end_now := func() -> void: OS.kill(OS.get_process_id())
var _tree: SceneTree
var _dress: Callable  # (material, slot, texture)
var _models := {}  # id -> {"loaded", "keys": of its pictures, "bytes": of its shapes, "used"}
var _pictures := {}  # key -> {"texture", "bytes", "used", "models": how many kept ones have it}
var _clock := 0
var _loading := 0
var _job: Job
var _ahead: Array = []  # [id, work] each
var _tasks := {}  # those on workers -> where the result goes


func _init(tree: SceneTree, dress: Callable) -> void:
	_tree = tree
	_dress = dress
	tree.root.tree_exiting.connect(_on_quit)


## The model `work` (on a worker) loads, null when something else was asked for meanwhile. At once when it is kept.
func ask(id: String, work: Callable) -> Loader.Loaded:
	_ahead = []
	if _models.has(id):
		drop()
		_touch(id)
		return _models[id]["loaded"]
	var job := _job if _job != null and _job.id == id else _start(id, work, true)
	job.picked = true
	if not job.done and not job.over:
		await job.ended
	return job.loaded


## Makes these [id, work] ready one after the other while nothing is asked for.
func prepare(list: Array) -> void:
	_ahead = list.duplicate()
	if _job == null:
		_next()


## Stops loading; what is kept stays.
func drop() -> void:
	_ahead = []
	var job := _job
	_job = null
	if job != null:
		job.drop()


## Lets everything go but the model that is shown, which its view has.
func clear() -> void:
	drop()
	_models = {}
	_pictures = {}
	total = 0


func has(id: String) -> bool:
	return _models.has(id)


func is_busy() -> bool:
	return _job != null or _loading > 0


## The launcher is closing: a model made after the graphics are gone couldn't be let go of any more. Godot itself waits for
## its workers without end, so when one doesn't finish the program is ended here; every page is closed by now.
func _on_quit() -> void:
	drop()
	var until := Time.get_ticks_msec() + patience
	for task: int in _tasks:
		while not WorkerThreadPool.is_task_completed(task):
			if Time.get_ticks_msec() > until:
				end_now.call()
				return
			OS.delay_msec(5)
		WorkerThreadPool.wait_for_task_completion(task)
		(_tasks[task] as Array).clear()
	_tasks = {}
	clear()


# --- loading ----------------------------------------------------------------------------------------------------------

func _next() -> void:
	while not _ahead.is_empty():
		var one: Array = _ahead.pop_front()
		if _models.has(one[0]):
			_touch(one[0])
		elif _has_room():
			_start(one[0], one[1], false)
			return


static func _has_room() -> bool:
	var free := int(OS.get_memory_info().get("available", -1))
	return free < 0 or free >= FREE_AHEAD


## The job. A small one may be done already, and is no longer _job then.
func _start(id: String, work: Callable, picked: bool) -> Job:
	var before := _job
	var job := Job.new()
	job.id = id
	job.work = work
	job.picked = picked
	_job = job
	if before != null:
		before.drop()
	_run(job)
	return job


func _run(job: Job) -> void:
	var me := self  # keeps this until the workers are done, also when the viewer is gone
	await _load(job)
	if me._job == job:  # else it was dropped
		_job = null
		_next()


func _load(job: Job) -> void:
	while _loading >= LOADS:
		await _tree.process_frame
	if job.over:
		return
	_loading += 1
	var got: Array = [null, []]
	var read := func() -> void:
		if not job.over:
			got[0] = job.work.call()
			got[1] = _parts_of(got[0])
	var task := Work.begin(read)
	_tasks[task] = got
	while not WorkerThreadPool.is_task_completed(task):
		await _tree.process_frame
	_end(task)
	_loading -= 1
	var loaded: Loader.Loaded = got[0]
	var parts: Array = got[1]
	if job.over:
		return
	if loaded == null or loaded.node == null:
		job.end(loaded)
		return
	if not job.picked and _size_of(loaded, parts) > LARGEST_AHEAD:
		job.drop()
		return
	await _fill(job, parts)
	if job.over:
		return
	for part: Part in parts:
		if part.texture != null:
			for use: Array in part.uses:
				_dress.call(use[0], use[1], part.texture)
	_keep(job.id, loaded, parts)
	job.end(loaded)


## Its pictures by what is in them, each once. On a worker.
static func _parts_of(loaded: Loader.Loaded) -> Array:
	var parts := {}
	if loaded != null:
		for p: Array in loaded.pictures:
			var side := Loader.side_for(p[1])
			var data: PackedByteArray = p[0]
			var key := "%d|%d|%d" % [hash(data), data.size(), side]
			if not parts.has(key):
				var part := Part.new()
				part.key = key
				part.data = data
				part.side = side
				parts[key] = part
			(parts[key] as Part).uses.append_array(p[1])
		loaded.pictures = []
	return parts.values()


## The bytes a picture takes while it is unpacked.
static func _unpacked_size(part: Part) -> int:
	var size := Catalog._size_said(part.data) if part.data.size() >= 32 else Vector2i.ZERO
	return size.x * size.y * 4


static func _size_of(loaded: Loader.Loaded, parts: Array) -> int:
	var out := loaded.bytes
	for part: Part in parts:
		out += mini(_unpacked_size(part), part.side * part.side * 4) * 4 / 3
	return out


## Gives each part its texture: a kept one, or its picture unpacked on a worker and sent to the graphics card.
func _fill(job: Job, parts: Array) -> void:
	var waiting: Array = []
	for part: Part in parts:
		if _pictures.has(part.key):
			_pictures[part.key]["used"] = _tick()
			part.texture = _pictures[part.key]["texture"]
			part.data = PackedByteArray()
		else:
			waiting.append(part)
	var running: Array = []
	var ready: Array = []
	while not (waiting.is_empty() and running.is_empty() and ready.is_empty()):
		var room := UNPACKED if job.picked else UNPACKED_AHEAD
		for part: Part in running + ready:
			room -= _unpacked_size(part)
		while not waiting.is_empty() and not job.over and (running.is_empty() or _unpacked_size(waiting[0]) <= room and (job.picked or running.size() < AHEAD)):
			var part: Part = waiting.pop_front()
			room -= _unpacked_size(part)
			unpacked += 1
			part.task = Work.begin(_unpack.bind(part, job))
			_tasks[part.task] = []
			running.append(part)
		await _tree.process_frame
		for part: Part in running.filter(func(p: Part) -> bool: return WorkerThreadPool.is_task_completed(p.task)):
			_end(part.task)
			running.erase(part)
			ready.append(part)
		if job.over:
			waiting = []
			ready = []
			continue
		var until := Time.get_ticks_usec() + int((UPLOAD_MS if job.picked else UPLOAD_MS_AHEAD) * 1000.0)
		while not ready.is_empty() and Time.get_ticks_usec() < until:
			_upload(ready.pop_front())


func _end(task: int) -> void:
	WorkerThreadPool.wait_for_task_completion(task)
	_tasks.erase(task)


static func _unpack(part: Part, job: Job) -> void:
	if not job.over:
		part.image = Loader.decode(part.data, part.side)


func _upload(part: Part) -> void:
	part.data = PackedByteArray()
	if part.image == null:  # damaged: the model is shown without it
		return
	part.texture = ImageTexture.create_from_image(part.image)
	_keep_picture(part.key, part.texture)
	part.image = null
	_trim()


# --- keeping ----------------------------------------------------------------------------------------------------------

func _tick() -> int:
	_clock += 1
	return _clock


func _keep_picture(key: String, texture: Texture2D) -> void:
	var bytes := texture.get_width() * texture.get_height() * 16 / 3  # four a pixel, and its smaller sizes
	_pictures[key] = {"texture": texture, "bytes": bytes, "used": _tick(), "models": 0}
	total += bytes


func _keep(id: String, loaded: Loader.Loaded, parts: Array) -> void:
	var keys: Array = []
	for part: Part in parts:
		if part.texture == null:
			continue
		if not _pictures.has(part.key):  # gone again already: this model alone is over the limit
			_keep_picture(part.key, part.texture)
		_pictures[part.key]["models"] += 1
		keys.append(part.key)
	_models[id] = {"loaded": loaded, "keys": keys, "bytes": loaded.bytes, "used": 0}
	total += loaded.bytes
	_touch(id)
	_trim(id)


func _touch(id: String) -> void:
	var at := _tick()
	_models[id]["used"] = at
	for key: String in _models[id]["keys"]:
		_pictures[key]["used"] = at


## Lets the oldest go until the rest is within the limit. A model on show stays, and so do the pictures it has: letting
## go of them here would free nothing. `but` is one that is about to be shown.
func _trim(but := "") -> void:
	while total > limit:
		var model := ""
		for id: String in _models:
			if id != but and _models[id]["loaded"].node != null and (model == "" or _models[id]["used"] < _models[model]["used"]):
				model = id
		var picture := ""
		for key: String in _pictures:
			if _pictures[key]["models"] == 0 and (picture == "" or _pictures[key]["used"] < _pictures[picture]["used"]):
				picture = key
		if picture != "" and (model == "" or _pictures[picture]["used"] <= _models[model]["used"]):
			total -= _pictures[picture]["bytes"]
			_pictures.erase(picture)
		elif model != "":
			total -= _models[model]["bytes"]
			for key: String in _models[model]["keys"]:
				_pictures[key]["models"] -= 1
			_models.erase(model)
		else:
			return


## The view has given a model's node back.
func returned() -> void:
	_trim()
