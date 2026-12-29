extends "res://scripts/ui/page.gd"
## The screenshots and recordings made in Zenith: small ones on the left, the chosen one large on the right with what can be
## done with it. The folders are read on a worker each time the page is opened or the window comes back to the front, and
## of the small pictures only those in sight are made.

const Item := preload("res://scripts/ui/item.gd")
const Grid := preload("res://scripts/ui/card_grid.gd")
const View := preload("res://scripts/ui/capture_view.gd")
const Captures := preload("res://scripts/core/captures.gd")
const Content := preload("res://scripts/core/content.gd")

const KINDS := [["", "All"], ["screenshot", "Screenshots"], ["recording", "Recordings"]]
const AT_ONCE := 2  # small pictures being made
const LOOKS_KEPT := 150  # of them, in memory; about 270 KB each
const HOW := "While you play, F12 takes a screenshot, and Ctrl+Shift+F8 starts and stops a recording. The Cinematic camera add-on does that."

var open_outside := func(path: String) -> void: OS.shell_open(path)  # tests: opens nothing
var _all: Array = []
var _items: Array = []  # what the grid shows
var _kind := ""
var _chosen := {}
var _where := {}
var _looks := {}  # stamp -> what captures.gd look() said, `texture` with it; the last used at the end
var _looking := {}  # stamps
var _listing := false
var _again := false
var _listed := false
var _kinds: Array[Button] = []
var _grid: Grid
var _nothing: VBoxContainer
var _right: PanelContainer
var _view: View
var _name: Label
var _facts: Label
var _buttons: HBoxContainer
var _folders: Array[Button] = []  # to open the screenshots', the recordings'


func build() -> void:
	_grid = Grid.new(_card)
	_grid.chose.connect(func(i: int) -> void: _choose(_items[i]))
	_grid.moved.connect(_look_on)
	_nothing = Ui.column([], 12)
	_nothing.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_nothing.visible = false
	var kinds := Ui.row([], 4)
	var group := ButtonGroup.new()
	for k: Array in KINDS:
		var b := Ui.button(str(k[1]), show_kind.bind(str(k[0])))
		b.theme_type_variation = "Nav"
		b.add_theme_font_size_override("font_size", Ui.SMALL)
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(str(k[0]) == _kind)
		_kinds.append(b)
		kinds.add_child(b)
	var left := Ui.panel("deep", Ui.column([kinds, _grid, _nothing], 8))
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.7

	_view = View.new()
	_view.app = app
	_name = Ui.heading("", Ui.LEAD)
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_facts = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	_buttons = Ui.row([
		Ui.button("Open", func() -> void: open_outside.call(_view.file()), "normal", "Opens it in the program your computer has for it"),
		Ui.button("Show in folder", func() -> void: OS.shell_show_in_file_manager(_view.file())),
		Ui.spacer(),
		Ui.button("Delete", _delete, "danger"),
	])
	var column := Ui.column([_view, _name, _facts, _buttons], 8)
	column.resized.connect(_give_room)
	_facts.minimum_size_changed.connect(_give_room)
	_right = Ui.panel("frame", column)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.visible = false
	var split := Ui.row([left, _right], 12)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	get_window().focus_entered.connect(_on_window)
	app.game.changed.connect(func() -> void: _view._say())


func header_actions() -> Array[Control]:
	for f: Array in [["Screenshots folder", "screenshot"], ["Recordings folder", "recording"]]:
		var b := Ui.button(str(f[0]), _open_folder.bind(str(f[1])))
		b.disabled = true
		_folders.append(b)
	return [_folders[0], _folders[1]]


func shown(_args: Dictionary = {}) -> void:
	_reload()


## The keyboard's place when the page is opened: the chosen one, else the tabs.
func first_focus() -> Control:
	var c := _grid.card(_grid.chosen)
	return c if c != null else _kinds[0]


func _on_window() -> void:
	if is_visible_in_tree():
		_reload()


## Until everything that was begun is done: tests.
func quiet() -> void:
	while _listing or not _looking.is_empty():
		await get_tree().process_frame
	await _view.quiet()


# --- the list ------------------------------------------------------------------------------------------------------

func _reload() -> void:
	_again = _listing
	if _listing:
		return
	_listing = true
	var done := busy("Looking through the folders") if not _listed else Callable()
	while true:
		_again = false
		var where := Captures.folders(app.zenith)
		var got: Array = await Content.off_thread(app, func() -> Variant: return [Captures.list(where),
			Captures.folder_now("screenshot", where), Captures.folder_now("recording", where)])
		_where = {"screenshot": got[1], "recording": got[2]}
		if got[0] != _all or not _listed:
			_all = got[0]
			_listed = true
			_fill()
		if not _again:
			break
	if done.is_valid():
		done.call()
	_listing = false
	for i in _folders.size():
		var dir := str(_where[KINDS[i + 1][0]])
		_folders[i].disabled = dir == ""
		_folders[i].tooltip_text = dir if dir != "" else "There is none yet: Zenith makes it with the first one."


