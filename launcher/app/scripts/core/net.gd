extends Node
## Every request the launcher makes goes through here, so there is one place that says what is sent: an HTTPS GET with
## "User-Agent: Zenith-Launcher/<version>" and nothing else. No id, no query string about the player, no upload.
##
## Nothing is asked on its own unless the player chose "Check automatically" (config network/mode "auto"): a request
## with `manual` false is answered from the cache, or with error "offline". `--offline`: no request at all.
##
## Answers are kept in the cache folder with their ETag; an unchanged one costs GitHub's hourly limit nothing.
## download() fetches a big file in pieces, goes on where it stopped, and only hands it over when its SHA-256 is right.

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Request := preload("res://scripts/core/request.gd")
const Work := preload("res://scripts/core/work.gd")

const TIMEOUT_MS := 20000
const LATE_MS := 1000  # after which a request that should have ended by itself is stopped from here
const QUIT_MS := 1000  # that a thread left behind has to end in when the launcher closes
const QUIET_MS := 30000  # a download goes on with a new connection when nothing came for so long
const PIECE := 32 * 1024 * 1024
const TRIES := 4
const MOST_UNSAID := 4 * 1024 * 1024 * 1024  # of a download that comes without its size
const NOT_HTTPS := "the server sends the launcher on to an address that isn't https"
const OTHER_HOST := "the server sends the launcher on to another one"


## One download. `state`: waiting, running, checking, done, failed, cancelled.
class Job extends RefCounted:
	signal progress(job: Job)
	signal finished(job: Job)
	var title := ""
	var url := ""
	var path := ""
	var size := 0  # expected bytes, 0 unknown
	var got := 0
	var speed := 0.0  # bytes a second
	var sha256 := ""
	var state := "waiting"
	var error := ""
	var _cancel := false

	func cancel() -> void:
		_cancel = true

	func active() -> bool:
		return state in ["waiting", "running", "checking"]


signal job_started(job: Job)

var config: RefCounted  # config.gd
var quiet_ms := QUIET_MS
var timeout_ms := TIMEOUT_MS
var end_now := func() -> void: OS.kill(OS.get_process_id())  # Godot waits for a thread without end
var _running: Array[Request] = []


func _ready() -> void:
	get_tree().root.tree_exiting.connect(_on_quit)


static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0"))


static func url_ok(url: String) -> bool:
	return Request.url_ok(url)


func allowed(manual: bool) -> bool:
	if Args.has("--offline"):
		return false
	return manual or (config != null and str(config.get_value("network", "mode")) == "auto")


## {ok, code, body: PackedByteArray, error, cached: bool}. `max_bytes` stops a wrong address from filling the memory.
## With `same_host` no other host is asked, also when this one sends the launcher on there.
func fetch(url: String, manual := false, accept := "", max_bytes := 16 * 1024 * 1024, same_host := false) -> Dictionary:
	var kept := _kept(url)
	if not url_ok(url):
		return {"ok": false, "code": 0, "body": PackedByteArray(), "error": "not an https address", "cached": false}
	if not allowed(manual):
		if kept.is_empty():
			return {"ok": false, "code": 0, "body": PackedByteArray(), "error": "offline", "cached": false}
		return {"ok": true, "code": 200, "body": kept["body"], "error": "", "cached": true}
	var headers := PackedStringArray(["User-Agent: Zenith-Launcher/" + version()])
	if accept != "":
		headers.append("Accept: " + accept)
	if not kept.is_empty() and str(kept["etag"]) != "":
		headers.append("If-None-Match: " + str(kept["etag"]))
	headers.append("Accept-Encoding: gzip")
	var r := Request.new()
	r.url = url
	r.headers = headers
	r.takes = {200: max_bytes}
	r.total_ms = timeout_ms
	r.same_host = same_host
	_begin(r)
	var until := Time.get_ticks_msec() + timeout_ms + LATE_MS
	while not r.over and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if not _done(r):
		return _fall_back(kept, 0, "no connection")
	var code := r.code
	if r.problem != "":
		return _fall_back(kept, code, {"quiet": "no connection", "lost": "no connection", "redirect": NOT_HTTPS, "host": OTHER_HOST}.get(r.problem, "the answer couldn't be read"))
	if code == 304 and not kept.is_empty():
		return {"ok": true, "code": 200, "body": kept["body"], "error": "", "cached": false}
	if code != 200:
		return _fall_back(kept, code, "the server is limiting requests; try again later" if code in [403, 429] else "the server answered %d" % code)
	_keep(url, r.header("etag"), r.body)
	return {"ok": true, "code": 200, "body": r.body, "error": "", "cached": false}


