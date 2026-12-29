extends SceneTree
## A video played in the News page: the launcher's side of it, with a stand-in for the program that shows it
## (tests/data/stand_in_player.py). No window, nothing asked of YouTube, no browser opened.
##   -s res://tests/video_player_test.gd -- --scratch=<dir> --python=<program>   (launcher/tools/check.py gives them)

const Args := preload("res://scripts/core/args.gd")
const Config := preload("res://scripts/core/config.gd")
const News := preload("res://scripts/core/news.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const Program := preload("res://scripts/core/player_program.gd")
const PLAYER := "res://scripts/core/video_player.gd"
const ID := "aaaaaaaaaaa"


class FakeNet extends RefCounted:
	var offline := false

	func allowed(manual: bool) -> bool:
		return manual and not offline

	func kept_body(_url: String) -> PackedByteArray:
		return PackedByteArray()

	func fetch(_url: String, _manual := false, _accept := "", _max := 0) -> Dictionary:
		return {"ok": false, "code": 0, "body": PackedByteArray(), "error": "offline", "cached": false}


class FakeGame extends RefCounted:
	var runs := false

	func running() -> bool:
		return runs


class PageApp extends Control:
	var config: Object
	var net: Object
	var news: Object
	var game: Object
	var releases: Object
	var catalog: Object
	var said: Array[String] = []
	var dialog := false
	var asked := 0
	var answer := false
	var _toasts := VBoxContainer.new()

	func toast(text: String, _kind := "") -> void:
		said.append(text)

	func refresh_header(_page: Control) -> void:
		pass

	func dialog_open() -> bool:
		return dialog

	func confirm(_heading: String, _text: String, _yes := "OK", _kind := "go", _no := "Cancel") -> bool:
		asked += 1
		return answer


var _passed := 0
var _failed := 0
var _scratch := ""
var _log := ""
var _app: PageApp
var _page: Control
var _opened: Array[String] = []


func _check(ok: bool, what: String, more: Variant = "") -> void:
	if ok:
		_passed += 1
		print("ok    ", what)
	else:
		_failed += 1
		print("FAIL  ", what, "  ", more)


func _initialize() -> void:
	_scratch = Args.value("--scratch=")
	if _scratch == "" or Args.value("--python=") == "":
		print("FAIL  give it a folder and a Python: -- --scratch=<dir> --python=<program>")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	_make_page()
	await _frames(3)
	_without()
	await _frames(3)
	await _plays()
	await _ends()
	await _fails()
	await _sound()
	await _elsewhere()
	print("%d passed, %d failed" % [_passed, _failed])
	_page.queue_free()
	_app.queue_free()
	await process_frame
	Ui.release()
	quit(1 if _failed > 0 else 0)


func _make_page() -> void:
	root.size = Vector2i(1280, 800)
	_app = PageApp.new()
	root.add_child(_app)
	_app.theme = Ui.theme()
	_app.size = Vector2(1280, 800)
	_app.add_child(_app._toasts)
	_app.config = Config.new(_scratch.path_join("player.cfg"))
	_app.net = FakeNet.new()
	_app.game = FakeGame.new()
	_app.news = News.new()
	_app.news.call("setup", _app)
	var two: Array = [{"id": ID, "title": "One with a title long enough for two lines of the page it is on, or three", "about": "words\n".repeat(60), "published": 2000},
		{"id": "bbbbbbbbbbb", "title": "Two", "about": "", "published": 1000}]
	_app.news.call("open_videos").set("_list", two)
	_page = (load("res://scripts/pages/news.gd") as GDScript).new()
	_page.set("app", _app)
	_page.set("open_outside", func(url: String) -> void: _opened.append(url))
	_app.add_child(_page)
	_page.position = Vector2(250, 90)
	_page.size = Vector2(1000, 690)
	_page.call("build")
	for c: Control in _page.call("header_actions"):
		_app.add_child(c)
	_page.call("shown", {})


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _stand_in(mode: String) -> void:
	_log = _scratch.path_join("said-%s.txt" % mode.validate_filename())
	DirAccess.remove_absolute(_log)
	Program.stand_in = PackedStringArray([Args.value("--python="), "-I", "-u",
		ProjectSettings.globalize_path("res://tests/data/stand_in_player.py"), _log, mode])


func _told() -> PackedStringArray:
	return FileAccess.get_file_as_string(_log).replace("\r", "").split("\n", false) if FileAccess.file_exists(_log) else PackedStringArray()


func _until(what: Callable, seconds := 15.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if bool(what.call()):
			return true
		await process_frame
	return false


func _press(mode: String) -> void:
	_stand_in(mode)
	(_page.get("_stage").get("place") as BaseButton).pressed.emit()


func _player() -> Node:
	return _page.get("_player")


func _is(state: String) -> bool:
	return await _until(func() -> bool: return _player() != null and str(_player().get("state")) == state)


func _close() -> Button:
	return _page.get("_close")


## The launcher as it is packed now: nothing hints at a player that isn't there.
func _without() -> void:
	var place: BaseButton = _page.get("_stage").get("place")
	Program.useless = true  # as with no program, also where one was built
	_page.get("_head").remove_meta("id")
	_page.call("_show_item")
	_check(place.tooltip_text == "Watch on YouTube (opens in your browser)" and place.accessibility_name.begins_with(place.tooltip_text + ": One"), "without a player the picture says that it opens in the browser", [place.tooltip_text, place.accessibility_name])
	place.pressed.emit()
	_check(_opened.size() == 1 and _opened[0].contains(ID), "and it does, at once", _opened)
	_check(_app.said.is_empty() and _player() == null and not _close().visible and not ResourceLoader.has_cached(PLAYER), "without a word, and without loading anything of the player", _app.said)
	Program.useless = false
	_opened.clear()


func _plays() -> void:
	var stage: Control = _page.get("_stage")
	var place: Control = stage.get("place")
	var reader: Control = _page.get("_reader")
	_check(not ResourceLoader.has_cached(PLAYER), "nothing of the player is loaded before a video is pressed")
	_check(stage.is_visible_in_tree() and absf(place.size.x / place.size.y - 16.0 / 9.0) < 0.02 and place.size.x > 480.0, "the picture is 16:9 and large", place.size)
	_check(reader.size.y >= 100.0 and reader.get_global_rect().position.y >= place.get_global_rect().end.y and not reader.is_ancestor_of(place), "the text has room under it, and scrolls without it", [reader.get_rect(), place.size])
	_check(not _close().visible, "no \"Close video\" before one plays")
	_stand_in("plays")
	_page.get("_head").remove_meta("id")
	_page.call("_show_item")
	await _frames(3)
	_check(place.tooltip_text == "Play the video" and (place as Control).accessibility_name.begins_with("Play the video: One"), "with a player it says that it plays", place.tooltip_text)
	_press("plays")
	var before := place.get_global_rect()
	_check(_close().visible and _player() != null, "pressing the picture starts the player")
	_check(await _is("playing"), "the player says that it plays")
	var r := place.get_global_rect()
	var told := _told()
	_check(told.size() > 0 and told[0].contains("--video=" + ID) and told[0].contains("--place=%d,%d,%d,%d" % [r.position.x, r.position.y, r.size.x, r.size.y]) and told[0].contains("--cache=") and not told[0].contains("http"), "it gets the video's id, never an address, and the picture's place", told)
	_check(r == before, "the picture stays where it was", [before, r])
	_check(told[0].contains("--muted"), "a launcher without sound plays without sound", told)
	_check(told[0].contains("--quiet"), "the first video ever starts without sound", told)
	_page.size.x -= 120
	_page.position.y += 10
	await _frames(3)
	_check(await _until(func() -> bool:
		var now := place.get_global_rect()
		return _told().has("place %d %d %d %d" % [now.position.x, now.position.y, now.size.x, now.size.y])), "it follows the picture's place", _told())
	root.content_scale_factor = 1.5
	await _frames(3)
	var big := Rect2(place.get_global_rect().position * 1.5, place.get_global_rect().size * 1.5)
	var from := Vector2i(big.position.round())
	var to := Vector2i(big.end.round())
	_check(await _until(func() -> bool: return _told().has("place %d %d %d %d" % [from.x, from.y, to.x - from.x, to.y - from.y])), "in the window's own pixels at another scaling", _told())
	root.content_scale_factor = 1.0
	await _covers()
	_page.call("_fill")
	await _frames(2)
	_check(_player() != null and str(_player().get("state")) == "playing", "a refreshed list doesn't end it")
	var others: Array = _app.news.get("videos").call("list").duplicate(true)
	others[0]["about"] = "other words"
	_app.news.get("videos").set("_list", others)
	_page.call("_fill")
	await _frames(2)
	_check(_player() != null and _close().visible, "nor do other words under it")
	_close().pressed.emit()
	_check(_player() == null and not _close().visible, "\"Close video\" ends it")
	_check(await _until(func() -> bool: return _told().has("over")), "and the program with it", _told())
	_check(_opened.is_empty() and _app.said.is_empty(), "no browser, no message", [_opened, _app.said])


func _covers() -> void:
	var place: Control = _page.get("_stage").get("place")
	var count := func(line: String) -> int: return Array(_told()).count(line)
	_app.dialog = true
	_check(await _until(func() -> bool: return count.call("hide") == 1), "a dialog hides it", _told())
	_app.dialog = false
	_check(await _until(func() -> bool: return count.call("show") == 1), "and it comes back", _told())
	var toast := Label.new()
	toast.text = "a message"
	_app._toasts.add_child(toast)
	_app._toasts.position = Vector2(4, 4)
	await _frames(5)
	_check(count.call("hide") == 1, "a message elsewhere leaves it", _told())
	_app._toasts.position = place.get_global_rect().get_center()
	_check(await _until(func() -> bool: return count.call("hide") == 2), "one over it hides it", _told())
	toast.free()
	_check(await _until(func() -> bool: return count.call("show") == 2), "until it is gone", _told())
	var menu := PopupMenu.new()
	menu.add_item("one")
	_app.add_child(menu)
	menu.popup(Rect2i(Vector2i(place.get_global_rect().get_center()), Vector2i(80, 40)))
	_check(await _until(func() -> bool: return count.call("hide") == 3), "so does a menu", _told())
	menu.free()
	_check(await _until(func() -> bool: return count.call("show") == 3), "until it is closed", _told())


func _gone() -> bool:
	return await _until(func() -> bool: return _player() == null and _told().has("over"))


func _ends() -> void:
	_press("plays")
	await _is("playing")
	_page.call("_open", "video-bbbbbbbbbbb")
	_check(await _gone(), "another item ends it", _told())
	_page.call("_open", "video-" + ID)
	await _frames(2)
	_press("plays")
	await _is("playing")
	_page.visible = false
	_check(await _gone(), "another page ends it", _told())
	_page.visible = true
	await _frames(2)
	_press("plays")
	await _is("playing")
	(_app.game as FakeGame).runs = true
	_check(await _gone(), "starting Zenith ends it", _told())
	(_app.game as FakeGame).runs = false
	_press("full")
	await _is("playing")
	await _until(func() -> bool: return bool(_player().get("full")))
	_app.dialog = true
	await _frames(5)
	_check(not _told().has("hide"), "over the whole screen nothing of the launcher is covered", _told())
	_app.dialog = false
	_page.call("_stop_video")
	_check(await _gone(), "and it can be closed")
	_check(_opened.is_empty() and _app.said.is_empty(), "none of this opens a browser or says anything", [_opened, _app.said])


func _fails() -> void:
	var watch := "https://www.youtube.com/watch?v=" + ID
	for mode: String in ["failed video 150", "failed <b>x</b>", "noise", "gone"]:
		_opened.clear()
		_app.said.clear()
		_press(mode)
		_check(await _until(func() -> bool: return _player() == null) and _opened.size() == 1 and _opened[0].begins_with(watch) and _app.said.size() == 1 and _app.said[0].contains("browser") and not _app.said[0].contains("<b>"),
			"%s: it opens in the browser, with a word about it" % mode, [_opened, _app.said])
	_opened.clear()
	_app.said.clear()
	_press("failed network")
	_check(await _until(func() -> bool: return _player() == null) and _opened.is_empty() and _app.said.size() == 1 and _app.said[0].contains("internet connection"),
		"without internet it says so, and opens no browser that can't show it either", [_opened, _app.said])
	_app.said.clear()
	_press("silent")
	_player().set("_asked_at", Time.get_ticks_msec() - 60000)
	_check(await _until(func() -> bool: return _player() == null) and _opened.size() == 1, "so does one that never answers", [_opened, _app.said])
	var starts := func() -> int: return Array(_told()).filter(func(l: String) -> bool: return l.begins_with("args ")).size()
	_opened.clear()
	_app.said.clear()
	_press("crashes once")
	_check(await _until(func() -> bool: return starts.call() == 2) and await _is("playing"), "a browser part that crashes at once is started again", _told())
	var lines := Array(_told()).filter(func(l: String) -> bool: return l.begins_with("args "))
	_check(not str(lines[0]).contains("--again") and str(lines[1]).contains("--again"), "the new start says that it is one", lines)
	await _frames(30)
	_check(_player() != null and starts.call() == 2 and _close().visible and _opened.is_empty() and _app.said.is_empty(), "and plays on, without a word", [_told(), _app.said])
	_page.call("_stop_video")
	await _gone()
	_press("crashes always")
	_check(await _until(func() -> bool: return _player() == null) and starts.call() == 3 and _opened.is_empty() and _app.said == (["The video stopped."] as Array[String]), "but only twice", [_told(), _app.said])
	_app.said.clear()
	_press("crashes once")
	_player().set("_played_at", -100000)
	_check(await _until(func() -> bool: return _player() == null) and starts.call() == 1, "and not one that has played a while", _told())
	_opened.clear()
	_app.said.clear()
	_press("plays")
	await _is("playing")
	var plays := int(_player().get("_pid"))
	if plays > 0:
		OS.kill(plays)
	_check(await _until(func() -> bool: return _player() == null) and _opened.is_empty() and _app.said == (["The video stopped."] as Array[String]), "one that crashes while it plays is only told of", [_opened, _app.said])


## The next video starts as the last one was left.
func _sound() -> void:
	_app.said.clear()
	var wanted := false
	for mode: String in ["sound off", "sound on", "sound off", "sound on"]:
		_press(mode)
		await _is("playing")
		_check(_told()[0].contains("--quiet") != wanted, "%s: it starts %s sound" % [mode, "with" if wanted else "without"], _told())
		wanted = mode == "sound on"
		_check(await _until(func() -> bool: return bool(_app.config.call("get_value", "news", "sound")) == wanted), "and what is heard is kept for the next")
		_page.call("_stop_video")
		await _gone()
	_check(_app.said.is_empty(), "without a word about it", _app.said)


func _elsewhere() -> void:
	var script := load(PLAYER) as GDScript
	_opened.clear()
	_app.said.clear()
	(_app.net as FakeNet).offline = true
	_press("plays")
	_check(_player() == null and _app.asked == 1 and _opened.is_empty() and _told().is_empty(), "with --offline the launcher starts nothing, and asks before the browser opens", [_app.asked, _opened, _told()])
	_app.answer = true
	_press("plays")
	_check(_player() == null and _app.asked == 2 and _opened.size() == 1 and _told().is_empty(), "which it does after a yes", [_app.asked, _opened, _told()])
	(_app.net as FakeNet).offline = false
	_press("failed no-runtime")
	_check(await _until(func() -> bool: return _player() == null) and _opened.size() == 2 and _app.said[-1].contains("WebView2") and (_page.get("_stage").get("place") as Control).tooltip_text.begins_with("Watch on"), "without WebView2 it opens in the browser, and the picture says so from then on", [_opened, _app.said])
	_press("plays")
	_check(_player() == null and _opened.size() == 3 and _app.said.size() == 1 and _app.asked == 2, "and so does the next, at once and without a word", [_opened, _app.said])
	Program.useless = false
	var player: Node = script.new()
	root.add_child(player)
	for id: String in ["", "aaaaaaaaaa", "aaaaaaaaaaaa", "aaaaaaaaaa\n", "aaaaaaaaaaa\n", "aaaaa aaaaa", "../aaaaaaaa", "https://a.b", "aaaaaaaaaa\""]:
		_check(not bool(player.call("play", id, _page)), "%s is no video" % JSON.stringify(id))
	player.free()
	Program.stand_in = PackedStringArray()
	if OS.get_name() != "Windows":
		_check(Program.path() == "", "no program on this system")
