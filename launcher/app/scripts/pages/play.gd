extends "res://scripts/ui/page.gd"
## The first page. The stage at the top has one large button for what comes next: install Zenith, show it Factorio, make
## a world, or go on with the last one. Under it the other worlds and ways to start. Works with nothing installed and
## with no connection.

const Motion := preload("res://scripts/ui/motion.gd")
const Stage := preload("res://scripts/ui/stage.gd")
const Gear := preload("res://scripts/ui/gear.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const LastWorld := preload("res://scripts/core/last_world.gd")
const Work := preload("res://scripts/core/work.gd")

const SLOWLY := 0.25  # radians a second: the gears behind the world, its button under the mouse
const STARTING := 1.6
const WORKING := 0.5  # while Zenith is installed
const OTHERS := 3  # worlds shown under the last one

const ROOMY := 292.0  # the stage's height, and the least it has when the window is low
const LEAST := 220.0
const ROUND_IT := 60.0  # what the stage has round the last world's picture
const CLEAR := 450.0  # px the words on the stage may take: they end before the gears that stand out

var _notes: VBoxContainer
var _place: VBoxContainer  # the stage's
var _worlds: VBoxContainer
var _more: BoxContainer
var _news: VBoxContainer
var _stage: Stage
var _scroll: ScrollContainer
var _all: VBoxContainer  # what it scrolls
var _big: Control  # the last world's picture on the stage
var _pictures := {}  # a world's path -> [its picture, what is hidden while there is none, what is hidden while there is one, the save it is in]
var _first: Button  # the stage's large one
var _bar: ProgressBar
var _bar_words: Label
var _saves: Array = []  # saves.list() as the page shows it
var _last := {}  # the save to go on with
var _others: Array = []  # one save of each other world of Zenith's
var _worlds_of: Object = null  # app.worlds, once there is something to ask it
var _fetching := false
var _in_place := false  # Zenith plays Factorio's saves as they are
var _of_factorio: Label  # what the card for them says
var _was := ""  # _next() when the stage was drawn last
var _crashed := false
var _looking := false


func build() -> void:
	subtitle = "Factorio in 3D"
	var parts := Ui.page_list(16)
	add_child(parts[0])
	_scroll = parts[0]
	var col: VBoxContainer = parts[1]
	_all = col
	_notes = Ui.column()
	_place = Ui.column()
	_worlds = Ui.column([], 10)
	_more = Ui.row([], 14)
	_news = Ui.column([], 10)
	for c: Control in [_notes, _place, _worlds, _more, _news]:
		col.add_child(c)
	_build_more()
	_all.minimum_size_changed.connect(_fit)
	_scroll.resized.connect(_fit)
	for part: String in ["installs", "releases", "game", "saves", "factorio", "news", "catalog"]:
		var o: Object = app.get(part)
		if o != null and o.has_signal("changed"):
			o.connect("changed", _refresh_soon)
	app.saves.preview_ready.connect(_on_preview)
	get_window().focus_entered.connect(_on_window)
	app.game.ended.connect(_on_ended)
	app.net.job_started.connect(_on_job)


## args: "do": "install" presses the stage's Install.
func shown(args: Dictionary = {}) -> void:
	app.installs.rescan()
	app.releases.refresh(false)
	_refresh()
	if str(args.get("do", "")) == "install" and not app.releases.installing():
		_install()


## Zenith or Factorio may have saved meanwhile. Drawn again only then: the click that brought the window back may be on a button.
func _on_window() -> void:
	if is_visible_in_tree() and app.saves.list() != _saves:
		_refresh_soon()


var _waiting := false


## Several parts often change at once: drawn again once, and only while the page is open (shown() does it otherwise).
func _refresh_soon() -> void:
	if _waiting or not visible:
		return
	_waiting = true
	await get_tree().process_frame
	_waiting = false
	_refresh()


func _refresh() -> void:
	_look_at_worlds(app.saves.list())  # once: it looks through the folders
	_in_place = app.game.in_place()
	_pictures.clear()
	_bar = null
	_refresh_notes()
	_refresh_stage()
	_refresh_worlds()
	_refresh_news()
	for part: Control in [_notes, _worlds, _news]:
		part.visible = part.get_child_count() > 0  # an empty one would still leave a gap
	if visible and get_viewport().gui_get_focus_owner() == null:  # what had it is gone; anywhere else it stays
		app.focus_page()


## The world played last, and the others (core/last_world.gd). Until it is known which world a save is of, each is taken for one of its
## own; Continue waits for that.
func _look_at_worlds(all: Array) -> void:
	_saves = all
	var timed := LastWorld.timed(all, LastWorld.noted())
	var mine := timed.filter(func(s: Dictionary) -> bool: return s["zeniths"])
	if _worlds_of != null:
		_worlds_of.call("look", all if InPlace.on and not mine.is_empty() else mine, all)
		timed = (_worlds_of.call("told", timed) as Array).filter(func(s: Dictionary) -> bool: return not s["writing"])
	elif not mine.is_empty():
		_fetch_worlds()
	var picked := LastWorld.pick(timed)
	_last = picked[0]
	_others = picked[1]


## Until it is known which world every save is of, and the page is drawn with that, a newer state of this one may lie beside it.
func _go_on(path: String) -> void:
	if InPlace.on and (_worlds_of == null or _waiting or bool(_worlds_of.get("_reading")) or not bool(_worlds_of.call("knows", _saves))):
		if _asked:
			return
		_asked = true
		var done := busy("Looking at your saves")
		while _worlds_of == null or _waiting or bool(_worlds_of.get("_reading")):
			await get_tree().process_frame
		done.call()
		_asked = false
		_refresh()
		if str(_last.get("path", "")) != path:
			app.toast("There is a newer save of this world. The button plays that one now.", "warn")
			return
	app.game.play_save(path)


var _asked := false


## Not at the launcher's start: the page is there first.
func _fetch_worlds() -> void:
	if _fetching:
		return
	_fetching = true
	await get_tree().process_frame
	await Work.script("res://scripts/core/worlds.gd")
	_worlds_of = app.worlds
	_worlds_of.connect("read", _refresh_soon)
	_refresh_soon()


## The keyboard starts on the button for what comes next.
func first_focus() -> Control:
	return _first if _first != null and is_instance_valid(_first) and not _first.disabled else null


# --- what needs a decision -----------------------------------------------------------------------------------------

func _refresh_notes() -> void:
	Ui.clear(_notes)
	if _crashed and not app.game.running():
		_notes.add_child(_note("Zenith closed unexpectedly. If it happens again, Safe start shows whether an add-on or a model pack causes it.",
			[_safe_start(), Ui.button("Report a bug", app.open_page.bind("report")), Ui.button("Close", _forget_crash)]))
	if str(app.releases.error) != "":
		_notes.add_child(_note(str(app.releases.error), [Ui.button("Open Versions", app.open_page.bind("versions")), Ui.button("Close", app.releases.forget_error)]))
	var update: Dictionary = app.releases.update()
	# Somebody who has it and plays an older one went back on purpose: said until they set it aside, not after.
	var there := str(app.releases.update_dir())
	if there != "" and not app.releases.unnoticed():
		update = {}
	if app.releases.installing() and _next() != "installing":
		var stop := _cancel_button()
		_notes.add_child(Ui.panel("note", Ui.row([_progress("You can go on playing and using the launcher.")] + ([stop] if stop != null else []), 14)))
	elif not update.is_empty() and not app.releases.installing():
		var version := str(update["version"])
		var get_it := Ui.button("Use " + version, app.installs.select.bind(there), "go") if there != "" else Ui.button("Update", app.releases.install.bind(update), "go")
		var choices := [Ui.button("What's new", app.open_page.bind("news", {"id": "release-" + version})), get_it]
		if app.releases.unnoticed():
			choices.append(Ui.button("Not now", app.releases.notice, "normal", "The mark at Versions stays"))
		var playing := str(app.installs.current()["version"])
		_notes.add_child(_note("Zenith %s is installed. You play %s." % [version, playing] if there != ""
			else "Zenith %s is out (%s); you play %s. Your worlds and settings stay." % [version, Ui.size_text(int(update["asset"]["size"])), playing], choices))
	# After the word of a newer Zenith, not beside it: the page fits its window with one, and the models may need that Zenith.
	if bool(app.catalog.mods_to_see()) and (update.is_empty() or not app.releases.unnoticed()):
		var models: Array = app.catalog.new_mods()
		_notes.add_child(_note(_new_models(models) if not models.is_empty() else FIRST_LOOK, [Ui.button("See the models", app.open_page.bind("packs", {"tab": "mods", "all": true}), "go"),
			Ui.button("Not now", _not_now.bind(models), "normal", "They stay under Model packs, Mods")]))


## Until the player has looked once, when nothing is known of single ones.
const FIRST_LOOK := "New: 3D models for some of Factorio's mods. Have a look at them under Model packs, Mods."


## "New model packs: 3D models for the mods Aircraft, Cargo Ships, Flare Stack and 5 more."
static func _new_models(models: Array) -> String:
	var names := PackedStringArray(models.map(func(e: Dictionary) -> String: return str(e["made_for"][0]["title"])))
	var last := names[-1] if names.size() < 5 else "%d more" % (names.size() - 3)
	var first := names.slice(0, names.size() - 1 if names.size() < 5 else 3)
	return "New model pack%s: 3D models for the mod%s %s." % ["" if names.size() == 1 else "s", "" if names.size() == 1 else "s",
		last if first.is_empty() else ", ".join(first) + " and " + last]


func _not_now(models: Array) -> void:
	app.catalog.see_mods(models)
	_refresh_soon()


func _forget_crash() -> void:
	_crashed = false
	_refresh_soon()


func _safe_start() -> Button:
	var why := str(app.game.safe_problem())
	var b := Ui.button("Safe start", app.game.safe_start, "normal", why if why != "" else "Without add-ons, and without the packs in its models folder")
	b.disabled = why != ""
	return b


func _note(text: String, buttons: Array) -> Control:
	var row := Ui.row([Ui.label(text, Ui.BODY, Ui.CAPTION, true)])
	for b: Button in buttons:
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
	return Ui.panel("note", row)


# --- the stage -----------------------------------------------------------------------------------------------------

## What the player does next: "installing", "install", "factorio", "running" (no world to show), "new" or "continue".
func _next() -> String:
	if (app.installs.current() as Dictionary).is_empty():
		return "installing" if app.releases.installing() else "install"
	var none := _last.is_empty()
	if app.game.running():
		return "running" if none else "continue"
	if str(app.factorio.problem()) != "":
		return "factorio"
	return "new" if none else "continue"


func _refresh_stage() -> void:
	Ui.clear(_place)
	var before := _stage
	_stage = Stage.new()
	if before != null:
		_stage.follow(before)
	_stage.custom_minimum_size.y = before.custom_minimum_size.y if before != null else ROOMY
	_big = null
	_first = null
	var next := _next()
	var lines: Array = []
	var buttons: Array = []
	match next:
		"install", "installing":
			_say_install(next == "installing", lines, buttons)
		"factorio":
			lines = [Ui.heading("Zenith needs Factorio", Ui.GRAND), Ui.label(str(app.factorio.problem()), Ui.LEAD, Ui.TEXT, true)]
			buttons = [_main_button("Choose Factorio", app.factorio.choose.bind(self)),
				Ui.button("Look again", _look_again, "normal", "For a Factorio installed a moment ago")]
		"running":
			lines = [Ui.heading("Zenith is starting" if app.starting() else "Zenith is running", Ui.GRAND),
				Ui.label("The worlds you make in it are here when you close it.", Ui.LEAD, Ui.TEXT, true)]
		"new":
			lines = [Ui.heading("Your first world", Ui.GRAND),
				Ui.label("Make a new one, or play one of your Factorio saves. " + ("Saving in Zenith goes back into it, and Zenith keeps a copy from before its first write." if _in_place
					else "Zenith plays a copy, so Factorio's own stays as it is."), Ui.LEAD, Ui.TEXT, true)]
			buttons = [_main_button("New world", app.open_page.bind("worlds", {"do": "new"})),
				Ui.button("Factorio saves", app.open_page.bind("worlds", {"show": "factorio"}))]
		"continue":
			_say_world(lines, buttons)
	for l: Control in lines:
		if l is Label and l.autowrap_mode != TextServer.AUTOWRAP_OFF and next != "continue":
			l.custom_minimum_size.x = CLEAR
			l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var text := Ui.column(lines, 6)
	text.add_child(Ui.spacer())
	if next in ["install", "installing", "factorio", "new"]:
		text.add_child(_steps())
	if not buttons.is_empty():
		text.add_child(Ui.row(buttons, 10))
	for b: Button in buttons:
		b.size_flags_vertical = Control.SIZE_SHRINK_END
	var row := Ui.row([text], 24)
	if next == "continue":
		row.add_child(_picture_frame(_last, Vector2.ONE * (_stage.custom_minimum_size.y - ROUND_IT)))
		_big = (_pictures[str(_last["path"])] as Array)[0]
	_stage.add_child(row)
	_place.add_child(_stage)
	_turn(0.0)
	if _was == "installing" and not (app.installs.current() as Dictionary).is_empty():
		_cheer()
	_was = next
	app.show_jobs()


## The stage gives the rows under it some of its height, so that the page fits its window where it can.
func _fit() -> void:
	if _stage == null or _stage.get_parent() == null or _scroll.size.y <= 0.0:
		return
	var others := _all.get_combined_minimum_size().y - _stage.get_combined_minimum_size().y
	var high := clampf(floorf(_scroll.size.y - others), LEAST, ROOMY)
	_stage.custom_minimum_size.y = high
	if _big != null and is_instance_valid(_big):
		_big.custom_minimum_size = Vector2.ONE * (high - ROUND_IT)


## What it takes to play, each ticked once it is there.
func _steps() -> Control:
	var now: Dictionary = app.installs.current()
	var found := str(app.factorio.problem()) == ""
	var out := Ui.row([], 22)
	for s: Array in [[not now.is_empty(), "Zenith %s" % str(now.get("version", ""))], [found, "Factorio %s" % str(app.factorio.version())],
			[not _last.is_empty(), "A world"]]:
		var one := Ui.row([Ui.icon("done" if s[0] else "open", 18, Ui.GOOD if s[0] else Ui.MUTED), Ui.label(str(s[1]).strip_edges(), Ui.BODY, Ui.TEXT if s[0] else Ui.MUTED)], 6)
		out.add_child(one)
	var room := MarginContainer.new()
	room.add_theme_constant_override("margin_bottom", 12)
	room.add_child(out)
	return room


func _say_install(busy_now: bool, lines: Array, buttons: Array) -> void:
	var newest: Dictionary = app.releases.newest()
	var update: Dictionary = {} if busy_now else app.releases.update_of_found()
	if not update.is_empty():
		_say_update_of_found(update, lines, buttons)
		return
	lines.append(Ui.heading("Installing Zenith" if busy_now else "Install Zenith", Ui.GRAND))
	if busy_now:
		lines.append(_progress("It starts from its own folder, and nothing else on this computer is changed."))
		var stop := _cancel_button()
		if stop != null:
			buttons.append(stop)
		return
	var elsewhere := str(app.installs.found_elsewhere())
	if elsewhere != "":
		lines.append(Ui.label("There is a Zenith on this computer already, in %s." % elsewhere, Ui.LEAD, Ui.TEXT, true))
		if _looking or app.releases.asking():  # a newer one may be in the list that is on its way
			var look := _main_button("Looking…", _install)
			look.disabled = true
			buttons.append_array([look, Ui.button("Use that one", _use.bind(elsewhere))])
			return
		buttons.append(_main_button("Use that one", _use.bind(elsewhere)))
	elif newest.is_empty():
		lines.append(Ui.label("Factorio's worlds in 3D. The launcher looks for the newest version, checks the download and unpacks it.", Ui.LEAD, Ui.TEXT, true))
	else:
		lines.append(Ui.label("Factorio's worlds in 3D. Version %s is a download of %s; the launcher checks it and unpacks it." % [
			str(newest["version"]), Ui.size_text(int(newest["asset"]["size"]))], Ui.LEAD, Ui.TEXT, true))
	if elsewhere == "":
		lines.append(Ui.label("Model packs and add-ons you put into an old Zenith's folder come along when you choose that folder first: I have it already.", Ui.SMALL, Ui.MUTED, true))
	var install := _main_button("Looking…" if _looking else "Install", _install) if elsewhere == "" else Ui.button("Install the newest", _install, "normal", "The model packs and add-ons you put into that folder are copied along")
	install.disabled = _looking
	buttons.append(install)
	if elsewhere == "":
		buttons.append(Ui.button("I have it already", _add_folder, "normal", "Choose the folder Zenith is in"))


## The Zenith that ran last here is older than the newest: the large button updates, so that nobody goes on with the old one unawares.
func _say_update_of_found(update: Dictionary, lines: Array, buttons: Array) -> void:
	var has := str(update["version"])
	var to := str(update["newest"]["version"])
	lines.append(Ui.heading("Zenith %s is out" % to, Ui.GRAND))
	lines.append(Ui.label(("You have %s." % has if has != "" else "You have Zenith already.") + " Your worlds and settings stay.", Ui.LEAD, Ui.TEXT, true))
	buttons.append_array([_main_button("Update to " + to, _install),
		Ui.button("Keep " + (has if has != "" else "the one I have"), _use.bind(str(update["dir"])), "normal", str(update["dir"]))])


func _say_world(lines: Array, buttons: Array) -> void:
	var save := _last
	var name := Ui.heading(str(save["title"]), Ui.GRAND)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.max_lines_visible = 2
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.append_array([Ui.label("Your last world" if int(save["went_on"]) > 0 else "Your world", Ui.LEAD, Ui.MUTED), name, Ui.label(_when(save), Ui.LEAD, Ui.MUTED)])
	var copied := LastWorld.is_copied(save)
	if copied:
		var says := Ui.label(InPlace.copy_words(app, str(save["path"])), Ui.SMALL, Ui.WARN, true)
		says.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		says.custom_minimum_size.x = CLEAR - 20.0  # before the gears, and beside the picture in the smallest window
		lines.append(says)
	var go := _main_button("Starting…" if app.starting() else "Zenith is running" if app.game.running() else "Play a copy" if copied else "Continue", _go_on.bind(str(save["path"])))
	go.disabled = str(app.game.busy_problem()) != ""
	buttons.append_array([go, Ui.button("All worlds", app.open_page.bind("worlds", {"show": ""}))])


static func _when(save: Dictionary) -> String:
	var whose := "" if str(save["source"]) == "zenith" and not save.get("moved", false) else ", in Factorio's saves"
	var at := int(save["state"]) if InPlace.on else int(save["went_on"])
	if at == 0:
		return "Not played yet" + whose
	return "Played " + Ui.when_text(at).replace("Today", "today").replace("Yesterday", "yesterday") + whose


## The one button to press: large, and the gears answer it.
func _main_button(text: String, action: Callable) -> Button:
	var b := Ui.button(text, action, "go")
	_first = b
	b.custom_minimum_size = Vector2(210, 54)
	b.add_theme_font_size_override("font_size", Ui.HEAD)
	b.mouse_entered.connect(func() -> void: _turn(SLOWLY))
	b.mouse_exited.connect(func() -> void: _turn(0.0))
	return b


## Zenith has just been installed: the gears get going for a moment.
func _cheer() -> void:
	var here := _stage
	here.turn(STARTING)
	await get_tree().create_timer(1.6).timeout
	if here == _stage:
		_turn(0.0)


func _turn(speed: float) -> void:
	if _stage != null:
		_stage.turn(STARTING if app.starting() else WORKING if app.releases.installing() else speed)


# --- installing ----------------------------------------------------------------------------------------------------

## The newest version, asked for first when the list isn't here yet.
func _install() -> void:
	if (app.releases.newest() as Dictionary).is_empty():
		_looking = true
		_refresh_stage()
		var done := busy("Checking for updates")
		var why := str(await app.releases.refresh(true))
		done.call()
		_looking = false
		_refresh_soon()
		if why != "":
			app.toast(why, "bad")
			return
		if (app.releases.newest() as Dictionary).is_empty():
			app.toast("There is no download for this system yet.", "warn")
			return
	app.releases.install(app.releases.newest())


func _use(dir: String) -> void:
	var why := str(app.installs.add_folder(dir))
	if why != "":
		app.toast(why, "bad")


func _look_again() -> void:
	var done := busy("Looking for Factorio")
	var why := str(await app.factorio.look_again())
	done.call()
	if why != "":
		app.toast(why, "warn")


func _add_folder() -> void:
	(load("res://scripts/pages/versions.gd") as GDScript).call("pick", self, "Choose the folder Zenith is in", "", _use)


func _on_job(job: RefCounted) -> void:
	job.connect("progress", func(j: RefCounted) -> void:
		if j == app.releases.job:  # and not an add-on's
			_show_progress())


## For the download of the version being installed; null when there is none to stop.
func _cancel_button() -> Button:
	var job: RefCounted = app.releases.job
	if job == null:
		return null
	var b := Ui.button("Cancel", job.call.bind("cancel"), "normal", "What is here already is kept for the next time")
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## Is this download's bar on this page?
func shows(job: RefCounted) -> bool:
	return job == app.releases.job and _bar != null and is_instance_valid(_bar)


## How far the install is: a bar while it is downloaded, the gear while it is unpacked.
func _progress(words: String) -> Control:
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 14)
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar_words = Ui.label("", Ui.LEAD)
	var gear := Gear.new(30.0)
	gear.turn()
	_show_progress()
	return Ui.column([Ui.row([gear, _bar_words], 10), _bar, Ui.label(words, Ui.BODY, Ui.MUTED, true)], 10)


