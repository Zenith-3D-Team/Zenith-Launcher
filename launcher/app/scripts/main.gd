extends Control
## The launcher's window: the page list and Play on the left, the open page on the right, dialogs, messages and
## downloads over them. The parts that do the work are in scripts/core/ (see launcher/docs/ARCHITECTURE.md); pages reach
## them through `app`, this node.

const Ui := preload("res://scripts/ui/ui.gd")
const Args := preload("res://scripts/core/args.gd")
const Config := preload("res://scripts/core/config.gd")
const Installs := preload("res://scripts/core/installs.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")
const Net := preload("res://scripts/core/net.gd")
const Content := preload("res://scripts/core/content.gd")
const LinkIcon := preload("res://scripts/ui/link_icon.gd")
const OneWindow := preload("res://scripts/core/one_window.gd")
const Paths := preload("res://scripts/core/paths.gd")
const WindowPlace := preload("res://scripts/ui/window_place.gd")
const Work := preload("res://scripts/core/work.gd")
const Motion := preload("res://scripts/ui/motion.gd")
const TextSize := preload("res://scripts/ui/text_size.gd")
const Nav := preload("res://scripts/ui/nav.gd")
const Gear := preload("res://scripts/ui/gear.gd")
const Ground := preload("res://scripts/ui/ground.gd")
const Waiting := preload("res://scripts/ui/waiting.gd")
const PLAYER_PROGRAM := "res://scripts/core/player_program.gd"  # the News page loads it
const LOGO := "res://assets/logo.png"
## The icons at the bottom left: name, address, picture. They open in the browser.
const LINKS := [
	["Discord", "https://discord.gg/PTzuYj4cPE", preload("res://assets/links/discord.svg")],
	["GitHub", "https://github.com/Zenith-3D-Team/Zenith", preload("res://assets/links/github.svg")],
	["YouTube", "https://www.youtube.com/@UnjustOdin", preload("res://assets/links/youtube.svg")],
]
const NOT_NOW := "Something is still being installed, removed or copied. Update the launcher when that is done."
const STARTING_MOST := 40.0  # seconds
const SMALLEST := Vector2(960, 620)  # the smallest window; tests/shots.gd checks that everything fits in it

## id, the name in the list, its script.
const PAGES := [
	["play", "Play", "res://scripts/pages/play.gd"],
	["worlds", "Worlds", "res://scripts/pages/worlds.gd"],
	["addons", "Add-ons", "res://scripts/pages/addons.gd"],
	["packs", "Model packs", "res://scripts/pages/packs.gd"],
	["screenshots", "Screenshots", "res://scripts/pages/screenshots.gd"],
	["news", "News", "res://scripts/pages/news.gd"],
	["guide", "Guide", "res://scripts/pages/guide.gd"],
	["settings", "Settings", "res://scripts/pages/settings.gd"],
	["versions", "Versions", "res://scripts/pages/versions.gd"],
	["report", "Report a bug", "res://scripts/pages/report.gd"],
]
## app.<name> -> its script, made in this order; each has setup(app).
const PARTS := [
	["factorio", "res://scripts/core/factorio.gd"],
	["installs", "res://scripts/core/installs.gd"],
	["releases", "res://scripts/core/releases.gd"],
	["saves", "res://scripts/core/saves.gd"],
	["game", "res://scripts/core/game.gd"],
	["catalog", "res://scripts/core/catalog.gd"],
	["news", "res://scripts/core/news.gd"],
]
## The same, but made when it is first asked for: the first page needs none of them, and the launcher has to open fast.
const PARTS_LATER := {
	"addons": "res://scripts/core/addons.gd",
	"packs": "res://scripts/core/packs.gd",
	"docs": "res://scripts/core/docs.gd",
	"bug_report": "res://scripts/core/bug_report.gd",
	"worlds": "res://scripts/core/worlds.gd",
	"factorio_run": "res://scripts/core/factorio_run.gd",
	"self_update": "res://scripts/core/self_update.gd",
}

var config: Config
var zenith: ZenithSettings
var net: Net
var factorio: Object
var installs: Object
var releases: Object
var saves: Object
var game: Object
var catalog: Object
var addons: Object:
	get:
		return _later("addons")
var packs: Object:
	get:
		return _later("packs")
var docs: Object:
	get:
		return _later("docs")
var news: Object
var bug_report: Object:
	get:
		return _later("bug_report")

var factorio_run: Object:
	get:
		return _later("factorio_run")
var worlds: Object:
	get:
		return _later("worlds")

var self_update: Object:
	get:
		return _later("self_update")

var _made := {}  # of PARTS_LATER, those that were asked for

var current_page := ""
var _pages := {}  # id -> its page
var _nav := {}  # id -> its button
var _pages_list: Nav
var _gear: Gear  # on Play: it turns under the mouse, and faster while Zenith starts
var _over_play := false
var _body: Control
var _sign: PanelContainer  # the open page's picture, beside its title
var _title: Label
var _subtitle: Label
var _actions: HBoxContainer
var _waiting: Waiting  # in the header: something is being done
var _doing := {}  # a number for each -> its words
var _done := 0
var _version: Label
var _newer_zenith: PanelContainer  # under the page while a newer Zenith is news
var _newer_words: Label
var _newer_get: Button  # "Update", or "Use x" when it is installed already
var _newer: Button  # a newer launcher, as GitHub or the catalogue says
var _newer_news: Button
var _one: OneWindow
var _handed_over := false  # to a newer launcher, which has the settings now
var _play: Button
var _starting := 0  # when Zenith was started, in ms; 0 once its window is there
var _was_running := false
var _jobs: VBoxContainer
var _toasts: VBoxContainer
var _dialogs: Control
var _closing := false  # it asks whether to
var _leaving := false  # it closes
var _lent: LineEdit  # the search field an opened page gave the keyboard, until somebody types or clicks: plus and minus aren't its yet
var _wanted := 1.0  # the screen's own scale
var screen_is := Rect2i()  # the room of a screen, for tests without one


