extends "res://scripts/ui/page.gd"
## News: Zenith's releases, the catalogue's items and the videos of Zenith's playlist on the left, the chosen one on the
## right. A video plays in the place of its picture (core/video_player.gd) when the launcher has the
## program for it, else it opens in the browser.

const Item := preload("res://scripts/ui/item.gd")
const Markdown := preload("res://scripts/ui/markdown.gd")
const Text := preload("res://scripts/ui/markdown_text.gd")
const VideoPlace := preload("res://scripts/ui/video_place.gd")
const Program := preload("res://scripts/core/player_program.gd")
const PLAYER := "res://scripts/core/video_player.gd"  # loaded when the first video is played
const LATER := "News shows when the launcher is online. \"Check for updates\" tries again."
const NEVER := "No news on this computer yet.\nPress \"Check for updates\" to ask GitHub for Zenith's releases and their notes."
const KINDS := [["", "All"], ["release", "Updates"], ["video", "Videos"]]  # "Updates": everything but the videos

var open_outside := func(url: String) -> void: OS.shell_open(url)  # tests: opens nothing
var _list: VBoxContainer
var _head: VBoxContainer
var _reader: ScrollContainer
var _text: VBoxContainer
var _stage: VideoPlace  # the open video's picture, over the text: a playing video can't scroll with it
var _split: HBoxContainer
var _nothing: Label
var _check: Button
var _kinds: Array[Button] = []
var _items: Array = []  # what the list shows
var _all: Array = []
var _kind := ""
var _rows := {}  # a video's id -> its picture in the list
var _day: Label
var _close: Button
var _player: Node  # while a video plays
var _new := {}  # ids that were unread when the page was opened: their mark stays until the next visit
var _shown_id := ""
var _busy := false
var _problem := ""
var _video_problem := ""
var _videos_busy := false
signal _videos_done
var _loading := false
var _asked_by_hand := false  # "Check for updates" was pressed: the pictures may be asked for too


func build() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := Ui.scroll_list(7)
	(left[0] as ScrollContainer).follow_focus = true
	_list = left[1]
	var kinds := Ui.row([], 4)
	var group := ButtonGroup.new()
	for k: Array in KINDS:
		var b := Ui.button(str(k[1]), _show_kind.bind(str(k[0])))
		b.theme_type_variation = "Nav"
		b.add_theme_font_size_override("font_size", Ui.SMALL)
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(str(k[0]) == _kind)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_kinds.append(b)
		kinds.add_child(b)
	var frame := Ui.panel("deep", Ui.column([kinds, left[0]], 6))
	frame.custom_minimum_size.x = 278
	var made := Markdown.reader()
	_reader = made[0]
	_text = made[1]
	_head = Ui.column([], 4)
	_stage = VideoPlace.new()
	_stage.pressed.connect(_play)
	var right := Ui.panel("frame", Ui.column([_head, _stage, _reader], 12))
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split = Ui.row([frame, right], 12)
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_split)
	_nothing = Ui.empty(NEVER, "news")
	add_child(_nothing)
	if app.news != null:
		app.news.connect("changed", _fill)


func header_actions() -> Array[Control]:
	_check = Ui.button("Check for updates", _refresh.bind(true), "normal", "Asks GitHub for Zenith's releases, Zenith's catalogue for news and YouTube for Zenith's videos")
	return [_check]


func shown(args: Dictionary = {}) -> void:
	_new.clear()
	_asked_by_hand = false
	if app.news != null:
		app.news.call("open_videos")
		for item: Dictionary in app.news.call("items"):
			if bool(app.news.call("is_unread", item)):
				_new[str(item["id"])] = true
	if args.has("id"):
		_shown_id = str(args["id"])
		_set_kind("")
	_fill()
	_refresh(false)


func _refresh(manual: bool) -> void:
	if app.news == null or _busy:
		return
	_busy = true
	_asked_by_hand = _asked_by_hand or manual
	_refresh_videos(manual)
	if _check != null:
		_check.disabled = true
		_check.text = "Checking…"
	var known := {}
	for item in _all:
		known[str(item["id"])] = true
	var done := busy("Looking for news")
	_problem = str(await app.news.call("refresh", manual))
	_fill()  # what is here already, while YouTube takes its time
	if _videos_busy:
		await _videos_done
	done.call()
	_busy = false
	_check.disabled = false
	_check.text = "Check for updates"
	for item: Dictionary in app.news.call("items"):
		if not known.is_empty() and not known.has(str(item["id"])):
			_new[str(item["id"])] = true
	_fill()
	if is_visible_in_tree():
		app.news.call("mark_seen")
	if manual:
		if _problem != "":
			app.toast(_sentence(_problem, _downloaded()), "warn")
		elif _video_problem != "":
			app.toast("YouTube couldn't be asked for new videos: %s." % _video_problem, "warn")
		else:
			app.toast("The news is up to date.", "good")


