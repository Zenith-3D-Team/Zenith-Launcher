extends VBoxContainer
## The Worlds page's form for a new world: everything Factorio's own map generator has, a picture of the map, and the mods. What
## there is to set comes from Factorio with the chosen mods (core/factorio_run.gd, core/map_options.gd). Zenith makes the world:
## it gets all this in one file (core/game.gd new_world()).

const Ui := preload("res://scripts/ui/ui.gd")
const Waiting := preload("res://scripts/ui/waiting.gd")
const ModSwitches := preload("res://scripts/ui/mod_switches.gd")
const MapOptions := preload("res://scripts/core/map_options.gd")
const ModList := preload("res://scripts/core/mod_list.gd")
const FactorioRun := preload("res://scripts/core/factorio_run.gd")

const MODS := "Mods"
const FILE := "new-world.json"
const SIDE := 248.0  # px the preview is wide
const NAME_WIDE := 128.0
const ACROSS := [512, 1024, 2048, 4096]  # tiles
const SEED_MOST := 4294967295
const ASKS := "Factorio says what there is to set"
const SPOILER := "The preview shows what is out there. Leave it if you want to find out yourself."

signal closed

var app: Control
var run: FactorioRun
var _name: LineEdit
var _seed: LineEdit
var _preset: OptionButton
var _about: Label
var _reset: Button
var _tabs := {}  # its name -> its button
var _tab := "Resources"
var _scroll: ScrollContainer
var _list: VBoxContainer
var _wait: Waiting
var _halt: Button
var _why: Label
var _create: Button
var _picture: TextureRect
var _over: Label  # on the picture
var _show_it: Button
var _planet: OptionButton
var _zoom: OptionButton
var _switches: ModSwitches
var _mode: OptionButton

var mods := {}  # core/mod_list.gd read()
var on := {}
var options := {}  # core/map_options.gd read(); {} until it is known
var settings := {}
var exchange := ""
var _base := {}  # what the preset has
var _chosen := "default"
var _for := "-"  # the mods the options are of
var _wrong := ""  # why there are none
var _loading := 0
var _waits := ""  # what for
var _pictured := ""  # what the picture shows, as _state() says it
var _drawing := false
var _checked := ""  # an exchange string Factorio has taken
var _busy := false  # the world is being made


func _init(a: Control) -> void:
	app = a
	run = app.get("factorio_run")
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_name = _field("Name", "New world")
	_seed = _field("Seed", "Random")
	_seed.text = _any_seed()
	_seed.text_changed.connect(func(_t: String) -> void: _touched())
	var dice := Ui.button("Random", func() -> void:
		_seed.text = _any_seed()
		_touched(), "normal", "Another seed, and with it another map")
	_preset = OptionButton.new()
	_preset.accessibility_name = "Preset"
	_preset.fit_to_longest_item = false
	_preset.clip_text = true
	_preset.custom_minimum_size.x = 170
	_preset.item_selected.connect(func(i: int) -> void: choose_preset(str(_preset.get_item_metadata(i))))
	add_child(Ui.row([Ui.label("Name"), _name, Ui.label("Preset"), _preset, Ui.label("Seed"), _seed, dice], 10))
	_about = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	add_child(_about)

	var group := ButtonGroup.new()
	var strip := Ui.row([], 4)
	for t: String in MapOptions.TABS + [MODS]:
		var b := Ui.button(t, open_tab.bind(t))
		b.theme_type_variation = "Nav"
		b.toggle_mode = true
		b.button_group = group
		_tabs[t] = b
		strip.add_child(b)
	Ui.strip(strip)
	_reset = Ui.button("Reset", func() -> void: choose_preset(_chosen), "dark", "Everything back to what the preset has")
	add_child(Ui.row([strip, Ui.spacer(), _reset]))

	var parts := Ui.scroll_list(6)
	_scroll = parts[0]
	_list = parts[1]
	_wait = Waiting.new()
	_halt = Ui.button("Cancel", func() -> void: run.stop())
	_halt.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var middle := Ui.column([_wait, _halt], 12)
	middle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := Ui.panel("deep", _scroll)
	left.add_child(middle)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var split := Ui.row([left, _build_preview()], 14)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)

	_why = Ui.label("", Ui.SMALL, Ui.BAD, true)
	_why.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_create = Ui.button("Create and play", create, "go")
	add_child(Ui.row([_why, Ui.button("Back", close), _create], 10))
	_mode = OptionButton.new()
	_mode.accessibility_name = "Mods"
	for t: String in ["As in my Factorio", "None (Factorio and Space Age only)", "My own choice"]:
		_mode.add_item(t)
	_mode.item_selected.connect(_on_mode)
	_switches = ModSwitches.new([_mode, Ui.label("The world keeps these mods. Your list in Factorio stays as it is.", Ui.SMALL, Ui.MUTED, true)])
	_switches.changed.connect(func() -> void:
		on = _switches.on
		_mode.select(2)
		_touched())
	app.game.changed.connect(_say)
	run.preparing.connect(_on_preparing)


