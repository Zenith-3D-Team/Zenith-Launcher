extends RefCounted
## Work on Godot's worker threads. Everything that goes there goes through here (tests/end_test.gd looks).
##
## Godot 4.8 holds tasks of low priority back until few enough run, and a program that ends while one still waits never
## ends: each worker looks once whether anything is left, and nobody wakes it when that has gone. It takes a computer with
## few threads and one unlucky moment. So nothing here has low priority, and scripts, which Godot itself loads with it, are
## loaded one after another.

static var _loading := false


## Starts `work`; the number is for WorkerThreadPool.
static func begin(work: Callable) -> int:
	return WorkerThreadPool.add_task(work, true)


## Runs `work` and waits for what it returns without holding the window up.
static func done(work: Callable) -> Variant:
	var out: Array = [null]
	var task := begin(func() -> void: out[0] = work.call())
	var tree := Engine.get_main_loop() as SceneTree
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return out[0]


## A script and all it needs, read on a worker; null when it can't be.
static func script(path: String) -> GDScript:
	var tree := Engine.get_main_loop() as SceneTree
	while _loading:
		await tree.process_frame
	_loading = true
	ResourceLoader.load_threaded_request(path)
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await tree.process_frame
	_loading = false
	return ResourceLoader.load_threaded_get(path) as GDScript