static func _sentence(problem: String, downloaded := true) -> String:
	if problem == "offline":
		return "The launcher is offline, so nothing was asked." + (" What is here was downloaded earlier." if downloaded else "")
	return problem if problem.ends_with(".") else "The news couldn't be checked: %s." % problem


func _fill() -> void:
	_all = app.news.call("items") if app.news != null else []
	_items = _all if _kind == "" else _all.filter(func(i: Dictionary) -> bool: return (str(i["kind"]) == "video") == (_kind == "video"))
	_split.visible = not _all.is_empty()
	_nothing.visible = _all.is_empty()
	_nothing.text = NEVER if _no_way() == "" else _no_way() + "\n" + LATER
	_say_where_from()
	var had := false
	for c in _list.get_children():
		had = had or (c as Control).has_focus()
	Ui.clear(_list)
	_rows.clear()
	if _items.is_empty():
		if _split.visible:
			_list.add_child(Ui.empty("Nothing here yet." if _no_way() == "" or _downloaded() else _no_way() + " " + LATER))
			_clear_item()
		return
	if not _items.any(func(i: Dictionary) -> bool: return str(i["id"]) == _shown_id):
		_shown_id = str(_items[0]["id"])
	var here := {}  # the versions on this computer
	if app.get("installs") != null:
		for i: Dictionary in app.installs.list():
			here[str(i["version"])] = true
	var group := ButtonGroup.new()
	for item: Dictionary in _items:
		var id := str(item["id"])
		var kind: Array = {"release": ["Release", "versions"], "video": ["Video", "play"]}.get(str(item["kind"]), ["News", "news"])
		var title := str(item["title"])
		var b := Item.new(title, str(kind[0]) + (", " + Ui.when_text(int(item["published"])) if int(item["published"]) > 0 else ""),
			_open.bind(id), title + ("\nNew since you last looked" if _new.has(id) else ""))
		b.kind(str(kind[1]))
		b.toggle_mode = true
		b.button_group = group
		if _new.has(id):
			b.beside(Ui.badge("New", Ui.ACCENT))
			b.accessibility_description = "New since you last looked"
		elif here.has(str(item.get("version", ""))):
			b.word("Installed", Ui.GOOD)
		if item.has("video"):
			_rows[str(item["video"])] = b.picture(app.news.videos.picture_now(str(item["video"])))
		_list.add_child(b)
		if id == _shown_id:
			b.set_pressed_no_signal(true)
			if had:
				b.grab_focus()
	_show_item()
	_load_pictures()


## Whether anything here came over the network: the launcher comes with a list of videos, which didn't.
func _downloaded() -> bool:
	return app.releases != null and not (app.releases.list() as Array).is_empty() \
			or app.news != null and app.news.videos != null and bool(app.news.videos.asked_before())


## Why nothing can be had now, as a sentence, or "".
func _no_way() -> String:
	if app.net != null and not bool(app.net.call("allowed", true)):
		return "No connection."
	var why := str(app.releases.call("answer")) if app.releases != null and app.releases.has_method("answer") else ""
	if why == "no connection":
		return "No connection."
	return "GitHub couldn't be reached." if (why != "" and why != "offline") or (_problem != "" and _problem != "offline") else ""


func _say_where_from() -> void:
	if app.net == null:
		return
	var no := _no_way()
	if no != "":
		var offline := not bool(app.net.call("allowed", true))
		subtitle = ("%s this was downloaded earlier." % ("Offline:" if offline else no.trim_suffix(".") + ":")) if _downloaded() else no + " " + LATER
	elif _video_problem != "" and _video_problem != "offline" and bool(app.news.videos.is_old()):
		subtitle = "YouTube couldn't be reached: newer videos may be missing."
	elif not bool(app.net.call("allowed", false)):
		subtitle = "The launcher asks only when you press \"Check for updates\"."
	else:
		subtitle = "Zenith's releases, news and videos."


func _open(id: String) -> void:
	if id != _shown_id:
		_stop_video()
	_shown_id = id
	_show_item()


