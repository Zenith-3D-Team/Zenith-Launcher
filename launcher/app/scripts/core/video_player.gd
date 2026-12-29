extends Node
## Plays one of Zenith's videos in the News page, on Windows: starts the small program beside the launcher
## (launcher/player/), which shows YouTube's own player over `place`, a control of the page, and ends with this node.
## Loaded when a video is played, never before (pages/news.gd).
##
## The program's window lies over everything the launcher draws. So it is hidden, and the video paused, while a dialog, a
## menu or a message is where it is.

signal started  # the video plays
signal over(problem: String, unseen: bool)  # it ended by itself: a sentence for the player; `unseen`: nothing was shown

const Paths := preload("res://scripts/core/paths.gd")
const Program := preload("res://scripts/core/player_program.gd")

const SLOWEST := 25000  # ms until the video must be there
const EARLY := 15000  # ms of playing in which a crash of the browser part is answered by starting again
const STARTS := 3  # at most
const MOST_WAITING := 4096  # bytes without a line's end: that isn't our program
const NO_RUNTIME := "Microsoft's WebView2, which shows videos here, isn't on this computer or is too old."
const WHY := {
	"no-runtime": NO_RUNTIME, "old-runtime": NO_RUNTIME,
	"video 100": "YouTube doesn't have this video any more, or it is private.",
	"video 101": "This video may only be watched on YouTube.",
	"video 150": "This video may only be watched on YouTube.",
	"network": "YouTube couldn't be reached. Check your internet connection. \"Watch on YouTube\" tries it in your browser.",
	"slow": "YouTube's player didn't answer.",
}

var app: Control
var place: Control
var state := ""  # "", starting, playing, paused, ended
var full := false  # over the whole screen

var _pid := -1
var _pipe: FileAccess
var _errors: FileAccess
var _heard := PackedByteArray()
var _asked_at := 0
var _seen := false
var _played_at := 0
var _id := ""
var _starts := 1
var _sent_place := Rect2i()
var _sent_shown := true


static func is_video(id: String) -> bool:
	return RegEx.create_from_string("^[A-Za-z0-9_-]{11}\\z").search(id) != null


## Plays `id` over the control `at`; false when that can't be done here.
func play(id: String, at: Control) -> bool:
	if not Program.there() or not is_video(id) or state != "":
		return false
	place = at
	_id = id
	return _start()


func _start() -> bool:
	_sent_place = _pixels()
	_sent_shown = true
	var line := Program.stand_in.slice(1)
	line.append_array(["--window=%d" % DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE, get_window().get_window_id()),
		"--video=" + _id, "--cache=" + Paths.cache_dir().replace("/", "\\" if OS.get_name() == "Windows" else "/"),
		"--place=%d,%d,%d,%d" % [_sent_place.position.x, _sent_place.position.y, _sent_place.size.x, _sent_place.size.y]])
	if not _sound():
		line.append("--quiet")  # the first one ever, and after one whose sound was off
	if _starts > 1:
		line.append("--again")
	if AudioServer.get_driver_name() == "Dummy":  # a launcher that is started without sound
		line.append("--muted")
	DirAccess.make_dir_recursive_absolute(Paths.cache_dir())
	var made := OS.execute_with_pipe(Program.path(), line, false)
	if made.is_empty():
		return false
	_pid = int(made["pid"])
	Program.has_started(_pid)
	add_to_group(Program.PLAYS)
	_pipe = made["stdio"]
	_errors = made["stderr"]
	_asked_at = Time.get_ticks_msec()
	state = "starting"
	return true


func _sound() -> bool:
	return app != null and app.get("config") != null and bool(app.get("config").call("get_value", "news", "sound"))


func playing() -> bool:
	return state != ""


## Ends the video. The program closes with its input, and empties its folder.
func stop() -> void:
	if state == "":
		return
	_say("stop")
	state = ""
	full = false
	_heard.clear()
	_pipe = null
	_errors = null


func _exit_tree() -> void:
	stop()


