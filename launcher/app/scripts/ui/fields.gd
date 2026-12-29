extends RefCounted
## The rows a list of settings is made of, for the Settings page and an add-on's settings: the words on the left, Reset
## and the control on the right. An entry says what the setting is:
##   label, help, type:
##     "toggle"
##     "choice" / "preset"  options: [[name, value, the first Zenith that has it (optional)], ...]
##     "slider"             min, max, step, show ("%d chunks" or "percent"), zero and top (words for the ends),
##                          float (keeps its decimals), raw (the page rounds), text_width, typed (its number is a
##                          field, for up to that much), costly (its number is red above that)
##     "text"               empty (the hint), address (asks `accept`), raw (kept with its spaces)
##   words: other names for it that a search finds
## A page makes one of these, gives it what it does with a change, and calls a row's `set` with what the files say.

const Ui := preload("res://scripts/ui/ui.gd")
const Content := preload("res://scripts/core/content.gd")

const CONTROL_WIDTH := 230

## The player changed a setting: (entry, value).
var apply: Callable
## Reset was pressed: (entry).
var reset: Callable
## What the setting is now: (entry) -> Variant.
var value_of: Callable
## Optional. (entry, text) -> bool: false puts the text back.
var accept := Callable()
## Optional. (entry, number, kept: it is the value in the files, not one being dragged) -> String, instead of value_text().
var words := Callable()
## Optional. (entry) -> float: how far a slider goes now, instead of max.
var top := Callable()
## Optional. (entry, number): a slider is being dragged and is there now; `apply` follows when it is let go.
var dragged := Callable()
## Optional. () -> String: the Zenith in use, for options newer than it.
var version := Callable()
## The controls are being set from the files, not by the player.
var filling := false


## A number as Zenith keeps it: JSON has only floats, and Zenith compares some of these with whole numbers.
static func typed(entry: Dictionary, value: Variant) -> Variant:
	return int(value) if value is float and not bool(entry.get("float", false)) else value