func _show_item() -> void:
	for item: Dictionary in _items:
		if str(item["id"]) != _shown_id:
			continue
		if str(_head.get_meta("id", "")) == _shown_id and _head.get_meta("body", 0) == str(item["body"]).hash():
			return  # it is there: a refresh doesn't take the reader back to the top
		_head.set_meta("id", _shown_id)
		_head.set_meta("body", str(item["body"]).hash())
		Ui.clear(_head)
		var title := Ui.heading(str(item["title"]))
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var line := Ui.row([title])
		var url := str(item["url"])
		var video := str(item.get("video", ""))
		if video != _stage.video:
			_stop_video()
		var opens: Button = null
		if video != "":
			opens = Ui.button("Watch on YouTube", func() -> void: open_outside.call(url), "go", "Opens in your browser: " + url)
		elif Text.web(url):
			opens = Ui.button("Open on GitHub" if url.begins_with("https://github.com/") else "Open in the browser", func() -> void: open_outside.call(url), "dark", url)
		if opens != null:
			opens.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			line.add_child(opens)
		_head.add_child(line)
		_day = Ui.label(Ui.when_text(int(item["published"])), Ui.SMALL, Ui.MUTED)
		_close = Ui.button("Close video", _stop_video, "dark")
		_close.visible = _player != null
		var under := Ui.row([_day, Ui.spacer(), _close])
		_head.add_child(under)
		if video != "" and _plays_here():
			under.custom_minimum_size.y = _close.get_combined_minimum_size().y  # so the button's coming moves nothing
		Ui.clear(_text)
		_reader.scroll_vertical = 0
		var body := str(item["body"]).strip_edges()
		if video != "":
			_stage.show_video(video, url, app.news.videos.picture_now(video), str(item["title"]))
			_stage.say(_plays_here())
			if body != "":  # YouTube shows every line break
				_text.add_child(Markdown.render(body.replace("\n", "\n\n")))
			return
		_stage.show_video("", "", null)
		if body.begins_with("# "):  # the title is over it already
			body = body.substr(body.find("\n") + 1) if body.contains("\n") else ""
		if body == "":
			_text.add_child(Ui.empty("Nothing more was written about this one."))
		else:
			_text.add_child(Markdown.render(body, {"base_url": "https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/release-notes/" if str(item["kind"]) == "release" else ""}))


func _clear_item() -> void:
	_stop_video()
	_stage.show_video("", "", null)
	_head.remove_meta("id")
	Ui.clear(_head)
	Ui.clear(_text)


# --- playing a video -----------------------------------------------------------------------------------------------

## Whether a video can play in the page. With --offline the launcher asks nobody.
func _plays_here() -> bool:
	return Program.there() and (app.net == null or bool(app.net.call("allowed", true)))


## The picture was pressed. Nothing of YouTube's player is asked for before.
func _play() -> void:
	if _player != null:
		return
	var url := _stage.url
	if app.net != null and not bool(app.net.call("allowed", true)):  # started with --offline: the browser isn't
		if await app.confirm("Watch it on YouTube?", "The launcher was started offline, so videos don't play in it. Your browser can open this one, which needs the internet.", "Open in the browser"):
			open_outside.call(url)
		return
	if not _plays_here():
		open_outside.call(url)
		return
	_player = (load(PLAYER) as GDScript).new()
	_player.set("app", app)
	add_child(_player)
	if not bool(_player.call("play", _stage.video, _stage.place)):
		_stop_video()
		open_outside.call(url)
		return
	_player.connect("started", _say_day)
	_player.connect("over", _video_over.bind(url))
	_day.text = "Starting the video…"
	_close.visible = true


func _video_over(problem: String, unseen: bool, url: String) -> void:
	_stop_video()
	_stage.say(_plays_here())  # it may have found that this computer can't
	if problem == "":
		return
	app.toast(problem + (" It opens in your browser instead." if unseen else ""), "warn")
	if unseen:
		open_outside.call(url)


func _stop_video() -> void:
	if _player == null:
		return
	_player.call("stop")
	_player.queue_free()
	_player = null
	if is_instance_valid(_close):
		_close.visible = false
	_say_day()


func _say_day() -> void:
	for item: Dictionary in _all:
		if str(item["id"]) == _shown_id and is_instance_valid(_day):
			_day.text = Ui.when_text(int(item["published"]))


# --- the videos ----------------------------------------------------------------------------------------------------

func _set_kind(kind: String) -> void:
	_kind = kind
	for i in _kinds.size():
		_kinds[i].set_pressed_no_signal(str(KINDS[i][0]) == kind)


func _show_kind(kind: String) -> void:
	_set_kind(kind)
	_fill()


func _refresh_videos(manual: bool) -> void:
	_videos_busy = true
	_video_problem = str(await app.news.videos.refresh(manual))
	_videos_busy = false
	_videos_done.emit()
	if manual:
		_load_pictures()


## One after the other, those at the top first, and only while the page is open. What is kept needs no request.
func _load_pictures() -> void:
	if _loading or app.news == null or app.news.videos == null:
		return
	_loading = true
	var videos: Object = app.news.videos
	var tried := {}
	while is_visible_in_tree():
		var left := _rows.keys().filter(func(v: String) -> bool: return not tried.has(v) and not bool(videos.call("has_picture", v)))
		if left.is_empty():
			break
		var id := str(left[0])
		if _stage.video in left:
			id = _stage.video
		tried[id] = true
		if not await videos.call("load_picture", id, _asked_by_hand):
			continue
		var picture: Texture2D = videos.call("picture_now", id)
		if _rows.has(id):
			(_rows[id] as TextureRect).texture = picture
		if _stage.video == id:
			_stage.set_picture(picture)
	_loading = false