func _field(title: String, hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.accessibility_name = title
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e


func _build_preview() -> Control:
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_picture.custom_minimum_size = Vector2(100, 100)
	_picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_over = Ui.label(SPOILER, Ui.SMALL, Ui.MUTED, true)
	_over.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_planet = OptionButton.new()
	_zoom = OptionButton.new()
	for o: Array in [[_planet, "Planet"], [_zoom, "How much of the map the preview shows"]]:
		(o[0] as OptionButton).accessibility_name = o[1]
		(o[0] as OptionButton).tooltip_text = o[1]
		(o[0] as OptionButton).fit_to_longest_item = false
		(o[0] as OptionButton).clip_text = true
		(o[0] as OptionButton).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(o[0] as OptionButton).item_selected.connect(func(_i: int) -> void: _again())
	for tiles: int in ACROSS:
		_zoom.add_item("%d tiles" % tiles)
	_zoom.select(1)
	_show_it = Ui.button("Preview", _on_preview)
	var frame := Ui.panel("deep", _picture)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var all := Ui.column([frame, _over, Ui.row([_planet, _zoom]), _show_it])
	all.size_flags_horizontal = Control.SIZE_SHRINK_END
	all.custom_minimum_size.x = SIDE
	return all


func _notification(what: int) -> void:
	if what != NOTIFICATION_VISIBILITY_CHANGED or not is_inside_tree() or _create == null:
		return
	if not is_visible_in_tree():
		run.stop()
	elif _loading > 0 or _wrong != "":
		return
	elif options.is_empty():  # also when it is put on the page
		start()
	elif _tab != MODS:
		load_options()


func _exit_tree() -> void:
	if _switches != null and _switches.get_parent() == null:
		_switches.queue_free()


func close() -> void:
	run.stop()
	run.tidy()
	closed.emit()


func first_focus() -> Control:
	return _name


# --- what there is -----------------------------------------------------------------------------------------------------

## Reads the mods, then what can be set with them.
func start() -> void:
	_open(_tab)
	_loading += 1
	_show_waiting("Reading your mods")
	mods = await run.mods()
	_loading -= 1
	if not is_inside_tree() or not is_visible_in_tree():
		return
	_mode.select(0)
	_take_mode()
	await load_options()


## Asks Factorio what there is to set, when the mods are others than last time. True when it is known.
func load_options() -> bool:
	var stamp := ModList.stamp(on, mods)
	if stamp == _for and not options.is_empty():
		return true
	var no := _switches.problem()
	_wrong = no
	if no == "":
		_loading += 1
		_show_waiting(ASKS)
		var got: Dictionary = await run.options(on, mods)
		_loading -= 1
		if not is_inside_tree():
			return false
		_wrong = got["why"]
		if _wrong == FactorioRun.STOPPED:
			_wrong = "This was stopped." if is_visible_in_tree() else ""  # else it begins again when the page is back
			_open(_tab)
			return false
		if stamp != ModList.stamp(on, mods):
			return await load_options()
		if _wrong == "":
			_take(got)
			_for = stamp
	_open(_tab)
	return _wrong == ""


func _take(got: Dictionary) -> void:
	var before := _base
	options = got
	var names: Array = got["presets"].map(func(p: Dictionary) -> String: return p["name"])
	if not names.has(_chosen):
		_chosen = "default"
	_base = MapOptions.preset(got, _chosen)
	settings = MapOptions.carried(settings, before, _base) if not before.is_empty() else _base.duplicate(true)
	_preset.clear()
	for p: Dictionary in got["presets"]:
		_preset.add_item(str(p["label"]))
		_preset.set_item_metadata(-1, p["name"])
		if p["name"] == _chosen:
			_preset.select(_preset.item_count - 1)
	var planet := _planet_name()
	_planet.clear()
	for p: Dictionary in got["planets"]:
		_planet.add_item(str(p["label"]))
		_planet.set_item_metadata(-1, p["name"])
		if p["name"] == planet:
			_planet.select(_planet.item_count - 1)
	_planet.disabled = _planet.item_count < 2


func _planet_name() -> String:
	return str(_planet.get_selected_metadata()) if _planet.selected >= 0 else "nauvis"


func choose_preset(name: String) -> void:
	if options.is_empty():
		return
	_chosen = name
	_base = MapOptions.preset(options, name)
	settings = _base.duplicate(true)
	_open(_tab)
	_touched()


func _on_mode(which: int) -> void:
	if which < 2:
		_take_mode()
		_touched()


func _take_mode() -> void:
	var left := {}
	if _mode.selected == 0:
		var made: Array = ModList.fitting(ModList.theirs(run.folders(), mods), mods)
		on = made[0]
		left = made[1]
	else:
		on = ModList.none(mods)
	_switches.fill(mods, on)
	if not left.is_empty():
		var first := str(left.keys()[0])
		_switches.say("Left off, because %s can't run: %s.%s" % ["it" if left.size() == 1 else "they", ModList.names(left.keys(), mods), " %s %s." % [ModList.title(first, mods), left[first]]])


# --- the tabs ----------------------------------------------------------------------------------------------------------

func open_tab(tab: String) -> void:
	_open(tab)
	if tab != MODS and _loading == 0:
		load_options()


func _open(tab: String) -> void:
	if tab != _tab:
		_scroll.scroll_vertical = 0
	_tab = tab
	(_tabs[tab] as Button).button_pressed = true
	if _switches.get_parent() != null:
		_list.remove_child(_switches)
	Ui.clear(_list)
	if _loading == 0 or tab == MODS:
		_wait.stop()
	else:
		_wait.start(_waits)
	_scroll.visible = tab == MODS or _loading == 0
	if tab == MODS:
		_list.add_child(_switches)
	elif _wrong != "":
		_list.add_child(Ui.note(_wrong))
		_list.add_child(Ui.row([Ui.button("Mods", open_tab.bind(MODS)), Ui.button("Go on without mods", func() -> void:
			_mode.select(1)
			_take_mode()
			_touched()
			load_options()), Ui.button("Try again", load_options)]))
	elif not options.is_empty():
		_fill(tab)
	_say()


## Mods on another drive are copied first; "" when that is over.
func _on_preparing(words: String) -> void:
	if _drawing:
		_say()
		if words != "":
			_over.text = words
	elif _loading > 0:
		_show_waiting(words if words != "" else ASKS)


func _show_waiting(words: String) -> void:
	_waits = words
	if _tab != MODS:
		_wait.start(words)
	_scroll.visible = _tab == MODS
	_say()


func _fill(tab: String) -> void:
	if exchange != "":
		_list.add_child(Ui.note("The map exchange string stands for everything but the name, the seed and the mods.", Ui.button("Take it out", func() -> void:
			exchange = ""
			if _seed.text == "":
				_seed.text = _any_seed()
			_open(_tab)
			_touched())))
		if tab != "Advanced":
			return
	if exchange == "":
		var had := {}
		if tab == "Terrain":
			_map_type()
		if tab == "Enemy":
			_controls("enemy")
		if tab in ["Resources", "Terrain"]:
			_entries(tab, "", had)
			_controls("resource" if tab == "Resources" else "terrain")
		if tab == "Terrain":
			_controls("cliff")
		for e: Array in MapOptions.ENTRIES:
			if e[0] == tab and not had.has(e[1]):
				_entries(tab, str(e[1]), had)
	if tab == "Advanced":
		_exchange()


func _map_type() -> void:
	var o := OptionButton.new()
	for t: Dictionary in options["types"]:
		o.add_item(str(t["label"]))
		o.set_item_metadata(-1, t["name"])
		if str(MapOptions.value(settings, MapOptions.MAP_TYPE, "")) == t["name"]:
			o.select(o.item_count - 1)
	o.item_selected.connect(func(i: int) -> void: _put(MapOptions.MAP_TYPE, o.get_item_metadata(i)))
	_row("Map type", "How land and water lie on Nauvis.", o)


func _entries(tab: String, section: String, had: Dictionary) -> void:
	had[section] = true
	var some: Array = MapOptions.ENTRIES.filter(func(e: Array) -> bool: return e[0] == tab and e[1] == section)
	if section != "" and not some.is_empty():
		_list.add_child(Ui.section(section))
	for e: Array in some:
		var path := str(e[3])
		var now: Variant = MapOptions.value(settings, path)
		match str(e[4]):
			"check":
				var b := CheckButton.new()
				b.set_pressed_no_signal(now is bool and bool(now))
				b.toggled.connect(func(to: bool) -> void: _put(path, to))
				_row(str(e[2]), str(e[5]), b)
			"steps":
				_row(str(e[2]), str(e[5]), _steps(path, str(e[2]), false, false))
			_:
				var s := SpinBox.new()
				s.min_value = e[6]
				s.max_value = e[7]
				s.step = e[8]
				s.suffix = e[10]
				s.allow_greater = true  # a preset or a mod may go further
				s.allow_lesser = true
				s.custom_minimum_size.x = 150
				s.set_value_no_signal(MapOptions.shown(e, now))
				s.value_changed.connect(func(v: float) -> void:
					var kept := clampf(v, e[6], e[7])
					s.set_value_no_signal(kept)  # what the world gets is what is shown
					_put(path, MapOptions.meant(e, kept)))
				s.get_line_edit().accessibility_name = "%s, %s" % [section, e[2]] if section != "" else str(e[2])
				_row(str(e[2]), str(e[5]), s)


func _row(title: String, about: String, control: Control) -> void:
	if control is BaseButton:
		control.accessibility_name = title
	control.size_flags_horizontal = Control.SIZE_SHRINK_END
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_list.add_child(Ui.row([Ui.column([Ui.label(title, Ui.BODY, Ui.TEXT, true), Ui.label(about, Ui.SMALL, Ui.MUTED, true)], 0), control], 12))


## The planets' own of one category: a line for each with a slider for every column.
func _controls(category: String) -> void:
	var group: Array = MapOptions.GROUPS[category]
	var titles: Array = group[3]
	var some: Array = options["controls"].filter(func(c: Dictionary) -> bool: return c["category"] == category)
	if some.is_empty():
		return
	if group[1] != "":
		_list.add_child(Ui.section(str(group[1])))
	var places: Array = options["planets"].map(func(p: Dictionary) -> Array: return [p["name"], p["label"]]) + [["", "Other places"]]
	var several := {}
	for c: Dictionary in some:
		several[c["planet"]] = true
	for place: Array in places:
		var here := some.filter(func(c: Dictionary) -> bool: return c["planet"] == place[0])
		if here.is_empty():
			continue
		var grid := GridContainer.new()
		grid.columns = 1 + titles.size()
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 4)
		grid.add_child(Ui.heading(str(place[1]) if several.size() > 1 else "", Ui.BODY))
		for t: String in titles:
			grid.add_child(Ui.label(t, Ui.SMALL, Ui.MUTED))
		for c: Dictionary in here:
			var title := Ui.label(str(c["label"]), Ui.BODY, Ui.TEXT, true)
			title.size_flags_horizontal = Control.SIZE_FILL
			title.custom_minimum_size.x = NAME_WIDE
			grid.add_child(title)
			for i in titles.size():
				var part := str(group[2][i])
				if part == "richness" and not c["richness"]:
					grid.add_child(Control.new())
					continue
				grid.add_child(_steps(MapOptions.CONTROLS + str(c["name"]) + "/" + part, "%s, %s" % [c["label"], titles[i]], category == "terrain" and part == "frequency", part == "size" and c["none"]))
		_list.add_child(grid)


