extends Node
## Pictures of a video playing in the News page, with the real program that shows it (Windows only):
## `res://tests/player_shots.tscn --position 20000,100 -- --shots=<dir> --python=<program> [--player=<program>]` and the
## options of shots.tscn that keep it in a scratch folder. --player: launcher/player/bin/box's stand-in, which asks nobody
## for anything; without it a real video plays, muted with --audio-driver Dummy. Off the screen, never focused. Exit code
## 1 when the program's window isn't where the page's picture is.

const Args := preload("res://scripts/core/args.gd")
const MAIN := preload("res://scenes/main.tscn")
const PLAYER := "res://scripts/core/video_player.gd"
const AT := Vector2i(20000, 100)

var _out := ""
var _app: Control
var _page: Control
var _failed := 0


func _ready() -> void:
	_out = Args.value("--shots=")
	DirAccess.make_dir_recursive_absolute(_out)
	var w := get_window()
	w.unfocusable = true
	OS.low_processor_usage_mode = false  # else no frame is drawn, and none waited for ends, while nothing changes
	_app = MAIN.instantiate()
	add_child(_app)
	w.content_scale_factor = 1.0
	w.min_size = Vector2i.ZERO  # main.gd's, for this screen's scale
	w.size = Vector2i(1280, 800)
	w.position = AT
	if Args.value("--player=") != "":
		(load("res://scripts/core/player_program.gd") as GDScript).set("stand_in", PackedStringArray([Args.value("--player=")]))
	await _wait(0.5)
	_app.call("open_page", "news")
	_page = _app.get("_pages")["news"][0]
	_page.set("open_outside", func(url: String) -> void: print("would open ", url))
	_page.call("_show_kind", "video")
	await _wait(0.5)
	await _shot("1-picture", false)
	if DisplayServer.get_name() == "headless":
		print("no player without a window")
		get_tree().quit()
		return
	var from := Time.get_ticks_msec()
	_page.call("_play")
	while _playing() == "starting" and Time.get_ticks_msec() - from < 30000:
		await get_tree().process_frame
	print("%s %d ms after the press" % [_playing() if _playing() != "" else "FAIL  nothing", Time.get_ticks_msec() - from])
	_failed += 0 if _playing() == "playing" else 1
	if _failed == 0:
		await _while_it_plays()
	get_tree().quit(1 if _failed > 0 else 0)


func _playing() -> String:
	var player: Variant = _page.get("_player")
	return str((player as Node).get("state")) if player != null else ""


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _while_it_plays() -> void:
	var w := get_window()
	await _wait(2.0)
	await _shot("2-plays", true)
	w.size = Vector2i(960, 620)
	await _wait(1.0)
	await _shot("3-smallest", true)
	w.size = Vector2i(1920, 1200)
	w.content_scale_factor = 1.5
	await _wait(1.0)
	await _shot("4-scaled", true)
	w.content_scale_factor = 1.0
	w.size = Vector2i(1280, 800)
	_app.call("message", "A dialog", "The video is hidden and paused while this is here.")
	await _wait(1.0)
	await _shot("5-dialog", false)
	(_app.get("_dialogs").get_child(-1).get_meta("cancel") as Callable).call()
	await _wait(1.0)
	await _shot("6-again", true)
	_page.call("_stop_video")
	await _wait(3.0)
	await _shot("7-closed", false)
	var left := DirAccess.get_directories_at(Args.value("--cache-dir=").path_join("youtube-player"))
	print("ok    its folder is empty" if left.is_empty() else "FAIL  left in its folder: %s" % [left])
	_failed += 0 if left.is_empty() else 1


## `there`: the video's window must lie exactly over the picture's place; else it must not be seen.
func _shot(name: String, there: bool) -> void:
	if DisplayServer.get_name() == "headless":
		print("no picture without a screen: ", name)
		return
	await RenderingServer.frame_post_draw
	var said := _out.path_join(name + ".txt")
	var hwnd := str(DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE))
	var made := OS.execute_with_pipe(Args.value("--python="), ["-I", ProjectSettings.globalize_path("res://tests/data/window_picture.py"), hwnd, _out.path_join(name + ".png")], false)
	while OS.is_process_running(int(made["pid"])):  # it asks this window to draw: frames must go on
		await get_tree().process_frame
	var text: String = (made["stdio"] as FileAccess).get_buffer(8192).get_string_from_utf8()
	FileAccess.open(said, FileAccess.WRITE).store_string(text)
	var place: Control = _page.get("_stage").get("place")
	var r := get_viewport().get_final_transform() * place.get_global_rect()
	var at := Vector2i(r.position.round())
	var size := Vector2i(r.end.round()) - at
	var wanted := "child ZenithLauncherPlayer %d %d %d %d shown" % [at.x, at.y, size.x, size.y]
	var ok := text.contains(wanted) if there else not RegEx.create_from_string("ZenithLauncherPlayer .* shown").search(text) != null
	print("%s  %s: %s" % ["ok  " if ok else "FAIL", name, wanted if there else "no video over it"])
	_failed += 0 if ok else 1
