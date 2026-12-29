extends Control
## The chosen save, at the right of the Worlds page: its picture, what is known of it and of its world, and under that what
## can be done with it. The facts scroll when there is no room for all; the buttons are always whole. No container: it takes the
## height there is, and must never ask for more.

signal asked(what: String)  # "play", "back up", "duplicate", "rename", "folder", "backups", "mods" or "delete"

const Ui := preload("res://scripts/ui/ui.gd")
const Shelf := preload("res://scripts/ui/shelf.gd")
const Worlds := preload("res://scripts/core/worlds.gd")
const WorldFacts := preload("res://scripts/core/world_facts.gd")
const Progress := preload("res://scripts/core/progress.gd")
const PackRow := preload("res://scripts/ui/pack_row.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Moved := preload("res://scripts/core/moved.gd")
const Installs := preload("res://scripts/core/installs.gd")
const LOGO := "res://assets/logo.png"
const WIDE := 286.0
const GAP := 10.0
const NAMES := 100.0  # px, so that both tables are one column
const NOTED := 50  # worlds whose facts are kept
const PACK := 20.0  # px a science pack
const BAR_GAP := 4  # px between the words and the scroll bar's room
const PICTURE_HIGH := 170.0
const PICTURE_LOW := 84.0  # in a low window
const WITH_PICTURE := 200.0  # px for the facts, under which the name would be out of sight below it

## Under one of Factorio's that Zenith plays as it is; client/scripts/menu/world_save.gd source_note() says the same.
const UNDATED := "As last played in Zenith, date unknown"
const GOES_BACK := "Saving in Zenith goes back into this save."
const ONE_AT_A_TIME := " Don't open it in Factorio at the same time: whoever saves last overwrites the other."
const KEEPS := " Zenith keeps a copy of it from before its first write."
## Of a world made in Zenith that lies there: Zenith knows it by its place, and the launcher changes nothing in Factorio's folder.
const HERE := "One of Zenith's, in the folder Zenith among Factorio's saves."
const LEFT_OUT := "It lies in Factorio's folder, so it isn't renamed or deleted from here."
const ADDED := "This save stays as it is: Zenith plays a copy in its own folder."
const AUTOSAVE := "One of Factorio's autosaves. Saving in Zenith asks for a name, and the autosave stays as it is."

var app: Control
var progress: Progress  # the page's
var picture: TextureRect
var _scroll: ScrollContainer
var _facts: VBoxContainer
var _actions: VBoxContainer
var _save := {}
var _world := {}
var _shown: Array = []
var _noted := {}  # a world's mark -> [the stamp of Zenith's file, what is in it], the newest last
var _ask := ""  # the mark to look at next
var _asking := false


func _init(a: Control) -> void:
	app = a
	custom_minimum_size.x = WIDE
	size_flags_horizontal = Control.SIZE_SHRINK_END
	var parts := Ui.scroll_list(10)
	_scroll = parts[0]
	_facts = parts[1]
	# It is made as high as its words are. With a bar that comes and goes they can need a line more beside it than without: then
	# there was no bar, and one, and none, all in one frame, until Godot's queue of messages was full and the launcher ended.
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_scroll.get_child(0).add_theme_constant_override("margin_right", BAR_GAP)
	_actions = Ui.column([], 10)
	add_child(_scroll)
	add_child(_actions)
	resized.connect(_fit)
	_facts.minimum_size_changed.connect(_fit)
	_actions.minimum_size_changed.connect(_fit)
	app.saves.preview_ready.connect(func(path: String) -> void:
		if picture != null and path == str(_save.get("picture", "")):
			_set_picture())


## `save` is one of `world`'s; with {} the side is empty.
func show_save(save: Dictionary, world: Dictionary) -> void:
	var other := str(save.get("path", "")) != str(_save.get("path", ""))
	_save = save
	_world = world
	# Made again only for something new: the click that brought the window back may be on one of its buttons.
	var now := [save, world, app.game.running(), app.game.preparing, _said_beside() if not save.is_empty() else "", _half() if not save.is_empty() else false].duplicate(true)
	if now != _shown:
		_shown = now
		Shelf.refill(self, _fill.bind(world))
	if other:
		_scroll.scroll_vertical = 0
	_ask = str(save.get("mark", ""))
	_look_at_facts()


## The pictures of the science packs have come.
func again() -> void:
	if not _save.is_empty():
		Shelf.refill(self, _fill.bind(_world))


## Zenith may write its file at any time, so it is looked at each time the side is shown; read only when it changed.
func _look_at_facts() -> void:
	if _asking:
		return
	_asking = true
	while _ask != "":
		var id := _ask
		_ask = ""
		var was: Array = _noted.get(id, ["", {}])
		var got: Array = await Installs.on_worker(WorldFacts.if_changed.bind(id, str(was[0])))
		if got.is_empty():
			continue
		_noted.erase(id)
		if _noted.size() >= NOTED:
			_noted.erase(_noted.keys()[0])
		_noted[id] = got
		if got[1] != was[1] and id == str(_save.get("mark", "")):
			Shelf.refill(self, _fill.bind(_world))
	_asking = false


func _fill(world: Dictionary) -> void:
	Ui.clear(_facts)
	Ui.clear(_actions)
	picture = null
	if _save.is_empty():
		return
	var saves: Array = world["saves"]
	picture = TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.custom_minimum_size.y = PICTURE_HIGH
	_set_picture()
	_facts.add_child(Ui.panel("deep", picture))
	var name := Ui.heading(str(_save["title"]), Ui.LEAD)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var about := PackedStringArray(["%s, %s" % [Ui.when_text(int(_save["modified"]), saves.size() > 1), Ui.size_text(int(_save["size"]))]])
	if Worlds.scattered(saves):
		about.append(_sentence(Worlds.place(_save)))
	_facts.add_child(Ui.column([name, Ui.label("\n".join(about), Ui.SMALL, Ui.MUTED, true)], 4))
	_say_world(saves)
	_fill_actions(saves)
	_fit()


## What is known of the world as a whole; nothing at all for one with a single save that Zenith has noted nothing of.
func _say_world(saves: Array) -> void:
	var lines: Array = []
	if saves.size() > 1:
		lines.append(["Saves", str(saves.size()), ""])
		lines.append(["First save here", Ui.when_text(int(saves.map(func(s: Dictionary) -> int: return int(s["modified"])).min())), "The date of the oldest save there is"])
	var started := int(saves.map(func(s: Dictionary) -> int: return int(s["started"])).max())
	if started > 0:
		lines.append(["Played from here", Ui.when_text(started), "When the launcher last started Zenith with a save of this world"])
	var noted: Dictionary = _noted.get(str(_save["mark"]), ["", {}])[1]
	var more := WorldFacts.lines(noted)
	if lines.is_empty() and more.is_empty():
		return
	var parts := Ui.column([Ui.heading("This world", Ui.BODY)], 4)
	if not lines.is_empty():
		parts.add_child(_table(lines))
	if not more.is_empty():
		var when := Ui.label(as_of(int(noted["written"])) if WorldFacts.dated(noted) else UNDATED, Ui.SMALL, Ui.MUTED, true)
		when.add_theme_font_override("font", Ui.bold())
		parts.add_child(when)
		var packs: Array = progress.packs(noted) if progress != null else []
		if not packs.is_empty():
			parts.add_child(PackRow.new(packs, PACK, true))
		parts.add_child(_table(more))
	_facts.add_child(parts)


## "As last played on 22 Dec 2026", "As last played today 14:05"
static func as_of(written: int) -> String:
	var when := Ui.when_text(written)
	var lately := when.begins_with("Today") or when.begins_with("Yesterday")
	return "As last played " + (when.left(1).to_lower() + when.substr(1) if lately else "on " + when)


## [name, value, more: a tooltip] each. A name in there can be anybody's words: plain labels only.
static func _table(lines: Array) -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 2)
	for line: Array in lines:
		var name := Ui.label(str(line[0]), Ui.SMALL, Ui.MUTED)
		name.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		name.custom_minimum_size.x = NAMES
		var value := Ui.label(str(line[1]), Ui.SMALL, Ui.TEXT, true)
		for l: Label in [name, value]:
			l.tooltip_text = str(line[2])
			l.mouse_filter = Control.MOUSE_FILTER_PASS if l.tooltip_text != "" else Control.MOUSE_FILTER_IGNORE
			grid.add_child(l)
	return grid