func _ready() -> void:
	if not _take_port():
		print("The launcher is open already, and was asked to come forward.")
		get_tree().quit()
		return
	# Started out of the old files of an update: the new launcher doesn't start, or is gone. This one takes its place back.
	if _update_left() and OS.get_executable_path().get_base_dir().get_base_dir().get_file() == Paths.UPDATE:
		_free_port()
		if bool(self_update.call("back_to_place", _again())):
			get_tree().quit()
			return
		_take_port()
	config = Config.new()
	zenith = ZenithSettings.new()
	net = Net.new()
	net.config = config
	add_child(net)
	for part: Array in PARTS:
		set(str(part[0]), _make(str(part[0]), str(part[1])))
		(get(str(part[0])) as Object).call("setup", self)
	_set_scale()
	Motion.reduce = str(config.get_value("look", "reduce_motion"))
	config.changed.connect(func(_section: String, key: String) -> void:
		Motion.reduce = str(config.get_value("look", "reduce_motion"))
		if key == "reduce_motion" and _pages_list != null:
			_pages_list.rest()
		if key == "text_size":
			_fit_text())
	zenith.changed.connect(func(_section: String, _key: String) -> void: _forget_upscaler())
	config.not_saved.connect(func() -> void: toast("The launcher couldn't save its own settings. Check that the disk isn't full.", "bad"))
	theme = Ui.theme(str(factorio.call("fonts_dir")) if factorio != null else "")
	_build()
	net.job_started.connect(_on_job)
	for part: Object in [installs, releases, game]:
		if part != null and part.has_signal("changed"):
			part.connect("changed", refresh_play)
	for part: Object in [installs, news]:  # news passes on what happens in releases
		if part != null:
			part.connect("changed", _show_dots)
	catalog.connect("changed", _show_new_packs)
	installs.connect("changed", _show_new_packs)
	config.changed.connect(func(section: String, _key: String) -> void:
		if section == "packs":
			_show_new_packs())
	for part: Object in [catalog, releases]:
		if part != null:
			part.connect("changed", _look_for_launcher)
	_look_for_launcher()
	get_viewport().gui_focus_changed.connect(_on_focus)
	get_window().focus_exited.connect(_started)
	refresh_play()
	_show_dots()
	var first := Args.value("--page=", "play")
	open_page(first if _nav.has(first) else str(PAGES[0][0]))
	if str(config.get_value("network", "mode")) == "ask" and not Args.has("--offline"):
		_ask_network.call_deferred()
	_show_new_packs()
	_look_for_packs()
	if Args.value("--update-check=") != "":
		_say_version()
	elif _update_left():
		await get_tree().create_timer(0.5).timeout
		self_update.call("look_after")


## Whether this is the only launcher; else the other one has been asked to come forward. `--one-window`: tests without a window.
func _take_port() -> bool:
	if DisplayServer.get_name() == "headless" and not Args.has("--one-window"):
		return true
	_one = OneWindow.new()
	add_child(_one)
	_one.asked.connect(_come_forward)
	return _one.is_first(Paths.config_file())


func _free_port() -> void:
	if _one != null:
		remove_child(_one)
		_one.free()
		_one = null


func _make(id: String, script: String) -> Object:
	var made: Object = (load(script) as GDScript).new()
	if made is Node:
		(made as Node).name = id.to_pascal_case()
		add_child(made as Node)
	return made


## Only from the main thread.
func _later(id: String) -> Object:
	if not _made.has(id):
		_made[id] = _make(id, str(PARTS_LATER[id]))
		(_made[id] as Object).call("setup", self)
	return _made[id]


## The header buttons of the pages that aren't open are in no tree, so nobody else frees them.
func _exit_tree() -> void:
	for id: String in _pages:
		for c: Control in _pages[id][1]:
			if is_instance_valid(c) and c.get_parent() == null:
				c.free()
	_pages.clear()
	if DisplayServer.get_name() != "headless" and config != null and not _handed_over:
		WindowPlace.keep(get_window(), config)
	Ui.release()


## The whole window at the screen's own scale and the player's text size, so text isn't tiny on a 4K screen, but never so
## large that the smallest window wouldn't fit on it.
func _set_scale() -> void:
	if DisplayServer.get_name() == "headless":
		if text_size() != TextSize.NORMAL:
			_fit_text()
		return
	var w := get_window()
	var wanted := WindowPlace.screens_scale()
	var title := WindowPlace.title_height(w, wanted)
	var back := WindowPlace.restore(w, config, title)
	if back and OS.get_name() == "macOS":  # it may be on another screen now, and there each has a scale of its own
		wanted = WindowPlace.screens_scale()
		title = WindowPlace.title_height(w, wanted)
	_wanted = wanted
	var usable := DisplayServer.screen_get_usable_rect(w.current_screen)
	var room := WindowPlace.room(usable, title)
	var s := scale_for(wanted, room.size, text_size() / 100.0)
	w.content_scale_factor = s
	w.min_size = Vector2i(SMALLEST * s)
	if not back and w.mode == Window.MODE_WINDOWED:
		var place := WindowPlace.first(Vector2i(Vector2(1280, 800) * s), room)
		w.size = place.size
		w.position = place.position
	if OS.get_name() == "Linux":
		_settle.call_deferred(usable)