func _process(_delta: float) -> void:
	if state == "":
		return
	_listen()
	if state == "":
		return
	if not _seen and Time.get_ticks_msec() - _asked_at > SLOWEST:
		_give_up("slow")
	elif not OS.is_process_running(_pid):
		var which := _pid
		_listen()  # its last words
		if state != "" and _pid == which:
			_give_up("gone")
	elif not is_instance_valid(place) or not place.is_visible_in_tree() or _minimised() or _zenith_runs():
		stop()
		over.emit("", false)
	else:
		_keep_in_place()


func _minimised() -> bool:
	return get_window().mode == Window.MODE_MINIMIZED and DisplayServer.get_name() != "headless"  # which has no other mode


func _zenith_runs() -> bool:
	var game: Object = app.get("game") if app != null else null
	return game != null and bool(game.call("running"))


# --- where it is -----------------------------------------------------------------------------------------------------

## The place in the window's own pixels, whatever the scaling.
func _pixels() -> Rect2i:
	var r := get_viewport().get_final_transform() * place.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, place.size)
	var from := Vector2i(r.position.round())
	return Rect2i(from, Vector2i(r.end.round()) - from)


func _keep_in_place() -> void:
	var now := _pixels()
	if now != _sent_place and now.size.x > 0 and now.size.y > 0:
		_sent_place = now
		_say("place %d %d %d %d" % [now.position.x, now.position.y, now.size.x, now.size.y])
	var shown := full or not covered()
	if not shown and not _seen:
		_asked_at = Time.get_ticks_msec()  # nothing loads while it is hidden: that time isn't the player's
	if shown != _sent_shown:
		_sent_shown = shown
		_say("show" if shown else "hide")


## Does the launcher show something where the video is?
func covered() -> bool:
	if app != null and app.has_method("dialog_open") and bool(app.call("dialog_open")):
		return true
	var here := place.get_global_rect()
	var toasts: Variant = app.get("_toasts") if app != null else null
	if toasts is Control:
		for t in (toasts as Control).get_children():
			if t is Control and (t as Control).is_visible_in_tree() and (t as Control).get_global_rect().intersects(here):
				return true
	for w in get_window().get_embedded_subwindows():
		if w.visible and w.theme_type_variation != &"TooltipPanel" and Rect2(w.position, w.size).intersects(here):
			return true
	return false


# --- the program -----------------------------------------------------------------------------------------------------

func _say(line: String) -> void:
	if _pipe != null:
		_pipe.store_buffer((line + "\n").to_utf8_buffer())


func _listen() -> void:
	if _pipe == null:
		return
	while true:
		var some := _pipe.get_buffer(512)
		_heard.append_array(some)
		if some.size() < 512:
			break
		if _heard.size() > MOST_WAITING:
			_give_up("gone")
			return
	while state != "" and _heard.has(10):
		var end := _heard.find(10)
		var line := _heard.slice(0, end).get_string_from_ascii().strip_edges()
		_heard = _heard.slice(end + 1)
		_hear(line)
	if _heard.size() > MOST_WAITING:
		_give_up("gone")


func _hear(line: String) -> void:
	match line:
		"ready":
			_seen = true
		"playing":
			_seen = true
			if _played_at == 0:
				_played_at = Time.get_ticks_msec()
			state = "playing"
			started.emit()
		"paused", "ended":
			state = line
		"sound on", "sound off":
			if _sound() != (line == "sound on") and app != null and app.get("config") != null:
				app.get("config").call("set_value", "news", "sound", line == "sound on")
		"full on":
			full = true
		"full off":
			full = false
		_:
			if line.begins_with("failed "):
				_give_up(line.trim_prefix("failed ").left(40))


func _give_up(why: String) -> void:
	print("[video] it ended: ", why)
	# A program that draws over others, as RivaTuner's does, is in the browser part too, and now and then a start ends by it.
	if why.begins_with("crashed") and state in ["starting", "playing"] and _starts < STARTS and (_played_at == 0 or Time.get_ticks_msec() - _played_at < EARLY):
		_starts += 1
		stop()
		_seen = false
		_played_at = 0
		if _start():
			return
	if why in ["no-runtime", "old-runtime"]:
		Program.useless = true
	stop()
	over.emit(str(WHY.get(why, "The video stopped." if _seen else "The video couldn't be shown here.")), not _seen and why != "network")  # without internet the browser can't either