## As fetch(), with "data": the JSON, or null and an error when it isn't any. One that was kept and can't be read is
## asked for again.
func fetch_json(url: String, manual := false, accept := "") -> Dictionary:
	var had := not kept_body(url).is_empty()
	var r: Dictionary = await fetch(url, manual, accept)
	var json := JSON.new()
	if r["ok"] and json.parse((r["body"] as PackedByteArray).get_string_from_utf8()) != OK:
		_forget(url)
		if had and allowed(manual):
			r = await fetch(url, manual, accept)
		if r["ok"] and json.parse((r["body"] as PackedByteArray).get_string_from_utf8()) != OK:
			_forget(url)
			r["ok"] = false
			r["error"] = "the answer isn't valid JSON"
	r["data"] = json.data if r["ok"] else null
	return r


## What fetch() would answer without asking: the kept body, or empty.
func kept_body(url: String) -> PackedByteArray:
	var kept := _kept(url)
	return kept["body"] if not kept.is_empty() else PackedByteArray()


## Drops what was kept of an address: it isn't there any more.
func forget(url: String) -> void:
	_forget(url)


func _fall_back(kept: Dictionary, code: int, error: String) -> Dictionary:
	if kept.is_empty():
		return {"ok": false, "code": code, "body": PackedByteArray(), "error": error, "cached": false}
	return {"ok": true, "code": code, "body": kept["body"], "error": error, "cached": true}


static func _cache_file(url: String) -> String:
	return Paths.cache_dir().path_join("http").path_join(url.sha256_text().left(32))


static func _kept(url: String) -> Dictionary:
	var file := _cache_file(url)
	if not FileAccess.file_exists(file):
		return {}
	var body := FileAccess.get_file_as_bytes(file)
	var tag := FileAccess.get_file_as_string(file + ".etag").split("\n") if FileAccess.file_exists(file + ".etag") else PackedStringArray()
	if tag.size() != 2:  # not said (older launchers): shown, but asked for as if it weren't there
		return {"body": body, "etag": ""}
	return {"body": body, "etag": tag[0]} if tag[1] == _sum(body) else {}


## Each file is whole or not there, and the body's tag, which has the sum of the body, comes last.
static func _keep(url: String, etag: String, body: PackedByteArray) -> void:
	var file := _cache_file(url)
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	if FileAccess.file_exists(file + ".etag") and DirAccess.remove_absolute(file + ".etag") != OK:
		return
	if _put(file, body):
		_put(file + ".etag", (etag + "\n" + _sum(body)).to_utf8_buffer())


static func _put(file: String, bytes: PackedByteArray) -> bool:
	var part := file + ".part"
	var f := FileAccess.open(part, FileAccess.WRITE)
	if f == null:
		return false
	var ok := f.store_buffer(bytes)
	f.close()
	if ok and FileAccess.get_size(part) == bytes.size() and DirAccess.rename_absolute(part, file) == OK:
		return true
	DirAccess.remove_absolute(part)
	return false