## A slider over Factorio's steps. `over`: it shows the scale, 1 / how often, as Factorio does for terrain.
func _steps(path: String, title: String, over: bool, none: bool) -> Control:
	var turned := func(v: float) -> float: return 1.0 / v if over and v > 0.0 else v
	var now: float = turned.call(float(str(MapOptions.value(settings, path, 1.0))))
	var s := HSlider.new()
	s.min_value = 0 if none else 1
	s.max_value = MapOptions.STEPS.size() - 1
	s.step = 1
	s.scrollable = false
	s.set_value_no_signal(MapOptions.step_of(now))
	s.accessibility_name = title
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.x = 48
	var words := Ui.label(MapOptions.percent(now), Ui.SMALL)
	words.custom_minimum_size.x = 38
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(v: float) -> void:
		var step: float = MapOptions.STEPS[int(v)]
		words.text = MapOptions.percent(step)
		_put(path, turned.call(step)))
	var out := Ui.row([s, words], 4)
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.custom_minimum_size.x = 180 if path == "gen/starting_area" else 0
	return out


func _exchange() -> void:
	_list.add_child(Ui.section("Map exchange string"))
	var e := _field("Map exchange string", ">>>...<<<")
	e.text = exchange
	var use := func() -> void:
		var clean := MapOptions.exchange(e.text)
		if clean == "":
			app.toast("That isn't a map exchange string. One begins with >>> and ends with <<<.", "warn")
			return
		exchange = clean
		_seed.text = ""
		_open(_tab)
		_touched()
	e.text_submitted.connect(func(_t: String) -> void: use.call())
	_list.add_child(Ui.row([e, Ui.button("Use it", use)]))
	_list.add_child(Ui.label("Factorio's own map generator gives one to share a map. It has the settings and the seed; a seed you write above counts instead. Factorio can't tell what is in it without its window, nor make one here.", Ui.SMALL, Ui.MUTED, true))


