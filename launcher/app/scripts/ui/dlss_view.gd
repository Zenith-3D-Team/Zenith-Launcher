extends VBoxContainer
## NVIDIA DLSS in one version, in a dialog that the Settings and the Versions page open: get NVIDIA's zip with the browser, find it
## in the system's own window, core/dlss.gd puts the files in, and the player answers Zenith's question about NVIDIA's updater here.

const Dlss := preload("res://scripts/core/dlss.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Picker := preload("res://scripts/ui/picker.gd")
const Ui := preload("res://scripts/ui/ui.gd")

const HOW := "DLSS can raise the frame rate on NVIDIA RTX cards. It needs files of NVIDIA's that don't come with Zenith. You download them from NVIDIA, under NVIDIA's licence, and the launcher puts them in their place."
const FIRST := "1.  Your browser downloads %s from NVIDIA (276 MB)." % Dlss.ZIP
const SECOND := "2.  When the download is done, press Find and choose that zip."
const DONE := "Done: NVIDIA's files are in their place. You can delete the zip now."
## The question Zenith asks (client/scripts/menu/settings_window.gd DLSS_PROMPT_TEXT), in its own words: tests/dlss_test.gd compares them.
const UPDATER := "NVIDIA DLSS uses your NVIDIA graphics driver. When DLSS starts, the driver runs NVIDIA's own updater (nvngx_update.exe), which may connect to NVIDIA's servers to check for DLSS updates. Zenith sends nothing itself and can't turn this off."
const ASK := UPDATER + "\n\nYou can turn it off again here, or in Zenith under Settings, Graphics, Upscaling.\n\nUse DLSS?"
const ON := "DLSS is on."
const AUTOMATIC := "Zenith's Upscaling is on Automatic, which may use DLSS."
const FIRST_START := "NVIDIA's driver gets it ready when Zenith starts. The first time, the loading screen can stand still for up to a minute."
const OFF := "DLSS is off."
const OLDER := "Zenith %s needs only nvngx_dlss.dll. The launcher takes that one out of the zip."
const OTHER := "There is another release of nvngx_dlss.dll than Zenith was tried with. Zenith checks it when you turn DLSS on."
const NO_CARD := "DLSS needs an NVIDIA RTX card, and the launcher runs on another one (%s). If this computer has an RTX card too, go on."
const ADULT := "NVIDIA's licence can only be accepted by an adult. If you aren't one, ask a parent or guardian."
const WHOSE := "NVIDIA and DLSS are trademarks of NVIDIA. Zenith is not made, sponsored or endorsed by NVIDIA."

static var open_outside := func(url: String) -> void: OS.shell_open(url)  # tests: opens nothing
static var pick := Callable()  # tests: (heading, folder, then, filters) in place of the system's window

var app: Object
var install := {}
var working := false
var said := ""  # what came of the last press, and whether it was good
var good := false
var _not_now: Button = null  # while it asks
var _close: Control = null  # the row with the dialog's own Close


## Awaited; opens the dialog for the version `of` and returns when it is closed.
static func open(the_app: Object, of: Dictionary) -> void:
	var view := (load("res://scripts/ui/dlss_view.gd") as GDScript).new() as VBoxContainer
	view.set("app", the_app)
	view.set("install", of)
	var state := await Dlss.state(str(of["dir"]))
	view.call("_fill", state, await Dlss.others(the_app.get("installs").call("list"), str(of["dir"])))
	await the_app.call("ask", "NVIDIA DLSS in Zenith %s" % of["version"], view, "Close", "normal", "")


## In a few words: {text, color, button}. `others`: Dlss.others().
static func short(state: Dictionary, others: Array, on: bool, automatic := false) -> Dictionary:
	if str(state["cant"]) != "":
		return {"text": "This download can't use it", "color": Ui.MUTED, "button": "Why?"}
	if Dlss.whole(state):
		if automatic:
			return {"text": "Automatic may use DLSS", "color": Ui.GOOD, "button": "Change"}
		return {"text": "On", "color": Ui.GOOD, "button": "Change"} if on else {"text": "NVIDIA's files are there, DLSS is off", "color": Ui.MUTED, "button": "Turn on"}
	var out := {"text": "NVIDIA's files are missing", "color": Ui.MUTED, "button": "Get DLSS"}
	if not (state["wrong"] as Array).is_empty():
		out.merge({"text": "%s doesn't fit" % " and ".join(PackedStringArray(state["wrong"])), "color": Ui.WARN}, true)
	elif not others.is_empty():
		out["text"] = "Missing here, Zenith %s has it" % others[0]["version"]
	elif (state["missing"] as Array).size() < (state["needs"] as Array).size():
		out["text"] = "Still missing: " + " and ".join(PackedStringArray(state["missing"]))
	if not Dlss.is_rtx(Dlss.card_name()):
		out["text"] = str(out["text"]) + "; needs an NVIDIA RTX card"
	return out


## The dialog's own Close goes while "Not now" is there. The button that gets the keyboard at first, or null for Close.
func own_buttons(row: Control) -> Control:
	_close = row
	_close.visible = _not_now == null
	return _not_now


func _init() -> void:
	add_theme_constant_override("separation", 10)


func _fill(state: Dictionary, others: Array) -> void:
	Ui.clear(self)
	_not_now = null
	_put_in(state, others)
	if _close != null:
		_close.visible = _not_now == null


func _put_in(state: Dictionary, others: Array) -> void:
	var dir := str(install["dir"])
	if str(state["cant"]) != "":
		_say(str(state["cant"]), Ui.WARN)
		_say(WHOSE, Ui.MUTED, Ui.SMALL)
		return
	var there := Dlss.whole(state)
	if said != "":
		_say(said, Ui.GOOD if good else Ui.BAD)
	var automatic := there and Dlss.by_automatic(app)
	var on := automatic or there and Dlss.is_on(app)
	if there and said == "":
		_say(AUTOMATIC if automatic else ON if on else "NVIDIA's files are there. DLSS is off.", Ui.GOOD if on else Ui.TEXT)
	if there:
		if on:
			_say(FIRST_START)
			if Dlss.hurdle(app) != "":
				_say(Dlss.hurdle(app), Ui.WARN)
			add_child(Ui.row([Ui.button("Turn off DLSS", _switch.bind(false)), Ui.spacer()]))
		else:
			_say(ASK)
			if not Dlss.is_rtx(Dlss.card_name()):
				_say(NO_CARD % Dlss.card_name(), Ui.WARN)
			# (the first one gets the keyboard, so Enter never says yes by itself)
			_not_now = Ui.button("Not now", func() -> void: app.call("close_dialog"))
			add_child(Ui.row([_not_now, Ui.button("Turn on DLSS", _switch.bind(true), "go"), Ui.spacer()]))
		if bool(state["other"]):
			_say(OTHER, Ui.WARN)
	else:
		if said == "":
			_say(HOW)
		if (state["needs"] as Array).size() == 1:
			_say(OLDER % install["version"])
		if not Dlss.is_rtx(Dlss.card_name()):
			_say(NO_CARD % Dlss.card_name(), Ui.WARN)
		if not others.is_empty():
			var from: Dictionary = others[0]
			_step("Zenith %s on this computer has them already." % from["version"],
				Ui.button("Copy them", _work.bind(Dlss.copy.bind(dir, str(from["dir"])), "Done: NVIDIA's files are in their place."), "go"))
		_step(FIRST, Ui.button("Get DLSS", func() -> void: open_outside.call(Dlss.DOWNLOAD), "go" if others.is_empty() else "normal", "%s, in your browser" % Dlss.DOWNLOAD))
		_step(SECOND, Ui.button("Find", _find, "go" if others.is_empty() else "normal", "Opens a window to choose %s" % Dlss.ZIP))
		_step(ADULT, Ui.button("NVIDIA's licence", func() -> void: open_outside.call(Dlss.LICENSE_PAGE), "normal", "%s, in your browser" % Dlss.LICENSE_PAGE))
	if (state["missing"] as Array).size() < (state["needs"] as Array).size():
		add_child(Ui.row([Ui.button("Remove NVIDIA's files", _work.bind(Dlss.remove.bind(dir), "Removed. They are in the recycle bin.", Dlss.off_without.bind(app, dir)), "normal", "Moves them to the recycle bin"), Ui.spacer()]))
	_say(WHOSE, Ui.MUTED, Ui.SMALL)


func _say(text: String, color := Ui.TEXT, size := Ui.BODY) -> void:
	add_child(Ui.label(text, size, color, true))


func _step(text: String, button: Button) -> void:
	var words := Ui.label(text, Ui.BODY, Ui.TEXT, true)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(Ui.row([words, button]))


func _find() -> void:
	var heading := "Choose %s" % Dlss.ZIP
	var filters := PackedStringArray(["*.zip;NVIDIA's zip"])
	var start := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if pick.is_valid():
		pick.call(heading, start, take_zip, filters)
	else:
		Picker.pick(self, heading, start, take_zip, filters)


func take_zip(path: String) -> void:
	_work(Dlss.take.bind(str(install["dir"]), path), DONE)


## Writes the player's answer into Zenith's settings.
func _switch(on: bool) -> void:
	if working:
		return
	working = true
	var why := Dlss.turn_on(app) if on else Dlss.turn_off(app)
	var dir := str(install["dir"])
	var state := await Dlss.state(dir)
	_said(why if why != "" else ON if on else OFF, why == "", state, await Dlss.others(app.get("installs").call("list"), dir))


## Does it on a worker and says what came of it. `after` is awaited when it went well, and gives words to add.
func _work(what: Callable, done: String, after := Callable()) -> void:
	if working:
		return
	working = true
	for b: Button in find_children("*", "Button", true, false):
		b.disabled = true
	if _close != null:
		_close.visible = true  # "Not now" can't be pressed meanwhile
	_run(app, str(install["dir"]), weakref(self), what, done, after)


## The dialog can be closed meanwhile, so this isn't the dialog's own: then a message in the window says what came of it.
static func _run(the_app: Object, dir: String, view: WeakRef, what: Callable, done: String, after := Callable()) -> void:
	var why := Dlss.in_the_way(the_app)
	if why == "":
		var hold := Installs.hold_files()  # nothing in between: from here on nobody else begins
		var stop: Callable = the_app.call("busy", "Checking NVIDIA's files")
		the_app.call("refresh_play")
		Dlss.kept = ""
		why = str(await Installs.on_worker(what))
		if Dlss.kept != "":
			done += " " + Dlss.kept
			why += " " + Dlss.kept if why != "" else ""
		hold = null
		stop.call()
		(the_app.get("installs") as Object).emit_signal("changed")
		if why == "" and after.is_valid():
			done = (done + " " + str(await after.call())).strip_edges()
	var state := await Dlss.state(dir)
	var others := await Dlss.others(the_app.get("installs").call("list"), dir)
	var here := view.get_ref() as Control
	if here == null or not here.is_inside_tree():
		the_app.call("toast", why if why != "" else done, "bad" if why != "" else "good")
	else:
		here.call("_said", why if why != "" else done, why == "", state, others)


func _said(text: String, is_good: bool, state: Dictionary, others: Array) -> void:
	said = text
	good = is_good
	working = false
	_fill(state, others)
	for b: Button in find_children("*", "Button", true, false):  # the pressed one is gone, and the keyboard with it
		b.grab_focus(true)
		break