## On Linux the window manager gives the window its title bar only once it is shown: looked at again then.
func _settle(usable: Rect2i) -> void:
	await get_tree().create_timer(0.5).timeout
	var w := get_window()
	if w.mode != Window.MODE_WINDOWED or not usable.has_area():
		return
	var at := Rect2i(w.position, w.size)
	var place := WindowPlace.inside(at, Rect2i(w.get_position_with_decorations(), w.get_size_with_decorations()), usable)
	if place != at:
		w.min_size = w.min_size.min(place.size)
		w.size = place.size
		w.position = place.position


## `wanted`: the screen's own scale; `room`: what a window may take of the screen; `text`: the player's own size on top.
static func scale_for(wanted: float, room: Vector2, text := 1.0) -> float:
	var s := clampf(wanted, 1.0, 3.0)
	if room.x <= 0.0 or room.y <= 0.0:
		return s * text
	var most := minf(room.x / SMALLEST.x, room.y / SMALLEST.y)
	return minf(minf(s, most) * text, most)


# --- the size of the text ------------------------------------------------------------------------------------------

## What the window may take of the screen it is on.
func _room() -> Rect2i:
	var w := get_window()
	return screen_is if DisplayServer.get_name() == "headless" \
		else WindowPlace.room(DisplayServer.screen_get_usable_rect(w.current_screen), WindowPlace.title_height(w, _wanted))


## The sizes to choose from: those the screen has room for the smallest window at.
func text_sizes() -> Array[int]:
	var room := Vector2(_room().size)
	return TextSize.STEPS.filter(func(p: int) -> bool:
		return p <= TextSize.NORMAL or is_equal_approx(scale_for(_wanted, room, p / 100.0), scale_for(_wanted, room) * p / 100.0))


## The size in use, in percent: the saved one, or the largest there is room for.
func text_size() -> int:
	var saved: Variant = config.get_value("look", "text_size")
	var all := text_sizes()
	return TextSize.nearest(int(saved) if saved is int or saved is float else TextSize.NORMAL, all)


## Everything in the window goes with the text, so what fits at 100% fits at every size: the smallest window gets larger
## with it, and this one when it is smaller than that. One that is too large for its screen, as it was moved there from a
## larger one, gets smaller and comes onto it.
func _fit_text() -> void:
	var w := get_window()
	var headless := DisplayServer.get_name() == "headless"
	var room := _room()
	var s := scale_for(_wanted, Vector2(room.size), text_size() / 100.0)
	var least := Vector2i(SMALLEST * s)
	var had := Rect2i(w.position, w.size)  # before the new limit, which can make the window larger by itself
	var frame := had if headless else Rect2i(w.get_position_with_decorations(), w.get_size_with_decorations())
	w.content_scale_factor = s
	w.min_size = least
	var more := had.size.max(least) - had.size
	# By its inside: the frame of a window at the screen's edge reaches a little over it, unseen.
	var too_large := room.has_area() and (had.size.x > room.size.x or had.size.y > room.size.y)
	if more == Vector2i.ZERO and not too_large or w.mode != Window.MODE_WINDOWED and not headless:
		return
	var usable := screen_is if headless else DisplayServer.screen_get_usable_rect(w.current_screen)
	var place := WindowPlace.inside(Rect2i(had.position, had.size + more), Rect2i(frame.position, frame.size + more), usable)
	w.size = place.size
	w.position = place.position


## Plus, minus or Ctrl+0: makes the text larger, smaller or as it was, and says so. False for any other key.
func _text_key(event: InputEventKey) -> bool:
	var asked := TextSize.asked(event)
	if asked == TextSize.NOTHING:
		return false
	if event.echo:  # one step a press
		return true
	var all := text_sizes()
	var now := text_size()
	var to := TextSize.next(now, asked, all)
	if to != now or asked == TextSize.RESET:
		config.set_value("look", "text_size", to)
	_fit_text()  # also when that is what was saved: the window may be on another screen now
	var end := "" if to != now or asked == TextSize.RESET else ", the smallest there is" if asked == TextSize.SMALLER \
		else ", the largest there is" if to == TextSize.STEPS[-1] else ", the largest that fits this screen"
	toast("Text size %d%%%s" % [to, end], "", "text size")
	return true


## Plain plus and minus, when nothing on the page took them.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.is_command_or_control_pressed() \
			and not TextSize.is_typing(get_viewport().gui_get_focus_owner()) and _text_key(key):
		get_viewport().set_input_as_handled()


## A second launcher was started: this one is it.
func _come_forward() -> void:
	var w := get_window()
	if w.mode == Window.MODE_MINIMIZED:
		w.mode = Window.MODE_WINDOWED
	w.move_to_foreground()
	w.request_attention()


# --- closing -------------------------------------------------------------------------------------------------------

