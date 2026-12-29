extends VBoxContainer
## One add-on's settings, in the place of the Add-ons page's list (pages/addons.gd makes it when Settings is first
## pressed). What there is to set comes from core/addon_settings.gd, the values from Zenith's settings file; a change is
## kept at once, as on the Settings page.

const AddonSettings := preload("res://scripts/core/addon_settings.gd")
const Fields := preload("res://scripts/ui/fields.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")

const SLICE_USEC := 8000  # of a frame, for making rows

signal closed

var app: Control
var id := ""

var _fields := Fields.new()
var _section := ""
var _rows: Array = []  # as ui/fields.gd row() gives them
var _making := 0  # counts up; a row maker that isn't the last one stops
var _whole := true  # every row is made
var _resetting := false
var _heading: Label
var _reset_all: Button
var _back: Button
var _lock_note: Control
var _about: Label  # what is special about these settings
var _scroll: ScrollContainer
var _list: VBoxContainer
var _known := {}


func _init(a: Control) -> void:
	app = a
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_fields.apply = _apply
	_fields.reset = _reset
	_fields.value_of = _value
	_fields.words = func(entry: Dictionary, v: float, _kept: bool) -> String: return AddonSettings.number_text(entry["def"], v)
	_back = Ui.button("Back", func() -> void: closed.emit())
	_heading = Ui.heading("", Ui.LEAD)
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_all = Ui.button("Reset all", _on_reset_all, "dark", "Every setting of this add-on back to its default; asks first")
	add_child(Ui.row([_back, _heading, _reset_all], 12))
	_lock_note = Ui.note("Zenith is running and keeps its settings to itself meanwhile. Change them in Zenith, or close it first.")
	add_child(_lock_note)
	_about = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	add_child(_about)
	var parts := Ui.page_list(6)
	_scroll = parts[0]
	_scroll.follow_focus = true
	_list = parts[1]
	add_child(_scroll)
	visibility_changed.connect(_on_visible)
	app.get("zenith").connect("changed", func(_s: String, _k: String) -> void: _on_outside())


## `m`: the add-on, as app.addons.list() has it. `known`: its settings (addon_settings.gd of()).
func open(m: Dictionary, known: Dictionary) -> void:
	id = str(m["id"])
	_section = AddonSettings.section(id)
	_heading.text = str(m["name"])
	_known = known
	_scroll.scroll_vertical = 0
	_make()
	_back.grab_focus()


## The same add-on with other settings: Zenith ran meanwhile and wrote them down again.
func renew(known: Dictionary) -> void:
	if known != _known:
		_known = known
		_make()
	else:
		read()


## The rows, a slice of a frame at a time: an add-on can have hundreds.
func _make() -> void:
	_making += 1
	var me := _making
	_whole = false
	_rows = []
	Ui.clear(_list)
	var about := PackedStringArray()
	if not bool(_known["fits"]):
		about.append("These are the settings of version %s of this add-on, not of the one you have. They are right again once Zenith has run with it on." % _known["version"])
	if bool(_known["puts_back"]):
		about.append("This version of the add-on puts an older value back when a setting is at its default as Zenith starts. To reset one, use Zenith's own Add-ons window.")
	_about.text = "\n".join(about)
	_about.visible = not about.is_empty()
	_show_state()
	var section := ""
	var at := Time.get_ticks_usec()
	for def: Dictionary in _known["settings"]:
		if str(def["section"]) != section:
			section = str(def["section"])
			if section != "":
				_list.add_child(Ui.heading(section, Ui.LEAD))
				(_list.get_child(-1) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var row := _fields.row(AddonSettings.entry(def, (_known["in_zenith"] as Array).has(def["id"])))
		_rows.append(row)
		_list.add_child(row["box"])
		_set_row(row)
		if Time.get_ticks_usec() - at > SLICE_USEC:
			await get_tree().process_frame
			if me != _making:
				return
			if not is_visible_in_tree():  # left meanwhile: made again when it is shown
				return
			at = Time.get_ticks_usec()
	if bool(_known["more"]):
		_list.add_child(Ui.label("It has more options in Zenith, on its page under Add-ons.", Ui.SMALL, Ui.MUTED, true))
	_whole = true
	_show_state()


func _on_visible() -> void:
	if not is_visible_in_tree() or id == "":
		return
	if _whole:
		read()
	else:
		_make()


func _on_outside() -> void:
	if is_visible_in_tree() and not _fields.filling and not _resetting:
		read()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		closed.emit()
		get_viewport().set_input_as_handled()


# --- values ----------------------------------------------------------------------------------------------------------

func _value(entry: Dictionary) -> Variant:
	var def: Dictionary = entry["def"]
	var key := str(def["id"])
	return AddonSettings.clean(def, app.zenith.get_value(_section, key)) if app.zenith.has_value(_section, key) else def["default"]


func _apply(entry: Dictionary, value: Variant) -> void:
	var def: Dictionary = entry["def"]
	var to: Variant = AddonSettings.clean(def, value)
	if _fields.filling or _resetting:
		return
	if not Fields.same(to, _value(entry)):
		_fields.filling = true
		var ok: bool = app.zenith.set_value(_section, str(def["id"]), to)
		_fields.filling = false
		if not ok:
			app.toast(ZenithSettings.not_saved(app.zenith), "bad")
	read()


func _reset(entry: Dictionary) -> void:
	if not app.zenith.reset_value(_section, str(entry["def"]["id"])):
		app.toast(ZenithSettings.not_saved(app.zenith), "bad")
	read()


func _on_reset_all() -> void:
	var asked := id
	if not await app.confirm("Reset all settings of %s?" % _heading.text, "Every setting in this list goes back to its default.", "Reset all", "danger") or asked != id:
		return
	_resetting = true
	_show_state()
	var ok := true
	var section := _section
	for def: Dictionary in (_known["settings"] as Array).duplicate():
		if app.zenith.has_value(section, str(def["id"])):
			ok = app.zenith.reset_value(section, str(def["id"]))
			if not ok:
				break
			await get_tree().process_frame  # each one writes the file
	_resetting = false
	if not ok:
		app.toast(ZenithSettings.not_saved(app.zenith), "bad")
	read()


## Every control as the file says.
func read() -> void:
	if _fields.filling:
		return
	for row: Dictionary in _rows:
		_set_row(row)
	_show_state()


func _set_row(row: Dictionary) -> void:
	var entry: Dictionary = row["entry"]
	var value: Variant = _value(entry)
	var off: bool = app.zenith.locked or _resetting or bool(entry["off"])
	_fields.filling = true
	(row["set"] as Callable).call(value, off)
	_fields.filling = false
	(row["reset"] as Button).visible = not Fields.same(value, entry["def"]["default"]) and not off and not bool(_known["puts_back"])


func _show_state() -> void:
	_lock_note.visible = app.zenith.locked
	var changed := _rows.any(func(row: Dictionary) -> bool: return not Fields.same(_value(row["entry"]), row["entry"]["def"]["default"]))
	_reset_all.disabled = app.zenith.locked or _resetting or not changed
	_reset_all.visible = not bool(_known["puts_back"])
