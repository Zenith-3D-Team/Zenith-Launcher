extends SceneTree
## Closing the launcher while a video plays doesn't wait for the program that shows it: its window is a child of the
## launcher's, and Windows holds the launcher's window back for as long as that program hears nothing. One that hangs
## (tests/data/stuck_player.py) is ended; one that is well gets the time to end itself (tests/data/stand_in_player.py).
## Then the launcher itself is closed as its X and Alt+F4 do it, while one hangs on its News page.
##   -s res://tests/close_test.gd -- --scratch=<dir> --python=<program>   (launcher/tools/check.py gives them)

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Program := preload("res://scripts/core/player_program.gd")
const PLAYER := "res://scripts/core/video_player.gd"
const ID := "aaaaaaaaaaa"
const LET_GO_MS := 1000  # half a second for the program, and a slow computer's rest
const STUCK_S := "8"

var _passed := 0
var _failed := 0
var _hangs := -1  # the program that hangs while the launcher closes
var _closed_at := 0
var _frames := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String, more: Variant = "") -> void:
	print("ok    " if ok else "FAIL  ", what, "" if ok else "  %s" % [more])
	_passed += int(ok)
	_failed += int(not ok)


func _run() -> void:
	await _closed("a player that hangs", [_data("stuck_player.py"), STUCK_S])
	var told := Args.value("--scratch=").path_join("close-player.txt")
	FileAccess.open(told, FileAccess.WRITE).close()
	await _closed("a player that is well", [_data("stand_in_player.py"), told, "plays"])
	var words := FileAccess.get_file_as_string(told).replace("\r", "")
	_check(words.ends_with("stop\nover\n"), "it was told to stop and ended by itself", words)
	await _nothing_plays()
	await _launcher()


func _nothing_plays() -> void:
	var before := Engine.get_process_frames()
	await Program.end_all(self)
	_check(Engine.get_process_frames() == before, "without a video nothing is waited for")


func _launcher() -> void:
	OS.set_environment("ZENITH_NO_FACTORIO", "1")
	DirAccess.make_dir_recursive_absolute(Paths.config_file().get_base_dir())
	FileAccess.open(Paths.config_file(), FileAccess.WRITE).store_string("[network]\n\nmode=\"manual\"\n")
	Program.stand_in = PackedStringArray([Args.value("--python="), "-I", "-u", _data("stuck_player.py"), STUCK_S])
	var app: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	for i in 10:
		await process_frame
	app.call("open_page", "news")
	var page: Control = app.get("_pages")["news"][0]
	page.call("_show_kind", "video")
	for i in 3:
		await process_frame
	page.call("_play")
	var player: Node = page.get("_player")
	var until := Time.get_ticks_msec() + 5000
	while player != null and player.get("state") != "playing" and Time.get_ticks_msec() < until:
		await process_frame
	_check(player != null and player.get("state") == "playing", "the launcher plays a video")
	if player == null:
		quit(1)
		return
	_hangs = int(player.get("_pid"))
	page.call("_stop_video")  # one that was closed before hangs just as well, and its node is gone
	await process_frame
	await process_frame
	process_frame.connect(func() -> void: _frames += 1)
	_closed_at = Time.get_ticks_msec()
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)


## The launcher has said quit(): its window is still there.
func _finalize() -> void:
	if _hangs > 0:
		var took := Time.get_ticks_msec() - _closed_at
		_check(not OS.is_process_running(_hangs), "the launcher's window goes after the program that hangs")
		_check(took <= LET_GO_MS and _frames > 5, "within a second, and it draws until then", [took, _frames])
	print("%d passed, %d failed" % [_passed, _failed])
	if _failed > 0 or _hangs <= 0:
		quit(1)


func _data(file: String) -> String:
	return ProjectSettings.globalize_path((get_script() as Script).resource_path.get_base_dir().path_join("data").path_join(file))


func _closed(who: String, args: Array) -> void:
	Program.stand_in = PackedStringArray([Args.value("--python="), "-I", "-u"] + args)
	var at := Control.new()
	at.size = Vector2(320, 180)
	root.add_child(at)
	var player: Node = (load(PLAYER) as GDScript).new()
	root.add_child(player)
	_check(bool(player.call("play", ID, at)), who + ": starts")
	var until := Time.get_ticks_msec() + 5000
	while player.get("state") != "playing" and Time.get_ticks_msec() < until:
		await process_frame
	var pid := int(player.get("_pid"))
	_check(player.get("state") == "playing" and OS.is_process_running(pid), who + ": plays")
	var from := Time.get_ticks_msec()
	await Program.end_all(self)  # what the launcher waits for before its window goes
	player.free()  # as the page does when the launcher closes
	var took := Time.get_ticks_msec() - from
	_check(took <= LET_GO_MS, who + ": the launcher goes on closing", "%d ms" % took)
	while OS.is_process_running(pid) and Time.get_ticks_msec() < from + LET_GO_MS:
		await process_frame
	_check(not OS.is_process_running(pid), who + ": is gone with the launcher", "still there %d ms after the closing" % (Time.get_ticks_msec() - from))
	at.free()
