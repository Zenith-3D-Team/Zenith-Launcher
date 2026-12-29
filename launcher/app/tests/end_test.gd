extends SceneTree
## The launcher's program ends, whatever is still waiting for a worker when it is closed: core/work.gd says what can go wrong.
## check.py runs this with four threads too, where it did, and stops a program that doesn't end.
##   -s res://tests/end_test.gd -- --scratch=<dir>

const Work := preload("res://scripts/core/work.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Content := preload("res://scripts/core/content.gd")
const ONLY := "core/work.gd"  # gives Godot's workers anything
const CALLS := ["WorkerThreadPool.add_task(", "WorkerThreadPool.add_group_task(", "load_threaded_request("]

var _failed := 0
var _passed := 0


func _initialize() -> void:
	_run()


func _check(ok: bool, what: String, more: Variant = "") -> void:
	print("ok    " if ok else "FAIL  ", what, "" if ok else "  %s" % more)
	_passed += int(ok)
	_failed += int(not ok)


func _run() -> void:
	_check(await Work.done(func() -> Variant: return 7) == 7 and await Installs.on_worker(func() -> Variant: return "x") == "x", "what the work returns comes back")
	var others: Array = []
	for f in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(f)
		for call: String in CALLS:
			if text.contains(call) and not f.ends_with(ONLY):
				others.append([f.trim_prefix("res://scripts/"), call])
	_check(others.is_empty(), "everything on other threads goes through %s" % ONLY, others)
	var got: Array = []
	for path: String in ["res://scripts/core/bug_report.gd", "res://scripts/core/log_text.gd"]:
		_load(path, got)
	while got.size() < 2:
		await process_frame
	_check(not got.has(null), "scripts asked for at once come one after another", got)
	print("%d passed, %d failed" % [_passed, _failed])
	for i in 3:  # with few threads some still wait when the program ends; long enough that all else has ended before them
		Installs.on_worker(OS.delay_msec.bind(400))
		Content.off_thread(null, OS.delay_msec.bind(400))
	quit(1 if _failed > 0 else 0)


func _load(path: String, into: Array) -> void:
	into.append(await Work.script(path))


func _scripts(under: String) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(under):
		if f.ends_with(".gd"):
			out.append(under.path_join(f))
	for d in DirAccess.get_directories_at(under):
		out.append_array(_scripts(under.path_join(d)))
	return out