func _enter_tree() -> void:
	get_tree().auto_accept_quit = false  # _on_close() does it


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_close()


## Closing the window: asked about first when it would cut something short.
func _on_close() -> void:
	if _closing or _leaving or _made.has("self_update") and str(self_update.get("step")) == "Restarting":
		return
	var why := under_way()
	if why != "":
		_closing = true
		var sure := await confirm("Close anyway?", why, "Close the launcher", "danger", "Keep it open")
		_closing = false
		if not sure:
			return
	leave()


## Closes the launcher; everything that does so while its window is there comes through here. A video's program goes first.
func leave() -> void:
	if _leaving:
		return
	_leaving = true
	if ResourceLoader.has_cached(PLAYER_PROGRAM):
		await (load(PLAYER_PROGRAM) as GDScript).call("end_all", get_tree())
	get_tree().quit()


## What closing the launcher now would cut short, in sentences; "" when nothing is.
func under_way() -> String:
	var out := PackedStringArray()
	var parts: Array = PARTS.map(func(part: Array) -> Object: return get(str(part[0])))
	for o: Object in parts + _made.values():  # of PARTS_LATER only those there are: asking for one would make it
		if o != null and o.has_method("under_way") and str(o.call("under_way")) != "":
			out.append(str(o.call("under_way")))
	return "\n\n".join(out)


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(Ground.new())
	var split := Ui.row([], 0)
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(split)
	split.add_child(_build_side())

	var right := MarginContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m: String in ["left", "right"]:
		right.add_theme_constant_override("margin_" + m, 24)
	right.add_theme_constant_override("margin_top", 18)
	right.add_theme_constant_override("margin_bottom", 16)
	split.add_child(right)
	var col := Ui.column([], 14)
	right.add_child(col)
	_title = Ui.heading("", Ui.TITLE)
	_subtitle = Ui.label("", Ui.BODY, Ui.MUTED, true)
	_waiting = Waiting.new()  # beside the title: it takes the room that is left there, so nothing moves for it
	_waiting.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for part: Control in [_waiting, _waiting.words]:
		part.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_waiting.words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_actions = Ui.row()
	_actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sign = Ui.tile("play")
	col.add_child(Ui.row([_sign, Ui.column([Ui.row([_title, _waiting], 16), _subtitle], 0), _actions], 16))
	_body = Control.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.clip_contents = true
	var wider := MarginContainer.new()  # than the header: what is on a page ends with it, a scroll bar stands beside that
	wider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wider.add_theme_constant_override("margin_right", -Ui.BESIDE)
	wider.add_child(_body)
	col.add_child(wider)
	_newer_words = Ui.label("", Ui.BODY, Ui.CAPTION, true)
	_newer_get = Ui.button("Update", _update_zenith, "go")
	_newer_zenith = Ui.panel("note", Ui.row([_newer_words, Ui.button("What's new", _whats_new), _newer_get,
		Ui.button("Not now", releases_notice, "normal", "The mark at Versions stays")], 10))
	_newer_zenith.visible = false
	col.add_child(_newer_zenith)
	_jobs = Ui.column([], 6)
	_jobs.visible = false
	col.add_child(_jobs)

	_toasts = VBoxContainer.new()
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 20)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toasts.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)
	_dialogs = Control.new()
	_dialogs.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialogs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dialogs)


func _build_side() -> Control:
	var side := Ui.panel("side")
	var light := Ground.light(Ui.LIT_SIDE, Ui.BOXES["side"][0])
	side.draw.connect(func() -> void:
		Ground.lay(side, light, side.size.x)
		side.draw_rect(Rect2(side.size.x - 1.0, 0, 1, side.size.y), Ui.EDGE))
	side.custom_minimum_size.x = 228
	var col := Ui.column([], 3)  # all of it fits in SMALLEST with the _newer button: tests/shots.gd looks
	side.add_child(col)
	var logo := TextureRect.new()
	logo.texture = load(LOGO) if ResourceLoader.exists(LOGO) else null  # a fork may not have it
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.custom_minimum_size = Vector2(0, 37)
	col.add_child(logo)
	var under := Ui.spacer()  # some of the height that is left goes here
	under.size_flags_stretch_ratio = 0.07
	col.add_child(under)
	_pages_list = Nav.new()
	col.add_child(_pages_list)
	var group := ButtonGroup.new()
	for p: Array in PAGES:
		if not ResourceLoader.exists(str(p[2])):
			continue
		var id := str(p[0])
		var b := Ui.button(str(p[1]), open_page.bind(id))
		b.theme_type_variation = "NavPage"
		b.icon = load("res://assets/pages/%s.svg" % id)
		b.toggle_mode = true
		b.button_group = group
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_pages_list.add_child(b)
		_nav[id] = b
	col.add_child(Ui.spacer())
	var links := Ui.row([], 0)
	for l: Array in LINKS:
		var icon := LinkIcon.new()
		icon.start(str(l[0]), str(l[1]), l[2])
		links.add_child(icon)
	col.add_child(links)
	_newer = Ui.button("", _update_launcher, "side")
	_newer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_newer_news = Ui.button("News", _launcher_news, "side", "What is new in it")
	for b: Button in [_newer, _newer_news]:
		b.visible = false
	_newer.clip_text = true  # it never makes the list wider
	col.add_child(Ui.row([_newer, _newer_news], 2))
	_version = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	_version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_version)
	_play = Ui.button("Play", _on_play, "go")
	_play.add_theme_font_size_override("font_size", 20)
	_play.custom_minimum_size.y = 48
	_gear = Gear.new(28.0)
	_gear.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_MINSIZE, 12)
	_play.add_child(_gear)
	for on: bool in [true, false]:
		(_play.mouse_entered if on else _play.mouse_exited).connect(func() -> void:
			_over_play = on
			_turn_gear())
	col.add_child(_play)
	return side


