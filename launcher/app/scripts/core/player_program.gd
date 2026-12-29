extends RefCounted
## Whether a video can play in the News page: the small program for it (launcher/player/) is beside the launcher. Apart
## from video_player.gd, so that the page can say what a press on a video does without loading that.

const PROGRAM := "Zenith-Launcher-Player.exe"
const PLAYS := &"plays a video"  # the group of video_player.gd's nodes
const TO_END := 500  # ms a program gets to end by itself when the launcher closes

static var useless := false  # this computer can't: the next videos open in the browser at once
static var stand_in: PackedStringArray = []  # tests: another program and its first arguments
static var _started: Array[int] = []  # the process ids of those that may still run


## The program, or "" where there is none: other systems, and a launcher built without it.
static func path() -> String:
	if not stand_in.is_empty():
		return stand_in[0]
	if OS.get_name() != "Windows":
		return ""
	var beside := OS.get_executable_path().get_base_dir().path_join(PROGRAM)
	if OS.has_feature("editor"):
		beside = ProjectSettings.globalize_path("res://").path_join("../player/bin").simplify_path().path_join(PROGRAM)
	return beside if FileAccess.file_exists(beside) else ""


static func there() -> bool:
	return not useless and path() != ""


static func has_started(pid: int) -> void:
	_started = _running()
	if pid > 0:
		_started.append(pid)


## Godot knows a process by its handle, so this is never another program that got the number since.
static func _running() -> Array[int]:
	return _started.filter(func(pid: int) -> bool: return OS.is_process_running(pid))


## Before the launcher's window goes: ends every video, and returns when none of their programs runs any more. Their window is a
## child of the launcher's, so Windows would hold that one back for as long as one of them hangs. Frames go on meanwhile; one
## that still runs after TO_END is ended. Its browser ends with it, and its folder is emptied by the next video's program.
## Returns at once when none runs.
static func end_all(tree: SceneTree) -> void:
	tree.call_group(PLAYS, "stop")
	var until := Time.get_ticks_msec() + TO_END
	while not _running().is_empty():
		if Time.get_ticks_msec() >= until:
			for pid in _running():
				print("[video] its program didn't end in time and was stopped")
				OS.kill(pid)
			break
		await tree.process_frame
	_started.clear()