# --- changes -----------------------------------------------------------------------------------------------------------

func _put(path: String, to: Variant) -> void:
	MapOptions.put(settings, path, to)
	_touched()


func _touched() -> void:
	_say()


static func _any_seed() -> String:
	return str(randi())


## Everything the preview depends on, as text.
func _state() -> String:
	return "|".join([exchange if exchange != "" else JSON.stringify(settings["gen"]) if not settings.is_empty() else "", _seed.text.strip_edges(), _planet_name(), ACROSS[_zoom.selected], ModList.stamp(on, mods)])


func seed_problem() -> String:
	var text := _seed.text.strip_edges()
	return "A seed is a whole number from 0 to %d." % SEED_MOST if text != "" and (not RegEx.create_from_string("^\\d{1,10}$").search(text) or int(text) > SEED_MOST) else ""


## The words and buttons that go with what is chosen now.
func _say() -> void:
	if _create == null or not is_inside_tree():
		return
	var count := MapOptions.changed(settings, _base).size() if not settings.is_empty() and exchange == "" else 0
	_reset.disabled = count == 0
	_reset.text = "Reset %d" % count if count > 0 else "Reset"
	_preset.disabled = options.is_empty() or exchange != ""
	_about.text = ""
	for p: Dictionary in options.get("presets", []):
		if p["name"] == _chosen:
			_about.text = "The exchange string's settings." if exchange != "" else str(p["about"])
	var running: bool = app.game.running()
	_halt.visible = _loading > 0 and _tab != MODS and not mods.is_empty()
	var no := _switches.problem()
	if no == "" and not settings.is_empty() and exchange == "":
		no = MapOptions.problem(settings)
	if no == "":
		no = seed_problem()
	_why.text = app.game.RUNNING if running else no
	_create.disabled = running or no != "" or _loading > 0 or _busy
	_show_it.disabled = (running or no != "" or _loading > 0 or _busy) and not _drawing
	_show_it.text = "Cancel" if _drawing else "Preview" if _pictured == "" else "Preview again"
	if _drawing:
		_over.text = "Factorio draws the map."
	elif _loading > 0 and _tab == MODS:  # the mods stay in sight meanwhile
		_over.text = _waits
	elif _pictured != "":
		var old := _pictured != _state()
		_over.text = "Outdated: something was changed since." if old else "This is the map you get."
		_picture.modulate.a = 0.4 if old else 1.0
	else:
		_over.text = SPOILER
	_over.add_theme_color_override("font_color", Ui.WARN if _pictured != "" and _pictured != _state() and not _drawing else Ui.MUTED)