func _turn_gear() -> void:
	_gear.turn(Gear.WORKING * 2.0 if starting() else Gear.WORKING if _over_play and not _play.disabled else 0.0)


## The upscaler that Turn off DLSS brings back (core/dlss.gd) is an old one once another than DLSS was chosen since.
func _forget_upscaler() -> void:
	if str(config.get_value("dlss", "before")) != "" and str(zenith.get_value("graphics", "upscaler", "")) != "dlss":
		config.set_value("dlss", "before", "")


## The Play button and the version over it: what pressing it does now.
func refresh_play() -> void:
	if _play == null:
		return
	var running := game != null and bool(game.call("running"))
	if zenith.locked and not running:  # what it was given in Zenith meanwhile
		zenith.reload()
		_forget_upscaler()
	zenith.locked = running
	var now: Dictionary = installs.call("current") if installs != null else {}
	if running and not _was_running:
		_starting = Time.get_ticks_msec() if is_inside_tree() and bool(game.call("started_here")) else 0
		if _starting > 0:
			var this := _starting
			get_tree().create_timer(STARTING_MOST).timeout.connect(func() -> void:
				if _starting == this:
					_started())
	elif not running:
		_starting = 0
	_was_running = running
	Motion.asleep = running and not starting()
	var installing := releases != null and bool(releases.call("installing")) and now.is_empty()
	_play.disabled = running or installing or starting() or Installs.files_held() or installs != null and bool(installs.call("removing"))
	_turn_gear()
	_play.text = "Starting…" if starting() else "Running" if running else "Play" if not now.is_empty() else "Installing…" if installing else "Update" if releases != null and not (releases.call("update_of_found") as Dictionary).is_empty() else "Install"
	_play.tooltip_text = "Opens Zenith at its main menu" if not now.is_empty() else ""
	_version.text = ("Zenith %s" % str(now["version"]) if not now.is_empty() else "Zenith isn't installed yet") + "\nLauncher " + own_version() + (" (trial build)" if ProjectSettings.get_setting("application/config/trial_build", false) else "")
	if Motion.asleep:
		_pages_list.rest()


func _whats_new() -> void:
	open_page("news", {"id": "release-" + str((releases.call("update") as Dictionary).get("version", ""))})


## Switches to it when it is installed; else installs it, on the Play page, which shows how far it is.
func _update_zenith() -> void:
	var there := str(releases.call("update_dir"))
	if there != "":
		installs.call("select", there)
		return
	var update: Dictionary = releases.call("update")
	open_page("play")
	releases.call("install", update)


## "Not now": the card goes and the glow stops; the mark at Versions stays.
func releases_notice() -> void:
	releases.call("notice")


## The card under the page, on every page but those that say it themselves (Play, Versions).
func _show_newer() -> void:
	if releases == null or _newer_zenith == null:
		return
	var had := get_viewport().gui_get_focus_owner()
	var on := bool(releases.call("unnoticed")) and not bool(releases.call("installing")) and not current_page in ["", "play", "versions"]
	if on:
		var version := str((releases.call("update") as Dictionary)["version"])
		var there := str(releases.call("update_dir")) != ""
		_newer_words.text = "Zenith %s is %s. You %s %s." % [version, "installed" if there else "new", "play" if there else "have", str(installs.call("current")["version"])]
		_newer_get.text = "Use " + version if there else "Update"
	elif _newer_zenith.visible and had != null and _newer_zenith.is_ancestor_of(had):
		(_nav[current_page] as Button).grab_focus(true)  # the card with the keyboard goes
	_newer_zenith.visible = on


## Zenith was started and isn't on the screen yet, as far as the launcher can tell: its window takes the focus.
func starting() -> bool:
	return _starting > 0 or game != null and bool(game.get("preparing"))


func _started() -> void:
	if _starting > 0:
		_starting = 0
		game.emit_signal("changed")


static func own_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version"))


## {version, url, and from GitHub notes and asset} of the newer one of what the list of releases and the catalogue say, or {}.
func newest_launcher() -> Dictionary:
	var out := {}
	for part: Object in [releases, catalog]:
		var one: Dictionary = part.call("launcher") if part != null else {}
		if not one.is_empty() and (out.is_empty() or Content.compare_versions(str(one["version"]), str(out["version"])) > 0):
			out = one
	return out


func _look_for_launcher() -> void:
	var newest := newest_launcher()
	_newer.visible = not newest.is_empty() and Content.compare_versions(str(newest["version"]), own_version()) > 0
	_newer_news.visible = _newer.visible and str(newest.get("notes", "")) != ""
	if not _newer.visible:
		return
	var step := str(self_update.get("step"))
	var can := str(self_update.call("problem", newest)) == ""
	_newer.disabled = not step in ["", "ready"]
	_newer.text = "Restart launcher" if step == "ready" else "Updating…" if step != "" else "Update launcher" if can else "Get launcher %s" % str(newest["version"])
	_newer.tooltip_text = "Launcher %s is downloaded and checked. A restart puts it in place" % str(self_update.get("version")) if step == "ready" \
		else "Gets launcher %s, checks it and starts it in place of this one" % str(newest["version"]) if can else "Opens the page to get it from in your browser"