func _show_progress() -> void:
	if _bar == null or not is_instance_valid(_bar):
		return
	var step := str(app.releases.step)
	var job: RefCounted = app.releases.job
	var loading: bool = job != null and int(job.get("size")) > 0
	_bar.visible = loading
	_bar_words.text = step
	if not loading:
		return
	var got := int(job.get("got"))
	var size := int(job.get("size"))
	var speed := float(job.get("speed"))
	_bar.value = float(got) / float(size)
	if str(job.get("state")) == "checking":
		_bar_words.text = "Checking the download"
		return
	_bar_words.text = "%d %%, %s of %s" % [got * 100 / size, Ui.size_text(got), Ui.size_text(size)] + (", %s" % time_left((size - got) / speed) if speed > 0.0 else "")


static func time_left(seconds: float) -> String:
	if seconds < 60.0:
		return "less than a minute left"
	var minutes := int(ceilf(seconds / 60.0))
	return "about a minute left" if minutes == 1 else "about %d minutes left" % minutes


# --- other worlds and ways to start --------------------------------------------------------------------------------

func _refresh_worlds() -> void:
	Ui.clear(_worlds)
	var next := _next()
	var ready := next in ["continue", "new", "running"]
	_more.visible = ready
	var why := str(app.game.busy_problem())
	_of_factorio.text = "Play one of yours in 3D" if _in_place else "Play a copy of one of yours"
	for card: PanelContainer in _more.get_children():
		card.visible = card.get_meta("when") in ["", "first" if next == "new" else "later"]
		if card.get_meta("starts"):
			Ui.card_off(card, why)
	if next != "continue" or _others.is_empty():
		return
	var row := Ui.row([], 14)
	for save: Dictionary in _others.slice(0, OTHERS):
		var path := str(save["path"])
		var words := _words(str(save["title"]), _when(save) + (". Plays a copy" if LastWorld.is_copied(save) else ""))
		var card := _card(Ui.row([Ui.tile("worlds", "chip"), _picture_frame(save, Vector2(72, 52)), words], 14), app.game.play_save.bind(path), ("Play a copy of " if LastWorld.is_copied(save) else "Play ") + str(save["title"]))
		(_pictures[path] as Array)[2] = card.get_child(0).get_child(0)
		_show_picture(path)
		Ui.card_off(card, why)
		row.add_child(card)
	_worlds.add_child(row)


