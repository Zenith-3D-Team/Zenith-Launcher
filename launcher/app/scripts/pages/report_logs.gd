extends VBoxContainer
## The logs on the page "Report a bug": one kind (bug_report.gd kinds()), its runs, and what is in one. Shown is the copy that would
## go into the zip, never the file as it is. Files are read, and looked through, on a thread of their own.

const Ui := preload("res://scripts/ui/ui.gd")
const Installs := preload("res://scripts/core/installs.gd")
const LogText := preload("res://scripts/core/log_text.gd")
const LogView := preload("res://scripts/ui/log_view.gd")
const Motion := preload("res://scripts/ui/motion.gd")

signal wanted(words: String)  # these go into the report
signal counted(kind: String, errors: int, warnings: int)  # in its last run

const RUNS := ["Last run", "The run before", "Two runs before"]
const LOOK := 1.0  # seconds between two looks at whether the game wrote more
const COST := 6.0  # reading takes at most one part in so many of the time
const TYPING := 0.2  # seconds without a letter, then it is searched
const MOST_LINES := 40  # that go into the report at once; the zip has them all
const MOST_LETTERS := 300  # of each

const NONE := {
	"zenith": "There is no log of Zenith yet. It is there once Zenith has been started.",
	"server": "There is no log of Factorio's server yet. It is there once you have played a world on this computer.",
	"factorio": "There is no log of your own Factorio, or Factorio wasn't found on this computer.",
	"launcher": "This launcher has written nothing yet.",
}
const EMPTY := "Nothing is written in this log yet."
const LOCKED := "This log can't be opened: another program keeps it to itself, or you may not read it. Close that program and try again."

var app: Control

var _kinds: Array = []
var _kind := ""
var _run := 0
var _log: LogText = null
var _there := false  # and in sight: until then the view still holds the log before it
var _shown: Array = [PackedInt32Array(), PackedInt32Array()]
var _opened := {}  # folds that are open, by their first line
var _hits: PackedInt32Array = []
var _counts := {}  # path -> [size, errors, warnings]
var _asked := 0  # the newest log asked for
var _turn := 0  # the newest look through it
var _counting := 0
var _seen := 0  # its size when it was read
var _of: Array = ["", 0]  # the open log's name in the zip, and when its run began
var _reading := false
var _looked := 0  # the last look through it that is over
var _following := true
var _next_look := 0  # msec

var _runs: HBoxContainer
var _said := ""  # what _runs was made from
var _problem: Label
var _problem_buttons: Array[Button] = []
var _all: Button
var _only: Button
var _find: LineEdit
var _found: Label
var _find_buttons: Array[Button] = []
var _view: LogView
var _none: Control
var _none_text: Label
var _again: Button
var _add: Button
var _copy: Button
var _folder: Button
var _fold: CheckBox
var _follow: CheckBox
var _typing: Timer