func show_kind(kind: String) -> void:
	_kind = kind
	for i in _kinds.size():
		_kinds[i].set_pressed_no_signal(str(KINDS[i][0]) == kind)
	_fill()


func _fill() -> void:
	var before := _grid.chosen
	_items = _all.filter(func(i: Dictionary) -> bool: return _kind == "" or i["kind"] == _kind)
	var at := -1
	for i in _items.size():
		if _items[i]["path"] == _chosen.get("path", ""):
			at = i
	if at < 0 and not _items.is_empty():  # after a deletion the next one, else the newest
		at = clampi(before, 0, _items.size() - 1) if not _all.any(func(i: Dictionary) -> bool: return i["path"] == _chosen.get("path", "")) else 0
	_grid.visible = not _items.is_empty()
	_right.visible = _grid.visible
	_nothing.visible = not _grid.visible
	_grid.fill(_items.size(), at)
	if _items.is_empty():
		_choose({})
		_say_nothing()
	elif _items[at] != _chosen:
		_choose(_items[at])
	var films := _all.filter(func(i: Dictionary) -> bool: return i["kind"] == "recording").size()
	subtitle = "%s, %s" % [_many(_all.size() - films, "screenshot"), _many(films, "recording")] if not _all.is_empty() else "None yet"


static func _many(n: int, what: String) -> String:
	return "%d %s" % [n, what if n == 1 else what + "s"]


func _say_nothing() -> void:
	Ui.clear(_nothing)
	var what: String = {"": "screenshots or recordings", "screenshot": "screenshots", "recording": "recordings"}[_kind]
	var addon := {}
	for a: Dictionary in app.addons.list():
		if Content.same_id(str(a["id"]), Captures.ADDON):
			addon = a
	var words := HOW
	if addon.is_empty():
		words += " It isn't installed."
	elif not bool(addon["on"]):
		words += " It is switched off."
	_nothing.add_child(Ui.empty("There are no %s yet.\n%s" % [what, words], "screenshots"))
	if addon.is_empty() or not bool(addon["on"]):
		var go := Ui.button("Go to Add-ons", func() -> void: app.open_page("addons", {"tab": "official"} if addon.is_empty() else {}))
		go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_nothing.add_child(go)
		var room := Control.new()
		room.custom_minimum_size.y = 40
		_nothing.add_child(room)


# --- the cards -----------------------------------------------------------------------------------------------------

## Its world is a recording's name; the day and time is in every card.
static func _title(item: Dictionary) -> String:
	return str(item["world"]) if item["kind"] == "recording" else str(item["name"])


static func _pixels(look: Dictionary) -> String:
	return "%d × %d" % [look["pixels"].x, look["pixels"].y] if look.get("pixels", Vector2i.ZERO) != Vector2i.ZERO else ""


func _about(item: Dictionary) -> String:
	var look: Dictionary = _looks.get(item["stamp"], {})
	var bits := PackedStringArray([_pixels(look), Ui.size_text(look.get("size", item["size"])) if look.get("size", item["size"]) >= 0 else ""])
	return "%s\n%s" % [Ui.when_text(int(item["modified"])), ", ".join(Array(bits).filter(func(b: String) -> bool: return b != ""))]


func _card(i: int) -> Item:
	var item: Dictionary = _items[i]
	var c := Item.new(_title(item), _about(item), Callable(), "")
	c.title.autowrap_mode = TextServer.AUTOWRAP_OFF
	c.title.max_lines_visible = 1
	c.set_meta("picture", c.picture(null))
	c.set_meta("stamp", item["stamp"])
	_dress(c, item)
	return c


## What look() has found of it.
func _dress(c: Item, item: Dictionary) -> void:
	var look: Dictionary = _looks.get(item["stamp"], {})
	var film: bool = item["kind"] == "recording"
	c.under.text = _about(item)
	c.accessibility_name = "%s %s, %s" % ["Recording of" if film else "Screenshot", _title(item), c.under.text.replace("\n", ", ")]
	var picture: TextureRect = c.get_meta("picture")
	Ui.clear(picture)
	picture.texture = look.get("texture")
	if film:
		var mark := Ui.row([Ui.icon("play", 11, Ui.ACCENT)], 5)
		if look.get("seconds", 0.0) > 0.0:
			mark.add_child(Ui.label(View.time_text(look["seconds"]), Ui.SMALL))
			c.accessibility_name += ", " + View.time_text(look["seconds"]) + " long"
		_lay(picture, Ui.panel("chip", mark), Control.PRESET_BOTTOM_RIGHT)
	if not look.is_empty() and look["texture"] == null:
		_lay(picture, Ui.icon("screenshots", 34, Ui.FAINT), Control.PRESET_CENTER)
		c.tooltip_text = "This one can't be shown. It may be damaged, or not finished yet."