## The button of a newer launcher: gets it, and starts it at once when that disturbs nobody. Else pressed again it does.
func _update_launcher() -> void:
	var newest := newest_launcher()
	if str(self_update.get("step")) == "ready":
		_restart_launcher()
		return
	if str(self_update.get("step")) != "" or newest.is_empty():
		return
	if str(self_update.call("problem", newest)) != "":
		OS.shell_open(str(newest["url"]))
		return
	if under_way() != "":
		toast(NOT_NOW, "warn")
		return
	var page := current_page
	var why := str(await self_update.call("get_ready", newest))
	if why != "":
		_launcher_stays(why)
	elif str(self_update.get("step")) == "ready":
		var writes := get_viewport().gui_get_focus_owner()
		var something := (writes is LineEdit or writes is TextEdit) and str(writes.get("text")) != ""
		if page == current_page and not dialog_open() and not something and restart_problem() == "":
			_restart_launcher()
		else:
			toast("Launcher %s is ready. Press \"Restart launcher\" when it suits you." % str(self_update.get("version")), "good")


## Why the launcher can't be restarted now, or "".
func restart_problem() -> String:
	if bool(game.call("running")) or bool(game.get("preparing")):
		return "Close Zenith first, then restart the launcher."
	return NOT_NOW if under_way() != "" or bool(game.call("moving")) else ""


func _restart_launcher() -> void:
	var why := restart_problem()
	if why != "":
		toast(why, "warn")
		return
	var words := Ui.label("Starting launcher %s…" % str(self_update.get("version")), Ui.LEAD)
	words.focus_mode = Control.FOCUS_ALL
	var shade := ColorRect.new()
	shade.color = Ui.SHADE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(Ui.panel("dialog", words))
	shade.add_child(center)
	shade.set_meta("first", words)
	shade.set_meta("cancel", func() -> void: pass)
	_dialogs.add_child(shade)
	words.grab_focus(true)
	if DisplayServer.get_name() != "headless":
		WindowPlace.keep(get_window(), config)  # the new one opens there
	for i in 3:
		await get_tree().process_frame
	get_tree().paused = true  # nothing is loaded while the program's file is another one
	_handed_over = bool(await self_update.call("swap", _again(), _free_port, _take_port))
	if _handed_over:
		leave()
		return
	get_tree().paused = false
	_dialogs.remove_child(shade)
	shade.queue_free()
	_launcher_stays(str(self_update.get("error")))


func _launcher_stays(why: String) -> void:
	if await confirm("The launcher wasn't updated", why, "Open its page", "go", "Close"):
		OS.shell_open(str(newest_launcher().get("url", "")))


## What the launcher is started again with: what this one was, on the same page.
func _again() -> PackedStringArray:
	var out := PackedStringArray(["--headless", "--audio-driver", "Dummy"] if DisplayServer.get_name() == "headless" else [])
	out.append("--")
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--page="):
			out.append(a)
	if current_page != "":
		out.append("--page=" + current_page)
	return out


func _launcher_news() -> void:
	var newest := newest_launcher()
	var markdown := load("res://scripts/ui/markdown.gd") as GDScript
	var made: Array = markdown.call("reader")
	(made[1] as Control).add_child(markdown.call("render", str(newest.get("notes", "")), {"base_url": str(newest["url"])}) as Control)
	(made[0] as Control).custom_minimum_size = Vector2(640, 340)
	if await ask("Launcher %s" % str(newest["version"]), made[0], _newer.text, "go", "Close") and not _newer.disabled:
		_update_launcher()


## Whether an update of the launcher itself left something beside the program, or this one was started out of that.
func _update_left() -> bool:
	var own := OS.get_executable_path().get_base_dir()
	return OS.has_feature("template") and (DirAccess.dir_exists_absolute(own.path_join(Paths.UPDATE)) or own.get_base_dir().get_file() == Paths.UPDATE and own.get_file() == "old-version")


## `--update-check=<file>`: an older launcher tries this one before it puts it in its place (self_update.gd CHECKED).
func _say_version() -> void:
	for i in 3:
		await get_tree().process_frame
	Paths.write_file(Args.value("--update-check="), ("zenith-launcher " + own_version()).to_utf8_buffer())
	get_tree().quit()


func _on_play() -> void:
	if installs == null or game == null or (installs.call("current") as Dictionary).is_empty():
		open_page("play", {"do": "install"})
	else:
		game.call("start")


# --- pages ---------------------------------------------------------------------------------------------------------

