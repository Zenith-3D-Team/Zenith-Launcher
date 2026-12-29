extends VBoxContainer
## The model viewer: every model, item, icon, ground tile and decorative of the installed packs, which pack each is taken
## from, and the player's own choices, as in Zenith's Model packs window. It takes the Model packs page's place
## (pages/packs.gd), which loads this and everything it uses only when it is first opened.
##
## This has the head, the tabs and the list; ui/model_details.gd the picture and the packs' versions of what is picked.

signal closed

const Ui := preload("res://scripts/ui/ui.gd")
const Shelf := preload("res://scripts/ui/shelf.gd")
const Content := preload("res://scripts/core/content.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Pck := preload("res://scripts/core/pck.gd")
const Names := preload("res://scripts/core/model_names.gd")
const Catalog := preload("res://scripts/core/model_catalog.gd")
const Choices := preload("res://scripts/core/model_choices.gd")
const Icons := preload("res://scripts/ui/model_icons.gd")
const Rows := preload("res://scripts/ui/rows.gd")
const Details := preload("res://scripts/ui/model_details.gd")

const TABS := [["models", "Models"], ["items", "Items"], ["icons", "Icons"], ["tiles", "Ground tiles"], ["decor", "Decoratives"]]
const LIST_WIDTH := 246
const SLICE_MS := 6.0  # of a frame, for filling the list

static var _kept: Catalog = null  # what the packs hold, for the next time
static var _kept_for := ""

var app: Control
var pack := ""  # whose things are listed
var tab := "models"
var catalog: Catalog
var choices: Choices
var _all: Array = []
var _listed: Array = []  # the packs' ids and switches the head shows
var _pick: OptionButton
var _facts: Label
var _link: Button
var _shading: CheckBox
var _shading_back: Button
var _tabs: HBoxContainer
var _find: LineEdit
var _list: ItemList
var _no_icon: Texture2D  # until its own comes: so the rows stay where they are
var _cards: Rows
var _empty: Label
var _details: Details
var _said: Label
var _reset: Button
var _locked: Control
var _icons: Icons
var _keys: Array = []  # the list's rows
var _rows := {}  # key -> its row
var _names := {}  # tab|key -> the name shown
var _todo: Array = []  # keys still to add
var _marks_from := -1  # the next row to mark again
var _picking := false
var _reading := false
var _again := false
var _want := {}  # what to pick once the packs are read


func start(a: Control, pack_id: String, args := {}) -> void:
	app = a
	pack = pack_id
	_want = args
	if str(args.get("tab", "")) != "":
		tab = str(args["tab"])
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_make_head()
	_make_body()
	for part: Object in [app.get("packs"), app.get("installs"), app.get("game"), app.get("factorio")]:
		if part != null and part.has_signal("changed"):
			part.connect("changed", read_again)
	_read()


func _make_head() -> void:
	var back := Ui.button("Back", func() -> void: closed.emit(), "dark", "To the list of packs")
	_pick = OptionButton.new()
	_pick.tooltip_text = "The pack whose models are listed"
	_pick.accessibility_name = "Pack"
	_pick.fit_to_longest_item = false
	_pick.custom_minimum_size.x = 170
	_pick.item_selected.connect(func(i: int) -> void: show_pack(str(_pick.get_item_metadata(i))))
	_facts = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	_facts.max_lines_visible = 2
	_facts.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_facts.mouse_filter = Control.MOUSE_FILTER_PASS
	_link = Ui.button("", func() -> void: OS.shell_open(str(_pack_of(pack).get("homepage", ""))), "dark")
	_link.visible = false
	_shading = CheckBox.new()
	_shading.text = "PBR shading"
	_shading.toggled.connect(func(on: bool) -> void: changed(choices.set_pack_pbr(pack, on)))
	_shading_back = Ui.button("Undo", func() -> void: changed(choices.reset_pack_pbr(pack)), "dark", "Shade this pack as its maker set it")
	_reset = Ui.button("Reset choices", _on_reset, "normal", "Every model back to the packs' order, and on again; asks first")
	add_child(Ui.row([back, _pick, _facts, _link, _shading, _shading_back, _reset], 6))
	_locked = Ui.note("Zenith is running. Close it to change models here, or use its own Model packs window.")
	add_child(_locked)
	_locked.visible = false
	_tabs = Shelf.tabs(TABS.map(func(t: Array) -> String: return str(t[1])), func(i: int) -> void: show_tab(str(TABS[i][0])))
	add_child(_tabs)


func _make_body() -> void:
	_find = LineEdit.new()
	_find.placeholder_text = "Search"
	_find.accessibility_name = "Search this pack"
	_find.clear_button_enabled = true
	_find.text_changed.connect(func(_t: String) -> void: _fill())
	_list = ItemList.new()
	_list.select_mode = ItemList.SELECT_MULTI
	_list.accessibility_name = "What is in this pack"
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.fixed_icon_size = Vector2i(26, 26)
	_no_icon = ImageTexture.create_from_image(Image.create_empty(26, 26, false, Image.FORMAT_RGBA8))
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.auto_height = false
	_list.tooltip_text = "Click to see one; hold Ctrl or Shift for several"
	_list.multi_selected.connect(func(_i: int, _on: bool) -> void:
		if not _picking:  # Shift picks many, one signal each
			_picking = true
			_on_picked.call_deferred())
	_cards = Rows.new(_list)
	_empty = Ui.label("Reading the packs\u2026", Ui.BODY, Ui.MUTED, true)
	var left := Ui.column([_find, _empty, _list], 6)
	left.custom_minimum_size.x = LIST_WIDTH
	left.size_flags_horizontal = Control.SIZE_FILL
	_details = Details.new()
	_details.start(self)
	var body := Ui.row([left, _details], 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	_said = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	_said.max_lines_visible = 2
	_said.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_said)
	_icons = Icons.new()
	_icons.came.connect(_on_icon)
	add_child(_icons)
	set_process(false)


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


# --- reading ----------------------------------------------------------------------------------------------------------

func read_again() -> void:
	_read.call_deferred()


## Reads the packs on a worker when something of theirs changed, then the player's choices.
func _read() -> void:
	if not is_inside_tree() or app.get("packs") == null:
		return
	if _reading:
		_again = true
		return
	_reading = true
	_all = app.get("packs").list()
	var installs: Object = app.get("installs")
	var dir := str((installs.call("current") as Dictionary).get("dir", "")) if installs != null else ""
	var factorio: Object = app.get("factorio")
	var data := str(factorio.call("data_dir")) if factorio != null else ""
	var all := _all.duplicate(true)
	var done: Callable = app.call("busy", "Reading the packs") if app.has_method("busy") else func() -> void: pass
	var stamp := str(await Content.off_thread(app, func() -> Variant: return _stamp(all, dir, data)))
	if _kept == null or stamp != _kept_for:
		var got: Catalog = await Content.off_thread(app, func() -> Variant: return _build(all, dir, data))
		_kept = got
		_kept_for = stamp
	done.call()
	var same := is_same(catalog, _kept) and _listed == _all.map(func(p: Dictionary) -> Array: return [p["id"], p["on"]])
	_listed = _all.map(func(p: Dictionary) -> Array: return [p["id"], p["on"]])
	catalog = _kept
	_icons.catalog = catalog
	choices = Choices.new(app, catalog)
	choices.reload(_all)
	_reading = false
	if _again:
		_again = false
		_read.call_deferred()
	if same:  # what is picked stays
		changed("")
	else:
		if _want.is_empty() and picked().size() == 1:
			_want = {"key": picked()[0]}
		_show_packs()


static func _build(all: Array, dir: String, data: String) -> Catalog:
	var c := Catalog.new()
	c.build(all, dir, data)
	c.factorio.name_of("models", "x")  # reads the names here rather than in the list
	return c


## What the packs' contents depend on. On a worker: a folder's files are all looked at.
static func _stamp(all: Array, dir: String, data: String) -> String:
	var out := PackedStringArray([dir, data])
	var pck := Pck.find(dir) if dir != "" else ""
	for p: Dictionary in all:
		out.append(Catalog.stamp(p, pck))
	return "\n".join(out)


func _pack_of(id: String) -> Dictionary:
	for p: Dictionary in _all:
		if str(p["id"]) == id:
			return p
	return {}


func is_locked() -> bool:
	return bool(app.get("zenith").get("locked"))


# --- showing ----------------------------------------------------------------------------------------------------------

func _show_packs() -> void:
	if _all.is_empty():
		closed.emit()
		return
	if _pack_of(pack).is_empty():
		pack = str(_all[0]["id"])
	_pick.clear()
	for used: bool in [true, false]:
		var group := _all.filter(func(p: Dictionary) -> bool: return Packs.in_use(p) == used)
		if not group.is_empty():
			_pick.add_separator("Selected" if used else "Available")
		for p: Dictionary in group:
			_pick.add_item(str(p["name"]))
			_pick.set_item_metadata(_pick.item_count - 1, str(p["id"]))
			if str(p["id"]) == pack:
				_pick.select(_pick.item_count - 1)
	show_pack(pack)


func show_pack(id: String) -> void:
	pack = id
	if catalog == null:
		return
	if catalog.names_on(pack, tab).is_empty():  # a pack of ground textures opens on those
		for t: Array in TABS:
			if not catalog.names_on(pack, str(t[0])).is_empty():
				tab = str(t[0])
				break
	_show_head()
	_details.clear()
	_fill()


func show_tab(id: String) -> void:
	tab = id
	if catalog == null:
		return
	_details.clear()
	_show_head()
	_fill()


func _show_head() -> void:
	var p := _pack_of(pack)
	var bits := PackedStringArray()
	for bit: String in ["by " + str(p["author"]) if str(p["author"]) != "" else "", str(p["licence"])]:
		if bit != "":
			bits.append(bit)
	_facts.text = " \u00b7 ".join(bits)
	_facts.tooltip_text = _facts.text
	var link := str(p.get("homepage", ""))
	_link.visible = link != ""
	_link.text = Packs.link_name(link)
	_link.tooltip_text = link
	var state := choices.pack_pbr(pack)
	_shading.visible = pack != Catalog.FACTORIO
	_shading.text = "PBR (mixed)" if state == "mixed" else "PBR shading"
	_shading.set_pressed_no_signal(state == "on" or (state == "mixed" and bool(choices.pbr_packs.get(pack, choices.default_pbr(pack)))))
	_shading.disabled = is_locked()
	_shading.tooltip_text = "Metal and gloss as the pack's files say, for the whole pack. Off: matt, like Factorio's pictures."
	_shading_back.visible = _shading.visible and choices.has_own_pbr(pack)
	_shading_back.disabled = is_locked()
	_reset.disabled = is_locked() or choices.nothing_set()
	_locked.visible = is_locked()
	for i in TABS.size():
		var b := _tabs.get_child(i) as Button
		var n := catalog.names_on(pack, str(TABS[i][0])).size()
		b.text = "%s %d" % [TABS[i][1], n]
		b.disabled = n == 0 and str(TABS[i][0]) != tab
		b.set_pressed_no_signal(str(TABS[i][0]) == tab)
	_said.text = choices.summary()
	_said.tooltip_text = _said.text
	_said.mouse_filter = Control.MOUSE_FILTER_PASS


func name_of(on: String, key: String) -> String:
	var k := on + "|" + key
	if not _names.has(k):
		_names[k] = catalog.factorio.name_of(on, key)
	return _names[k]


## The things of the pack and tab that the search finds, by name; added a slice a frame.
func _fill() -> void:
	if catalog == null:
		return
	_icons.stop()
	_list.clear()
	_cards.off.clear()
	_rows = {}
	_marks_from = -1
	var words := _find.text.strip_edges().to_lower()
	var keys := catalog.names_on(pack, tab)
	var found: Array = []
	for k: String in keys:
		if words == "" or k.contains(words) or name_of(tab, k).to_lower().contains(words) or _variant_match(k, words) != "":
			found.append(k)
	_keys = []
	_todo = found
	_empty.visible = found.is_empty()
	_empty.text = _why_empty(keys.is_empty())
	_step()
	set_process(not _todo.is_empty())
	_icons.want(pack, tab, found)
	if not _want.is_empty() and str(_want.get("key", "")) != "":
		pick(str(_want["key"]))
	_want = {}


func _why_empty(nothing: bool) -> String:
	if not nothing:
		return "Nothing matches the search."
	var problem := str(catalog.pack(pack).get("problem", ""))
	if problem != "":
		return "This pack can't be used: %s." % problem
	if pack.begins_with("builtin:") and catalog.problem != "" and pack != Catalog.FACTORIO:
		return "%s." % catalog.problem
	if pack == Catalog.FACTORIO and catalog.factorio.data == "":
		return "Factorio isn't found on this computer, so its pictures can't be shown. Set its folder in Settings."
	return "This pack has none."


## A model of the family the search found by its own name, "" when it is the family that matches.
func _variant_match(key: String, words: String) -> String:
	if tab != "models" or words == "":
		return ""
	for n: String in catalog.families(pack).get(key, []):
		if n.contains(words) or Names.variant_label(key, n).to_lower().contains(words):
			return n
	return ""


func _process(_delta: float) -> void:
	_step()
	if _todo.is_empty() and _marks_from < 0:
		set_process(false)


func _step() -> void:
	var until := Time.get_ticks_usec() + int(SLICE_MS * 1000.0)
	while not _todo.is_empty() and Time.get_ticks_usec() < until:
		var from := _keys.size()
		var part := _todo.slice(0, 20)
		_todo = _todo.slice(20)
		for i in part.size():
			var key := str(part[i])
			_keys.append(key)
			_rows[key] = from + i
			var icon: Texture2D = _icons.texture(pack, tab, key)
			_list.add_item("", icon if icon != null else _no_icon)
			_mark(from + i)
	while _marks_from >= 0 and Time.get_ticks_usec() < until:
		if _marks_from >= _keys.size():
			_marks_from = -1
			break
		_mark(_marks_from)
		_marks_from += 1


## A row's text and colour: chosen, switched off, or another pack's in use.
func _mark(i: int) -> void:
	var key := str(_keys[i])
	var ck := Choices.key_of(tab, key)
	var off := choices.is_disabled(pack, ck)
	var count := (catalog.families(pack).get(key, []) as Array).size() if tab == "models" else 1
	var used := choices.in_use(tab, key)
	_list.set_item_text(i, ("\u2715 " if off else ("\u2714 " if str(choices.choices.get(ck, "")) == pack else "")) + name_of(tab, key)
		+ (" (%d)" % count if count > 1 else ""))
	_list.set_item_custom_fg_color(i, Ui.MUTED if off or used != pack else Ui.TEXT)
	if off:
		_cards.off[i] = true
	else:
		_cards.off.erase(i)
	var where := key if used == "" else "%s\nIn use: %s" % [key, str(_pack_of(used).get("name", used))]
	_list.set_item_tooltip(i, where + ("\nSwitched off in this pack" if off else ""))


func _on_icon(key: String, texture: Texture2D) -> void:
	if _rows.has(key):
		_list.set_item_icon(int(_rows[key]), texture)


# --- picking and changing ---------------------------------------------------------------------------------------------

func picked() -> Array:
	return Array(_list.get_selected_items()).map(func(i: int) -> String: return str(_keys[i]))


## Picks one by its key, as a click does.
func pick(key: String) -> void:
	while not _rows.has(key) and not _todo.is_empty():
		_step()
	if _rows.has(key):
		_list.deselect_all()
		_list.select(int(_rows[key]))
		_list.ensure_current_is_visible()
		_on_picked()


## The keys of the rows next to one: the one under it first, as lists are mostly gone through downwards.
func beside(key: String) -> Array:
	var at := int(_rows.get(key, -2))
	return [at + 1, at - 1].filter(func(i: int) -> bool: return at >= 0 and i >= 0 and i < _keys.size()).map(func(i: int) -> String: return str(_keys[i]))


func _on_picked() -> void:
	_picking = false
	var keys := picked()
	if keys.size() == 1:
		_details.show_one(tab, str(keys[0]), pack, _variant_match(str(keys[0]), _find.text.strip_edges().to_lower()) \
			if not str(keys[0]).contains(_find.text.strip_edges().to_lower()) else "")
	elif keys.size() > 1:
		_details.show_several(tab, keys, pack)
	else:
		_details.clear()


## After a change: "" or why it wasn't made.
func changed(why: String, good := "") -> void:
	Shelf.say(app, why, good)
	_show_head()
	_marks_from = 0
	set_process(true)
	_details.refresh()


func _on_reset() -> void:
	if await app.call("confirm", "Reset your choices?", "Every model, item, icon, sound, ground tile and decorative goes by the packs' order again, and those switched off in a pack are on again. The packs' order and shading stay.", "Reset", "danger"):
		changed(choices.reset_choices(), "Your choices are reset.")


func pack_name(id: String) -> String:
	return str(_pack_of(id).get("name", id))


func pack_info(id: String) -> Dictionary:
	return _pack_of(id)