## Whether two values are the same; GDScript has no == between a text and a number, which a file may hold.
static func same(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return is_equal_approx(float(a), float(b))
	return typeof(a) == typeof(b) and a == b


## {entry, box: the row, set: Callable(value, disabled), reset: its button, words: what a search looks in, say: Callable()
## for when the entry's label or help changed}. `made`: the control of a type that isn't one of these, [the control, set].
func row(entry: Dictionary, made: Array = []) -> Dictionary:
	var made_here := made.is_empty()
	var name := Ui.title("")
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var text := Ui.column([name], 0)
	var about: Label = null
	if str(entry.get("help", "")) != "":
		about = Ui.label("", Ui.SMALL, Ui.MUTED, true)
		text.add_child(about)
	var back := Ui.button("Reset", reset.bind(entry), "dark", "Back to the default")
	back.add_theme_font_size_override("font_size", Ui.SMALL)
	if made.is_empty():
		match str(entry["type"]):
			"choice", "preset":
				made = choice(entry)
			"toggle":
				made = _toggle(entry)
			"slider":
				made = _slider(entry)
			_:
				made = _text(entry)
	var control: Control = made[0]
	control.custom_minimum_size.x = CONTROL_WIDTH
	control.size_flags_horizontal = Control.SIZE_SHRINK_END
	for c: Control in [text, back, control]:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var say := func() -> void:
		var label := str(entry["label"])
		name.text = label
		if about != null:
			about.text = str(entry["help"])
		back.accessibility_name = "Reset " + label
		for c: Control in [control] + control.get_children():
			if c is BaseButton or c is LineEdit or c is Slider:
				c.accessibility_name = "%s, %s" % [(c as Button).text, label] if not made_here and c is Button else label
				c.accessibility_description = str(entry.get("help", ""))
	say.call()
	return {"entry": entry, "box": Ui.panel("card", Ui.row([text, back, control], 12)), "set": made[1], "reset": back, "say": say,
		"words": _said(entry).to_lower()}


## Everything a search looks in: the words shown, the choices, and `words`, other names for the setting.
static func _said(entry: Dictionary) -> String:
	var out := PackedStringArray([str(entry["label"]), str(entry.get("help", "")), str(entry.get("words", ""))])
	for o: Array in entry.get("options", []):
		out.append(str(o[0]))
	return " ".join(out)


## Whether every word of a search is somewhere in `text` (small letters).
static func has_words(text: String, search: String) -> bool:
	return Array(search.to_lower().split(" ", false)).all(func(w: String) -> bool: return text.contains(w))


## Whether an option ([name, value, the first Zenith that has it]) is too new for this Zenith. Without one: no.
static func too_new(option: Array, zenith: String) -> bool:
	return option.size() > 2 and zenith != "" and Content.compare_versions(zenith, str(option[2])) < 0


func choice(entry: Dictionary) -> Array:
	var o := OptionButton.new()
	o.fit_to_longest_item = false
	o.clip_text = true
	var options: Array = entry["options"]
	for i in options.size():
		o.add_item(str(options[i][0]))
		o.set_item_metadata(i, typed(entry, options[i][1]))
	o.item_selected.connect(func(i: int) -> void: apply.call(entry, o.get_item_metadata(i)))
	var set_value := func(value: Variant, off: bool) -> void:
		while o.item_count > options.size():
			o.remove_item(o.item_count - 1)
		var zenith := str(version.call()) if version.is_valid() else ""
		for i in options.size():
			var early := too_new(options[i], zenith)
			o.set_item_text(i, str(options[i][0]) + (" (from %s)" % options[i][2] if early else ""))
			o.set_item_disabled(i, early)
		var at := -1
		for i in o.item_count:
			if same(o.get_item_metadata(i), value):
				at = i
		if at < 0:  # chosen in Zenith, which has more to choose from
			at = o.item_count
			var names: Dictionary = entry.get("names", {})
			var known := str(names[value]) if names.has(value) else str(value) + " (set in Zenith)"
			if entry.has("other"):
				known = str(entry["other"]) % value
			o.add_item("Custom" if str(entry["type"]) == "preset" else known)
			o.set_item_metadata(at, value)
		o.select(at)
		o.disabled = off
	return [o, set_value]


func _toggle(entry: Dictionary) -> Array:
	var b := CheckButton.new()
	b.toggled.connect(func(on: bool) -> void: apply.call(entry, on))
	var set_value := func(value: Variant, off: bool) -> void:
		b.set_pressed_no_signal(bool(value))
		b.disabled = off
	return [b, set_value]


func _slider(entry: Dictionary) -> Array:
	var s := HSlider.new()
	s.min_value = float(entry["min"])
	s.max_value = float(entry.get("max", entry["min"]))
	s.step = float(entry["step"])
	s.scrollable = false  # the wheel scrolls the page
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var typing := [false]
	var text: Control = _typed(entry, typing) if entry.has("typed") else Ui.label("", Ui.SMALL)
	text.custom_minimum_size.x = float(entry.get("text_width", 92 if entry.has("typed") else 74))
	if text is Label:
		(text as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if entry.has("text_width"):  # words the launcher doesn't know: never wider than that
		(text as Label).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var said := func(v: float, kept: bool) -> String:
		return str(words.call(entry, v, kept)) if words.is_valid() else value_text(entry, v)
	var drag := [false]
	var keep := func() -> void:
		if bool(entry.get("raw", false)):
			apply.call(entry, s.value)
		else:
			apply.call(entry, snappedf(s.value, float(entry["step"])) if bool(entry.get("float", false)) else roundi(s.value))
	s.drag_started.connect(func() -> void: drag[0] = true)
	s.drag_ended.connect(func(moved: bool) -> void:
		drag[0] = false
		if moved:
			keep.call())
	var show := func(v: float, kept: bool) -> void:
		text.set("text", str(said.call(v, kept)))
		if entry.has("costly"):
			text.add_theme_color_override("font_color", Ui.BAD if v > float(entry["costly"]) else Ui.TEXT)
	s.value_changed.connect(func(v: float) -> void:
		show.call(v, false)
		if filling:
			return
		if not bool(drag[0]):
			keep.call()
		elif dragged.is_valid():
			dragged.call(entry, v))
	var set_value := func(value: Variant, off: bool) -> void:
		s.max_value = maxf(float(top.call(entry)) if top.is_valid() else float(entry["max"]), float(value))  # Zenith lets some go further
		s.set_value_no_signal(float(value))
		if off:
			typing[0] = false
		if not bool(typing[0]):
			show.call(float(value), true)
		if text is LineEdit:
			(text as LineEdit).editable = not off
		s.editable = not off
		s.modulate.a = 0.5 if off else 1.0
	return [Ui.row([s, text]), set_value]


## A slider's number as a field, for what goes further than its slider: the first number in it counts. Escape, or no number
## in it, puts the old one back.
func _typed(entry: Dictionary, typing: Array) -> LineEdit:
	var e := LineEdit.new()
	e.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	e.select_all_on_focus = true
	e.add_theme_font_size_override("font_size", Ui.SMALL)
	var number := RegEx.create_from_string("-?[0-9]+([.][0-9]+)?")
	var thousands := RegEx.create_from_string("(?<=[0-9])[, \\x{00A0}\\x{202F}'](?=[0-9]{3}(?![0-9]))")  # 1,024 and 1 024
	var done := func(keep: bool) -> void:
		if not bool(typing[0]):
			return
		typing[0] = false
		var m := number.search(thousands.sub(e.text, "", true))
		if keep and m != null:
			var least := float(entry["min"])
			var v := least + snappedf(m.get_string().to_float() - least, float(entry["step"]))
			v = clampf(v, least, maxf(float(entry["typed"]), float(entry["max"])))
			apply.call(entry, v if bool(entry.get("float", false)) else roundi(v))
		var now := float(value_of.call(entry))
		e.text = str(words.call(entry, now, true)) if words.is_valid() else value_text(entry, now)
	e.text_changed.connect(func(_t: String) -> void: typing[0] = true)
	e.text_submitted.connect(func(_t: String) -> void: done.call(true))
	e.focus_exited.connect(func() -> void: done.call(true))
	e.gui_input.connect(func(event: InputEvent) -> void:
		if bool(typing[0]) and event.is_action_pressed("ui_cancel"):
			done.call(false)
			e.accept_event())
	return e


static func value_text(entry: Dictionary, v: float) -> String:
	if entry.has("zero") and v <= 0.0:
		return str(entry["zero"])
	if entry.has("top") and v >= float(entry["max"]):
		return str(entry["top"])
	if str(entry["show"]) == "percent":
		return "%d%%" % roundi(v * 100.0)
	return str(entry["show"]) % (v if str(entry["show"]).contains(".") else float(roundi(v)))


func _text(entry: Dictionary) -> Array:
	var e := LineEdit.new()
	e.placeholder_text = str(entry.get("empty", ""))
	var keep := func() -> void:
		var value := e.text if bool(entry.get("raw", false)) else e.text.strip_edges()
		if accept.is_valid() and not bool(accept.call(entry, value)):
			e.text = str(value_of.call(entry))
			return
		apply.call(entry, value)
	var typing := [false]  # else leaving a field that was only looked at would put back what it showed
	e.text_changed.connect(func(_t: String) -> void: typing[0] = true)
	e.text_submitted.connect(func(_t: String) -> void:
		typing[0] = false
		keep.call())
	e.focus_exited.connect(func() -> void:
		if bool(typing[0]):
			typing[0] = false
			keep.call())
	var set_value := func(value: Variant, off: bool) -> void:
		if off:
			typing[0] = false
		if not bool(typing[0]) and e.text != str(value):
			e.text = str(value)
		e.editable = not off
	return [e, set_value]