func open_page(id: String, args: Dictionary = {}) -> void:
	if not _nav.has(id):
		return
	if not _pages.has(id):
		for p: Array in PAGES:
			if str(p[0]) == id:
				var made: Control = (load(str(p[2])) as GDScript).new()
				made.set("app", self)
				if str(made.get("title")) == "":
					made.set("title", str(p[1]))
				made.set_anchors_preset(Control.PRESET_FULL_RECT)
				made.offset_right = -Ui.BESIDE
				_body.add_child(made)
				_pages[id] = [made, []]
				made.call("build")
				_pages[id][1] = made.call("header_actions")
	for other: String in _pages:
		(_pages[other][0] as Control).visible = other == id
	(_nav[id] as Button).button_pressed = true  # set_pressed_no_signal() would leave the group's others pressed
	_pages_list.open(_nav[id])
	if current_page != id and current_page != "":
		Motion.appear(_body)
	current_page = id
	_show_newer()
	for c in _actions.get_children():
		_actions.remove_child(c)
	for c: Control in _pages[id][1]:
		_actions.add_child(c)
	refresh_header(_pages[id][0])
	zenith.reload()
	_forget_upscaler()
	(_pages[id][0] as Control).call("shown", args)
	show_jobs()
	focus_page()


## Gives the keyboard a place on the open page when it has none there: what the page's first_focus() names, else its first
## control. No ring is drawn round it until a key is used. In the page list it stays.
func focus_page() -> void:
	var page := _pages[current_page][0] as Control
	var has := get_viewport().gui_get_focus_owner()
	if dialog_open() or has == _nav[current_page] or has != null and has.is_visible_in_tree() and page.is_ancestor_of(has):
		return
	var to: Control = page.call("first_focus") if page.has_method("first_focus") else null
	if to == null:
		to = page.find_next_valid_focus()
	if to == null or not page.is_ancestor_of(to):
		to = _nav[current_page]
	to.grab_focus(true)
	_lent = to as LineEdit


func _show_dots() -> void:
	if news != null and _nav.has("news"):
		_pages_list.dot(_nav["news"], int(news.call("unread")) > 0)
	if releases != null and _nav.has("versions"):
		var update: Dictionary = releases.call("update")
		_pages_list.flag(_nav["versions"], not update.is_empty(), bool(releases.call("unnoticed")))
		_show_newer()


## What was kept of the last look at the models for mods is read once the window is there; nothing is asked for.
func _look_for_packs() -> void:
	await get_tree().create_timer(0.4).timeout
	await Work.script("res://scripts/core/mod_models.gd")
	if catalog.get("mod_models") != null and not (catalog.call("new_mods") as Array).is_empty():
		catalog.emit_signal("changed")


## The dot at Model packs, until its Mods tab was seen.
func _show_new_packs() -> void:
	if _nav.has("packs"):
		_pages_list.dot(_nav["packs"], bool(catalog.call("mods_to_see")), "There are models for mods to look at")


func refresh_header(page: Control) -> void:
	if _title == null or not _pages.has(current_page) or _pages[current_page][0] != page:
		return
	_title.text = str(page.get("title"))
	(_sign.get_child(0) as TextureRect).texture = (_nav[current_page] as Button).icon
	_subtitle.text = str(page.get("subtitle"))
	_subtitle.visible = _subtitle.text != ""


## The gear in the header turns, with these words, until what this returns is called.
func busy(words: String) -> Callable:
	_done += 1
	var mine := _done
	_doing[mine] = words
	_waiting.start(words)
	return func() -> void:
		_doing.erase(mine)
		if _doing.is_empty():
			_waiting.stop()
		else:
			_waiting.start(str(_doing.values()[-1]))


# --- dialogs and messages ------------------------------------------------------------------------------------------

## A line at the bottom right for a few seconds. kind: "good", "warn", "bad" or "". One with the same `about` takes the
## place of the one before.
func toast(text: String, kind := "", about := "") -> void:
	for old: Node in _toasts.get_children():
		if about != "" and str(old.get_meta("about", "")) == about:
			_toasts.remove_child(old)
			old.queue_free()
	var color: Color = {"good": Ui.GOOD, "warn": Ui.WARN, "bad": Ui.BAD}.get(kind, Ui.TEXT)
	var l := Ui.label(text, Ui.BODY, color, true)
	l.custom_minimum_size.x = 340
	var p := Ui.panel("dialog", l)
	p.set_meta("about", about)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE  # it lies over buttons for some seconds: a click there is theirs
	_toasts.add_child(p)
	Motion.appear(p, Vector2(40, 0))
	p.create_tween().tween_callback(func() -> void: Motion.leave(p, p.queue_free)).set_delay(6.0 if kind in ["bad", "warn"] else 4.0)  # goes with it


## Asks, and waits for the answer: `if await app.confirm(...)`. The words on the buttons say what they do.
func confirm(heading: String, text: String, yes := "OK", kind := "go", no := "Cancel") -> bool:
	return await _dialog(heading, Ui.label(text, Ui.BODY, Ui.TEXT, true), yes, kind, no)


func message(heading: String, text: String) -> void:
	await _dialog(heading, Ui.label(text, Ui.BODY, Ui.TEXT, true), "Close", "normal", "")


## As confirm(), with your own controls in it (a form); read them after it returns true. The first text field gets the
## keyboard, and Enter in one is the yes button.
func ask(heading: String, content: Control, yes := "OK", kind := "go", no := "Cancel") -> bool:
	return await _dialog(heading, content, yes, kind, no)