static func _forget(url: String) -> void:
	for file: String in [_cache_file(url), _cache_file(url) + ".etag"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


static func _sum(body: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if not body.is_empty():
		h.update(body)
	return h.finish().hex_encode()


# --- downloads -----------------------------------------------------------------------------------------------------

## Fetches `url` into `path`; always the player's own click. `sha256` is required: a file nobody can check isn't kept.
## The job is returned at once; wait with `await job.finished` (or look at job.state when it is no longer active()).
func download(url: String, path: String, size: int, sha256: String, title: String) -> Job:
	var job := Job.new()
	job.url = url
	job.path = path
	job.size = size
	job.sha256 = sha256.to_lower().trim_prefix("sha256:")
	job.title = title
	_run.call_deferred(job)
	job_started.emit(job)
	return job


func _run(job: Job) -> void:
	if Args.has("--offline"):
		return _end(job, "failed", "the launcher was started with --offline")
	if not url_ok(job.url):
		return _end(job, "failed", "not an https address")
	if job.sha256.length() != 64:
		return _end(job, "failed", "it has no SHA-256 to check it with")
	DirAccess.make_dir_recursive_absolute(job.path.get_base_dir())
	var part := job.path + ".part"
	var note := job.path + ".part.txt"  # what the part is of: another file's rest is never added to it
	if not FileAccess.file_exists(note) or FileAccess.get_file_as_string(note) != job.sha256:
		DirAccess.remove_absolute(part)
	var n := FileAccess.open(note, FileAccess.WRITE)
	if n == null:
		return _end(job, "failed", "can't write to %s" % job.path.get_base_dir())
	n.store_string(job.sha256)
	n.close()
	job.got = _size(part)
	job.state = "running"
	job.progress.emit(job)
	var tries := 0
	var whole := false
	while not whole and (job.size == 0 or job.got < job.size):
		if job._cancel:
			return _end(job, "cancelled", "")
		var before := job.got
		var r: Dictionary = await _piece(job, part)
		if job._cancel:
			return _end(job, "cancelled", "")
		whole = bool(r["whole"])
		if str(r["error"]) == "":
			tries = 0
			if job.got == before and not whole:
				return _end(job, "failed", "the server sent nothing")
			continue
		tries = 1 if job.got > before else tries + 1
		if tries >= TRIES or bool(r["final"]):
			return _end(job, "failed", str(r["error"]))
		var again := Time.get_ticks_msec() + 2000 * tries
		while Time.get_ticks_msec() < again and not job._cancel:
			await get_tree().process_frame
	job.state = "checking"
	job.progress.emit(job)
	var out := [""]
	var task := Work.begin(func() -> void: out[0] = FileAccess.get_sha256(part))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	if job._cancel:
		return _end(job, "cancelled", "")
	if str(out[0]).to_lower() != job.sha256:
		DirAccess.remove_absolute(part)
		DirAccess.remove_absolute(note)
		return _end(job, "failed", "the file isn't the published one (its SHA-256 differs), so it was deleted")
	if FileAccess.file_exists(job.path):
		DirAccess.remove_absolute(job.path)
	if DirAccess.rename_absolute(part, job.path) != OK:
		return _end(job, "failed", "can't write %s" % job.path)
	DirAccess.remove_absolute(note)
	_end(job, "done", "")


## The next PIECE of the file, added to `part`. {error, final: no use trying again, whole: the server sent all of it}
func _piece(job: Job, part: String) -> Dictionary:
	var from := job.got
	var last := from + PIECE - 1
	if job.size > 0:
		last = mini(last, job.size - 1)
	var r := Request.new()
	r.url = job.url
	r.headers = PackedStringArray(["User-Agent: Zenith-Launcher/" + version(), "Range: bytes=%d-%d" % [from, last]])
	r.takes = {200: job.size if job.size > 0 else MOST_UNSAID, 206: last - from + 1}
	r.file = part
	r.from = from
	r.quiet_ms = quiet_ms
	var seen := 0
	var at := Time.get_ticks_msec()
	_begin(r)
	while not r.over and not job._cancel and Time.get_ticks_msec() - r.alive_ms < quiet_ms + LATE_MS:
		await get_tree().process_frame
		var msec := Time.get_ticks_msec()
		if msec - at >= 250:
			var now := r.got
			var rate := float(now - seen) / (float(msec - at) / 1000.0)
			job.speed = rate if job.speed == 0.0 else lerpf(job.speed, rate, 0.25)
			seen = now
			at = msec
			job.got = now if r.code == 200 else from + now  # 200: all of it from the start, as the part isn't added to
			job.progress.emit(job)
	var ended := _done(r)
	job.got = _size(part)  # what came before a connection was lost is kept
	if not ended:
		return {"error": "the connection went quiet", "final": false, "whole": false}
	if r.problem != "":
		return {"error": {"quiet": "the connection went quiet", "lost": "the connection was lost", "redirect": NOT_HTTPS,
			"part": "the server sends another part of the file than was asked for", "large": "the server sends more than the file has", "write": "can't write %s (is the disk full?)" % part}.get(r.problem, "the answer couldn't be read"),
			"final": not r.problem in ["quiet", "lost"], "whole": false}
	match r.code:
		200:  # no Range there: this is the whole file
			return {"error": "", "final": false, "whole": true}
		206:
			return {"error": "", "final": false, "whole": job.size == 0 and r.got < last - from + 1}
		416:  # nothing after what is here: whole when the size wasn't known
			return {"error": "" if job.size == 0 else "the file on the server is shorter than it should be", "final": true, "whole": true}
	return {"error": "the server answered %d" % r.code, "final": r.code in [401, 403, 404, 410], "whole": false}


func _begin(r: Request) -> void:
	_running.append(r)
	if r.start() != OK:
		r.problem = "lost"
		r.over = true


## Ends it when it still runs, which takes a few milliseconds. False when it couldn't be ended: see Request.stop().
func _done(r: Request) -> bool:
	_running.erase(r)
	return r.stop()


func _exit_tree() -> void:
	for r: Request in _running:
		r._stop = true  # all at once, so that the waiting is for one
	for r: Request in _running.duplicate():
		_done(r)


func _on_quit() -> void:
	var until := Time.get_ticks_msec() + QUIT_MS
	while Request.left() > 0:
		if Time.get_ticks_msec() > until:
			end_now.call()
			return
		OS.delay_msec(5)


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else 0


func _end(job: Job, state: String, error: String) -> void:
	job.state = state
	job.error = error
	job.speed = 0.0
	if state == "failed":
		print("[download] %s: %s" % [job.title, error])
	job.progress.emit(job)
	job.finished.emit(job)