func _fill_actions(saves: Array) -> void:
	var added := str(_save["source"]) == "custom"
	var moved := bool(_save.get("moved", false))
	var as_it_is := bool(_save["in_place"])
	var running: bool = app.game.running()
	if _half():
		var open := _button("Open Zenith", "play", "world/play", "go")
		open.disabled = running or app.game.preparing
		open.custom_minimum_size.y = 40
		_actions.add_child(open)
		_actions.add_child(Ui.label(Moved.HALF, Ui.SMALL, Ui.WARN, true))
		return
	var own := added or str(_save["source"]) == "factorio" or (moved and not as_it_is)  # not played as it is, or not to be changed
	var words := "Play a copy" if own and not as_it_is else "Play"
	if saves.size() > 1:  # which one of them
		words += (" of " if own and not as_it_is else " ") + str(_save["inside"])
	var play := _button("Copying the save" if app.game.preparing else words, "play", "world/play", "go")
	play.disabled = running or app.game.preparing
	play.custom_minimum_size.y = 40
	play.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	play.clip_text = true
	play.tooltip_text = app.game.RUNNING if running else "%s, %s" % [_save["title"], Ui.when_text(int(_save["modified"]), true)] if saves.size() > 1 else ""
	_actions.add_child(play)
	var said: String = InPlace.held_line(app, str(_save["path"]), "Play") if app.game.in_place() else ""
	if said != "" and not running:
		_actions.add_child(Ui.label(said, Ui.SMALL, Ui.WARN, true))
	if moved and as_it_is:
		_actions.add_child(Ui.label(_said_beside(), Ui.SMALL, Ui.MUTED, true))
	var made: bool = own and not added and not moved and InPlace.made_in_zenith(str(_save["path"]))
	if own:
		_actions.add_child(Ui.label(_said_beside(), Ui.SMALL, Ui.WARN if (made or moved) and not as_it_is else Ui.MUTED, true))
	var mods := ["Mods", "mods", "Shows the mods of this world, and turns them on or off"]
	own = own and not moved  # Zenith's, wherever it lies: all of it is offered
	if own and not as_it_is and not made:
		var two := Ui.row([_button("Open folder", "folder", "world/folder"), _button(mods[0], mods[1], "world/mods")])
		for b: Button in two.get_children():
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		two.get_child(1).tooltip_text = mods[2]
		two.get_child(1).disabled = running
		_actions.add_child(two)
		return
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", Ui.GAP)
	grid.add_theme_constant_override("v_separation", Ui.GAP)
	var back_up := ["Back up", "back up", "Copies this save into the save-backups folder with today's date"]
	var backups := ["Backups", "backups", "Shows the copies of this save, and brings one back"]
	var folder := ["Open folder", "folder", ""]
	var twice := ["Duplicate", "duplicate", "Makes a second save to try things in" + (", among Zenith's own" if made else "")]
	var there: Array = [back_up, twice, folder, backups, mods] if made else [back_up, backups, folder, mods] if own else [back_up, twice, ["Rename", "rename", ""], folder, backups, mods, ["Delete", "delete", ""]]
	for i in there.size():
		var b := _button(there[i][0], there[i][1], "world/%d" % i, "danger" if there[i][1] == "delete" else "normal")
		b.tooltip_text = there[i][2]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		b.disabled = running and there[i][1] in ["duplicate", "rename", "delete", "mods"]
		grid.add_child(b)
	_actions.add_child(grid)
	if made:
		_actions.add_child(Ui.label(LEFT_OUT, Ui.SMALL, Ui.MUTED, true))
	elif running and not own:
		_actions.add_child(Ui.label("Close Zenith to change its worlds.", Ui.SMALL, Ui.MUTED, true))