func build() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_runs = Ui.row([], 4)
	_problem = Ui.label("", Ui.SMALL, Ui.MUTED)
	_problem_buttons = [_step_button("Up", _next_problem.bind(true), "The error before (Shift+F8)"), _step_button("Down", _next_problem.bind(false), "The next error (F8)")]
	add_child(Ui.row([_runs, Ui.spacer(), _problem, _problem_buttons[0], _problem_buttons[1]], 6))

	var group := ButtonGroup.new()
	_all = _filter("All", group)
	_only = _filter("Errors and warnings", group)
	_all.button_pressed = true
	var filters := Ui.row([_all, _only], 4)
	Ui.strip(filters)
	_find = LineEdit.new()
	_find.placeholder_text = "Search this log"
	_find.accessibility_name = "Search this log"
	_find.tooltip_text = "Ctrl+F. Enter goes to the next line with it, Shift+Enter to the one before"
	_find.clear_button_enabled = true
	_find.keep_editing_on_text_submit = true
	_find.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_typing = Timer.new()
	_typing.one_shot = true
	_typing.timeout.connect(_search)
	add_child(_typing)
	_find.text_changed.connect(func(_t: String) -> void: _typing.start(TYPING))
	_find.text_submitted.connect(func(_t: String) -> void: _step(Input.is_key_pressed(KEY_SHIFT)))
	_found = Ui.label("", Ui.SMALL, Ui.MUTED)
	_find_buttons = [_step_button("Up", _step.bind(true), "The line before with it (Shift+F3)"), _step_button("Down", _step.bind(false), "The next line with it (F3)")]
	add_child(Ui.row([filters, _find, _found, _find_buttons[0], _find_buttons[1]], 6))

	_view = LogView.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.moved.connect(func() -> void: _set_following(_view.at_end()))
	_view.picked.connect(_say_chosen)
	_view.fold_pressed.connect(func(fold: int) -> void:
		if not _opened.erase(fold):
			_opened[fold] = true
		_refill())
	_none_text = Ui.empty("")
	_again = Ui.button("Try again", func() -> void: open(_kind, _run))
	_again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var none := Ui.column([_none_text, _again], 10)
	none.alignment = BoxContainer.ALIGNMENT_CENTER
	_none = Ui.panel("deep", none)
	_none.set_anchors_preset(Control.PRESET_FULL_RECT)
	var both := Control.new()
	both.size_flags_vertical = Control.SIZE_EXPAND_FILL
	both.custom_minimum_size.y = 120
	both.add_child(_view)
	both.add_child(_none)
	add_child(both)

	_add = Ui.button("Add to the report", _add_lines, "normal")
	_copy = Ui.button("Copy", _copy_lines, "normal", "Ctrl+C")
	_folder = Ui.button("Open the folder", func() -> void: OS.shell_show_in_file_manager(str(_file()["path"])), "dark", "Shows the file itself, with nothing taken out of it")
	_fold = _switch("Fold repeats", "Lines, and blocks of them, that differ only in their numbers are shown once, with how often they came")
	_fold.button_pressed = true
	_fold.toggled.connect(func(_on: bool) -> void:
		_opened.clear()
		_sift())
	_follow = _switch("Follow along", "Stays at the end while more is written. Scrolling up stops it")
	_follow.toggled.connect(func(on: bool) -> void:
		_following = on
		if on:
			_view.to_end()
			_look())
	add_child(Ui.row([_add, _copy, _folder, Ui.spacer(), _fold, _follow], 6))
	var timer := Timer.new()
	timer.wait_time = LOOK
	timer.autostart = true
	timer.timeout.connect(_look)
	add_child(timer)


func _step_button(way: String, action: Callable, tip: String) -> Button:
	var b := Ui.button("", action, "dark", tip)
	b.accessibility_name = tip
	b.icon = get_theme_icon("up" if way == "Up" else "down", "SpinBox")
	return b


func _filter(text: String, group: ButtonGroup) -> Button:
	var b := Ui.button(text, _sift)
	b.theme_type_variation = "Nav"
	b.add_theme_font_size_override("font_size", Ui.BODY)
	b.toggle_mode = true
	b.button_group = group
	return b


