extends "res://scripts/ui/page.gd"
## Report a bug: what happened, the logs that go with it, and GitHub's form filled in. The launcher sends nothing, but the text is
## in the form's address, so GitHub has it once the form opens; the page says so (SENT). The tabs beside the report show the
## logs themselves (report_logs.gd).

const BugReport := preload("res://scripts/core/bug_report.gd")
const Logs := preload("res://scripts/pages/report_logs.gd")

const ABOUT_REPORT := "You see all of it here, before GitHub does."
const SENT := "When you press the button below, GitHub's form opens with the text above already in it, %s. So GitHub gets that at once. The zip goes there only when you drag it into the form, and others can read the report once you press Submit."
const WITH_SYSTEM := "and with the versions, system, processor, memory and graphics card"
const WITHOUT_SYSTEM := "but nothing about the versions and this computer"
const NO_ADDONS := "none"
const ABOUT_LOGS := "The zip's copy: private things left out."
const COUNTS_GAP := 7
const HIGH_WITH_LINES := 180
const BOXES_HIGH := [84.0, 58.0, 58.0]  # what happened, what was expected, how
const BOXES_LOW := [56.0, 40.0, 40.0]  # in a low window: the lines under them stay in sight

var _tabs: HBoxContainer
var _report: VBoxContainer
var _logs: Logs
var _kinds := PackedStringArray()  # what the tabs after the first show
var _added := PackedStringArray()  # lines of logs put under "What happened"
var _top: VBoxContainer
var _what: TextEdit
var _expected: TextEdit
var _how: TextEdit
var _version: LineEdit
var _addons: LineEdit
var _version_row: Control
var _sent: Label
var _files: VBoxContainer
var _ticks := {}  # name -> its CheckBox
var _own := {}  # name -> whether the player wants it: what they ticked or unticked, whatever kind of bug it is
var _about: OptionButton  # the kinds of bugs, BugReport.ABOUT
var _why: Label  # why these are ticked
var _save: Button
var _after: VBoxContainer
var _scroll: ScrollContainer
var _form: Control
var _filled := {}  # what the launcher wrote in the version and add-on fields


func build() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	subtitle = ABOUT_REPORT
	_logs = Logs.new()
	_logs.app = app
	_logs.visible = false
	_logs.wanted.connect(_take_lines)
	_logs.counted.connect(_show_count)
	_tabs = Ui.row([], 4)
	_tab("The report", "", ButtonGroup.new())
	Ui.strip(_tabs)
	add_child(_tabs)
	_report = Ui.column([], 8)
	_report.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_report)
	add_child(_logs)
	_logs.build()
	var made := Ui.page_list(14)
	_scroll = made[0]
	_scroll.follow_focus = true
	var col: VBoxContainer = made[1]
	_report.add_child(_scroll)
	_top = Ui.column([], 8)
	col.add_child(_top)
	_what = _box("For example: the train at the north station is drawn beside the track", BOXES_HIGH[0])
	_expected = _box("For example: the train on its track", BOXES_HIGH[1])
	_how = _box("For example: load the save, walk to the station, wait for the train", BOXES_HIGH[2])
	_version_row = _line("Zenith version", _add_line("_version"))
	_about = OptionButton.new()
	_about.accessibility_name = "What kind of bug it is"
	_about.tooltip_text = "Ticks the logs that help with it, further down"
	_about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_about.add_item("Choose one")
	for a: Array in BugReport.ABOUT:
		_about.add_item(str(a[1]))
	_about.item_selected.connect(func(_i: int) -> void: _fill_files())
	_form = Ui.panel("frame", Ui.column([
		_line("What kind of bug", _about),
		_field("What happened", _what), _field("What you expected", _expected), _field("How to make it happen, if you know", _how),
		_version_row, _line("Add-ons that are on", _add_line("_addons")),
	], 12))
	_addons.tooltip_text = "Empty it to leave the add-ons out of the report"
	col.add_child(_form)
	_scroll.resized.connect(_fit_boxes)
	_files = Ui.column([], 6)
	_sent = Ui.label("", Ui.BODY, Ui.TEXT, true)
	_why = Ui.label("", Ui.BODY, Ui.TEXT, true)
	col.add_child(Ui.panel("frame", Ui.column([
		Ui.heading("Files that go with it", Ui.LEAD),
		Ui.label("They are put in one zip on this computer. Your user name, your folder, this computer's name, passwords, and the internet addresses of players and servers are taken out of the copies. Player names in the game stay in. Untick what you don't want to send.", Ui.BODY, Ui.MUTED, true),
		_why, _files, _sent], 10)))
	_save = Ui.button("Save the logs and open GitHub", _make, "go", "Writes the zip, then opens GitHub's form in your browser. GitHub gets the report's text with that, the zip only when you add it")
	var copy := Ui.button("Copy the text", _copy, "normal", "To paste it somewhere else")
	_after = Ui.column([], 8)
	col.add_child(_after)
	_report.add_child(Ui.row([_save, copy, Ui.spacer()]))  # under the list, so that it is in sight in the smallest window too