## Before the first world, the buttons over them say New world and Factorio saves already.
func _build_more() -> void:
	for c: Array in [["New world", "Pick a name, a preset and a seed", "new", app.open_page.bind("worlds", {"do": "new"}), "later", true],
			["Factorio saves", "Play a copy of one of yours", "worlds", app.open_page.bind("worlds", {"show": "factorio"}), "later", false],
			["Connect to address", "A world on a server set up for Zenith", "join", app.open_page.bind("worlds", {"do": "join"}), "", true],
			["Model packs", "Choose what everything looks like", "packs", app.open_page.bind("packs"), "first", false],
			["Guide", "How to play, and with friends", "guide", app.open_page.bind("guide"), "first", false]]:
		var card := _card(Ui.row([Ui.tile(str(c[2]), "chip"), _words(str(c[0]), str(c[1]))], 14), c[3], str(c[0]))
		if str(c[0]) == "Factorio saves":
			_of_factorio = card.find_children("*", "Label", true, false)[1]
		card.set_meta("when", c[4])
		card.set_meta("starts", c[5])
		_more.add_child(card)


func _words(title: String, under: String) -> Control:
	var t := Ui.heading(title, Ui.LEAD)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.max_lines_visible = 2
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var both := Ui.column([t, Ui.label(under, Ui.SMALL, Ui.MUTED, true)], 0)
	both.alignment = BoxContainer.ALIGNMENT_CENTER  # as the icon is, beside a card with a longer name
	return both