static func _lay(on: Control, what: Control, where: Control.LayoutPreset) -> void:
	if what is PanelContainer:
		what.add_theme_stylebox_override("panel", Ui.box("chip", 7, 0))
	on.add_child(what)
	what.set_anchors_and_offsets_preset(where)
	what.grow_horizontal = Control.GROW_DIRECTION_BEGIN if where == Control.PRESET_BOTTOM_RIGHT else Control.GROW_DIRECTION_BOTH
	what.grow_vertical = what.grow_horizontal
	what.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in what.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


## Makes the next small picture that is missing: the chosen one's, then those in sight from the top.
func _look_on() -> void:
	if not is_visible_in_tree():
		return
	var wanted: Array = [_chosen] if not _chosen.is_empty() else []
	for i: int in _grid.in_sight():
		wanted.append(_items[i])
	for item: Dictionary in wanted:
		if _looking.size() >= AT_ONCE:
			return
		if not _looks.has(item["stamp"]) and not _looking.has(item["stamp"]):
			_look(item)


func _look(item: Dictionary) -> void:
	var stamp := str(item["stamp"])
	_looking[stamp] = true
	var look: Dictionary = await Content.off_thread(app, func() -> Variant: return Captures.look(item))
	_looking.erase(stamp)
	look["texture"] = null
	if look["picture"] != null:
		(look["picture"] as Image).generate_mipmaps()
		look["texture"] = ImageTexture.create_from_image(look["picture"])
	look.erase("picture")
	_forget()
	_looks[stamp] = look
	for i: int in _grid.in_sight():
		if _items[i]["stamp"] == stamp and _grid.card(i) != null:
			_dress(_grid.card(i), _items[i])
	if stamp == _chosen.get("stamp", ""):
		_view.small_picture(look["texture"])
		_say_facts()
	_look_on()


## Those out of sight go first when there are too many; one that is scrolled back to is read from the cache folder.
func _forget() -> void:
	if _looks.size() < LOOKS_KEPT:
		return
	var needed := {_chosen.get("stamp", ""): true}
	for i: int in _grid.in_sight():
		needed[_items[i]["stamp"]] = true
	for stamp: String in _looks.keys():
		if _looks.size() < LOOKS_KEPT:
			return
		if not needed.has(stamp):
			_looks.erase(stamp)


# --- the chosen one ------------------------------------------------------------------------------------------------

func _choose(item: Dictionary) -> void:
	_chosen = item
	if item.is_empty():
		_view.pause()
		return
	var look: Dictionary = _looks.get(item["stamp"], {})
	_name.text = _title(item)
	_say_facts()
	_view.show_one(item, look.get("texture"))
	_look_on()


func _say_facts() -> void:
	var look: Dictionary = _looks.get(_chosen["stamp"], {})
	var film: bool = _chosen["kind"] == "recording"
	var bits: Array = ["Recording" if film else "Screenshot", Ui.when_text(int(_chosen["modified"])), _pixels(look)]
	if look.get("seconds", 0.0) > 0.0:
		bits.append(View.time_text(look["seconds"]))
	var size_now: int = look.get("size", _chosen["size"])
	if size_now >= 0:
		bits.append(Ui.size_text(size_now))
	if film and _chosen["files"].size() > 1:
		bits.append("%d files" % _chosen["files"].size())
	_facts.text = " · ".join(bits.filter(func(b: String) -> bool: return b != ""))


## The picture gets what the words and buttons under it leave.
func _give_room() -> void:
	var column := _view.get_parent() as VBoxContainer
	var rest := 0.0
	for c: Control in [_name, _facts, _buttons]:
		rest += c.get_combined_minimum_size().y + column.get_theme_constant("separation")
	if column.size.y - rest != _view.most:
		_view.most = column.size.y - rest
		_view.fit.call_deferred()


func _open_folder(kind: String) -> void:
	open_outside.call(str(_where.get(kind, "")))


var _deleting := false  # from the press on Delete until it is gone, or stays


func _delete() -> void:
	if _deleting or _chosen.is_empty():
		return
	_deleting = true
	var item := _chosen
	var film: bool = item["kind"] == "recording"
	var words := "%s goes to the recycle bin. " % str(item["path"]).get_file()
	if film:
		words = "The recording of %s in the folder %s, with %s, goes to the recycle bin. " % [item["world"], item["name"], _many(item["files"].size(), "file")]
	if not await app.confirm("Delete this recording?" if film else "Delete %s?" % str(item["path"]).get_file(), words + Ui.BIN_NOTE, "Delete", "danger"):
		_deleting = false
		return
	_view.pause()
	await _view.quiet()  # an open file can't be moved
	var done := busy("Deleting")
	var why := str(await Content.off_thread(self, Captures.trash.bind(item, bool(app.game.running()))))
	done.call()
	_deleting = false
	app.toast(why if why != "" else "Removed.", "bad" if why != "" else "good")
	_reload()