# --- the report and the logs ---------------------------------------------------------------------------------------

func _tab(text: String, tip: String, group: ButtonGroup) -> void:
	var b := Ui.button(text, _open_tab.bind(_tabs.get_child_count()), "normal", tip)
	b.theme_type_variation = "Nav"
	b.toggle_mode = true
	b.button_group = group
	b.button_pressed = _tabs.get_child_count() == 0
	_tabs.add_child(b)


## 0 is the report, the others are the kinds of logs. `file`: one of files(), by its name.
func _open_tab(i: int, file := "", to_problem := false) -> void:
	(_tabs.get_child(i) as Button).button_pressed = true  # and with it the others not
	_report.visible = i == 0
	_logs.visible = i > 0
	subtitle = ABOUT_REPORT if i == 0 else ABOUT_LOGS
	if file != "":
		_logs.open_file(file)
	elif i > 0:
		_logs.open(_kinds[i - 1], 0, to_problem)


func _look(file: Dictionary) -> void:
	_open_tab(maxi(1, _kinds.find("system" if str(file["path"]) == "" else str(file["name"]).get_slice("/", 0)) + 1), str(file["name"]))


## The number of errors and warnings in a kind's last run, on its tab.
func _show_count(kind: String, errors: int, warnings: int) -> void:
	var b := _tabs.get_child(_kinds.find(kind) + 1) as Button
	for old in b.get_children():
		b.remove_child(old)
		old.queue_free()
	b.custom_minimum_size.x = 0
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var marks := Ui.row([], 4)
	var words := PackedStringArray()
	for m: Array in [[errors, Ui.BAD, "error"], [warnings, Ui.WARN, "warning"]]:
		if int(m[0]) > 0:
			marks.add_child(Ui.count(int(m[0]), m[1]))
			words.append("%d %s%s" % [m[0], m[2], "" if int(m[0]) == 1 else "s"])
	b.tooltip_text = str(b.get_meta("about")) + (": " + " and ".join(words) + " in the last run" if not words.is_empty() else "")
	b.accessibility_name = b.text + (", " + ", ".join(words) if not words.is_empty() else "")
	if words.is_empty():
		marks.free()
		return
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(marks)
	var side := b.get_theme_stylebox("normal").get_margin(SIDE_RIGHT)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.x = b.get_minimum_size().x + COUNTS_GAP + marks.get_combined_minimum_size().x
	marks.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	marks.offset_left -= side
	marks.offset_right -= side


## Lines the player chose in a log: under what they wrote.
func _take_lines(words: String) -> void:
	_added.append(words)
	var own := _what.text.strip_edges(false, true)
	_what.text = own + ("\n\n" if own != "" else "") + words + "\n"
	_what.custom_minimum_size.y = HIGH_WITH_LINES


func header_actions() -> Array[Control]:
	return [Ui.button("Safe start", func() -> void: app.game.safe_start(), "normal", "Starts Zenith without add-ons and model packs. If the problem is gone, one of them causes it"),
		Ui.button("Look for known problems first", _look_for_known, "normal", "Searches Zenith's issues on GitHub in your browser, with the first line of what you wrote")]


func _look_for_known() -> void:
	OS.shell_open(BugReport.search_url(str(app.bug_report.call("redact", _what.text.strip_edges().get_slice("\n", 0)))))


func _copy() -> void:
	var text := str(app.bug_report.call("redact", app.bug_report.call("report_text", _details(), "")))
	if text == "":
		app.toast("The private parts couldn't be taken out of the text, so it isn't copied.", "warn")
		return
	DisplayServer.clipboard_set(text)
	app.toast("The report's text is copied.", "good")