func _dialog(heading: String, content: Control, yes: String, kind: String, no: String) -> bool:
	var had_focus := get_viewport().gui_get_focus_owner()
	var had_ring := had_focus != null and had_focus.has_focus(true)
	var shade := ColorRect.new()
	shade.color = Ui.SHADE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var answer: Array = []
	var ok := Ui.button(yes, func() -> void: answer.append(true), kind)
	var first: Control = ok
	var buttons := Ui.row([Ui.spacer()])
	if no != "":
		var cancel := Ui.button(no, func() -> void: answer.append(false))
		buttons.add_child(cancel)
		if kind == "danger":
			first = cancel
	buttons.add_child(ok)
	if content.has_meta("tick"):  # a box that must be ticked first
		var tick := content.get_meta("tick") as CheckBox
		ok.disabled = not tick.button_pressed
		tick.toggled.connect(func(on: bool) -> void: ok.disabled = not on)
	var fields := ([content] if content is LineEdit else []) + content.find_children("*", "LineEdit", true, false)
	for field: LineEdit in fields:
		field.text_submitted.connect(func(_text: String) -> void:
			if not ok.disabled:
				answer.append(true))
	if not fields.is_empty():
		first = fields[0]
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if content.has_method("own_buttons"):  # it has a No of its own at times: `buttons` is hidden then
		var instead: Control = content.call("own_buttons", buttons)
		first = instead if instead != null else first
	var title := Ui.heading(heading)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # a save's name in it may be long
	title.max_lines_visible = 2
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var box := Ui.panel("dialog", Ui.column([title, content, buttons], 14))
	box.custom_minimum_size.x = 520
	center.add_child(box)
	shade.set_meta("cancel", func() -> void: answer.append(no == ""))
	shade.set_meta("first", first)
	_dialogs.add_child(shade)
	Motion.pop(box)
	_focus_dialog.call_deferred()
	while answer.is_empty():
		await get_tree().process_frame
	_dialogs.remove_child(shade)
	shade.queue_free()
	if had_focus != null and is_instance_valid(had_focus) and had_focus.is_visible_in_tree():
		had_focus.grab_focus(not had_ring)
	else:
		focus_page()
	return bool(answer[0])


## Closes the open dialog as Escape does: for a button inside one that leads elsewhere.
func close_dialog() -> void:
	if dialog_open():
		(_dialogs.get_child(-1).get_meta("cancel") as Callable).call()


func _focus_dialog() -> void:
	if not dialog_open():
		return
	var first := _dialogs.get_child(-1).get_meta("first") as Control
	first.grab_focus()
	if first is LineEdit:
		(first as LineEdit).edit()
		(first as LineEdit).select_all()


## The keyboard stays in the open dialog: the shade keeps only the mouse from what is under it.
func _on_focus(to: Control) -> void:
	if dialog_open() and not _dialogs.get_child(-1).is_ancestor_of(to):
		_focus_dialog.call_deferred()


func dialog_open() -> bool:
	return _dialogs != null and _dialogs.get_child_count() > 0


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and dialog_open():
		close_dialog()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		_lent = null
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	var untouched := is_instance_valid(_lent) and _lent.has_focus() and _lent.text == ""
	if (key.is_command_or_control_pressed() or untouched) and _text_key(key):  # with Ctrl also while somebody types
		get_viewport().set_input_as_handled()
	elif not key.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		_lent = null


func _ask_network() -> void:
	var yes := await confirm("Check for updates automatically?",
		"When it opens, the launcher can ask GitHub for new Zenith versions and Zenith's catalogue for add-ons, model packs and news.\n\n" \
		+ "It downloads those lists, and what a page you open shows: a document, an add-on's pictures, or Zenith's videos from YouTube. Nothing about you or your computer is sent, and nothing is installed until you press a button. You can change this in Settings.",
		"Check automatically", "go", "Only when I ask")
	config.set_value("network", "mode", "auto" if yes else "manual")
	if yes and _pages.has(current_page):
		(_pages[current_page][0] as Control).call("shown", {})


# --- downloads -----------------------------------------------------------------------------------------------------

## The downloads under the page, but for one the home page itself shows.
func show_jobs() -> void:
	var there := false
	for p: Control in _jobs.get_children():
		p.visible = current_page != "play" or not bool((_pages["play"][0] as Control).call("shows", p.get_meta("job")))
		there = there or p.visible
	_jobs.visible = there


func _on_job(job: Net.Job) -> void:
	var name_label := Ui.label(job.title)
	var state := Ui.label("", Ui.SMALL, Ui.MUTED)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 8
	bar.max_value = 1.0
	bar.step = 0.0
	var stop := Ui.button("Cancel", job.cancel)
	var p := Ui.panel("card", Ui.row([Ui.column([Ui.row([name_label, Ui.spacer(), state]), bar], 6), stop], 14))
	p.set_meta("job", job)
	_jobs.add_child(p)
	show_jobs()
	Motion.appear(p, Vector2(0, 20))
	job.progress.connect(func(j: Net.Job) -> void:
		bar.value = float(j.got) / float(j.size) if j.size > 0 else 0.0
		if j.state == "checking":
			state.text = "Checking the file…"
		elif j.size > 0:
			state.text = "%s of %s" % [Ui.size_text(j.got), Ui.size_text(j.size)] + (", %s/s" % Ui.size_text(int(j.speed)) if j.speed > 0.0 else ""))
	job.finished.connect(func(j: Net.Job) -> void:
		_jobs.remove_child(p)
		p.queue_free()
		show_jobs()
		var said: bool = releases.job == j and current_page in ["play", "versions"]  # there releases.error stands at the top
		if j.state == "failed" and not said:
			toast("%s wasn't downloaded: %s." % [j.title, j.error], "bad"))
