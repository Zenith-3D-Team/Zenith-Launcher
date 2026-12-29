extends VBoxContainer
## Factorio's mods with a switch each, to search through: for a new world and for one there is (core/mod_list.gd). What a mod needs
## goes on with it, what needs it goes off with it, and what can't run says why. Zenith's bridge is always on.

const Ui := preload("res://scripts/ui/ui.gd")
const ModList := preload("res://scripts/core/mod_list.gd")

## The player used a switch.
signal changed

var on := {}  # {name: true}
var mods := {}
var _missing := {}  # {name: what is said of it}: the world has them and the mods folder hasn't
var _rows := {}  # name -> {box, words, switch, about}
var _said: Label
var _find: LineEdit
var _list: VBoxContainer
var _none: Label
var _locked := false


## `more`: controls that come before the search.
func _init(more: Array = []) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c: Control in more:
		add_child(c)
	_find = LineEdit.new()
	_find.placeholder_text = "Search mods"
	_find.accessibility_name = _find.placeholder_text
	_find.clear_button_enabled = true
	_find.text_changed.connect(func(_t: String) -> void: _filter())
	add_child(_find)
	_said = Ui.label("", Ui.SMALL, Ui.CAPTION, true)
	_said.visible = false
	add_child(_said)
	_list = Ui.column([], 4)
	add_child(_list)
	_none = Ui.label("No mod has that in its name.", Ui.BODY, Ui.MUTED)
	_none.visible = false
	add_child(_none)


## `locked`: they can only be looked at.
func fill(all: Dictionary, now: Dictionary, missing := {}, locked := false) -> void:
	mods = all
	on = now.duplicate()
	_missing = missing
	_locked = locked
	_rows.clear()
	Ui.clear(_list)
	for name: String in missing:
		_add(name, name, str(missing[name]))
	_add(ModList.BRIDGE, "Zenith's bridge", "Zenith needs it, so it is always on.")
	var names := all.keys().filter(func(n: String) -> bool: return n != ModList.BASE and not missing.has(n))
	names.sort_custom(func(a: String, b: String) -> bool:
		if all[a]["game"] != all[b]["game"]:
			return all[a]["game"]
		return str(all[a]["title"]).naturalnocasecmp_to(str(all[b]["title"])) < 0)
	for name: String in names:
		var m: Dictionary = all[name]
		_add(name, str(m["title"]), "Version %s%s" % [m["version"], ", by " + str(m["author"]) if str(m["author"]) != "" else ""])
	say("")
	_show()
	_filter()


func _add(name: String, title: String, about: String) -> void:
	var switch := CheckButton.new()
	switch.accessibility_name = title
	switch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	switch.toggled.connect(_turn.bind(name))
	var words := Ui.label("", Ui.SMALL, Ui.MUTED, true)
	var head := Ui.title(title)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var box := Ui.panel("card", Ui.row([Ui.column([head, words], 0), switch], 12))
	_list.add_child(box)
	_rows[name] = {"box": box, "about": about, "words": words, "switch": switch, "find": (title + " " + name).to_lower()}


func _turn(to: bool, name: String) -> void:
	var made: Array = ModList.with(name, on, mods) if to else ModList.without(name, on, mods)
	on = made[0]
	var more: Array = made[1]
	say("" if more.is_empty() else "%s with it: %s." % ["Switched on" if to else "Switched off", ModList.names(more, mods)])
	_show()
	changed.emit()


## A line over the list, "" for none.
func say(text: String) -> void:
	_said.text = text
	_said.visible = text != ""


func _show() -> void:
	var troubles := ModList.troubles(on, mods)
	for name: String in _rows:
		var r: Dictionary = _rows[name]
		var fixed := name == ModList.BRIDGE or _missing.has(name)
		var switch := r["switch"] as CheckButton
		switch.set_pressed_no_signal(fixed or on.has(name))
		var fits: bool = fixed or bool(mods[name]["fits"])
		switch.disabled = fixed or _locked or (not fits and not on.has(name))
		var words := r["words"] as Label
		var bad := troubles.has(name) and not fixed
		words.text = "It %s." % troubles[name] if bad else "%s. For Factorio %s" % [r["about"], mods[name]["for"]] if not fits else str(r["about"])
		words.add_theme_color_override("font_color", Ui.BAD if bad or _missing.has(name) else Ui.MUTED)


func _filter() -> void:
	var words := _find.text.strip_edges().to_lower()
	var any := false
	for name: String in _rows:
		var seen: bool = words == "" or str(_rows[name]["find"]).contains(words)
		(_rows[name]["box"] as Control).visible = seen
		any = any or seen
	_none.visible = not any


## Why this list can't be used, or "".
func problem() -> String:
	var bad := ModList.troubles(on, mods)
	if bad.is_empty():
		return ""
	var first := str(bad.keys()[0])
	return "%s %s.%s" % [ModList.title(first, mods), bad[first], "" if bad.size() == 1 else " %d more mods can't run: the Mods list says why." % (bad.size() - 1)]