func _box(hint: String, height: int) -> TextEdit:
	var t := TextEdit.new()
	t.placeholder_text = hint
	t.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	t.custom_minimum_size.y = height
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Tab goes to the next field, as in any form.
	t.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_focus_next", true, true) or event.is_action_pressed("ui_focus_prev", true, true):
			var to := t.find_next_valid_focus() if event.is_action_pressed("ui_focus_next", true, true) else t.find_prev_valid_focus()
			if to != null:
				to.grab_focus()
			t.accept_event())
	return t


func _add_line(name_of: String) -> LineEdit:
	var l := LineEdit.new()
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set(name_of, l)
	return l


## The three boxes give up some of their height rather than let the form's last line be cut through at the lower edge.
func _fit_boxes() -> void:
	var boxes: Array = [_what, _expected, _how]
	var others := _form.get_combined_minimum_size().y
	var high := 0.0
	var low := 0.0
	for i in boxes.size():
		others -= (boxes[i] as Control).get_combined_minimum_size().y
		high += float(BOXES_HIGH[i])
		low += float(BOXES_LOW[i])
	var share := clampf((others + high - _scroll.size.y) / (high - low), 0.0, 1.0)
	for i in boxes.size():
		if i > 0 or _added.is_empty():  # with lines from a log it is as high as they need
			(boxes[i] as Control).custom_minimum_size.y = floorf(lerpf(float(BOXES_HIGH[i]), float(BOXES_LOW[i]), share))


func _field(caption: String, field: Control) -> Control:
	return Ui.column([Ui.label(caption, Ui.BODY, Ui.CAPTION), field], 4)


func _line(caption: String, field: Control) -> Control:
	var l := Ui.label(caption, Ui.BODY, Ui.CAPTION)
	l.custom_minimum_size.x = 170
	return Ui.row([l, field])


## args: {"crash": Zenith's exit code} after a crash.
func shown(args: Dictionary = {}) -> void:
	if app.bug_report == null:
		return
	Ui.clear(_top)
	if _kinds.is_empty():
		for k: Dictionary in _logs.kinds():
			_kinds.append(str(k["id"]))
			_tab(str(k["title"]), str(k["about"]), (_tabs.get_child(0) as Button).button_group)
			(_tabs.get_child(-1) as Button).set_meta("about", str(k["about"]))
	# Play's own button for this comes without the code.
	var code := int(args["crash"]) if args.has("crash") else int(app.game.get("last_code")) if app.game != null else 0
	if args.has("crash") or code > 0 or code < -1:
		_open_tab(0)
		_top.add_child(Ui.note("Zenith stopped unexpectedly (code %s). Its log of that run is in the list below. Say what you were doing just before, and save the logs." % code,
			Ui.button("Look at that log", _open_tab.bind(_kinds.find("zenith") + 1, "", true))))
		if _kind() == "":
			_choose("crash")
		if _what.text.strip_edges() == "":
			_what.text = "Zenith closed by itself while I was "
			_what.set_caret_column(_what.text.length())
		_what.grab_focus.call_deferred()
		_scroll.set_deferred("scroll_vertical", 0)
	_top.visible = _top.get_child_count() > 0
	_fill_in(_version, "version", str(app.bug_report.call("zenith_version")))
	var addons: PackedStringArray = app.bug_report.call("addons_on")
	_fill_in(_addons, "addons", ", ".join(addons) if not addons.is_empty() else NO_ADDONS)
	_fill_files()
	_logs.refresh()


## Kept as the player wrote it once they changed it.
func _fill_in(field: LineEdit, key: String, value: String) -> void:
	if field.text == str(_filled.get(key, "")):
		field.text = value
		_filled[key] = value


## The id of the kind of bug that is chosen, "" for none.
func _kind() -> String:
	return str(BugReport.ABOUT[_about.selected - 1][0]) if _about.selected > 0 else ""


func _choose(id: String) -> void:
	for i in BugReport.ABOUT.size():
		if BugReport.ABOUT[i][0] == id:
			_about.select(i + 1)