# --- the preview -------------------------------------------------------------------------------------------------------

func _on_preview() -> void:
	if _drawing:
		run.stop()
	else:
		preview()


## Another planet or another part of the map: a picture that is there is made again.
func _again() -> void:
	if _pictured != "" and not _show_it.disabled and not _drawing:
		preview()
	else:
		_say()


func _seeded() -> void:
	if _seed.text.strip_edges() == "" and exchange == "":
		_seed.text = _any_seed()


## True when the picture is there.
func preview(size := 0) -> bool:
	if not await load_options():
		return false
	_seeded()
	var state := _state()
	_drawing = true
	_say()
	var got: Dictionary = await run.preview(settings, exchange, _seed.text.strip_edges(), _planet_name(), size if size > 0 else int(ACROSS[_zoom.selected]), on, mods)
	_drawing = false
	if not is_inside_tree():
		return false
	if got["why"] == "":
		_checked = exchange
		if size == 0:
			var image: Image = got["image"]
			image.generate_mipmaps()
			_picture.texture = ImageTexture.create_from_image(image)
			_pictured = state
	elif got["why"] != FactorioRun.STOPPED:
		app.toast(_exchange_words(got["why"]), "bad")
	_say()
	return got["why"] == ""


func _exchange_words(why: String) -> String:
	return "Factorio doesn't take this map exchange string. It may be cut short, or need other mods." + (" " + why if why.begins_with("Factorio says") else "") if exchange != "" and exchange != _checked else why


# --- the world ---------------------------------------------------------------------------------------------------------

func create() -> void:
	if _busy:
		return
	var world := _name.text if _name.text.strip_edges() != "" else _name.placeholder_text
	var no: String = app.game.new_world_problem(world, "default", _seed.text)
	if no != "":
		_why.text = no
		return
	_busy = true
	_say()
	run.stop()  # a picture that is still being made
	var ready := await load_options()
	if ready and exchange != "" and exchange != _checked:
		ready = await preview(ACROSS[0])  # Zenith would only find out in the middle of a start
	_busy = false
	if not is_inside_tree():
		return
	_say()
	if not ready:
		return
	_seeded()
	var file := run.dir().path_join(FILE)
	if not MapOptions.write(file, world_file()):
		app.toast("The launcher couldn't write in its own folder %s. Is the disk full?" % run.dir(), "bad")
		return
	if app.game.new_world(world, "default", _seed.text, file):
		close()


## What Zenith gets (client/scripts/menu/world_mods.gd new_world()).
func world_file() -> Dictionary:
	var with := {}
	for name: String in on:
		if name != ModList.BASE and name != ModList.BRIDGE:
			with[name] = true
	return {"settings": settings, "exchange": exchange, "mods": with}