func _card(content: Control, action: Callable, name: String) -> PanelContainer:
	var card := Ui.card_button(content, action, name)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Motion.lift(card, card.get_child(-1))
	return card


func _picture_frame(save: Dictionary, side: Vector2) -> Control:
	var path := str(save["path"])
	var p := TextureRect.new()
	p.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	p.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	p.custom_minimum_size = side
	var frame := Ui.panel("picture", p)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pictures[path] = [p, frame, null, str(save.get("picture", path))]
	_show_picture(path)
	return frame


func _on_preview(of: String) -> void:
	for path: String in _pictures:
		if _pictures[path][3] == of:
			_show_picture(path)


## A world's picture has come, or there is none (worlds of Zenith's own server have none).
func _show_picture(path: String) -> void:
	var at: Array = _pictures[path]
	var picture := at[0] as TextureRect
	var fresh := picture.texture == null
	picture.texture = app.saves.preview(at[3]) if at[3] != "" else null
	(at[1] as Control).visible = picture.texture != null
	if at[2] != null:
		(at[2] as Control).visible = picture.texture == null
	if fresh and picture.texture != null:
		Motion.appear(at[1], Vector2(12, 0))


func _on_ended(code: int) -> void:
	_crashed = code != 0 and code != app.game.NO_CODE
	if _crashed:
		app.toast("Zenith closed unexpectedly.", "warn")


# --- news ----------------------------------------------------------------------------------------------------------

func _all_news() -> Button:
	var b := Ui.button("All news", app.open_page.bind("news"), "dark", "Opens the News page")
	b.add_theme_font_size_override("font_size", Ui.SMALL)
	return b


func _refresh_news() -> void:
	Ui.clear(_news)
	if app.news == null:
		return
	var items: Array = app.news.items()
	var title := Ui.section("News")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_news.add_child(Ui.row([title, _all_news()], 14))
	if items.is_empty():
		_news.add_child(Ui.label("No news on this computer yet.", Ui.BODY, Ui.MUTED, true))
		return
	var row := Ui.row([], 14)
	_news.add_child(row)
	for item: Dictionary in items.slice(0, 3):
		var kind: Array = {"release": ["Release", "versions"], "video": ["Video", "play"]}.get(str(item.get("kind", "")), ["News", "news"])
		var words := _words(str(item.get("title", "")), str(kind[0]) + (", " + Ui.when_text(int(item["published"])) if int(item.get("published", 0)) > 0 else ""))
		row.add_child(_card(Ui.row([Ui.tile(str(kind[1]), "chip"), words], 14), app.open_page.bind("news", {"id": str(item.get("id", ""))}), str(item.get("title", ""))))