func _half() -> bool:
	return Moved.unfinished(app, str(_save["path"]))


## What is said under Play of a save of Factorio's folder: how it is played, and what that means for it.
func _said_beside() -> String:
	var path := str(_save["path"])
	if _save.get("moved", false):
		return HERE + ONE_AT_A_TIME if bool(_save["in_place"]) else InPlace.copy_words(app, path)
	if str(_save["source"]) == "zenith":
		return ""
	if str(_save["source"]) == "custom":
		return ADDED
	if not bool(_save["in_place"]):
		return InPlace.copy_words(app, path)
	return AUTOSAVE if app.saves.is_autosave_name(str(_save["name"])) else GOES_BACK + ("" if InPlace.made_in_zenith(path) else KEEPS) + ONE_AT_A_TIME


func _button(text: String, what: String, key: String, kind := "normal") -> Button:
	return Shelf.name_control(Ui.button(text, func() -> void: asked.emit(what), kind), key)


static func _sentence(words: String) -> String:
	return words.left(1).to_upper() + words.substr(1)


## The picture takes what the words and buttons leave.
func _fit() -> void:
	if picture == null or size.y <= 0.0:
		return
	_actions.size = Vector2(size.x, 0.0)
	var room := maxf(0.0, size.y - _actions.get_combined_minimum_size().y - GAP)
	var frame := picture.get_parent() as Control
	frame.visible = room >= WITH_PICTURE
	var words := _facts.get_combined_minimum_size().y - (picture.custom_minimum_size.y if frame.visible else 0.0)
	picture.custom_minimum_size.y = clampf(floorf(room - words), PICTURE_LOW, PICTURE_HIGH)
	_scroll.size = Vector2(size.x, minf(room, words + (picture.custom_minimum_size.y if frame.visible else 0.0)))
	_actions.position.y = _scroll.size.y + GAP


func _set_picture() -> void:
	var of := str(_save["picture"])
	var texture: Texture2D = app.saves.preview(of) if of != "" else null
	picture.texture = texture if texture != null else load(LOGO) if ResourceLoader.exists(LOGO) else null
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if texture != null else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.modulate = Color.WHITE if texture != null else Color(1, 1, 1, 0.4)