func _fill_files() -> void:
	Ui.clear(_files)
	_ticks.clear()
	var found: Array = app.bug_report.call("files")
	for f: Dictionary in found:
		var name_of := str(f["name"])
		var tick := CheckBox.new()
		tick.text = str(f["title"])
		tick.tooltip_text = "In the zip as " + name_of
		tick.button_pressed = bool(_own.get(name_of, BugReport.suits(_kind(), name_of, found)))
		_ticks[name_of] = tick
		var amount := Ui.label(Ui.size_text(int(f["size"])), Ui.SMALL, Ui.MUTED)
		var card := Ui.panel("card", Ui.row([tick, Ui.spacer(), amount, Ui.button("Look at it", _look.bind(f), "dark", "Shows the copy as it would be sent, to read and search")]))
		var look := func(on: bool) -> void: card.add_theme_stylebox_override("panel", Ui.box("card" if on else "card_off", 8, 4))
		look.call(tick.button_pressed)
		tick.toggled.connect(func(on: bool) -> void:
			look.call(on)
			_own[name_of] = on
			_say_sent())
		_files.add_child(card)
	_why.text = "Everything is ticked. Choose what kind of bug it is at the top, and only the logs that help with it are." if _kind() == "" \
		else "Everything is ticked for \"%s\"." % _about.text if _kind() == BugReport.OTHER else "Ticked are the logs that help with \"%s\"." % _about.text
	if not _own.is_empty():
		_why.text += " What you ticked or unticked yourself stays that way."
	if found.size() < 2:
		_files.add_child(Ui.label("There are no logs of Zenith yet. They appear once it has been started.", Ui.BODY, Ui.MUTED, true))
	_say_sent()


## What GitHub gets with the form, and the version's field only while the versions go along.
func _say_sent() -> void:
	var with := not _ticks.has(BugReport.SYSTEM) or (_ticks[BugReport.SYSTEM] as CheckBox).button_pressed
	_version_row.visible = with
	_sent.text = SENT % (WITH_SYSTEM if with else WITHOUT_SYSTEM)
	_fit_boxes()


func _details() -> Dictionary:
	var names: Array = []
	for n: String in _ticks:
		if (_ticks[n] as CheckBox).button_pressed:
			names.append(n)
	return {"about": _kind(), "what": _what.text, "expected": _expected.text, "how": _how.text, "version": _version.text, "addons": _addons.text, "files": names}


## What the player wrote, without the lines from logs.
func _own_words() -> String:
	var own := _what.text
	for lines in _added:
		own = own.replace(lines, "")
	return own.strip_edges()


func _make() -> void:
	if _own_words() == "":
		app.toast("Write what happened first: one sentence is enough.", "warn")
		_what.set_caret_line(0)
		_what.set_caret_column(0)
		_what.grab_focus()
		_scroll.scroll_vertical = 0
		return
	_save.disabled = true
	_save.text = "Saving…"
	var details := _details()
	var done := busy("Saving the logs")
	var path := str(await app.bug_report.call("make", details))
	done.call()
	_save.disabled = false
	_save.text = "Save the logs and open GitHub"
	if path == "":
		app.message("The logs weren't saved", str(app.bug_report.get("problem")))
		return
	var issue: Dictionary = app.bug_report.call("issue", details, path.get_file())
	_steps(path, issue)
	OS.shell_open(str(issue["url"]))


func _steps(path: String, issue: Dictionary) -> void:
	Ui.clear(_after)
	var steps := PackedStringArray(["GitHub's form is open in your browser. Sign in there if it asks (an account is free)."])
	if bool(issue["cut"]):
		steps.append("Your text was too long for the link, so it is cut short there. All of it is in the zip; press \"Copy the text\" to paste it in whole.")
	steps.append("Drag %s from its folder into the big text box, and wait until its name shows there." % path.get_file())
	steps.append("Add a screenshot if it helps, read it through once, and press Submit on GitHub. GitHub has the form's text already, but others see the report only after that.")
	var col := Ui.column([Ui.heading("What is left to do", Ui.LEAD)], 8)
	for i in steps.size():
		col.add_child(Ui.label("%d. %s" % [i + 1, steps[i]], Ui.BODY, Ui.TEXT, true))
	var missing: Array = app.bug_report.get("left_out")
	if not missing.is_empty():
		col.add_child(Ui.label("Not in the zip, because the launcher couldn't read them or take the private parts out: %s." % ", ".join(PackedStringArray(missing)), Ui.BODY, Ui.WARN, true))
	var url := str(issue["url"])
	var folder := Ui.button("Show the zip", func() -> void: OS.shell_show_in_file_manager(path), "go")
	col.add_child(Ui.row([folder, Ui.button("Open GitHub again", func() -> void: OS.shell_open(url)), Ui.spacer()]))
	_after.add_child(Ui.panel("frame", col))
	folder.grab_focus.call_deferred()
	await get_tree().process_frame
	_scroll.ensure_control_visible(_after)