func _switch(text: String, tip: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.tooltip_text = tip
	return c


# --- which log -----------------------------------------------------------------------------------------------------

## The kinds as the tabs show them: what the player looks for most is first.
func kinds() -> Array:
	var out: Array = app.bug_report.call("kinds")
	out.push_back(out.pop_front())
	return out


## The page is there again: what is new since, with what was open left as it is.
func refresh() -> void:
	_kinds = kinds()
	if _kind != "":
		var at := _place()
		if at < 0:
			open(_kind)
			return
		_stand(at)
	_count()


## Which of the runs is the open one, also after its log got another name because a new run began; -1 when it is gone.
func _place() -> int:
	var runs: Array = _kind_now()["runs"]
	for by_name: bool in [true, false]:
		for i in runs.size():
			if int(runs[i]["from"]) == int(_of[1]) and (str(runs[i]["name"]) == str(_of[0]) if by_name else str(runs[i]["state"]) != "missing"):
				return i
	return -1


func _stand(at: int) -> void:
	_run = at
	_fill_runs()
	_say_all()


func open(kind: String, run := 0, to_problem := false) -> void:
	_kinds = kinds()
	_kind = kind
	_run = clampi(run, 0, maxi(0, (_kind_now().get("runs", []) as Array).size() - 1))
	_opened.clear()
	_set_following(true)
	_fill_runs()
	var mine := _asked + 1
	await _load(false)
	if mine != _asked:
		return
	if to_problem and _log != null and not _problems().is_empty():
		_next_problem(true)
	_count()


## The log called `file` in the zip.
func open_file(file: String) -> void:
	for k: Dictionary in kinds():
		var runs: Array = k["runs"]
		for i in runs.size():
			if str(runs[i]["name"]) == file:
				open(str(k["id"]), i)
				return


func _kind_now() -> Dictionary:
	for k: Dictionary in _kinds:
		if str(k["id"]) == _kind:
			return k
	return {}


func _file() -> Dictionary:
	var runs: Array = _kind_now().get("runs", [])
	return runs[_run] if _run < runs.size() else {"name": "", "path": "", "size": 0, "state": "missing"}


func _fill_runs() -> void:
	var texts := PackedStringArray()
	for r: Dictionary in _kind_now().get("runs", []):
		texts.append(_when(r, texts.size()))
	var say := _kind + "|" + "|".join(texts)
	if say != _said:
		_said = say
		Ui.clear(_runs)
		if _kind == "system":
			_runs.add_child(Ui.label("What this computer and the versions are", Ui.BODY, Ui.MUTED))
		else:
			var group := ButtonGroup.new()
			for i in texts.size():
				var b := _filter(texts[i], group)
				b.pressed.disconnect(_sift)
				b.pressed.connect(func() -> void: open(_kind, i))
				b.tooltip_text = RUNS[i]
				_runs.add_child(b)
	for i in _runs.get_child_count():
		if _runs.get_child(i) is Button:
			(_runs.get_child(i) as Button).set_pressed_no_signal(i == _run)


## The day and time a run began, else until when it was.
func _when(run: Dictionary, i: int) -> String:
	var when := Ui.when_text(int(run["from"]), true)
	if when == "" and int(run["to"]) > 0:
		when = ("until %s" if i == 0 else "Before %s") % Ui.when_text(int(run["to"]), true)
	return RUNS[i] if when == "" else RUNS[i] + ", " + when if i == 0 else when


## Reads the file. `more`: it is the same one, grown.
func _load(more: bool) -> void:
	_asked += 1
	var mine := _asked
	var file := _file()
	_seen = int(file["size"])
	_of = [str(file["name"]), int(file["from"])]
	if not more:
		_log = null
		_there = false
		_add.disabled = true
		_copy.disabled = true
		_shown = [PackedInt32Array(), PackedInt32Array()]
		_hits = []  # what was in sight stays until the new one is there
	if str(file["state"]) != "":
		_reading = false
		_say_none(LOCKED if str(file["state"]) == "locked" else EMPTY if str(file["state"]) == "empty" else str(NONE.get(_kind, EMPTY)), str(file["state"]) == "locked")
		_say_all()
		return
	_reading = true
	var began := Time.get_ticks_msec()
	if not more:
		get_tree().create_timer(0.3).timeout.connect(func() -> void:
			if mine == _asked and _reading:
				_say_none("Reading…", false)
				_say_all())
	var log: LogText = await Installs.on_worker(_read.bind(app.bug_report, file))
	if mine != _asked:
		return
	_reading = false
	_next_look = Time.get_ticks_msec() + roundi((Time.get_ticks_msec() - began) * COST)
	if log.lines.is_empty():
		_say_none(LOCKED, true)
		_say_all()
		return
	_log = log
	_note(file, log)
	await _refill(true)


static func _read(report: Object, file: Dictionary) -> LogText:
	var log := LogText.new()
	var text: Variant = report.call("text_of", file)
	log.read(str(text) if text is String else "")  # none at all: it can't be read or cleaned, and isn't sent
	return log


## Another filter: at the end it stays there, but a chosen line stays where it is, with what is around it.
func _sift() -> void:
	_refill(_view.here() < 0, true)


## Looks through the log again: another filter, other words, a fold opened or closed, or more of it. `end`: and stays at
## its end when it follows along; `chosen`: else the chosen line stays where it is, not the first in sight.
func _refill(end := false, chosen := false) -> void:
	_turn += 1
	var mine := _turn
	if _log == null:
		_looked = mine
		return
	var words := _find.text.strip_edges()
	var got: Array = await Installs.on_worker(_look_through.bind(_log, _only.button_pressed, _fold.button_pressed, _opened.duplicate(), words))
	if mine != _turn or _log == null:
		if mine == _turn:
			_looked = mine
		return
	_shown = got[0]
	_hits = got[1]
	_view.words = words
	if not _there:
		_view.forget()
	_there = true
	_view.put(_log, _shown, end and _following, chosen)
	if not _view.at_end():
		_set_following(false)
	var none := (_shown[0] as PackedInt32Array).is_empty()
	_view.visible = not none
	_none.visible = none
	if none:
		_say_none("There are no errors or warnings in this log.", false)
	_say_all()
	_looked = mine


func is_busy() -> bool:
	return _reading or _looked != _turn


static func _look_through(log: LogText, problems: bool, fold: bool, opened: Dictionary, words: String) -> Array:
	var shown := log.rows(problems, fold, opened)
	return [shown, log.find(words, shown, problems) if words != "" else PackedInt32Array()]


## Whether more was written, or a new run began. Only while somebody looks.
func _look() -> void:
	var file := _file()
	if _reading or _kind == "" or _run != 0 or str(file["path"]) == "" or not is_visible_in_tree() or Time.get_ticks_msec() < _next_look \
			or get_window().mode == Window.MODE_MINIMIZED and not Motion.windowless:  # without a window it says it is minimised
		return
	var f := FileAccess.open(str(file["path"]), FileAccess.READ)
	var size := f.get_length() if f != null else 0
	if size == _seen:
		return
	_kinds = kinds()
	var at := _place()
	if _log == null or at < 0 or at > 0 and _following or at == 0 and size < _seen:
		open(_kind)
	elif at > 0:  # the one that is being read stays open
		_stand(at)
		_count()
	elif _following:
		_fill_runs()
		_load(true)


# --- how many errors -----------------------------------------------------------------------------------------------

func _note(file: Dictionary, log: LogText) -> void:
	_counts[str(file["path"])] = [int(file["size"]), log.errors.size(), log.warnings.size()]
	if _run == 0:
		counted.emit(_kind, log.errors.size(), log.warnings.size())


## Reads the last run of the other kinds too, one after the other, for the numbers beside their names.
func _count() -> void:
	_counting += 1
	var mine := _counting
	for k: Dictionary in _kinds:
		var file: Dictionary = (k["runs"] as Array)[0]
		var path := str(file["path"])
		if path == "" or str(file["state"]) != "":
			counted.emit(str(k["id"]), 0, 0)
			continue
		if not _counts.has(path) or int(_counts[path][0]) != int(file["size"]):
			var log: LogText = await Installs.on_worker(_read.bind(app.bug_report, file))
			_counts[path] = [int(file["size"]), log.errors.size(), log.warnings.size()]
			if mine != _counting:
				return  # whoever asked again counts on
		counted.emit(str(k["id"]), int(_counts[path][1]), int(_counts[path][2]))


# --- going through it ----------------------------------------------------------------------------------------------

func _search() -> void:
	_typing.stop()
	await _refill()
	if not _hits.is_empty() and not _hits.has(_view.here()):
		_step(false)


## To the next line with the words, or the one before; round at the end.
func _step(back: bool) -> void:
	if not _typing.is_stopped() or _find.text.strip_edges() != _view.words:
		_search()
		return
	if not _hits.is_empty():
		_go_to(_hits[_after(_hits, back)])


func _next_problem(back: bool) -> void:
	var there := _problems()
	if there.is_empty():
		return
	# One that is folded away is the same again: the next that is shown.
	var i := _after(there, back)
	for n in there.size():
		if _view.shows(there[i]):
			_go_to(there[i])
			return
		i = posmod(i + (-1 if back else 1), there.size())


## Errors; the warnings when there are none.
func _problems() -> PackedInt32Array:
	return PackedInt32Array() if not _there else _log.errors if not _log.errors.is_empty() else _log.warnings


func _after(lines: PackedInt32Array, back: bool) -> int:
	var here := _view.here()
	if here < 0:
		return lines.size() - 1 if back else 0
	return posmod(lines.bsearch(here) - 1 if back else lines.bsearch(here, false), lines.size())


func _go_to(line: int) -> void:
	if not _view.shows(line):
		var fold := LogText.fold_of(line, _shown)
		if fold < 0:
			return
		_opened[fold] = true
		var of := _log
		await _refill()
		if of != _log or not _view.shows(line):
			return
	_view.go_to(line)


func _shortcut_input(event: InputEvent) -> void:
	var e := event as InputEventKey
	if e == null or not e.pressed or not is_visible_in_tree() or app.has_method("dialog_open") and app.dialog_open():
		return
	if e.keycode == KEY_F3:
		_step(e.shift_pressed)
	elif e.keycode == KEY_F8:
		_next_problem(e.shift_pressed)
	elif e.keycode == KEY_F and e.is_command_or_control_pressed():
		_find.grab_focus()
		_find.select_all()
	elif e.is_action("ui_copy") and _view.has_focus():
		_copy_lines()
	else:
		return
	get_viewport().set_input_as_handled()


# --- taking something out ------------------------------------------------------------------------------------------

func _add_lines() -> void:
	if not _there:
		return
	var got := _view.chosen_text(MOST_LINES, MOST_LETTERS)
	if int(got[1]) < 0:
		return
	var c := _view.chosen()
	var which := "line %d" % (int(got[1]) + 1) if got[1] == got[2] else "lines %d to %d" % [int(got[1]) + 1, int(got[2]) + 1]
	wanted.emit("From %s, %s:\n```\n%s\n```" % [_file()["name"], which, str(got[0]).replace("```", "'''")])
	app.toast("The first %d of them are in the report. All of them are in the zip." % MOST_LINES if c.y - c.x > MOST_LINES else "They are in the report." if c.y - c.x > 1 else "It is in the report.", "good")


func _copy_lines() -> void:
	if not _there:
		return
	var c := _view.chosen()
	DisplayServer.clipboard_set(str(_view.chosen_text()[0]) if c.y > c.x else _log.text)
	app.toast("The whole log is copied." if c.y <= c.x else "%s copied." % _lines(c.y - c.x), "good")


static func _lines(n: int) -> String:
	return "1 line" if n == 1 else "%d lines" % n


# --- the words round it --------------------------------------------------------------------------------------------

func _say_none(text: String, again: bool) -> void:
	_none_text.text = text
	_again.visible = again
	_none.visible = true
	_view.visible = false


func _set_following(on: bool) -> void:
	_following = on
	_follow.set_pressed_no_signal(on)


func _say_all() -> void:
	var many := _log.errors.size() + _log.warnings.size() if _log != null else 0
	_all.text = "All %d" % _log.lines.size() if _log != null else "All"
	_only.text = "Errors and warnings %d" % many if many > 0 else "Errors and warnings"
	for b: Control in [_all, _only, _find, _copy, _fold]:
		if b is BaseButton:
			(b as BaseButton).disabled = _log == null
	_find.editable = _log != null
	_folder.disabled = str(_file()["path"]) == "" or str(_file()["state"]) == "missing"
	_follow.visible = _run == 0 and _kind != "system" and _log != null
	for b in _find_buttons:
		b.disabled = _hits.is_empty()
	for b in _problem_buttons:
		b.disabled = _problems().is_empty()
	for c: Control in [_problem, _problem_buttons[0], _problem_buttons[1], _fold]:
		c.visible = _kind != "system"
	_say_chosen()


func _say_chosen() -> void:
	var c := _view.chosen() if _there else Vector2i.ZERO
	var some := c.y - c.x
	_add.disabled = some < 1
	_add.text = "Add %s to the report" % _lines(mini(some, MOST_LINES)) if some > 0 else "Add lines to the report"
	_add.tooltip_text = "Puts the first %d of the %d lines you chose under \"What happened\". The zip has all of them" % [MOST_LINES, some] if some > MOST_LINES \
		else "Puts what you chose under \"What happened\"" if some > 0 else "Click a line first. Drag, or Shift+click, for more than one"
	_copy.text = "Copy %s" % _lines(some) if some > 0 else "Copy all"
	var here := _view.here()
	_found.text = "" if _view.words == "" or not _there else "Not found" if _hits.is_empty() else "%d of %d" % [_hits.bsearch(here) + 1, _hits.size()] if _hits.has(here) else "%d found" % _hits.size()
	var there := _problems()
	var what := "error" if _there and not _log.errors.is_empty() else "warning"
	_problem.text = "" if not _there else "No errors or warnings" if there.is_empty() \
		else "%s %d of %d" % [what.capitalize(), there.bsearch(here) + 1, there.size()] if there.has(here) else "%d %s%s" % [there.size(), what, "" if there.size() == 1 else "s"]
	_problem.add_theme_color_override("font_color", Ui.MUTED if there.is_empty() else Ui.BAD if what == "error" else Ui.WARN)
